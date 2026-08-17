import XCTest
@testable import ZebraCore

/// S3's decision model. Every case here is a pure function call — no view, no cache, no network.
///
/// The React rules each assertion pins are named in the test's own comment, with the `file:line` they
/// were read from, so a future reader can check the port rather than trusting it.
final class CardMenuTests: XCTestCase {

    // MARK: - 1. When: which cards have a menu at all

    /// `!isGuest && !!item.tmdbId && (type === 'movie' || type === 'series')`
    /// — `FeedGridItem.tsx:76-77`.
    func testMovieAndSeriesNeedATmdbIDAndASignedInSession() {
        XCTAssertTrue(CardMenu.isEnabled(for: movie(550), isGuest: false))
        XCTAssertTrue(CardMenu.isEnabled(for: series(1399), isGuest: false))

        XCTAssertFalse(CardMenu.isEnabled(for: movie(550), isGuest: true), "guests get no menu")
        XCTAssertFalse(
            CardMenu.isEnabled(for: FeedItem(name: "No id", type: .movie), isGuest: false),
            "no tmdbId, nothing to favourite"
        )
    }

    /// `!isGuest && !!item.streamId` — `FeedLiveItem.tsx:111`. Note it is `streamId`, not `tmdbId`:
    /// a live channel usually has no `tmdbId` at all.
    func testLiveNeedsAStreamIDAndNotATmdbID() {
        XCTAssertTrue(CardMenu.isEnabled(for: live(4242), isGuest: false))
        XCTAssertFalse(CardMenu.isEnabled(for: FeedItem(name: "BBC", type: .live), isGuest: false))
        XCTAssertFalse(CardMenu.isEnabled(for: live(4242), isGuest: true))
    }

    /// Neither `FeedGenreItem` nor `FeedPersonItem` imports the dropdown, so there is no branch to
    /// port — the menu simply does not exist on those two kinds.
    func testGenreAndPersonCardsNeverHaveAMenu() {
        let genre = FeedItem(tmdbId: 18, name: "Drama", type: .genre)
        let person = FeedItem(tmdbId: 287, name: "Brad Pitt", type: .person)

        XCTAssertFalse(CardMenu.isEnabled(for: genre, isGuest: false))
        XCTAssertFalse(CardMenu.isEnabled(for: person, isGuest: false))
        XCTAssertFalse(CardMenu.resolve(item: genre, row: .ordinary, isGuest: false).isAvailable)
        XCTAssertFalse(CardMenu.resolve(item: person, row: .favorites, isGuest: false).isAvailable)
    }

    /// **Not** suppressed on an unavailable title. Neither app checks `isPlayable` before opening the
    /// menu — the lock overlay is a *playback* affordance, and favouriting something the current
    /// playlist cannot serve is how a user keeps it for later.
    func testAnUnplayableCardStillHasAMenu() {
        let unplayable = FeedItem(tmdbId: 550, name: "Fight Club", type: .movie, isPlayable: false)

        let menu = CardMenu.resolve(item: unplayable, row: .ordinary, isGuest: false)

        XCTAssertTrue(menu.isAvailable)
        XCTAssertEqual(menu.entries.map(\.action), [.details, .toggleFavorite, .cancel])
    }

    func testAGuestGetsNoEntriesAtAll() {
        let menu = CardMenu.resolve(
            item: movie(550),
            row: .favorites,
            status: CardMenuStatus(isFavorite: true, watchID: "9001"),
            isGuest: true
        )

        XCTAssertEqual(menu, .unavailable)
        XCTAssertNil(menu.initialFocus)
        XCTAssertFalse(menu.isAvailable)
    }

    // MARK: - 2. What: the entry set, branch by branch

    /// The plain case: an ordinary movie row with nothing cached.
    func testOrdinaryMovieOffersDetailsAddToFavoritesAndCancel() {
        let menu = CardMenu.resolve(item: movie(550), row: .ordinary, isGuest: false)

        XCTAssertEqual(menu.entries.map(\.action), [.details, .toggleFavorite, .cancel])
        XCTAssertEqual(menu.entries.map(\.title), ["Details", "Add to Favorites", "Cancel"])
        XCTAssertEqual(
            menu.entries.map(\.systemImage),
            ["info.circle", "star", nil]
        )
        XCTAssertFalse(menu.isFavorite)
        XCTAssertNil(menu.watchID)
    }

    /// `isFavorite={isFavorites || (cardStatus?.isFavorite ?? false)}` — `FeedGridItem.tsx:382`.
    /// The row alone is enough; no cache lookup has to succeed.
    func testTheFavoritesRowFlipsTheLabelWithoutAnyCachedStatus() {
        let onRow = CardMenu.resolve(item: movie(550), row: .favorites, isGuest: false)
        XCTAssertTrue(onRow.isFavorite)
        XCTAssertEqual(entry(onRow, .toggleFavorite)?.title, "Remove from Favorites")
        XCTAssertEqual(entry(onRow, .toggleFavorite)?.systemImage, "star.slash")

        let elsewhere = CardMenu.resolve(
            item: movie(550),
            row: .ordinary,
            status: CardMenuStatus(isFavorite: true),
            isGuest: false
        )
        XCTAssertTrue(elsewhere.isFavorite, "the cache is the other half of the same rule")
        XCTAssertEqual(entry(elsewhere, .toggleFavorite)?.title, "Remove from Favorites")
    }

    /// `showRemoveContinueWatching={!!resolvedWatchId}` with
    /// `resolvedWatchId = item.watchProgress?.watchId ?? cardStatus?.watchId`
    /// — `FeedGridItem.tsx:381,395`.
    func testMovieShowsTheRemovalRowOnlyWhenAWatchIDIsKnown() {
        let none = CardMenu.resolve(item: movie(550), row: .continueWatching, isGuest: false)
        XCTAssertFalse(none.contains(.removeFromContinueWatching), "no id, nothing to DELETE")

        let fromItem = CardMenu.resolve(
            item: movie(550, watchProgress: WatchProgress(current: 120, watchId: "9001")),
            row: .continueWatching,
            isGuest: false
        )
        XCTAssertTrue(fromItem.contains(.removeFromContinueWatching))
        XCTAssertEqual(fromItem.watchID, "9001")

        let fromCache = CardMenu.resolve(
            item: movie(550),
            row: .ordinary,
            status: CardMenuStatus(watchID: "7", isInContinueWatching: true),
            isGuest: false
        )
        XCTAssertTrue(
            fromCache.contains(.removeFromContinueWatching),
            "the row does not have to be continue-watching for the option to appear"
        )
        XCTAssertEqual(fromCache.watchID, "7")
    }

    /// The item's own progress beats the cache's — `FeedGridItem.tsx:381`'s `??` order.
    func testTheItemsOwnWatchIDWinsOverTheCachedOne() {
        let menu = CardMenu.resolve(
            item: movie(550, watchProgress: WatchProgress(watchId: "fresh")),
            row: .continueWatching,
            status: CardMenuStatus(watchID: "stale"),
            isGuest: false
        )

        XCTAssertEqual(menu.watchID, "fresh")
    }

    /// Movie/series say "Continue Watching"; a live channel says "Recently Watched"
    /// — `FeedLiveItem.tsx:322`.
    func testTheRemovalLabelIsDifferentForALiveChannel() {
        let movieMenu = CardMenu.resolve(
            item: movie(550, watchProgress: WatchProgress(watchId: "1")),
            row: .continueWatching,
            isGuest: false
        )
        XCTAssertEqual(
            entry(movieMenu, .removeFromContinueWatching)?.title,
            "Remove from Continue Watching"
        )

        let liveMenu = CardMenu.resolve(
            item: live(4242, watchProgress: WatchProgress(watchId: "1")),
            row: .continueWatching,
            isGuest: false
        )
        XCTAssertEqual(
            entry(liveMenu, .removeFromContinueWatching)?.title,
            "Remove from Recently Watched"
        )
        XCTAssertEqual(
            entry(liveMenu, .removeFromContinueWatching)?.systemImage,
            "minus.circle",
            "same glyph, different words"
        )
    }

    /// `showDetails={false}` — `FeedLiveItem.tsx:320`. A channel has no details screen.
    func testALiveCardHasNoDetailsRow() {
        let menu = CardMenu.resolve(item: live(4242), row: .ordinary, isGuest: false)

        XCTAssertEqual(menu.entries.map(\.action), [.toggleFavorite, .cancel])
        XCTAssertFalse(menu.contains(.details))
    }

    /// Live's looser rule: `!!item.watchProgress?.watchId || !!cardStatus?.watchId ||
    /// cardStatus?.isContinueWatching === true` — `FeedLiveItem.tsx:306-307`. A channel can be known to
    /// be recently-watched without any id, because the removal patches the local list first and only
    /// calls the API when an id happens to exist (`FeedLiveItem.tsx:279-283`).
    func testALiveCardOffersRemovalOnTheFlagAloneWhereAMovieDoesNot() {
        let flagOnly = CardMenuStatus(isInContinueWatching: true)

        let liveMenu = CardMenu.resolve(item: live(4242), row: .ordinary, status: flagOnly, isGuest: false)
        XCTAssertTrue(liveMenu.contains(.removeFromContinueWatching))
        XCTAssertNil(liveMenu.watchID, "offered without an id — that asymmetry is the point")

        let movieMenu = CardMenu.resolve(item: movie(550), row: .ordinary, status: flagOnly, isGuest: false)
        XCTAssertFalse(
            movieMenu.contains(.removeFromContinueWatching),
            "a movie needs the id itself; the flag alone is not enough"
        )
    }

    /// The fullest menu a card can have, in order.
    func testTheOrderIsAlwaysDetailsRemovalFavoriteCancel() {
        let menu = CardMenu.resolve(
            item: series(1399, watchProgress: WatchProgress(watchId: "9001")),
            row: .favorites,
            status: CardMenuStatus(isFavorite: true, watchID: "9001", isInContinueWatching: true),
            isGuest: false
        )

        XCTAssertEqual(
            menu.entries.map(\.action),
            [.details, .removeFromContinueWatching, .toggleFavorite, .cancel]
        )
        XCTAssertEqual(
            menu.entries.map(\.title),
            ["Details", "Remove from Continue Watching", "Remove from Favorites", "Cancel"]
        )
    }

    /// The favourite row is present on **every** card that has a menu, whatever else is.
    func testTheFavoriteRowIsNeverAbsent() {
        let cases: [(FeedItem, CardMenuRowRole)] = [
            (movie(1), .ordinary),
            (series(2), .continueWatching),
            (live(3), .favorites),
            (movie(4, watchProgress: WatchProgress(watchId: "x")), .continueWatching)
        ]

        for (item, row) in cases {
            let menu = CardMenu.resolve(item: item, row: row, isGuest: false)
            XCTAssertTrue(menu.contains(.toggleFavorite), "\(item.id) on \(row)")
            XCTAssertTrue(menu.contains(.cancel), "\(item.id) on \(row)")
            XCTAssertEqual(menu.entries.last?.action, .cancel, "Cancel is always last")
        }
    }

    // MARK: - 3. Where focus lands

    /// `firstButtonKey` — `FeedGridItemDropdown.tsx:82-86`.
    func testInitialFocusIsTheFirstActionableRowNeverCancel() {
        XCTAssertEqual(
            CardMenu.resolve(item: movie(550), row: .ordinary, isGuest: false).initialFocus,
            .details
        )
        XCTAssertEqual(
            CardMenu.resolve(
                item: live(4242, watchProgress: WatchProgress(watchId: "1")),
                row: .ordinary,
                isGuest: false
            ).initialFocus,
            .removeFromContinueWatching,
            "no Details on live, so the removal row is first"
        )
        XCTAssertEqual(
            CardMenu.resolve(item: live(4242), row: .ordinary, isGuest: false).initialFocus,
            .toggleFavorite,
            "nothing above it — but never Cancel"
        )
    }

    /// Deliberately *not* the shipped `AnchoredContextMenu`'s `items.last?.id`
    /// (`AnchoredContextMenu.swift:36`), which would land on Cancel.
    func testInitialFocusIsNotTheLastEntry() {
        let menu = CardMenu.resolve(item: movie(550), row: .ordinary, isGuest: false)

        XCTAssertNotEqual(menu.initialFocus, menu.entries.last?.action)
    }

    // MARK: - 3b. While a request is in flight

    func testNothingPendingLeavesEveryRowIdle() {
        for action in CardMenuAction.allCases {
            XCTAssertEqual(CardMenu.rowState(for: action, pending: nil), .idle, "\(action)")
        }
        XCTAssertFalse(CardMenuRowState.idle.isPending)
        XCTAssertTrue(CardMenuRowState.idle.canActivate)
    }

    /// `favoriteLoading={toggleFavoriteMutation.isPending}` — `FeedGridItem.tsx:396`. One flag per
    /// mutation, so only the row that was pressed shows anything.
    func testOnlyThePressedRowSpins() {
        let state = CardMenu.rowState(for: .toggleFavorite, pending: .toggleFavorite)

        XCTAssertTrue(state.isPending)
        XCTAssertFalse(state.canActivate, "a second press must not fire the mutation again")
    }

    /// Details and Cancel are never handed a loading flag in React, and the *other* mutating row is
    /// driven by its own mutation — so a favourite toggle leaves the removal row alone.
    func testEveryOtherRowIsUntouchedWhileOneIsPending() {
        for action in CardMenuAction.allCases where action != .toggleFavorite {
            let state = CardMenu.rowState(for: action, pending: .toggleFavorite)

            XCTAssertFalse(state.isPending, "\(action) must not spin")
            XCTAssertTrue(state.canActivate, "\(action) stays pressable")
        }
    }

    /// The whole point of `canActivate` being separate from a SwiftUI `.disabled`: on tvOS a disabled
    /// view leaves the focus engine, and the pending row is the one the user is standing on.
    func testAPendingRowStaysFocusable() {
        let pending = CardMenu.rowState(for: .removeFromContinueWatching, pending: .removeFromContinueWatching)

        XCTAssertTrue(pending.isPending)
        XCTAssertFalse(pending.canActivate)
        XCTAssertTrue(pending.isFocusable, "focus must survive the request")
        XCTAssertTrue(CardMenuRowState.idle.isFocusable)
    }

    func testActivationIsRefusedOnlyForTheRunningMutation() {
        XCTAssertFalse(CardMenu.allowsActivation(of: .toggleFavorite, whilePending: .toggleFavorite))
        XCTAssertTrue(CardMenu.allowsActivation(of: .cancel, whilePending: .toggleFavorite))
        XCTAssertTrue(CardMenu.allowsActivation(of: .details, whilePending: .toggleFavorite))
        XCTAssertTrue(
            CardMenu.allowsActivation(of: .removeFromContinueWatching, whilePending: .toggleFavorite),
            "a different mutation is not blocked — React's flags are per-mutation"
        )
        XCTAssertTrue(CardMenu.allowsActivation(of: .toggleFavorite, whilePending: nil))
    }

    // MARK: - 4. What the row does afterwards

    func testDetailsNavigatesAndCancelJustCloses() {
        XCTAssertEqual(CardMenu.outcome(after: .details, row: .favorites), .openDetails)
        XCTAssertEqual(CardMenu.outcome(after: .cancel, row: .continueWatching), .dismiss)
    }

    /// `if (!nowFavorite && isFavorites) finishRemovalOnOwningRow() else handleCloseDropdown()`
    /// — `FeedGridItem.tsx:337-344`.
    func testUnfavouritingRemovesTheCardOnlyOnTheFavoritesRow() {
        XCTAssertEqual(
            CardMenu.outcome(after: .toggleFavorite, row: .favorites, nowFavorite: false),
            .removeCardFromRow
        )
        XCTAssertEqual(
            CardMenu.outcome(after: .toggleFavorite, row: .ordinary, nowFavorite: false),
            .dismiss,
            "the same title on Trending stays exactly where it is"
        )
        XCTAssertEqual(
            CardMenu.outcome(after: .toggleFavorite, row: .favorites, nowFavorite: true),
            .dismiss,
            "favouriting never deletes"
        )
    }

    /// `if (isContinueWatching) finishRemovalOnOwningRow() else handleCloseDropdown()`
    /// — `FeedGridItem.tsx:310-317`.
    func testRemovingProgressRemovesTheCardOnlyOnTheContinueWatchingRow() {
        XCTAssertEqual(
            CardMenu.outcome(after: .removeFromContinueWatching, row: .continueWatching),
            .removeCardFromRow
        )
        XCTAssertEqual(
            CardMenu.outcome(after: .removeFromContinueWatching, row: .ordinary),
            .dismiss
        )
        XCTAssertEqual(
            CardMenu.outcome(after: .removeFromContinueWatching, row: .favorites),
            .dismiss,
            "unwatching does not un-favourite"
        )
    }

    /// Both `onError` handlers call the plain close — `FeedGridItem.tsx:317,345`. A failed mutation
    /// must never delete the card.
    func testAFailedMutationOnlyCloses() {
        XCTAssertEqual(
            CardMenu.outcome(
                after: .toggleFavorite, row: .favorites, succeeded: false, nowFavorite: false
            ),
            .dismiss
        )
        XCTAssertEqual(
            CardMenu.outcome(after: .removeFromContinueWatching, row: .continueWatching, succeeded: false),
            .dismiss
        )
    }

    // MARK: - 5. Row role

    /// The role comes off the same key fragments `isSinglePage` already uses.
    func testRowRoleIsDerivedFromTheCollectionKey() {
        XCTAssertEqual(
            CardMenuRowRole(collection: FeedCollection(id: "a", key: "continue_watching", name: "Resume")),
            .continueWatching
        )
        XCTAssertEqual(
            CardMenuRowRole(collection: FeedCollection(id: "b", key: "user_favorites", name: "Saved")),
            .favorites
        )
        XCTAssertEqual(
            CardMenuRowRole(collection: FeedCollection(id: "c", key: "trending", name: "Trending")),
            .ordinary
        )
        XCTAssertEqual(
            CardMenuRowRole(collection: FeedCollection(id: "d", key: "CONTINUE_WATCHING_TV", name: "x")),
            .continueWatching,
            "matched on a lowercased key, like the rest of FeedRowConventions"
        )
    }

    /// Both fragments still drive `isSinglePage` — the refactor that introduced
    /// `favoritesKeyFragment` must not have narrowed it.
    func testFavoritesRowsAreStillSinglePage() {
        let favorites = FeedCollection(id: "b", key: "favorites", name: "Saved")

        XCTAssertTrue(favorites.isFavorites)
        XCTAssertTrue(favorites.isSinglePage)
        XCTAssertEqual(favorites.itemsPerPage, 50)
        XCTAssertFalse(favorites.isContinueWatching)
    }

    // MARK: - Helpers

    private func entry(_ menu: CardMenu, _ action: CardMenuAction) -> CardMenuEntry? {
        menu.entries.first { $0.action == action }
    }

    private func movie(_ id: Int, watchProgress: WatchProgress? = nil) -> FeedItem {
        FeedItem(tmdbId: id, name: "Movie \(id)", type: .movie, watchProgress: watchProgress)
    }

    private func series(_ id: Int, watchProgress: WatchProgress? = nil) -> FeedItem {
        FeedItem(tmdbId: id, name: "Series \(id)", type: .series, watchProgress: watchProgress)
    }

    private func live(_ streamId: Int, watchProgress: WatchProgress? = nil) -> FeedItem {
        FeedItem(
            name: "Channel \(streamId)",
            type: .live,
            watchProgress: watchProgress,
            streamId: streamId
        )
    }
}
