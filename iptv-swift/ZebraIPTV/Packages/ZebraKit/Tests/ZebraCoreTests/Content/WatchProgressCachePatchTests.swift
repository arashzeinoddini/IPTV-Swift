import XCTest
@testable import ZebraCore

/// Reporting a position must also *write* it, or nothing in the app knows where the user got to.
///
/// The bug these cover: the reporter POSTed and stopped. `ContentStatusResolver.watchProgressKey` was
/// documented as the key the player writes and had no writer at all, so Details re-read a cache nobody
/// had touched and `Resume` offered whatever the last feed fetch had said.
@MainActor
final class WatchProgressCachePatchTests: XCTestCase {

    private var client: QueryClient!

    override func setUp() async throws {
        client = QueryClient(cache: QueryCache(), persister: InMemoryQueryPersister(), sleep: { _ in })
    }

    // MARK: - 1. The per-title entry

    /// The one `DetailsViewModel.reappear()` reads back to turn Play into `Resume`.
    func testTheResumePositionIsWritten() {
        apply(current: 900, duration: 5400)

        XCTAssertEqual(perTitleProgress()?.current, 900)
        XCTAssertEqual(perTitleProgress()?.duration, 5400)
    }

    /// **First watch of a title.** Nothing in the cache had ever heard of it, so an implementation that
    /// only patched existing entries would leave no `Resume` at all — the worst version of the bug.
    func testAFirstWatchCreatesTheEntry() {
        XCTAssertNil(perTitleProgress())

        apply(current: 60, duration: 5400)

        XCTAssertEqual(perTitleProgress()?.current, 60)
    }

    /// `VersionSelection` rung 3 resumes on the *version* the user was watching, and matches on these.
    func testTheVersionIdsTravelWithThePosition() {
        apply(current: 900, duration: 5400, streamId: 8080)

        XCTAssertEqual(perTitleProgress()?.streamId, 8080)
    }

    /// A periodic tick that ran before the server answered carries no `watchId`. Dropping the one an
    /// earlier sync learned would take *Remove from Continue Watching* off the card menu mid-film.
    func testAnEarlierWatchIdSurvivesATickThatHasNone() {
        apply(current: 60, duration: 5400, watchId: 4242)
        apply(current: 180, duration: 5400, watchId: nil)

        XCTAssertEqual(perTitleProgress()?.watchId, "4242")
        XCTAssertEqual(perTitleProgress()?.current, 180, "but the position is the new one")
    }

    // MARK: - Refusals

    /// The payload has no position for live, and the row it feeds has no bar.
    func testLiveIsNotWritten() {
        WatchProgressCachePatch.apply(
            meta: WatchingMeta(kind: .live, tmdbId: 550, streamId: 7, videoURL: "http://x/a.ts"),
            current: 900,
            duration: 5400,
            watchId: nil,
            queryClient: client
        )

        XCTAssertNil(perTitleProgress())
    }

    /// A duration the player has not measured yet would write a bar with no denominator. `WatchingPayload`
    /// refuses to send in the same case, so refusing to write keeps the two halves saying the same thing.
    func testNothingIsWrittenBeforeTheDurationIsKnown() {
        apply(current: 30, duration: 0)

        XCTAssertNil(perTitleProgress())
    }

    // MARK: - 3. The rows

    func testTheContinueWatchingRowIsUpdatedInPlace() {
        seedContinueWatchingRow(with: [item(550, name: "Fight Club"), item(680)])

        apply(current: 900, duration: 5400)

        let row = cachedRow()
        XCTAssertEqual(row?.map(\.tmdbId), [550, 680], "no reordering — the card must not move under the user")
        XCTAssertEqual(row?.first?.watchProgress?.current, 900)
        XCTAssertEqual(row?.first?.name, "Fight Club", "and the card keeps what the player never knew")
    }

    /// A title not in the row yet goes to the head: what you just started is the first thing you should
    /// see in Continue Watching.
    func testANewTitleIsPrepended() {
        seedContinueWatchingRow(with: [item(680)])

        apply(current: 60, duration: 5400)

        XCTAssertEqual(cachedRow()?.map(\.tmdbId), [550, 680])
    }

    /// The player is handed ids and a URL, not artwork. React scans the other rows for it and so does
    /// this — otherwise the most visible row on the screen gains a grey rectangle.
    func testTheArtworkIsFoundInAnotherRow() {
        seedRow(key: "trending", items: [item(550, name: "Fight Club", poster: "/p550.jpg")])
        seedContinueWatchingRow(with: [])

        apply(current: 60, duration: 5400)

        XCTAssertEqual(cachedRow()?.first?.poster, "/p550.jpg")
        XCTAssertEqual(cachedRow()?.first?.name, "Fight Club")
    }

    /// Nothing cached to patch means no row to write into, so the collections list is marked for a
    /// refetch instead — React's own fallback.
    func testWithNoCachedRowTheCollectionsAreInvalidated() {
        seedRow(key: "trending", items: [item(550)])
        // `invalidate` clears `updatedAt`, which is what makes the next `fetch` go to the network.
        try? client.cache.setValue(["seed"], forKey: QueryKeys.feedCollections, updatedAt: Date())
        XCTAssertNotNil(client.cache.entry(forKey: QueryKeys.feedCollections)?.updatedAt)

        apply(current: 60, duration: 5400)

        XCTAssertNil(client.cache.entry(forKey: QueryKeys.feedCollections)?.updatedAt)
    }

    // MARK: - 2. The hero

    func testTheHerosProgressBarIsPatchedRatherThanBlanked() {
        let key = ContentStatusResolver.minifyKey(tmdbId: 550, kind: .movie)
        try? client.cache.setValue(
            MinifyContentDetails(tmdbId: 550, type: "movie", title: "Fight Club"),
            forKey: key,
            updatedAt: Date()
        )

        apply(current: 900, duration: 5400)

        let patched = (try? client.cache.value(forKey: key, as: MinifyContentDetails.self)) ?? nil
        XCTAssertEqual(patched?.watchProgress?.current, 900)
        XCTAssertEqual(patched?.title, "Fight Club", "the rest of the entry is untouched")
    }

    // MARK: - Helpers

    private func apply(
        current: Double,
        duration: Double,
        streamId: Int? = nil,
        watchId: Int? = nil
    ) {
        WatchProgressCachePatch.apply(
            meta: WatchingMeta(
                kind: .movie,
                tmdbId: 550,
                streamId: streamId,
                videoURL: "http://x/a.mkv"
            ),
            current: current,
            duration: duration,
            watchId: watchId,
            queryClient: client
        )
    }

    private func perTitleProgress() -> WatchProgress? {
        (try? client.cache.value(
            forKey: ContentStatusResolver.watchProgressKey(tmdbId: 550, kind: .movie),
            as: WatchProgress.self
        )) ?? nil
    }

    private func item(
        _ tmdbId: Int,
        name: String? = nil,
        poster: String? = nil
    ) -> FeedItem {
        FeedItem(tmdbId: tmdbId, name: name, poster: poster, type: .movie)
    }

    private var continueWatchingKey: QueryKey {
        QueryKeys.feedCollectionItems.appending("continue_watching", "infinite", "50", "none")
    }

    private func seedContinueWatchingRow(with items: [FeedItem]) {
        try? client.cache.setValue(paged(items), forKey: continueWatchingKey, updatedAt: Date())
    }

    private func seedRow(key: String, items: [FeedItem]) {
        try? client.cache.setValue(
            paged(items),
            forKey: QueryKeys.feedCollectionItems.appending(key, "infinite", "20", "none"),
            updatedAt: Date()
        )
    }

    private func paged(_ items: [FeedItem]) -> PagedQuery<FeedItem> {
        var query = PagedQuery<FeedItem>()
        query.append(
            Page(
                items: items,
                pagination: Pagination(page: 1, perPage: 50, totalItems: items.count, total: 1, hasNext: false)
            )
        )
        return query
    }

    private func cachedRow() -> [FeedItem]? {
        let paged = (try? client.cache.value(
            forKey: continueWatchingKey,
            as: PagedQuery<FeedItem>.self
        )) ?? nil
        return paged?.pages.first?.items
    }
}
