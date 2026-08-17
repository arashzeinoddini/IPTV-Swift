import XCTest
@testable import ZebraCore

/// What pressing a feed card means.
///
/// The owner's report in one sentence: *"on the series or movies pages we get a row from the backend
/// called genre — when I press one it goes to the details page, whereas it should add a value to the
/// request instead."* Every expectation below is React's, cited per test.
final class FeedSelectionTests: XCTestCase {

    // MARK: - Fixtures

    private func genre(id: String?, name: String? = "Comedy") -> FeedItem {
        FeedItem(wireID: id, tmdbId: 35, name: name, type: .genre, description: "Funny things")
    }

    // MARK: - The fork

    /// `FeedGridItem.tsx:253-266` — a movie or a series pushes `details`.
    func testAMovieOrASeriesOpensDetails() {
        let movie = FeedItem(tmdbId: 7, name: "A Film", type: .movie)
        let series = FeedItem(tmdbId: 9, name: "A Show", type: .series)

        XCTAssertEqual(FeedSelection(item: movie), .openDetails(movie))
        XCTAssertEqual(FeedSelection(item: series), .openDetails(series))
    }

    /// `FeedGenreItem.tsx:111-117` — a genre re-pushes the *current* route with a `genreId`. It is a
    /// filter on the feed, not a destination.
    func testAGenreFiltersTheFeedInsteadOfOpeningDetails() {
        XCTAssertEqual(
            FeedSelection(item: genre(id: "35")),
            .filterByGenre(GenreFilter(id: "35", name: "Comedy"))
        )
    }

    /// The filter value is the collection item's own `id` — `item?.id?.toString()`
    /// (`FeedGenreItem.tsx:115`) — **not** its `tmdbId`, which that component uses only to pick a gradient
    /// (`:58`). The fixture gives the two different values on purpose.
    func testTheFilterValueIsTheItemIdNotTheTmdbId() {
        let item = FeedItem(wireID: "878", tmdbId: 35, name: "Sci-Fi", type: .genre)

        XCTAssertEqual(FeedSelection(item: item), .filterByGenre(GenreFilter(id: "878", name: "Sci-Fi")))
    }

    /// The name travels with the id because the hero reads it back to mark which of the focused title's
    /// genres is the active one (`ActiveHero.tsx:24`, `HeroCommonUi.tsx:112-126`).
    func testTheGenreNameTravelsWithTheFilter() {
        XCTAssertEqual(FeedSelection(item: genre(id: "12", name: "Adventure")).filter?.name, "Adventure")
        XCTAssertNil(FeedSelection(item: genre(id: "12", name: nil)).filter?.name)
    }

    /// ⚠️ Deliberate divergence, recorded in `KNOWN_ISSUES.md`: React pushes an *unfiltered* duplicate of
    /// the current screen when the genre card has no `id` (`item?.id?.toString()` is `undefined`), which
    /// the user then has to press Back to escape. Doing nothing filters exactly as much, without the trap.
    func testAGenreWithNoIdDoesNothing() {
        XCTAssertEqual(FeedSelection(item: genre(id: nil)), .ignored)
        XCTAssertEqual(FeedSelection(item: genre(id: "")), .ignored)
        XCTAssertEqual(FeedSelection(item: genre(id: "   ")), .ignored)
    }

    /// Live and person cards keep the Details ending they have today — React sends them elsewhere, but
    /// both destinations belong to slices that are not written yet (S6, S5), and an unowned behaviour must
    /// not drift while this one is fixed.
    func testLiveAndPersonCardsAreUnchanged() {
        let channel = FeedItem(name: "Channel 1", type: .live, streamId: 42)
        let person = FeedItem(wireID: "500", name: "An Actor", type: .person)

        XCTAssertEqual(FeedSelection(item: channel), .openDetails(channel))
        XCTAssertEqual(FeedSelection(item: person), .openDetails(person))
    }

    // MARK: - `genreFilterID`

    func testOnlyAGenreCardHasAFilterId() {
        XCTAssertEqual(genre(id: "35").genreFilterID, "35")
        XCTAssertNil(FeedItem(wireID: "35", tmdbId: 7, type: .movie).genreFilterID)
    }
}

private extension FeedSelection {
    var filter: GenreFilter? {
        guard case let .filterByGenre(filter) = self else { return nil }
        return filter
    }
}
