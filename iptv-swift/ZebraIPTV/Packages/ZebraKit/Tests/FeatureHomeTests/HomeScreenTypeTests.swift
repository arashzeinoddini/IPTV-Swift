import XCTest
import ZebraCore
@testable import FeatureHome

/// Movies and Series are Home with one flag flipped. These are the four things the flag changes:
/// the request, the genre rows, the item filter, and the once-per-session header card.
@MainActor
final class HomeScreenTypeTests: XCTestCase {

    // MARK: - 1. The flag reaches the request

    func testMoviesSendsTypeMovieOnCollectionsAndOrdinaryRows() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])

        let model = makeModel(feed: feed, screen: .movies)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(feed.collectionsCalls, [.init(page: 1, type: "movie", genreId: nil)])
        XCTAssertEqual(feed.itemsCalls.first?.type, "movie")
    }

    func testSeriesSendsTypeSeries() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1, kind: .series)])

        let model = makeModel(feed: feed, screen: .series)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(feed.collectionsCalls, [.init(page: 1, type: "series", genreId: nil)])
        XCTAssertEqual(feed.itemsCalls.first?.type, "series")
    }

    func testHomeSendsNoType() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])

        let model = makeModel(feed: feed, screen: .home)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertNil(feed.collectionsCalls.first?.type)
        XCTAssertNil(feed.itemsCalls.first?.type)
    }

    /// Pagination must keep carrying the flag — a page 2 fetched without it would splice series into a
    /// movies row three cards from the end.
    func testTheFlagSurvivesRowPagination() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page(
            (1...10).map { HomeFixture.item($0) }, page: 1, total: 2, hasNext: true
        )
        feed.itemPages["trending#2"] = HomeFixture.page(
            (11...20).map { HomeFixture.item($0) }, page: 2, total: 2, hasNext: false
        )

        let model = makeModel(feed: feed, screen: .movies)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        model.focusChanged(rowIndex: 0, itemIndex: 7, item: model.rows[0].items[7])
        await model.settle()

        XCTAssertEqual(feed.itemsCalls.count, 2)
        XCTAssertEqual(feed.itemsCalls.map(\.type), ["movie", "movie"])
    }

    // MARK: - 2. Genre rows: present on Movies and Series, absent on Home

    func testGenreRowsAppearOnMoviesAndSeriesAndNotOnHome() async {
        for screen in [FeedScreenType.movies, .series] {
            let feed = FeedServiceStub()
            feed.collectionPages[1] = HomeFixture.page(
                [
                    HomeFixture.collection("trending", name: "Trending"),
                    HomeFixture.collection("by_genre", name: "Browse by GENRE")
                ],
                perPage: 5
            )
            let kind: FeedItemKind = screen == .movies ? .movie : .series
            feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1, kind: kind)])
            feed.itemPages["by_genre#1"] = HomeFixture.page([HomeFixture.item(2, kind: .genre)])

            let model = makeModel(feed: feed, screen: screen)
            await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

            XCTAssertEqual(model.rows.map(\.collection.key), ["trending", "by_genre"], "\(screen)")
            XCTAssertTrue(feed.itemsCalls.contains { $0.key == "by_genre" }, "\(screen) fetches it")
        }

        // Home, for contrast: the row is not created and never fetched. (Owner decision S2 §3.2 —
        // and a divergence from React, which suppresses the row on all three screens.)
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [
                HomeFixture.collection("trending", name: "Trending"),
                HomeFixture.collection("by_genre", name: "Browse by GENRE")
            ],
            perPage: 5
        )
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])

        let model = makeModel(feed: feed, screen: .home)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows.map(\.collection.key), ["trending"])
        XCTAssertFalse(feed.itemsCalls.contains { $0.key == "by_genre" })
    }

    /// A genre row the server has nothing for degrades to React's outcome — no row — rather than to an
    /// empty band. This is the safety net for the divergence above.
    func testAGenreRowWithNoItemsIsDroppedOnMovies() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [
                HomeFixture.collection("trending", name: "Trending"),
                HomeFixture.collection("by_genre", name: "Browse by genre")
            ],
            perPage: 5
        )
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])
        feed.itemPages["by_genre#1"] = HomeFixture.page([])

        let model = makeModel(feed: feed, screen: .movies)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows.map(\.collection.key), ["trending"])
    }

    // MARK: - 3. Continue watching, filtered

    /// The crux. The server is *not* told the type for this row (React `HomeFeedRow.tsx:72`), so it sends
    /// back the mixed list and the client narrows it — React's `typesToShow`, `Home.screen.tsx:318-323`.
    func testContinueWatchingIsFilteredToTheScreensKinds() async {
        let mixed = [
            HomeFixture.item(1, kind: .movie),
            HomeFixture.item(2, kind: .series),
            HomeFixture.item(3, kind: .live),
            HomeFixture.item(4, kind: .person),
            HomeFixture.item(5, kind: .movie)
        ]

        let expected: [FeedScreenType: [Int]] = [
            .movies: [1, 5],
            .series: [2],
            // Home is unchanged by this slice: everything but the live channel the owner excluded.
            .home: [1, 2, 4, 5]
        ]

        for (screen, tmdbIds) in expected {
            let feed = FeedServiceStub()
            feed.collectionPages[1] = HomeFixture.page(
                [HomeFixture.collection("continue_watching")], perPage: 5
            )
            feed.itemPages["continue_watching#1"] = HomeFixture.page(mixed, perPage: 50)

            let model = makeModel(feed: feed, screen: screen)
            await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

            XCTAssertEqual(model.rows.first?.items.compactMap(\.tmdbId), tmdbIds, "\(screen)")
            XCTAssertNil(
                feed.itemsCalls.first?.type,
                "\(screen) must still ask the server for the whole cross-type list"
            )
            XCTAssertEqual(feed.itemsCalls.first?.perPage, 50, "\(screen)")
        }
    }

    // MARK: - 3b. Favorites, filtered the same way (owner, 2026-08-06)

    /// **Defect 2.** *"In the favourites rows the same filter that was done on continue watching has to be
    /// applied. For instance live items are never shown on Home, on the series page, or on the movies page.
    /// Films are not shown in the favourites row on the series page; series don't appear in the favourites
    /// row on the movies page."*
    ///
    /// React needs no separate rule for it — `typesToShow` is passed to **every** row
    /// (`Home.screen.tsx:377`) and never contains `live` on any of the three screens, so a favorites row is
    /// filtered by the same gate a continue-watching row is. Ours applies it in `HomeRow.accepts`, and the
    /// live clause is now scoped to both single-page rows rather than to continue-watching alone.
    func testTheFavoritesRowIsFilteredExactlyLikeContinueWatching() async {
        let mixed = [
            HomeFixture.item(1, kind: .movie),
            HomeFixture.item(2, kind: .series),
            HomeFixture.item(3, kind: .live),
            HomeFixture.item(5, kind: .movie)
        ]

        let expected: [FeedScreenType: [Int]] = [
            .movies: [1, 5],
            .series: [2],
            // Home keeps both kinds and drops the channel — the owner's rule, and React's.
            .home: [1, 2, 5]
        ]

        for (screen, tmdbIds) in expected {
            let feed = FeedServiceStub()
            feed.collectionPages[1] = HomeFixture.page(
                [HomeFixture.collection("favorites", name: "Favorites")], perPage: 5
            )
            feed.itemPages["favorites#1"] = HomeFixture.page(mixed, perPage: 50)

            let model = makeModel(feed: feed, screen: screen)
            await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

            XCTAssertEqual(model.rows.first?.items.compactMap(\.tmdbId), tmdbIds, "\(screen)")
            XCTAssertFalse(
                model.rows.first?.items.contains { $0.type == .live } ?? false,
                "\(screen) must never show a live channel in the favorites row"
            )
            XCTAssertNil(
                feed.itemsCalls.first?.type,
                "\(screen) still asks the server for the whole cross-type list"
            )
        }
    }

    /// The exclusion is scoped to the two session lists, not applied to every row: an *ordinary* row on
    /// Home may still carry a live card, which is behaviour Home has today and neither defect touches.
    func testAnOrdinaryHomeRowStillKeepsItsLiveCards() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([
            HomeFixture.item(1, kind: .movie),
            HomeFixture.item(2, kind: .live)
        ])

        let model = makeModel(feed: feed, screen: .home)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows.first?.items.map(\.type), [.movie, .live])
    }

    /// The filter is not special to continue-watching: React applies `typesToShow` to every row, which is
    /// the client's guard against a server that ignores `type`.
    func testOrdinaryRowsAreFilteredToo() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([
            HomeFixture.item(1, kind: .movie),
            HomeFixture.item(2, kind: .series),
            HomeFixture.item(3, kind: .genre)
        ])

        let model = makeModel(feed: feed, screen: .movies)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows.first?.items.compactMap(\.tmdbId), [1, 3])
    }

    /// React: `if (allItems.length === 0) return null` (`HomeFeedRow.tsx:150`). A series-only
    /// continue-watching list means the Movies screen has no continue-watching row at all — not an empty
    /// one, which would be a focus trap.
    func testARowFilteredEmptyIsRemovedEntirely() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("continue_watching"), HomeFixture.collection("trending")],
            perPage: 5
        )
        feed.itemPages["continue_watching#1"] = HomeFixture.page(
            [HomeFixture.item(1, kind: .series), HomeFixture.item(2, kind: .series)], perPage: 50
        )
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(3, kind: .movie)])

        let model = makeModel(feed: feed, screen: .movies)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows.map(\.collection.key), ["trending"])
    }

    // MARK: - 4. Cache namespacing

    /// Ordinary rows and the collection list are per screen; the single-page rows deliberately share one
    /// entry, because their request is byte-identical on all three screens and React shares it too
    /// (`useSessionListsPrefetch.ts:84-95`).
    func testCacheKeysSeparateTheScreensExceptWhereReactSharesThem() async {
        let client = HomeTestQueryClient.make()
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("continue_watching"), HomeFixture.collection("trending")],
            perPage: 5
        )
        feed.itemPages["continue_watching#1"] = HomeFixture.page([HomeFixture.item(1)], perPage: 50)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(2)])

        let model = makeModel(feed: feed, client: client, screen: .movies)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        // Per screen: the collection list…
        XCTAssertNotNil(client.cache.entry(forKey: HomeQueryKeys.collections(type: "movie", genreId: nil)))
        XCTAssertNil(client.cache.entry(forKey: HomeQueryKeys.collections(type: nil, genreId: nil)))
        // …and an ordinary row.
        XCTAssertNotNil(
            client.cache.entry(forKey: HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: "movie"))
        )
        XCTAssertNil(
            client.cache.entry(forKey: HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: nil))
        )
        // Shared: the single-page row lands on the same key Home would have used.
        XCTAssertNotNil(
            client.cache.entry(
                forKey: HomeQueryKeys.items(collectionKey: "continue_watching", perPage: 50, type: nil)
            )
        )
    }

    // MARK: - 5. The header card is shown once per session, not once per tab

    func testTheHeaderCardIsSpentForAllThreeScreensAtOnce() async {
        let latch = HeaderCardLatch()

        let homeFeed = FeedServiceStub()
        homeFeed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        homeFeed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])
        let home = makeModel(feed: homeFeed, screen: .home, headerCardLatch: latch)
        await home.appear(snapshot: HomeFixture.snapshotGuest)

        XCTAssertEqual(home.heroMode.headerCard, .getStarted, "the guest is prompted on Home")
        XCTAssertFalse(latch.isConsumed)

        // Focus lands on a card: the hero switches to content, one way, and the latch closes.
        home.focusChanged(rowIndex: 0, itemIndex: 0, item: home.rows[0].items[0])
        await home.settle()
        XCTAssertNil(home.heroMode.headerCard)
        XCTAssertTrue(latch.isConsumed)

        // Movies, opened afterwards, does not prompt again.
        let moviesFeed = FeedServiceStub()
        moviesFeed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        moviesFeed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(2)])
        let movies = makeModel(feed: moviesFeed, screen: .movies, headerCardLatch: latch)
        await movies.appear(snapshot: HomeFixture.snapshotGuest)

        XCTAssertNil(movies.heroMode.headerCard, "shown once per session, not once per tab")
        XCTAssertEqual(movies.heroMode, .content(nil))
        // The resolved value is still readable — only the hero mode was suppressed.
        XCTAssertEqual(movies.headerCard, .getStarted)
    }

    func testAnUnspentLatchStillLetsTheFirstScreenPrompt() async {
        let latch = HeaderCardLatch()
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([HomeFixture.collection("trending")], perPage: 5)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])

        let movies = makeModel(feed: feed, screen: .movies, headerCardLatch: latch)
        await movies.appear(snapshot: HomeFixture.snapshotGuest)

        XCTAssertEqual(movies.heroMode.headerCard, .getStarted, "Movies prompts if it is opened first")
    }

    // MARK: - Helpers

    private func makeModel(
        feed: FeedServiceStub,
        client: QueryClient? = nil,
        screen: FeedScreenType,
        headerCardLatch: HeaderCardLatch? = nil
    ) -> HomeViewModel {
        HomeViewModel(
            feed: feed,
            queryClient: client ?? HomeTestQueryClient.make(),
            screen: screen,
            headerCardLatch: headerCardLatch,
            heroDebounce: 0,
            sleep: { _ in }
        )
    }
}
