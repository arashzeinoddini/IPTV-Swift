import XCTest
import ZebraCore
@testable import FeatureHome

/// S7 §3.8. The prefetch lives in `ZebraCore` — Details reads what it warms and Home does not own it —
/// but its **one interesting property** is a statement about `HomeQueryKeys`, so the test lives here,
/// where it can assert against the real key builder instead of a hand-written array.
@MainActor
final class SessionListsPrefetchTests: XCTestCase {

    private let collectionsKey = HomeQueryKeys.collections(type: nil, genreId: nil)

    /// `nonisolated` and `static` so it can be handed in as the `@Sendable` key builder — which is
    /// also the honest shape: `HomeQueryKeys.items` is pure.
    nonisolated static func rowKey(_ collectionKey: String) -> QueryKey {
        HomeQueryKeys.items(collectionKey: collectionKey, perPage: FeedPageSize.singlePageItems, type: nil)
    }

    private func makePrefetch(
        client: QueryClient,
        feed: FeedServiceStub,
        onSleep: (@Sendable (Duration) async -> Void)? = nil
    ) -> SessionListsPrefetch {
        SessionListsPrefetch(
            queryClient: client,
            feed: feed,
            collectionsKey: collectionsKey,
            rowKey: { key in Self.rowKey(key) },
            sleep: onSleep ?? { _ in }
        )
    }

    private func seedCollections(_ client: QueryClient, _ collections: [FeedCollection]) throws {
        try client.cache.setValue(
            PagedQuery(pages: [HomeFixture.page(collections, perPage: 5)]),
            forKey: collectionsKey,
            updatedAt: Date(),
            gcTime: 86_400,
            persist: false
        )
    }

    // MARK: - The key

    /// **The whole point.** The prefetch must write the *same* entry the row query reads, or an
    /// in-flight screen query creates a second copy and the de-duplication that makes this cheap is gone
    /// (`useSessionListsPrefetch.ts:88-95`).
    func testWarmsExactlyTheKeyTheSinglePageRowQueryUses() async throws {
        let client = HomeTestQueryClient.make()
        let feed = FeedServiceStub()
        try seedCollections(client, [HomeFixture.collection("continue_watching"),
                                     HomeFixture.collection("favorites")])
        feed.itemPages["continue_watching#1"] = HomeFixture.page([HomeFixture.item(1)], perPage: 50)
        feed.itemPages["favorites#1"] = HomeFixture.page([HomeFixture.item(2)], perPage: 50)

        await makePrefetch(client: client, feed: feed).run(snapshot: HomeFixture.snapshotFullyProvisioned)

        for key in ["continue_watching", "favorites"] {
            let expected = HomeQueryKeys.items(collectionKey: key, perPage: 50, type: nil)
            XCTAssertNotNil(
                try client.cache.value(forKey: expected, as: PagedQuery<FeedItem>.self),
                "\(key) must be warmed under the row query's own key"
            )
        }
        XCTAssertEqual(feed.itemsCalls.map(\.perPage), [50, 50])
        XCTAssertEqual(feed.itemsCalls.map(\.type), [nil, nil])
        XCTAssertEqual(feed.itemsCalls.map(\.genreId), [nil, nil])
    }

    /// Ordinary rows are none of its business: it warms only the two the status lookups read.
    func testOnlySinglePageRowsAreWarmed() async throws {
        let client = HomeTestQueryClient.make()
        let feed = FeedServiceStub()
        try seedCollections(client, [HomeFixture.collection("trending"),
                                     HomeFixture.collection("continue_watching")])
        feed.itemPages["continue_watching#1"] = HomeFixture.page([HomeFixture.item(1)], perPage: 50)

        await makePrefetch(client: client, feed: feed).run(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(feed.itemsCalls.map(\.key), ["continue_watching"])
    }

    // MARK: - Who it runs for

    func testGuestsAreSkippedEntirely() async throws {
        let client = HomeTestQueryClient.make()
        let feed = FeedServiceStub()
        try seedCollections(client, [HomeFixture.collection("favorites")])

        await makePrefetch(client: client, feed: feed).run(snapshot: HomeFixture.snapshotGuest)

        XCTAssertTrue(feed.itemsCalls.isEmpty)
    }

    func testItRunsAtMostOncePerSession() async throws {
        let client = HomeTestQueryClient.make()
        let feed = FeedServiceStub()
        try seedCollections(client, [HomeFixture.collection("favorites")])
        feed.itemPages["favorites#1"] = HomeFixture.page([HomeFixture.item(1)], perPage: 50)

        let prefetch = makePrefetch(client: client, feed: feed)
        await prefetch.run(snapshot: HomeFixture.snapshotFullyProvisioned)
        await prefetch.run(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(feed.itemsCalls.count, 1)
    }

    // MARK: - The cold-launch race

    /// The collections entry is not there yet — React sleeps 5 s and tries once more
    /// (`useSessionListsPrefetch.ts:117`). Nothing is thrown either way.
    func testItSkipsQuietlyAndRetriesOnceWhenTheCollectionsEntryIsMissing() async throws {
        let client = HomeTestQueryClient.make()
        let feed = FeedServiceStub()
        let sleeps = SleepRecorder()

        let prefetch = makePrefetch(client: client, feed: feed, onSleep: { duration in
            await sleeps.record(duration)
        })
        await prefetch.run(snapshot: HomeFixture.snapshotFullyProvisioned)

        let recorded = await sleeps.durations
        XCTAssertEqual(recorded, [SessionListsPrefetch.retryDelay])
        XCTAssertTrue(feed.itemsCalls.isEmpty, "two misses means two no-ops, not a request")
    }

    /// …and when the entry lands during the wait, the retry warms it.
    func testTheRetryWarmsTheRowsWhenTheCollectionsEntryArrivesInTheMeantime() async throws {
        let client = HomeTestQueryClient.make()
        let feed = FeedServiceStub()
        feed.itemPages["favorites#1"] = HomeFixture.page([HomeFixture.item(1)], perPage: 50)

        let prefetch = SessionListsPrefetch(
            queryClient: client,
            feed: feed,
            collectionsKey: collectionsKey,
            rowKey: { key in Self.rowKey(key) },
            sleep: { _ in
                await MainActor.run {
                    try? client.cache.setValue(
                        PagedQuery(pages: [HomeFixture.page([HomeFixture.collection("favorites")], perPage: 5)]),
                        forKey: HomeQueryKeys.collections(type: nil, genreId: nil),
                        updatedAt: Date(),
                        gcTime: 86_400,
                        persist: false
                    )
                }
            }
        )
        await prefetch.run(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(feed.itemsCalls.map(\.key), ["favorites"])
    }

    /// A failing request is swallowed — `QueryClient.prefetch` already does that, and a prefetch that
    /// surfaced an error would break whatever screen happened to be starting up.
    func testAFailedRowNeverThrows() async throws {
        let client = HomeTestQueryClient.make()
        let feed = FeedServiceStub()
        feed.failingItemKeys = ["favorites"]
        try seedCollections(client, [HomeFixture.collection("favorites")])

        await makePrefetch(client: client, feed: feed).run(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertNil(try client.cache.value(forKey: Self.rowKey("favorites"), as: PagedQuery<FeedItem>.self))
    }
}

private actor SleepRecorder {
    private(set) var durations: [Duration] = []
    func record(_ duration: Duration) { durations.append(duration) }
}

/// **A cold cache is the case this exists for, and it used to be the one case it could not handle.**
///
/// The prefetch only warmed rows from an already-cached collections list. Every login drops the cache, so
/// after signing in there is no such list and nobody writes one unless the user walks to Home — which is
/// exactly the walk this component exists to make unnecessary. A user who signed in on the Favorites
/// screen and stayed there saw an empty list for an account with favourites.
@MainActor
final class SessionListsPrefetchColdCacheTests: XCTestCase {

    private let collectionsKey = HomeQueryKeys.collections(type: nil, genreId: nil)

    nonisolated static func rowKey(_ collectionKey: String) -> QueryKey {
        HomeQueryKeys.items(collectionKey: collectionKey, perPage: FeedPageSize.singlePageItems, type: nil)
    }

    private func makePrefetch(client: QueryClient, feed: FeedServiceStub) -> SessionListsPrefetch {
        SessionListsPrefetch(
            queryClient: client,
            feed: feed,
            collectionsKey: collectionsKey,
            rowKey: { key in Self.rowKey(key) },
            sleep: { _ in }
        )
    }

    private func stubbedFeed() -> FeedServiceStub {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [
                HomeFixture.collection("continue_watching"),
                HomeFixture.collection("favorites"),
                HomeFixture.collection("trending")
            ],
            perPage: 5
        )
        feed.itemPages["continue_watching#1"] = HomeFixture.page([HomeFixture.item(550)])
        feed.itemPages["favorites#1"] = HomeFixture.page([HomeFixture.item(680)])
        return feed
    }

    private let signedIn = AuthSnapshot(
        isAuthenticated: true, isGuest: false, subscriptionActive: true,
        hasUsedFreeTrial: false, hasPlaylist: true, playlistExpired: false
    )

    // MARK: - The fix

    func testItFetchesTheCollectionsListWhenTheCacheHasNone() async {
        let client = HomeTestQueryClient.make()
        let feed = stubbedFeed()

        await makePrefetch(client: client, feed: feed).run(snapshot: signedIn)

        XCTAssertEqual(feed.collectionsCalls.count, 1)
        XCTAssertEqual(Set(feed.itemsCalls.map(\.key)), ["continue_watching", "favorites"])
    }

    /// And the rows really land in the cache the screens read.
    func testTheRowsAreInTheCacheAfterwards() async throws {
        let client = HomeTestQueryClient.make()

        await makePrefetch(client: client, feed: stubbedFeed()).run(snapshot: signedIn)

        let favorites = try XCTUnwrap(
            client.cache.value(forKey: Self.rowKey("favorites"), as: PagedQuery<FeedItem>.self)
        )
        XCTAssertEqual(favorites.items.map(\.tmdbId), [680])
    }

    /// **Only the two session lists.** Fetching every row would be the trip to Home this replaces.
    func testItDoesNotWarmTheCatalogueRows() async {
        let feed = stubbedFeed()

        await makePrefetch(client: HomeTestQueryClient.make(), feed: feed).run(snapshot: signedIn)

        XCTAssertFalse(feed.itemsCalls.contains { $0.key == "trending" })
    }

    // MARK: - Cheapness

    /// A warm cache still costs nothing: `prefetch` returns a fresh entry without asking.
    func testAWarmCollectionsEntryIsNotRefetched() async throws {
        let client = HomeTestQueryClient.make()
        let feed = stubbedFeed()
        try client.cache.setValue(
            PagedQuery(pages: [HomeFixture.page([HomeFixture.collection("favorites")], perPage: 5)]),
            forKey: collectionsKey,
            updatedAt: Date(),
            gcTime: 86_400,
            persist: false
        )

        await makePrefetch(client: client, feed: feed).run(snapshot: signedIn)

        XCTAssertTrue(feed.collectionsCalls.isEmpty, "the cached list answered")
    }

    /// Guests have neither list, and the endpoints would 401.
    func testAGuestAsksForNothing() async {
        let feed = stubbedFeed()
        let guest = AuthSnapshot(
            isAuthenticated: false, isGuest: true, subscriptionActive: false,
            hasUsedFreeTrial: false, hasPlaylist: false, playlistExpired: false
        )

        await makePrefetch(client: HomeTestQueryClient.make(), feed: feed).run(snapshot: guest)

        XCTAssertTrue(feed.collectionsCalls.isEmpty)
        XCTAssertTrue(feed.itemsCalls.isEmpty)
    }
}
