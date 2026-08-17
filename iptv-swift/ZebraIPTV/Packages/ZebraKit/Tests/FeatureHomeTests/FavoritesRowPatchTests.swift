import XCTest
import ZebraCore
@testable import FeatureHome

/// The **visible** half of the favourite patch: what happens to `[HomeRow]`, and to the focus index that
/// was pointing into it.
///
/// A pure function, so "does favouriting a live channel put a card on Home?" is a test and not a device
/// session.
@MainActor
final class FavoritesRowPatchTests: XCTestCase {

    // MARK: - Fixtures

    private let favorites = HomeFixture.collection("favorites", name: "My Favorites")
    private let continueWatching = HomeFixture.collection("continue_watching", name: "Continue Watching")
    private let trending = HomeFixture.collection("trending", name: "Trending")

    private func row(_ collection: FeedCollection, _ items: [FeedItem], screen: FeedScreenType = .home) -> HomeRow {
        var row = HomeRow(collection: collection, screen: screen)
        row.items = items
        return row
    }

    private func channel(_ streamId: Int) -> FeedItem {
        FeedItem(name: "Channel \(streamId)", type: .live, streamId: streamId)
    }

    // MARK: - Favouriting

    /// Defect 1, in the row the owner was looking at: the film appears at the head of Favorites straight
    /// away, without a GET.
    func testFavouritingPrependsToTheFavoritesRow() {
        let rows = [row(favorites, [HomeFixture.item(1)]), row(trending, [HomeFixture.item(2)])]

        let outcome = FavoritesRowPatch.apply(
            isFavorite: true,
            item: HomeFixture.item(9),
            rows: rows,
            collections: [favorites, trending],
            screen: .home
        )

        XCTAssertEqual(outcome.rows[0].items.compactMap(\.tmdbId), [9, 1])
        XCTAssertEqual(outcome.rows[1].items.compactMap(\.tmdbId), [2], "the acting row is untouched")
        XCTAssertEqual(outcome.change, .none)
    }

    /// The toggle came from Trending, not from Favorites — React patches the favourites row regardless of
    /// where the mutation was fired (`cache-manager.ts:447-464` runs unconditionally).
    func testFavouritingFromAnyRowStillChangesTheFavoritesRow() {
        let rows = [row(trending, [HomeFixture.item(2)]), row(favorites, [])]

        let outcome = FavoritesRowPatch.apply(
            isFavorite: true,
            item: HomeFixture.item(2),
            rows: rows,
            collections: [trending, favorites],
            screen: .home
        )

        XCTAssertEqual(outcome.rows[1].items.compactMap(\.tmdbId), [2])
    }

    func testFavouritingSomethingAlreadyInTheRowDoesNotDuplicateIt() {
        let rows = [row(favorites, [HomeFixture.item(1), HomeFixture.item(2)])]

        let outcome = FavoritesRowPatch.apply(
            isFavorite: true,
            item: HomeFixture.item(2),
            rows: rows,
            collections: [favorites],
            screen: .home
        )

        XCTAssertEqual(outcome.rows[0].items.compactMap(\.tmdbId), [1, 2])
    }

    // MARK: - The screen's own filter (defect 2, at the patch)

    /// **The interaction between the two defects.** Favourite a channel from Live TV and the Favorites row
    /// on Home must not gain a live card — the screen's rule says live is not shown there, and a patched
    /// card obeys the same rule a fetched page does.
    func testALiveChannelIsNeverPatchedIntoTheFavoritesRow() {
        for screen in FeedScreenType.allCases {
            let rows = [row(favorites, [HomeFixture.item(1)], screen: screen)]

            let outcome = FavoritesRowPatch.apply(
                isFavorite: true,
                item: channel(42),
                rows: rows,
                collections: [favorites],
                screen: screen
            )

            XCTAssertEqual(outcome.rows[0].items.compactMap(\.tmdbId), [1], "\(screen)")
            XCTAssertEqual(outcome.change, .none, "\(screen)")
        }
    }

    /// A series favourited on the Movies screen is not a card the Movies favorites row may show
    /// (`FeedScreenType.acceptedItemKinds`), and vice versa.
    func testTheScreensKindFilterAppliesToAPatchedCard() {
        let seriesItem = HomeFixture.item(9, kind: .series)

        let onMovies = FavoritesRowPatch.apply(
            isFavorite: true,
            item: seriesItem,
            rows: [row(favorites, [HomeFixture.item(1)], screen: .movies)],
            collections: [favorites],
            screen: .movies
        )
        XCTAssertEqual(onMovies.rows[0].items.compactMap(\.tmdbId), [1])

        let onSeries = FavoritesRowPatch.apply(
            isFavorite: true,
            item: seriesItem,
            rows: [row(favorites, [HomeFixture.item(1, kind: .series)], screen: .series)],
            collections: [favorites],
            screen: .series
        )
        XCTAssertEqual(onSeries.rows[0].items.compactMap(\.tmdbId), [9, 1])
    }

    // MARK: - Rebuilding a dropped row

    /// A user with no favourites has no favorites row at all (`HomeViewModel.apply` removes an empty one).
    /// Their first favourite has to bring the row back — in server order, not at the end of the feed.
    func testTheFirstFavouriteRebuildsTheRowInServerOrder() {
        let rows = [row(continueWatching, [HomeFixture.item(1)]), row(trending, [HomeFixture.item(2)])]

        let outcome = FavoritesRowPatch.apply(
            isFavorite: true,
            item: HomeFixture.item(9),
            rows: rows,
            // The server lists Favorites between the two rows that survived.
            collections: [continueWatching, favorites, trending],
            screen: .home
        )

        XCTAssertEqual(outcome.rows.map(\.collection.key), ["continue_watching", "favorites", "trending"])
        XCTAssertEqual(outcome.rows[1].items.compactMap(\.tmdbId), [9])
        XCTAssertFalse(outcome.rows[1].hasMore, "a single-page row never thinks it has more")
        XCTAssertEqual(outcome.change, .inserted(at: 1))
    }

    func testAFeedWithNoFavoritesCollectionGainsNothing() {
        let rows = [row(trending, [HomeFixture.item(2)])]

        let outcome = FavoritesRowPatch.apply(
            isFavorite: true,
            item: HomeFixture.item(9),
            rows: rows,
            collections: [trending],
            screen: .home
        )

        XCTAssertEqual(outcome.rows.map(\.collection.key), ["trending"])
        XCTAssertEqual(outcome.change, .none)
    }

    /// A rebuilt row obeys the filter too — favouriting a channel cannot conjure a live-only Favorites row.
    func testARebuiltRowIsNotCreatedForACardTheScreenWouldReject() {
        let outcome = FavoritesRowPatch.apply(
            isFavorite: true,
            item: channel(42),
            rows: [row(trending, [HomeFixture.item(2)])],
            collections: [favorites, trending],
            screen: .home
        )

        XCTAssertEqual(outcome.rows.map(\.collection.key), ["trending"])
        XCTAssertEqual(outcome.change, .none)
    }

    // MARK: - Unfavouriting

    func testUnfavouritingRemovesTheCardFromTheFavoritesRow() {
        let rows = [row(favorites, [HomeFixture.item(1), HomeFixture.item(2)]), row(trending, [])]

        let outcome = FavoritesRowPatch.apply(
            isFavorite: false,
            item: HomeFixture.item(1),
            rows: rows,
            collections: [favorites, trending],
            screen: .home
        )

        XCTAssertEqual(outcome.rows[0].items.compactMap(\.tmdbId), [2])
        XCTAssertEqual(outcome.change, .none)
    }

    /// An emptied row is removed, for the same reason `HomeViewModel.apply` removes one: a 0-height row is
    /// somewhere focus can land and nothing can be seen.
    func testUnfavouritingTheLastCardRemovesTheRow() {
        let rows = [row(favorites, [HomeFixture.item(1)]), row(trending, [HomeFixture.item(2)])]

        let outcome = FavoritesRowPatch.apply(
            isFavorite: false,
            item: HomeFixture.item(1),
            rows: rows,
            collections: [favorites, trending],
            screen: .home
        )

        XCTAssertEqual(outcome.rows.map(\.collection.key), ["trending"])
        XCTAssertEqual(outcome.change, .removed(at: 0))
    }

    // MARK: - Focus re-numbering

    /// The reason `FavoritesRowChange` exists: the menu is about to hand focus back by *index*, and a row
    /// that appeared above it re-numbered every row below.
    func testFocusFollowsTheRowItWasOnWhenARowIsInserted() {
        XCTAssertEqual(
            FavoritesRowPatch.shifting(.card(rowIndex: 3, itemIndex: 2), by: .inserted(at: 1)),
            .card(rowIndex: 4, itemIndex: 2)
        )
        XCTAssertEqual(
            FavoritesRowPatch.shifting(.card(rowIndex: 3, itemIndex: 2), by: .inserted(at: 5)),
            .card(rowIndex: 3, itemIndex: 2)
        )
    }

    func testFocusFollowsTheRowItWasOnWhenARowIsRemoved() {
        XCTAssertEqual(
            FavoritesRowPatch.shifting(.card(rowIndex: 3, itemIndex: 2), by: .removed(at: 1)),
            .card(rowIndex: 2, itemIndex: 2)
        )
        XCTAssertEqual(
            FavoritesRowPatch.shifting(.card(rowIndex: 3, itemIndex: 2), by: .removed(at: 4)),
            .card(rowIndex: 3, itemIndex: 2)
        )
    }

    func testNonCardFocusAndNoFocusAreLeftAlone() {
        XCTAssertEqual(FavoritesRowPatch.shifting(.refresh, by: .inserted(at: 0)), .refresh)
        XCTAssertNil(FavoritesRowPatch.shifting(nil, by: .inserted(at: 0)))
        XCTAssertEqual(
            FavoritesRowPatch.shifting(.card(rowIndex: 1, itemIndex: 0), by: .none),
            .card(rowIndex: 1, itemIndex: 0)
        )
    }
}
