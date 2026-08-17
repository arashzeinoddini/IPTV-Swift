import XCTest
import ZebraCore
@testable import FeatureHome

/// The Favorites screen's rows, as a pure function of the favourites list.
///
/// Every expectation here was read off `Favorites.screen.tsx:60-136` — the three collections, their order,
/// their titles, and the two kinds it leaves out.
@MainActor
final class FavoritesScreenRowsTests: XCTestCase {

    private func channel(_ streamId: Int) -> FeedItem {
        FeedItem(name: "Channel \(streamId)", type: .live, streamId: streamId)
    }

    // MARK: - The three buckets

    /// `:71-130`, in order: movies, series, live.
    func testBucketsInReactsOrderWithReactsTitles() {
        let rows = FavoritesScreenRows.rows(from: [
            channel(500),
            HomeFixture.item(2, kind: .series),
            HomeFixture.item(1, kind: .movie),
        ])

        XCTAssertEqual(rows.map(\.title), ["Favorite Movies", "Favorite Series", "Favorite Live TV"])
        XCTAssertEqual(rows.map(\.id), ["favorites-movies", "favorites-series", "favorites-live"])
    }

    /// `if (data.results.data.movie.length > 0)` — an empty bucket contributes no collection, so the
    /// screen never shows a titled row with nothing under it.
    func testEmptyBucketsProduceNoRow() {
        let rows = FavoritesScreenRows.rows(from: [HomeFixture.item(1, kind: .movie)])

        XCTAssertEqual(rows.map(\.id), ["favorites-movies"])
        XCTAssertEqual(
            FavoritesScreenRows.collections(for: [HomeFixture.item(1, kind: .movie)]).map(\.key),
            ["favorites-movies"]
        )
    }

    func testNoFavouritesProducesNoRows() {
        XCTAssertTrue(FavoritesScreenRows.rows(from: []).isEmpty)
        XCTAssertTrue(FavoritesScreenRows.collections(for: []).isEmpty)
    }

    // MARK: - What is shown, and what is not

    /// **The question the brief asked.** A favourites screen shows the channels the user favourited —
    /// React's third collection (`:109-130`) — even though the same list on Home, Movies and Series does
    /// not (`FeedScreenType.allowsLiveInSessionLists`).
    func testLiveChannelsAppearOnTheFavoritesScreen() {
        let rows = FavoritesScreenRows.rows(from: [channel(500), channel(501)])

        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].title, "Favorite Live TV")
        XCTAssertEqual(rows[0].items.map(\.streamId), [500, 501])
    }

    /// The other side of the same coin, pinned so a future change to `HomeRow.accepts` cannot quietly put
    /// a channel back on Home.
    func testTheSameListHidesLiveChannelsOnTheThreeFeedScreens() {
        for screen in [FeedScreenType.home, .movies, .series] {
            var row = HomeRow(collection: HomeFixture.collection("favorites"), screen: screen)
            row.append([channel(500), HomeFixture.item(1)])
            XCTAssertFalse(row.items.contains { $0.type == .live }, "\(screen)")
        }
    }

    /// `:132` — *"Person favorites are not included as GridRow doesn't support person type"*. Genre goes
    /// with it, for the simpler reason that a genre cannot be favourited (`CardMenu.isEnabled`).
    func testPersonAndGenreFavouritesAreDropped() {
        let rows = FavoritesScreenRows.rows(from: [
            FeedItem(name: "Someone", type: .person),
            FeedItem(name: "Comedy", type: .genre),
            HomeFixture.item(1),
        ])

        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].id, "favorites-movies")
    }

    // MARK: - Row behaviour

    /// The keys carry the `favorites` fragment so `CardMenuRowRole` reads `.favorites` and the menu offers
    /// *Remove from Favorites* with no cache lookup — React's `isFavorites || cardStatus?.isFavorite`
    /// (`FeedGridItem.tsx:382`). The same fragment makes them single-page, so nothing paginates.
    func testEveryRowIsAFavouritesRowAndNeverPaginates() {
        let rows = FavoritesScreenRows.rows(from: [
            HomeFixture.item(1),
            HomeFixture.item(2, kind: .series),
            channel(500),
        ])

        for row in rows {
            XCTAssertEqual(CardMenuRowRole(collection: row.collection), .favorites, row.id)
            XCTAssertTrue(row.isSinglePage, row.id)
            XCTAssertFalse(row.hasMore, row.id)
            XCTAssertFalse(row.shouldPaginate(focusedItemIndex: 0), row.id)
            XCTAssertFalse(row.isTopTen, row.id)
        }
    }

    /// Order within a row is the cache's order, which is what carries React's *"newest favourite first"*
    /// through: `FeedRowPatch.prepending` put it at the head of the cached page.
    func testOrderWithinARowIsPreserved() {
        let rows = FavoritesScreenRows.rows(from: [
            HomeFixture.item(3),
            HomeFixture.item(1),
            HomeFixture.item(2),
        ])

        XCTAssertEqual(rows[0].items.map(\.tmdbId), [3, 1, 2])
    }

    /// Two cached favourites entries — possible if the server ever renames the row — must not double a
    /// card. `HomeRow.append` de-duplicates by id, and this is the test that says we rely on it.
    func testRepeatedItemsAppearOnce() {
        let rows = FavoritesScreenRows.rows(from: [
            HomeFixture.item(1),
            HomeFixture.item(1),
        ])

        XCTAssertEqual(rows[0].items.count, 1)
    }

    // MARK: - Re-numbering after a rebuild

    func testChangeBetweenIdenticalRowListsIsNone() {
        XCTAssertEqual(FavoritesRowChange.between(before: ["a", "b"], after: ["a", "b"]), .none)
    }

    /// Unfavouriting the last movie: the *Favorite Movies* row goes, and everything below it moves up one.
    func testChangeReportsARemovedRowByIndex() {
        XCTAssertEqual(
            FavoritesRowChange.between(before: ["a", "b", "c"], after: ["a", "c"]),
            .removed(at: 1)
        )
        XCTAssertEqual(FavoritesRowChange.between(before: ["a", "b"], after: ["a"]), .removed(at: 1))
        XCTAssertEqual(FavoritesRowChange.between(before: ["a", "b"], after: ["b"]), .removed(at: 0))
    }

    func testChangeReportsAnInsertedRowByIndex() {
        XCTAssertEqual(
            FavoritesRowChange.between(before: ["a", "c"], after: ["a", "b", "c"]),
            .inserted(at: 1)
        )
        XCTAssertEqual(FavoritesRowChange.between(before: [], after: ["a"]), .inserted(at: 0))
    }

    /// More than one row moved. There is no single index that describes it, so the honest answer is
    /// "nothing I can re-number" — which leaves the caller's focus where it is rather than moving it
    /// somewhere arbitrary.
    func testChangeGivesUpOnAnythingLargerThanOneRow() {
        XCTAssertEqual(FavoritesRowChange.between(before: ["a", "b", "c"], after: ["c"]), .none)
        XCTAssertEqual(FavoritesRowChange.between(before: ["a", "b"], after: ["b", "a"]), .none)
    }
}
