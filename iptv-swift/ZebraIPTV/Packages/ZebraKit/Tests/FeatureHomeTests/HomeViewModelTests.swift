import XCTest
import ZebraCore
@testable import FeatureHome
import ZebraHero

/// S2 §5 bullets 9–13.
@MainActor
final class HomeViewModelTests: XCTestCase {

    // MARK: - 9. Appearance sequence

    func testAppearLoadsCollectionsThenEachRowSerially() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("trending"), HomeFixture.collection("new_releases")],
            perPage: 5
        )
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1), HomeFixture.item(2)])
        feed.itemPages["new_releases#1"] = HomeFixture.page([HomeFixture.item(3)])

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(feed.collectionsCalls, [.init(page: 1, type: nil, genreId: nil)])
        XCTAssertEqual(
            feed.itemsCalls.map(\.key),
            ["trending", "new_releases"],
            "rows load one at a time, in server order"
        )
        XCTAssertEqual(model.rows.map(\.collection.key), ["trending", "new_releases"])
        XCTAssertEqual(model.rows[0].items.count, 2)
        XCTAssertFalse(model.isLoadingCollections)
        XCTAssertNil(model.error)
    }

    func testAppearIsIdempotent() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        await model.appear(snapshot: HomeFixture.snapshotGuest)

        XCTAssertEqual(feed.collectionsCalls.count, 1)
        XCTAssertEqual(model.headerCard, .none, "the second, guest snapshot must not re-resolve it")
    }

    /// Only the continue-watching and favorites rows are invalidated on appear — everything else keeps
    /// its cached pages, which is what makes a return to Home instant.
    func testAppearInvalidatesOnlyTheSessionListRowCaches() async {
        let client = HomeTestQueryClient.make()

        // Pre-warm three item caches as if a previous appearance had loaded them.
        let keys = [
            HomeQueryKeys.items(collectionKey: "continue_watching", perPage: 50, type: nil),
            HomeQueryKeys.items(collectionKey: "favorites", perPage: 50, type: nil),
            HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: nil)
        ]
        for key in keys {
            var paged = PagedQuery<FeedItem>()
            paged.append(HomeFixture.page([HomeFixture.item(1)]))
            try? client.cache.setValue(paged, forKey: key, updatedAt: Date())
        }
        for key in keys {
            XCTAssertTrue(client.cache.isFresh(key, staleTime: QueryOptions.longLived.staleTime))
        }

        let feed = FeedServiceStub()
        feed.collectionsError = FeedServiceStub.StubError.scripted
        let model = makeModel(feed: feed, client: client)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        let staleTime = QueryOptions.longLived.staleTime
        XCTAssertFalse(client.cache.isFresh(keys[0], staleTime: staleTime), "continue_watching")
        XCTAssertFalse(client.cache.isFresh(keys[1], staleTime: staleTime), "favorites")
        XCTAssertTrue(client.cache.isFresh(keys[2], staleTime: staleTime), "trending untouched")
        // Invalidation keeps the data — React's `invalidateQueries`, not `removeQueries`.
        XCTAssertNotNil(client.cache.entry(forKey: keys[0])?.data)
    }

    func testAWarmCacheRendersWithoutAnyRequest() async {
        let client = HomeTestQueryClient.make()
        var collections = PagedQuery<FeedCollection>()
        collections.append(HomeFixture.page([HomeFixture.collection("trending")], perPage: 5))
        try? client.cache.setValue(
            collections,
            forKey: HomeQueryKeys.collections(type: nil, genreId: nil),
            updatedAt: Date()
        )
        var items = PagedQuery<FeedItem>()
        items.append(HomeFixture.page([HomeFixture.item(1)]))
        try? client.cache.setValue(
            items,
            forKey: HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: nil),
            updatedAt: Date()
        )

        let feed = FeedServiceStub()
        let model = makeModel(feed: feed, client: client)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertTrue(feed.collectionsCalls.isEmpty)
        XCTAssertTrue(feed.itemsCalls.isEmpty)
        XCTAssertEqual(model.rows.map(\.collection.key), ["trending"])
        XCTAssertEqual(model.rows[0].items.count, 1)
    }

    // MARK: - 4 (view-model half). Genre rows never become rows

    func testGenreCollectionsNeverBecomeRows() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [
                HomeFixture.collection("trending", name: "Trending"),
                HomeFixture.collection("by_genre", name: "Browse by GENRE"),
                HomeFixture.collection("top", name: "Top 10 Now")
            ],
            perPage: 5
        )
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])
        feed.itemPages["top#1"] = HomeFixture.page([HomeFixture.item(2)])

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows.map(\.collection.key), ["trending", "top"])
        XCTAssertFalse(
            feed.itemsCalls.contains { $0.key == "by_genre" },
            "the genre row is never even fetched"
        )
        XCTAssertTrue(model.rows[1].isTopTen)
    }

    func testSinglePageRowsAskForFiftyItemsWithNoTypeFilter() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("continue_watching"), HomeFixture.collection("trending")],
            perPage: 5
        )
        feed.itemPages["continue_watching#1"] = HomeFixture.page(
            (1...50).map { HomeFixture.item($0) },
            hasNext: true,
            perPage: 50
        )
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(99)])

        // A screen type is supplied so the "forced to nil" half is observable.
        let model = makeModel(feed: feed, screen: .movies)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        let cw = feed.itemsCalls.first { $0.key == "continue_watching" }
        XCTAssertEqual(cw?.perPage, 50)
        XCTAssertNil(cw?.type)
        let trending = feed.itemsCalls.first { $0.key == "trending" }
        XCTAssertEqual(trending?.perPage, 10)
        XCTAssertEqual(trending?.type, "movie")

        // `hasNext: true` on the wire is ignored: a single-page row never paginates.
        XCTAssertFalse(model.rows[0].hasMore)
        XCTAssertFalse(model.rows[0].shouldPaginate(focusedItemIndex: 49))
    }

    // MARK: - 10. Row pagination

    func testRowPaginationFiresAtCountMinusThreeAndNotBefore() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page(
            (1...10).map { HomeFixture.item($0) },
            page: 1, total: 3, hasNext: true
        )
        feed.itemPages["trending#2"] = HomeFixture.page(
            (11...20).map { HomeFixture.item($0) },
            page: 2, total: 3, hasNext: false
        )

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        XCTAssertTrue(model.rows[0].hasMore)

        XCTAssertFalse(model.rows[0].shouldPaginate(focusedItemIndex: 6), "10 - 3 = 7")
        XCTAssertTrue(model.rows[0].shouldPaginate(focusedItemIndex: 7))

        model.focusChanged(rowIndex: 0, itemIndex: 6, item: model.rows[0].items[6])
        await model.settle()
        XCTAssertEqual(feed.itemsCalls.filter { $0.key == "trending" }.count, 1, "no page 2 yet")

        model.focusChanged(rowIndex: 0, itemIndex: 7, item: model.rows[0].items[7])
        await model.settle()
        XCTAssertEqual(feed.itemsCalls.map(\.page), [1, 2])
        XCTAssertEqual(model.rows[0].items.count, 20)
        XCTAssertFalse(model.rows[0].hasMore, "hasNext: false on page 2")
    }

    func testRowPaginationNeverFiresForASinglePageRow() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("favorites")], perPage: 5)
        feed.itemPages["favorites#1"] = HomeFixture.page(
            (1...50).map { HomeFixture.item($0) },
            page: 1, total: 4, hasNext: true, perPage: 50
        )

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        model.focusChanged(rowIndex: 0, itemIndex: 49, item: model.rows[0].items[49])
        await model.settle()

        XCTAssertEqual(feed.itemsCalls.count, 1, "one page, ever")
    }

    // MARK: - 11. Collection pagination

    func testCollectionPaginationFiresAtSeventyPercentAndOnlyOncePerPage() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            (1...5).map { HomeFixture.collection("row\($0)") },
            page: 1, total: 3, hasNext: true, perPage: 5
        )
        feed.collectionPages[2] = HomeFixture.page(
            (6...10).map { HomeFixture.collection("row\($0)") },
            page: 2, total: 3, hasNext: true, perPage: 5
        )
        for index in 1...10 {
            feed.itemPages["row\(index)#1"] = HomeFixture.page([HomeFixture.item(index)])
        }

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        XCTAssertEqual(model.rows.count, 5)

        // floor(5 * 0.7) == 3
        XCTAssertFalse(model.shouldPaginateCollections(focusedRowIndex: 2))
        XCTAssertTrue(model.shouldPaginateCollections(focusedRowIndex: 3))

        model.focusChanged(rowIndex: 2, itemIndex: 0, item: model.rows[2].items[0])
        await model.settle()
        XCTAssertEqual(feed.collectionsCalls.count, 1)

        // Two focus events past the threshold must still produce exactly one page-2 request.
        model.focusChanged(rowIndex: 3, itemIndex: 0, item: model.rows[3].items[0])
        model.focusChanged(rowIndex: 4, itemIndex: 0, item: model.rows[4].items[0])
        await model.settle()

        XCTAssertEqual(feed.collectionsCalls.map(\.page), [1, 2], "no double-fire")
        XCTAssertEqual(model.rows.count, 10)
        XCTAssertEqual(model.rows[0].items.count, 1, "existing rows keep their items")
    }

    func testCollectionPaginationStopsWhenTotalIsReached() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("row1")],
            page: 1, total: 1, hasNext: true, perPage: 5
        )
        feed.itemPages["row1#1"] = HomeFixture.page([HomeFixture.item(1)])

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertFalse(model.hasMoreCollections, "total: 1 means one page, hasNext notwithstanding")
        XCTAssertFalse(model.shouldPaginateCollections(focusedRowIndex: 99))
    }

    // MARK: - 12. Failures

    func testAFailingRowIsAbsentAndTheOthersSurvive() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [
                HomeFixture.collection("good1"),
                HomeFixture.collection("bad"),
                HomeFixture.collection("good2"),
                HomeFixture.collection("empty")
            ],
            perPage: 5
        )
        feed.failingItemKeys = ["bad"]
        feed.itemPages["good1#1"] = HomeFixture.page([HomeFixture.item(1)])
        feed.itemPages["good2#1"] = HomeFixture.page([HomeFixture.item(2)])
        feed.itemPages["empty#1"] = HomeFixture.page([FeedItem]())

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows.map(\.collection.key), ["good1", "good2"])
        XCTAssertNil(model.error, "a row failure is never a screen error")
    }

    func testAFailingCollectionsCallSetsTheErrorState() async {
        let feed = FeedServiceStub()
        feed.collectionsError = APIError(kind: .transport, message: "offline")

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.error, "offline")
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertFalse(model.isLoadingCollections)
        XCTAssertTrue(feed.itemsCalls.isEmpty, "no row is attempted")
    }

    func testRetryClearsTheErrorAndReloads() async {
        let feed = FeedServiceStub()
        feed.collectionsError = APIError(kind: .transport, message: "offline")

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotGuest)
        XCTAssertEqual(model.error, "offline")
        XCTAssertEqual(model.heroMode, .headerCard(.getStarted))

        feed.collectionsError = nil
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])
        await model.retry()

        XCTAssertNil(model.error)
        XCTAssertEqual(model.rows.count, 1)
        XCTAssertEqual(
            model.heroMode,
            .headerCard(.getStarted),
            "retry is not a new appearance: the header card is untouched"
        )
    }

    // MARK: - 13. The header card, and the one-way hero transition

    func testHeaderCardResolvesFromTheSnapshotAndSeedsTheHero() async {
        let cases: [(AuthSnapshot, HomeHeaderCard)] = [
            (HomeFixture.snapshotGuest, .getStarted),
            (HomeFixture.snapshotFullyProvisioned, .none),
            (
                AuthSnapshot(
                    isAuthenticated: true, isGuest: false, subscriptionActive: false,
                    hasUsedFreeTrial: true, hasPlaylist: true, playlistExpired: false
                ),
                .renewPlan
            ),
            (
                AuthSnapshot(
                    isAuthenticated: true, isGuest: false, subscriptionActive: true,
                    hasUsedFreeTrial: true, hasPlaylist: false, playlistExpired: false
                ),
                .addPlaylist
            ),
            (
                AuthSnapshot(
                    isAuthenticated: true, isGuest: false, subscriptionActive: true,
                    hasUsedFreeTrial: true, hasPlaylist: true, playlistExpired: true
                ),
                .managePlaylist
            )
        ]

        for (snapshot, expected) in cases {
            let feed = FeedServiceStub()
            feed.collectionsError = FeedServiceStub.StubError.scripted
            let model = makeModel(feed: feed)
            await model.appear(snapshot: snapshot)

            XCTAssertEqual(model.headerCard, expected)
            XCTAssertEqual(
                model.heroMode,
                expected == .none ? .content(nil) : .headerCard(expected),
                "\(expected)"
            )
        }
    }

    func testTheHeroSwitchesToContentOnFirstCardFocusAndNeverGoesBack() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1), HomeFixture.item(2)])
        feed.minifyResults[1] = HomeFixture.details(1)
        feed.minifyResults[2] = HomeFixture.details(2)

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotGuest)
        XCTAssertEqual(model.heroMode, .headerCard(.getStarted))

        model.focusChanged(rowIndex: 0, itemIndex: 0, item: model.rows[0].items[0])
        await model.settle()

        XCTAssertEqual(model.heroMode.subject?.item.tmdbId, 1)
        XCTAssertNil(model.heroMode.headerCard, "no path back to the card")
        XCTAssertEqual(
            model.headerCard,
            .getStarted,
            "the resolved card is remembered, it just no longer owns the hero"
        )

        // Neither a second focus nor a retry may resurrect it.
        model.focusChanged(rowIndex: 0, itemIndex: 1, item: model.rows[0].items[1])
        await model.settle()
        await model.retry()
        XCTAssertNil(model.heroMode.headerCard)
    }

    // MARK: - The hero pipeline

    func testAHeroCacheHitCommitsWithoutARequest() async {
        let feed = FeedServiceStub()
        let client = HomeTestQueryClient.make()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(7)])
        try? client.cache.setValue(
            HomeFixture.details(7, title: "From Cache"),
            forKey: HomeQueryKeys.minify(tmdbId: 7, kind: .movie),
            updatedAt: Date()
        )

        let model = makeModel(feed: feed, client: client)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        model.focusChanged(rowIndex: 0, itemIndex: 0, item: model.rows[0].items[0])
        await model.settle()

        XCTAssertEqual(model.heroMode.subject?.details?.title, "From Cache")
        XCTAssertTrue(feed.minifyCalls.isEmpty, "cache hit → no network at all")
    }

    /// **Overturned 2026-08-09.** This used to pin the opposite: a cache miss kept the previous subject
    /// on screen, on the rule that moving focus must never replace content with a skeleton.
    ///
    /// The owner filmed the result — focus lands on a card and for about 0.7 s the hero is still
    /// describing the previous one, title, artwork and all — and asked for the skeleton instead:
    /// *"can you show the shimmer while the hero is shifting."* A hero that confidently describes the
    /// wrong title reads as lag; one that says it is loading reads as loading.
    ///
    /// What this can still pin is the outcome either side of the shimmer. The shimmer itself is
    /// `.content(nil)`, set between the cache miss and the answer, and the harness settles both in one
    /// step — so it is the state machine that says it is drawn, not this test.
    func testACacheMissNoLongerLeavesThePreviousSubjectOnScreen() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1), HomeFixture.item(2)])
        feed.minifyResults[1] = HomeFixture.details(1, title: "First")
        // No answer scripted for 2, so its fetch fails after the debounce.

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        model.focusChanged(rowIndex: 0, itemIndex: 0, item: model.rows[0].items[0])
        await model.settle()
        XCTAssertEqual(model.heroMode.subject?.details?.title, "First")

        model.focusChanged(rowIndex: 0, itemIndex: 1, item: model.rows[0].items[1])
        await model.settle()

        XCTAssertNotEqual(
            model.heroMode.subject?.details?.title,
            "First",
            "the hero must not still be describing the card focus has left"
        )
    }

    /// **And a failed fetch must not leave the shimmer running for ever.** With the skeleton now shown
    /// during every miss there is no "whatever it was showing" to fall back on, so the newly focused
    /// card fills the layout itself — the placeholder §4.3.2 allows, reached only on a real failure.
    func testAFailedFetchFallsBackToTheCardRatherThanShimmeringForEver() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([
            HomeFixture.item(1), HomeFixture.item(2, name: "Second Card")
        ])
        feed.minifyResults[1] = HomeFixture.details(1, title: "First")

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        model.focusChanged(rowIndex: 0, itemIndex: 0, item: model.rows[0].items[0])
        await model.settle()

        model.focusChanged(rowIndex: 0, itemIndex: 1, item: model.rows[0].items[1])
        await model.settle()

        XCTAssertEqual(model.heroMode.subject?.item.name, "Second Card")
        XCTAssertNil(model.heroMode.subject?.details, "the card alone — the request failed")
    }

    func testTheFirstSubjectRendersFromTheCardWhileItsDetailsLoad() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1, name: "Card Title")])
        // No minify answer: the details never arrive.

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        model.focusChanged(rowIndex: 0, itemIndex: 0, item: model.rows[0].items[0])
        await model.settle()

        // Nothing was on screen, so the card's own data is allowed to stand in (§4.3.2's one exception).
        XCTAssertEqual(model.heroMode.subject?.item.name, "Card Title")
        XCTAssertNil(model.heroMode.subject?.details)
        XCTAssertEqual(HeroPresentation(subject: model.heroMode.subject!).title, "Card Title")
    }

    func testASupersededHeroFetchCannotWinTheRace() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1), HomeFixture.item(2)])
        feed.minifyResults[1] = HomeFixture.details(1, title: "Stale")
        feed.minifyResults[2] = HomeFixture.details(2, title: "Latest")

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        // Two focus moves with no await between them: the debounce must collapse them to the last.
        model.focusChanged(rowIndex: 0, itemIndex: 0, item: model.rows[0].items[0])
        model.focusChanged(rowIndex: 0, itemIndex: 1, item: model.rows[0].items[1])
        await model.settle()

        XCTAssertEqual(model.heroMode.subject?.details?.title, "Latest")
        XCTAssertEqual(feed.minifyCalls, [2], "the superseded fetch is never even started")
    }

    func testLiveAndPersonCardsNeverDriveTheHero() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("mixed")], perPage: 5)
        feed.itemPages["mixed#1"] = HomeFixture.page([
            HomeFixture.item(1),
            HomeFixture.item(2, kind: .person),
            HomeFixture.item(3, kind: .live)
        ])
        feed.minifyResults[1] = HomeFixture.details(1, title: "Movie")

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        model.focusChanged(rowIndex: 0, itemIndex: 0, item: model.rows[0].items[0])
        await model.settle()
        model.focusChanged(rowIndex: 0, itemIndex: 1, item: model.rows[0].items[1])
        await model.settle()
        model.focusChanged(rowIndex: 0, itemIndex: 2, item: model.rows[0].items[2])
        await model.settle()

        XCTAssertEqual(model.heroMode.subject?.details?.title, "Movie")
        XCTAssertEqual(feed.minifyCalls, [1], "neither kind has a minify endpoint")
    }

    func testTopTenRowsAreCappedAtTenDisplayedCards() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("top", name: "Top 10 Movies")],
            perPage: 5
        )
        feed.itemPages["top#1"] = HomeFixture.page((1...14).map { HomeFixture.item($0) })

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows[0].items.count, 14)
        XCTAssertEqual(model.rows[0].displayedItems.count, 10, "badge art only goes to g10")
    }

    func testDuplicateItemsAcrossPagesAreDropped() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page(
            (1...10).map { HomeFixture.item($0) },
            page: 1, total: 2, hasNext: true
        )
        // Page 2 re-lists items 9 and 10 — the list shifted under the cursor.
        feed.itemPages["trending#2"] = HomeFixture.page(
            [9, 10, 11, 12].map { HomeFixture.item($0) },
            page: 2, total: 2, hasNext: false
        )

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        model.focusChanged(rowIndex: 0, itemIndex: 9, item: model.rows[0].items[9])
        await model.settle()

        XCTAssertEqual(model.rows[0].items.map(\.tmdbId), Array(1...12))
        XCTAssertEqual(Set(model.rows[0].items.map(\.id)).count, 12, "no duplicate ids in one ForEach")
    }

    // MARK: - Focus restore

    /// Focus-playbook rule 1's restore clause. The screen's own `@FocusState` cannot do this: the sidebar
    /// wraps its content in `.id(selectionCounter)`, so a tab switch destroys the view.
    func testFocusIsRememberedAndRestoredWhileItStillResolves() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("a"), HomeFixture.collection("b")],
            perPage: 5
        )
        feed.itemPages["a#1"] = HomeFixture.page([HomeFixture.item(1), HomeFixture.item(2)])
        feed.itemPages["b#1"] = HomeFixture.page([HomeFixture.item(3)])
        feed.minifyResults[2] = HomeFixture.details(2)

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        XCTAssertNil(model.focusToRestore(), "nothing focused yet → fall back to the first row")

        model.focusChanged(rowIndex: 0, itemIndex: 1, item: model.rows[0].items[1])
        await model.settle()

        XCTAssertEqual(model.lastFocus, .card(rowIndex: 0, itemIndex: 1))
        XCTAssertEqual(model.focusToRestore(), .card(rowIndex: 0, itemIndex: 1))
    }

    func testAStaleRememberedPositionFallsBack() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("a")], perPage: 5)
        feed.itemPages["a#1"] = HomeFixture.page([HomeFixture.item(1)])

        let model = makeModel(feed: feed)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        // A position that never existed stands in for a row that shrank while Home was off screen.
        model.focusChanged(rowIndex: 0, itemIndex: 0, item: model.rows[0].items[0])
        await model.settle()
        XCTAssertNotNil(model.focusToRestore())

        model.focusChanged(rowIndex: 9, itemIndex: 9, item: model.rows[0].items[0])
        await model.settle()
        XCTAssertEqual(model.lastFocus, .card(rowIndex: 9, itemIndex: 9))
        XCTAssertNil(model.focusToRestore(), "unresolvable → the screen picks the first ready row")
    }

    // MARK: - Helpers

    private func makeModel(
        feed: FeedServiceStub,
        client: QueryClient? = nil,
        screen: FeedScreenType = .home,
        headerCardLatch: HeaderCardLatch? = nil
    ) -> HomeViewModel {
        HomeViewModel(
            feed: feed,
            queryClient: client ?? HomeTestQueryClient.make(),
            screen: screen,
            headerCardLatch: headerCardLatch,
            // No debounce and no retry backoff: nothing in these tests waits on real time.
            heroDebounce: 0,
            sleep: { _ in }
        )
    }

    /// **A duplicate collection id must not become a duplicate row id.**
    ///
    /// From the device, on a genre-filtered feed: `ForEach<…HomeRow>: the ID 36 occurs multiple times
    /// within the collection, this will give undefined results!` SwiftUI means that literally, and
    /// "undefined" covers focus landing on a row other than the one on screen — which is the family of
    /// bug this screen spent several rounds chasing.
    ///
    /// The server sends the duplicate (KI-53). The first wins, because that is the order the feed intends.
    @MainActor
    func testTwoCollectionsWithTheSameIdProduceOneRow() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [
                HomeFixture.collection("trending", name: "Trending", id: "36"),
                HomeFixture.collection("anime", name: "Anime", id: "36"),
                HomeFixture.collection("top_10", name: "Top 10", id: "37")
            ],
            perPage: 5
        )
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])
        feed.itemPages["top_10#1"] = HomeFixture.page([HomeFixture.item(2)])

        let model = HomeViewModel(
            feed: feed,
            queryClient: HomeTestQueryClient.make(),
            heroDebounce: 0,
            sleep: { _ in }
        )
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows.map(\.id).count, Set(model.rows.map(\.id)).count, "ids must be unique")
        XCTAssertEqual(model.rows.map(\.title), ["Trending", "Top 10"], "the first of the pair survives")
    }
}
