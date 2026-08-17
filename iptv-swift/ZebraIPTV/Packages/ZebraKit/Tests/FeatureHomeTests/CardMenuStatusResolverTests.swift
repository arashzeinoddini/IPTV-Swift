import XCTest
import ZebraCore
@testable import FeatureHome

/// Where the card menu's labels come from: the rows the screen already holds.
///
/// Pure calls throughout — no view model, no query client.
final class CardMenuStatusResolverTests: XCTestCase {

    // MARK: - Favourite

    func testAnItemOnTheFavoritesRowIsFavorited() {
        let rows = [
            row("trending", items: [HomeFixture.item(550)]),
            row("favorites", items: [HomeFixture.item(550), HomeFixture.item(680)])
        ]

        XCTAssertTrue(CardMenuStatusResolver.status(for: HomeFixture.item(550), in: rows).isFavorite)
        XCTAssertTrue(CardMenuStatusResolver.status(for: HomeFixture.item(680), in: rows).isFavorite)
        XCTAssertFalse(CardMenuStatusResolver.status(for: HomeFixture.item(999), in: rows).isFavorite)
    }

    func testNoFavoritesRowMeansNotFavorited() {
        let rows = [row("trending", items: [HomeFixture.item(550)])]

        let status = CardMenuStatusResolver.status(for: HomeFixture.item(550), in: rows)

        XCTAssertEqual(status, .unknown, "absence of evidence is the honest answer, not `true`")
    }

    // MARK: - Continue watching

    func testTheContinueWatchingRowSuppliesTheFlagAndTheWatchID() {
        let resumable = HomeFixture.item(550, watchProgress: WatchProgress(current: 120, watchId: "9001"))
        let rows = [
            row("continue_watching", items: [resumable]),
            row("trending", items: [HomeFixture.item(550)])
        ]

        // Deliberately asked with the *trending* copy, which carries no progress of its own: the
        // status must come from the row that owns it.
        let status = CardMenuStatusResolver.status(for: HomeFixture.item(550), in: rows)

        XCTAssertTrue(status.isInContinueWatching)
        XCTAssertEqual(status.watchID, "9001")
        XCTAssertFalse(status.isFavorite)
    }

    /// A continue-watching entry with no `watchId` still reports the flag — that is the shape live
    /// channels arrive in, and `CardMenu` treats the two differently on purpose.
    func testAContinueWatchingEntryWithoutAnIDStillSetsTheFlag() {
        let rows = [row("continue_watching", items: [HomeFixture.item(550)])]

        let status = CardMenuStatusResolver.status(for: HomeFixture.item(550), in: rows)

        XCTAssertTrue(status.isInContinueWatching)
        XCTAssertNil(status.watchID)
    }

    /// Both flags at once, from two different rows.
    func testAnItemCanBeBothFavoritedAndResumable() {
        let resumable = HomeFixture.item(550, watchProgress: WatchProgress(watchId: "42"))
        let rows = [
            row("continue_watching", items: [resumable]),
            row("favorites", items: [HomeFixture.item(550)])
        ]

        let status = CardMenuStatusResolver.status(for: HomeFixture.item(550), in: rows)

        XCTAssertEqual(
            status,
            CardMenuStatus(isFavorite: true, watchID: "42", isInContinueWatching: true)
        )
    }

    // MARK: - Identity

    /// Live channels are keyed by `streamId`, everything else by `tmdbId` — the two id spaces overlap
    /// numerically and must never cross-match.
    func testLiveChannelsMatchOnStreamIDAndNeverOnTmdbID() {
        let channel = FeedItem(name: "BBC One", type: .live, streamId: 42)
        let movie = HomeFixture.item(42)
        let rows = [row("favorites", items: [channel])]

        XCTAssertTrue(CardMenuStatusResolver.status(for: channel, in: rows).isFavorite)
        XCTAssertFalse(
            CardMenuStatusResolver.status(for: movie, in: rows).isFavorite,
            "movie 42 is not channel 42"
        )
    }

    func testAMovieAndASeriesWithTheSameTmdbIDDoNotMatch() {
        let movie = HomeFixture.item(550, kind: .movie)
        let series = HomeFixture.item(550, kind: .series)
        let rows = [row("favorites", items: [series])]

        XCTAssertTrue(CardMenuStatusResolver.status(for: series, in: rows).isFavorite)
        XCTAssertFalse(CardMenuStatusResolver.status(for: movie, in: rows).isFavorite)
    }

    func testAnItemWithNoIDMatchesNothing() {
        let anonymous = FeedItem(name: "Mystery", type: .movie)
        let rows = [row("favorites", items: [anonymous])]

        XCTAssertEqual(
            CardMenuStatusResolver.status(for: anonymous, in: rows),
            .unknown,
            "no tmdbId to compare, so no claim is made"
        )
    }

    func testGenreAndPersonNeverResolveAStatus() {
        let genre = FeedItem(tmdbId: 18, name: "Drama", type: .genre)
        let rows = [row("favorites", items: [genre])]

        XCTAssertEqual(CardMenuStatusResolver.status(for: genre, in: rows), .unknown)
    }

    // MARK: - End to end with the menu

    /// The two pieces together: the resolver's answer is what flips the menu's labels.
    func testTheResolvedStatusDrivesTheMenu() {
        let resumable = HomeFixture.item(550, watchProgress: WatchProgress(watchId: "9001"))
        let rows = [
            row("continue_watching", items: [resumable]),
            row("favorites", items: [HomeFixture.item(550)]),
            row("trending", items: [HomeFixture.item(550)])
        ]
        let onTrending = rows[2].items[0]

        let menu = CardMenu.resolve(
            item: onTrending,
            row: CardMenuRowRole(collection: rows[2].collection),
            status: CardMenuStatusResolver.status(for: onTrending, in: rows),
            isGuest: false
        )

        XCTAssertEqual(
            menu.entries.map(\.title),
            ["Details", "Remove from Continue Watching", "Remove from Favorites", "Cancel"],
            "standing on Trending, but the other two rows know the item"
        )
        XCTAssertEqual(menu.watchID, "9001")
        XCTAssertEqual(
            CardMenu.outcome(after: .toggleFavorite, row: .ordinary, nowFavorite: false),
            .dismiss,
            "and unfavouriting it here leaves the Trending card in place"
        )
    }

    // MARK: - Helpers

    private func row(_ key: String, items: [FeedItem]) -> HomeRow {
        var row = HomeRow(collection: HomeFixture.collection(key))
        row.items = items
        return row
    }
}
