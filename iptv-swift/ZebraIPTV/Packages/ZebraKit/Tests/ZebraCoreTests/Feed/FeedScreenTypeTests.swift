import XCTest
@testable import ZebraCore

/// The one flag that turns Home into Movies or Series.
///
/// Every value here was read off a React call site, not inferred from the screen's name — the wire values
/// are singular, and Series is `"series"` and not `"tv"`.
final class FeedScreenTypeTests: XCTestCase {

    // MARK: - The flag on the wire

    func testWireValuesMatchReact() {
        // `Movies.screen.tsx:15` → `params={{ type: 'movie' }}`
        XCTAssertEqual(FeedScreenType.movies.wireValue, "movie")
        // `Series.screen.tsx:13` → `params={{ type: 'series' }}`
        XCTAssertEqual(FeedScreenType.series.wireValue, "series")
        // Home's route carries no params at all, and axios drops `undefined`, so no `type` key is sent.
        XCTAssertNil(FeedScreenType.home.wireValue)
    }

    /// Distinct for the three screens that actually make the request. Favorites shares Home's `nil`
    /// **and that is safe only because it makes no request** — it never builds a collections key, because
    /// `readsFavoritesFromCache` sends `load()` down the cache path before one is needed. The two
    /// assertions are one fact: if the second ever stopped holding, the first would be a silent cache
    /// collision between Home and Favorites.
    func testTheFetchingScreensAreDistinctOnTheWire() {
        let fetching = FeedScreenType.allCases.filter { !$0.readsFavoritesFromCache }
        let values = fetching.map(\.wireValue)
        XCTAssertEqual(values.count, Set(values.map { $0 ?? "«absent»" }).count)

        XCTAssertEqual(FeedScreenType.allCases.filter(\.readsFavoritesFromCache), [.favorites])
        XCTAssertNil(FeedScreenType.favorites.wireValue)
    }

    // MARK: - Live channels, per screen

    /// The brief's question, answered from React rather than assumed.
    ///
    /// The three feed screens hide live channels in their session-list rows (owner, 2026-08-06; React's
    /// `typesToShow` never contains `live` on any of them). The **Favorites screen shows them**: React
    /// builds a third collection, `favorites-live` / *"Favorite Live TV"*, at
    /// `Favorites.screen.tsx:109-130`.
    func testOnlyFavoritesShowsLiveChannelsInASessionList() {
        XCTAssertFalse(FeedScreenType.home.allowsLiveInSessionLists)
        XCTAssertFalse(FeedScreenType.movies.allowsLiveInSessionLists)
        XCTAssertFalse(FeedScreenType.series.allowsLiveInSessionLists)
        XCTAssertTrue(FeedScreenType.favorites.allowsLiveInSessionLists)
    }

    // MARK: - Genre rows

    /// Owner decision (S2 §3.2), and a **deliberate divergence from React**, which suppresses the genre
    /// row on all three screens (`HomeFeedRow.tsx:54,58`).
    func testGenreRowsBelongToMoviesAndSeriesOnly() {
        XCTAssertFalse(FeedScreenType.home.showsGenreRows)
        XCTAssertTrue(FeedScreenType.movies.showsGenreRows)
        XCTAssertTrue(FeedScreenType.series.showsGenreRows)
        // Not because of the owner's Home decision — because a genre cannot be favourited.
        XCTAssertFalse(FeedScreenType.favorites.showsGenreRows)
    }

    // MARK: - The client-side item filter (React's `typesToShow`)

    func testAcceptedItemKindsMatchReactsTypesToShow() {
        XCTAssertEqual(FeedScreenType.movies.acceptedItemKinds, [.movie, .genre])
        XCTAssertEqual(FeedScreenType.series.acceptedItemKinds, [.series, .genre])
    }

    /// Favorites names its set to **widen** it, not to narrow it: React's three collections are movie,
    /// series and live (`Favorites.screen.tsx:71`, `:90`, `:109`), and the two omissions are React's own —
    /// `person` excluded in a comment at `:132`, `genre` unfavouritable.
    func testFavoritesAcceptsTheThreeKindsReactBuildsCollectionsFor() {
        XCTAssertEqual(FeedScreenType.favorites.acceptedItemKinds, [.movie, .series, .live])
    }

    /// Home's `nil` is not React's `['movie','series','genre']`, and the difference is deliberate:
    /// React's set would also drop `person` cards and non-continue-watching `live` cards, which is
    /// behaviour Home has today. Home's single exclusion lives in `HomeRow.accepts`.
    func testHomeAppliesNoScreenFilter() {
        XCTAssertNil(FeedScreenType.home.acceptedItemKinds)
    }

    func testMoviesRejectsSeriesAndSeriesRejectsMovies() {
        XCTAssertFalse(FeedScreenType.movies.acceptedItemKinds?.contains(.series) ?? true)
        XCTAssertFalse(FeedScreenType.series.acceptedItemKinds?.contains(.movie) ?? true)
        for screen in [FeedScreenType.movies, .series] {
            XCTAssertFalse(screen.acceptedItemKinds?.contains(.live) ?? true, "\(screen)")
            XCTAssertFalse(screen.acceptedItemKinds?.contains(.person) ?? true, "\(screen)")
        }
    }

    // MARK: - The single-page rows keep sending no type, on every screen

    /// The crux the brief asked about: `FeedCollection.itemsType` forcing `nil` is **not** a Home-only
    /// decision. React discards `collectionType` for these two rows on every screen
    /// (`HomeFeedRow.tsx:72`), so the server answers with the mixed list and the client narrows it.
    func testSinglePageRowsSendNoTypeOnAnyScreen() {
        let continueWatching = FeedCollection(id: "1", key: "continue_watching", name: "Continue Watching")
        let favorites = FeedCollection(id: "2", key: "favorites", name: "My List")

        for screen in FeedScreenType.allCases {
            XCTAssertNil(continueWatching.itemsType(screen: screen), "continue_watching on \(screen)")
            XCTAssertNil(favorites.itemsType(screen: screen), "favorites on \(screen)")
        }
    }

    func testOrdinaryRowsForwardTheScreenType() {
        let trending = FeedCollection(id: "3", key: "trending", name: "Trending")

        XCTAssertNil(trending.itemsType(screen: .home))
        XCTAssertEqual(trending.itemsType(screen: .movies), "movie")
        XCTAssertEqual(trending.itemsType(screen: .series), "series")
    }
}
