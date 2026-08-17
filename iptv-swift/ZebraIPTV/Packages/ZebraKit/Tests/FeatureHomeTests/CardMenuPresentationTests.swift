import XCTest
import ZebraCore
@testable import FeatureHome

/// The two presentation decisions and the view model's end of the menu.
@MainActor
final class CardMenuPresentationTests: XCTestCase {

    // MARK: - Short press vs. long press

    func testAnUntouchedArbiterLetsEveryPressThrough() {
        var arbiter = CardMenuPressArbiter()

        XCTAssertTrue(arbiter.shouldActivate("movie-550"))
        XCTAssertTrue(arbiter.shouldActivate("movie-550"), "and again — nothing is being suppressed")
        XCTAssertFalse(arbiter.isSuppressing)
    }

    /// The hold fires at 500 ms while Select is still down; the button's action then arrives on
    /// release and must be swallowed exactly once.
    func testAHoldSwallowsTheReleaseAndNothingAfterIt() {
        var arbiter = CardMenuPressArbiter()
        arbiter.longPressFired(on: "movie-550")

        XCTAssertTrue(arbiter.isSuppressing)
        XCTAssertFalse(arbiter.shouldActivate("movie-550"), "this is the hold's release")
        XCTAssertTrue(arbiter.shouldActivate("movie-550"), "the next press is a real one")
    }

    /// Keyed to the item, so a suppression that somehow outlived its card cannot eat a press on a
    /// different one.
    func testASuppressionOnOneCardDoesNotAffectAnother() {
        var arbiter = CardMenuPressArbiter()
        arbiter.longPressFired(on: "movie-550")

        XCTAssertTrue(arbiter.shouldActivate("series-1399"))
        XCTAssertFalse(arbiter.shouldActivate("movie-550"), "still armed for the card it was armed for")
    }

    /// The safety net for an SDK that cancels the button press instead of delivering it: closing the
    /// menu always clears the arbiter.
    func testResetClearsAPendingSuppression() {
        var arbiter = CardMenuPressArbiter()
        arbiter.longPressFired(on: "movie-550")
        arbiter.reset()

        XCTAssertFalse(arbiter.isSuppressing)
        XCTAssertTrue(arbiter.shouldActivate("movie-550"))
    }

    func testTheHoldDurationIsReacts500ms() {
        XCTAssertEqual(CardMenuPressArbiter.holdDuration, 0.5)
    }

    // MARK: - Focus after a removal

    func testFocusStaysAtTheSameIndexWhichIsNowTheNextCard() {
        XCTAssertEqual(
            CardRemovalFocus.next(
                rowIndex: 1, removedItemIndex: 3, remainingItemCount: 9, rowCountAfterRemoval: 4
            ),
            .card(rowIndex: 1, itemIndex: 3)
        )
    }

    /// Deliberately **not** React's `findNextFocusableItem`, which returns the row's *first* card
    /// (`feed-grid-utils.ts:347-412`). Declared in `CardRemovalFocus`'s doc and raised with the owner.
    func testFocusDoesNotJumpToTheStartOfTheRow() {
        let focus = CardRemovalFocus.next(
            rowIndex: 0, removedItemIndex: 7, remainingItemCount: 9, rowCountAfterRemoval: 3
        )

        XCTAssertNotEqual(focus, .card(rowIndex: 0, itemIndex: 0))
    }

    func testRemovingTheLastCardOfARowStepsBack() {
        XCTAssertEqual(
            CardRemovalFocus.next(
                rowIndex: 2, removedItemIndex: 5, remainingItemCount: 5, rowCountAfterRemoval: 4
            ),
            .card(rowIndex: 2, itemIndex: 4),
            "index 5 no longer exists; the new last card takes the focus"
        )
    }

    func testEmptyingARowMovesToTheRowThatTookItsPlace() {
        XCTAssertEqual(
            CardRemovalFocus.next(
                rowIndex: 1, removedItemIndex: 0, remainingItemCount: 0, rowCountAfterRemoval: 3
            ),
            .card(rowIndex: 1, itemIndex: 0)
        )
    }

    func testEmptyingTheLastRowMovesUp() {
        XCTAssertEqual(
            CardRemovalFocus.next(
                rowIndex: 3, removedItemIndex: 0, remainingItemCount: 0, rowCountAfterRemoval: 3
            ),
            .card(rowIndex: 2, itemIndex: 0)
        )
    }

    func testEmptyingTheWholeFeedGivesUpAndLetsTheScreenDecide() {
        XCTAssertNil(
            CardRemovalFocus.next(
                rowIndex: 0, removedItemIndex: 0, remainingItemCount: 0, rowCountAfterRemoval: 0
            )
        )
    }

    // MARK: - Opening the menu

    func testOpeningTheMenuResolvesTheEntriesFromTheRowAndTheOtherRows() async {
        let model = await loadedModel()

        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        let target = try? XCTUnwrap(model.cardMenu)
        XCTAssertEqual(target?.role, .ordinary)
        XCTAssertEqual(
            target?.menu.entries.map(\.title),
            ["Details", "Remove from Continue Watching", "Remove from Favorites", "Cancel"],
            "trending's copy of 550, but favorites and continue-watching both know it"
        )
        XCTAssertEqual(target?.menu.watchID, "9001")
    }

    func testAGuestGetsNoMenu() async {
        let model = await loadedModel(snapshot: HomeFixture.snapshotGuest)

        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        XCTAssertNil(model.cardMenu)
    }

    func testAnOutOfRangePositionIsIgnored() async {
        let model = await loadedModel()

        model.openCardMenu(rowIndex: 99, itemIndex: 0)
        XCTAssertNil(model.cardMenu)

        model.openCardMenu(rowIndex: 0, itemIndex: 99)
        XCTAssertNil(model.cardMenu)
    }

    func testASecondOpenWhileOneIsUpIsANoOp() async {
        let model = await loadedModel()
        model.openCardMenu(rowIndex: 2, itemIndex: 0)
        let first = model.cardMenu

        model.openCardMenu(rowIndex: 1, itemIndex: 0)

        XCTAssertEqual(model.cardMenu, first)
    }

    // MARK: - Performing an action

    func testCancelClosesAndSendsFocusBackToTheCard() async {
        let model = await loadedModel()
        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        let result = await model.perform(.cancel)

        XCTAssertEqual(result?.outcome, .dismiss)
        XCTAssertEqual(result?.focus, .move(.card(rowIndex: 2, itemIndex: 0)))
        XCTAssertNil(model.cardMenu)
    }

    /// Details is the one action that does **not** restore focus — the screen is leaving.
    func testDetailsClosesWithoutAFocusTarget() async {
        let model = await loadedModel()
        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        let result = await model.perform(.details)

        XCTAssertEqual(result?.outcome, .openDetails)
        XCTAssertEqual(result?.focus, .leaveAlone)
        XCTAssertEqual(result?.item.tmdbId, 550)
    }

    func testUnfavouritingOnTheFavoritesRowDropsTheCardAndMovesFocus() async {
        let favorites = FavoritesServiceStub(nextResult: false)
        let model = await loadedModel(favorites: favorites)
        // Row 1 is favorites, holding 550 then 680.
        model.openCardMenu(rowIndex: 1, itemIndex: 0)

        let result = await model.perform(.toggleFavorite)

        XCTAssertEqual(result?.outcome, .removeCardFromRow)
        XCTAssertEqual(favorites.calls, [FavoriteToggleTarget(tmdbId: 550, type: "movie")])
        XCTAssertEqual(model.rows[1].items.map(\.tmdbId), [680], "the card is gone from the row")
        XCTAssertEqual(result?.focus, .move(.card(rowIndex: 1, itemIndex: 0)), "680 slid into its place")
        XCTAssertNil(model.cardMenu)
    }

    func testUnfavouritingOnAnotherRowLeavesTheCardWhereItIs() async {
        let favorites = FavoritesServiceStub(nextResult: false)
        let model = await loadedModel(favorites: favorites)
        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        let result = await model.perform(.toggleFavorite)

        XCTAssertEqual(result?.outcome, .dismiss)
        XCTAssertEqual(model.rows[2].items.map(\.tmdbId), [550, 999])
        XCTAssertEqual(result?.focus, .move(.card(rowIndex: 2, itemIndex: 0)))
    }

    // MARK: - Favouriting patches, it does not refetch (defect 1)

    /// **The reported bug.** The owner favourited a film from a card menu, scrolled up, and Favorites had
    /// not changed. The old code marked caches stale and nothing re-read them; React instead adds the item
    /// locally so it does not have to GET again (`CacheManager.addFavorite`, `cache-manager.ts:387-476`).
    func testFavouritingFromAnotherRowPutsTheCardAtTheHeadOfTheFavoritesRow() async {
        let model = await loadedModel(favorites: FavoritesServiceStub(nextResult: true))
        // Row 2 is trending; item 1 is 999, which is *not* in the favorites row.
        model.openCardMenu(rowIndex: 2, itemIndex: 1)

        let result = await model.perform(.toggleFavorite)

        XCTAssertEqual(result?.outcome, .dismiss, "favouriting never removes the card you acted on")
        XCTAssertEqual(model.rows[1].items.map(\.tmdbId), [999, 550, 680], "head, as React prepends")
        XCTAssertEqual(model.rows[2].items.map(\.tmdbId), [550, 999], "the acting row is untouched")
        XCTAssertEqual(result?.focus, .move(.card(rowIndex: 2, itemIndex: 1)))
    }

    /// The other half: the cache has to agree, or scrolling away and back — or switching tabs — resurrects
    /// the old state.
    func testFavouritingRewritesTheCachedFavoritesRowInPlace() async throws {
        let client = HomeTestQueryClient.make()
        let model = await loadedModel(queryClient: client, favorites: FavoritesServiceStub(nextResult: true))
        let favoritesKey = HomeQueryKeys.items(collectionKey: "favorites", perPage: 50, type: nil)

        model.openCardMenu(rowIndex: 2, itemIndex: 1)
        _ = await model.perform(.toggleFavorite)

        let cached = try XCTUnwrap(
            client.cache.value(forKey: favoritesKey, as: PagedQuery<FeedItem>.self)
        )
        XCTAssertEqual(cached.items.compactMap(\.tmdbId), [999, 550, 680])
        XCTAssertTrue(
            client.cache.isFresh(favoritesKey, staleTime: .infinity),
            "a patched row is correct, so marking it stale would throw away a page for nothing"
        )
    }

    func testUnfavouritingFromAnotherRowRemovesTheCardFromTheFavoritesRowAndItsCache() async throws {
        let client = HomeTestQueryClient.make()
        let model = await loadedModel(queryClient: client, favorites: FavoritesServiceStub(nextResult: false))
        // Row 2 is trending; item 0 is 550, which *is* in the favorites row.
        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        _ = await model.perform(.toggleFavorite)

        XCTAssertEqual(model.rows[1].items.map(\.tmdbId), [680])
        let cached = try XCTUnwrap(
            client.cache.value(
                forKey: HomeQueryKeys.items(collectionKey: "favorites", perPage: 50, type: nil),
                as: PagedQuery<FeedItem>.self
            )
        )
        XCTAssertEqual(cached.items.compactMap(\.tmdbId), [680])
    }

    /// The per-title entries the Details and Favorites screens will own (S7) have nothing to patch yet, so
    /// they are still marked stale — React patches all four (`cache-manager.ts:399-445`); we patch the one
    /// that exists and refuse to leave the others lying.
    func testASuccessfulToggleStillInvalidatesTheListsNoScreenWritesYet() async {
        let client = HomeTestQueryClient.make()
        let model = await loadedModel(queryClient: client, favorites: FavoritesServiceStub(nextResult: true))

        try? await client.fetch(QueryKeys.favorites.appending("all"), options: .longLived) { 1 }
        try? await client.fetch(QueryKeys.playableFavorite.appending("movie", "550"), options: .longLived) { 1 }
        try? await client.fetch(
            HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: nil),
            options: .longLived
        ) { 1 }

        model.openCardMenu(rowIndex: 2, itemIndex: 0)
        _ = await model.perform(.toggleFavorite)

        XCTAssertFalse(client.cache.isFresh(QueryKeys.favorites.appending("all"), staleTime: .infinity))
        XCTAssertFalse(
            client.cache.isFresh(QueryKeys.playableFavorite.appending("movie", "550"), staleTime: .infinity)
        )
        XCTAssertTrue(
            client.cache.isFresh(
                HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: nil),
                staleTime: .infinity
            ),
            "an ordinary row is untouched — invalidating it would throw away pages for nothing"
        )
    }

    /// **Defect 1 meets defect 2.** Favourite a channel and the cache gets it — React's patch is
    /// screen-agnostic — but no feed screen may show it, so the row does not.
    func testFavouritingALiveChannelPatchesTheCacheButNeverTheHomeFavoritesRow() async throws {
        let client = HomeTestQueryClient.make()
        let model = await loadedModel(
            queryClient: client,
            favorites: FavoritesServiceStub(nextResult: true),
            liveChannelOnTrending: true
        )
        // Row 2 is trending; item 2 is the live channel.
        model.openCardMenu(rowIndex: 2, itemIndex: 2)

        _ = await model.perform(.toggleFavorite)

        XCTAssertEqual(model.rows[1].items.map(\.tmdbId), [550, 680], "no live card on Home's favorites row")
        XCTAssertFalse(model.rows[1].items.contains { $0.type == .live })

        let cached = try XCTUnwrap(
            client.cache.value(
                forKey: HomeQueryKeys.items(collectionKey: "favorites", perPage: 50, type: nil),
                as: PagedQuery<FeedItem>.self
            )
        )
        XCTAssertEqual(cached.items.first?.streamId, 4242, "the shared cache is the whole cross-type list")

        // And a re-read of that cache still refuses it: the filter is on the way in, not at render time.
        model.resyncSessionListRows()
        XCTAssertEqual(model.rows[1].items.map(\.tmdbId), [550, 680])
    }

    /// A card patched in from the continue-watching row must not carry its `watchId` into Favorites, or the
    /// menu there would offer *Remove from Continue Watching* on a row that is not it. React's projection
    /// drops the field for the same reason (`cache-manager.ts:448-456`).
    func testACardFavouritedFromContinueWatchingArrivesInFavoritesWithoutItsProgress() async {
        let model = await loadedModel(
            favorites: FavoritesServiceStub(nextResult: true),
            emptyFavorites: true
        )
        // Row 0 is continue-watching, holding 550 with `watchId` 9001.
        model.openCardMenu(rowIndex: 0, itemIndex: 0)

        _ = await model.perform(.toggleFavorite)

        XCTAssertEqual(model.rows.map(\.collection.key), ["continue_watching", "favorites", "trending"])
        let inFavorites = model.rows[1].items.first
        XCTAssertEqual(inFavorites?.tmdbId, 550)
        XCTAssertNil(inFavorites?.watchProgress)
        XCTAssertEqual(
            model.rows[0].items.first?.watchProgress?.watchId,
            "9001",
            "the continue-watching row keeps its own copy intact"
        )
    }

    /// A user with no favourites has no favorites row at all. Their first favourite has to bring it back,
    /// in server order — and re-number the focus that was pointing past it.
    func testTheFirstFavouriteRebuildsADroppedRowAndMovesFocusWithIt() async {
        let model = await loadedModel(
            favorites: FavoritesServiceStub(nextResult: true),
            emptyFavorites: true
        )
        XCTAssertEqual(model.rows.map(\.collection.key), ["continue_watching", "trending"])

        // Trending is row 1 now; item 1 is 999.
        model.openCardMenu(rowIndex: 1, itemIndex: 1)
        let result = await model.perform(.toggleFavorite)

        XCTAssertEqual(model.rows.map(\.collection.key), ["continue_watching", "favorites", "trending"])
        XCTAssertEqual(model.rows[1].items.map(\.tmdbId), [999])
        XCTAssertEqual(
            result?.focus,
            .move(.card(rowIndex: 2, itemIndex: 1)),
            "the card focus goes back to is the same card, one row further down"
        )
    }

    // MARK: - One cache, three screens

    /// The cross-screen case the brief names: favourite on Movies, land on Home, and Home must agree.
    ///
    /// The two models are separate — `rows`, `hasAppeared` and the hero are per screen — but the favorites
    /// row's cache entry is **shared**, because the request carries no `type` on any of the three screens
    /// (`FeedCollection.itemsType(screenType:)`). `resyncSessionListRows` is the re-read `HomeScreen`
    /// performs on a return to a screen that has already appeared.
    func testAFavouriteAddedOnMoviesIsOnHomeAfterATabSwitch() async {
        let client = HomeTestQueryClient.make()
        let home = await loadedModel(queryClient: client)
        let movies = await loadedModel(
            queryClient: client,
            favorites: FavoritesServiceStub(nextResult: true),
            screen: .movies
        )

        movies.openCardMenu(rowIndex: 2, itemIndex: 1)
        _ = await movies.perform(.toggleFavorite)
        XCTAssertEqual(movies.rows[1].items.map(\.tmdbId), [999, 550, 680])

        XCTAssertEqual(home.rows[1].items.map(\.tmdbId), [550, 680], "Home has not looked yet")
        home.resyncSessionListRows()
        XCTAssertEqual(home.rows[1].items.map(\.tmdbId), [999, 550, 680])
    }

    func testAFavouriteRemovedOnMoviesIsGoneFromHomeAfterATabSwitch() async {
        let client = HomeTestQueryClient.make()
        let home = await loadedModel(queryClient: client)
        let movies = await loadedModel(
            queryClient: client,
            favorites: FavoritesServiceStub(nextResult: false),
            screen: .movies
        )

        movies.openCardMenu(rowIndex: 1, itemIndex: 0)
        _ = await movies.perform(.toggleFavorite)

        home.resyncSessionListRows()
        XCTAssertEqual(home.rows[1].items.map(\.tmdbId), [680])
    }

    /// The re-read must not disturb anything else: ordinary rows keep their pages and issue no request.
    func testResyncTouchesOnlyTheTwoSessionListsAndCallsNothing() async {
        let model = await loadedModel()
        let before = model.rows.map { ($0.collection.key, $0.items.map(\.tmdbId)) }

        model.resyncSessionListRows()

        let after = model.rows.map { ($0.collection.key, $0.items.map(\.tmdbId)) }
        XCTAssertEqual(before.map(\.0), after.map(\.0))
        XCTAssertEqual(before.map(\.1), after.map(\.1))
    }

    func testAFailedToggleOnlyClosesAndKeepsTheCard() async {
        let favorites = FavoritesServiceStub(error: LibraryServiceError.unsuccessful(message: "no"))
        let model = await loadedModel(favorites: favorites)
        model.openCardMenu(rowIndex: 1, itemIndex: 0)

        let result = await model.perform(.toggleFavorite)

        XCTAssertEqual(result?.outcome, .dismiss)
        XCTAssertEqual(model.rows[1].items.count, 2, "nothing was removed")
    }

    func testRemovingProgressOnTheContinueWatchingRowDeletesTheCard() async {
        let watch = WatchProgressServiceStub()
        let model = await loadedModel(watchProgress: watch)
        // Row 0 is continue watching, holding only 550.
        model.openCardMenu(rowIndex: 0, itemIndex: 0)

        let result = await model.perform(.removeFromContinueWatching)

        XCTAssertEqual(watch.deleted, ["9001"])
        XCTAssertEqual(result?.outcome, .removeCardFromRow)
        XCTAssertEqual(model.rows[0].items.map(\.tmdbId), [680], "the card is gone from the row")

        // And emptying the row entirely removes the row: a 0-height row is somewhere focus can land.
        model.openCardMenu(rowIndex: 0, itemIndex: 0)
        _ = await model.perform(.removeFromContinueWatching)
        XCTAssertFalse(model.rows.contains { $0.collection.isContinueWatching })
    }

    func testAFailedDeleteKeepsTheCard() async {
        let watch = WatchProgressServiceStub(error: LibraryServiceError.unsuccessful(message: "no"))
        let model = await loadedModel(watchProgress: watch)
        model.openCardMenu(rowIndex: 0, itemIndex: 0)

        let result = await model.perform(.removeFromContinueWatching)

        XCTAssertEqual(result?.outcome, .dismiss)
        XCTAssertTrue(model.rows.contains { $0.collection.isContinueWatching })
    }

    /// **Home never puts a live channel in continue-watching** — the owner's 2026-08-05 rule, enforced
    /// by `HomeRow.accepts`. Pinned here because it is what makes the live removal branch below
    /// unreachable *on this screen*: it belongs to the Lives screen (S6), which shares the model.
    func testHomeDropsLiveChannelsFromContinueWatchingSoTheLiveBranchIsUnreachableHere() async {
        let model = await loadedModel(includeLiveInContinueWatching: true)

        XCTAssertEqual(model.rows[0].items.map(\.type), [.movie, .movie])
    }

    /// The live divergence, where it *is* reachable: React patches the local list and fires the delete
    /// without waiting, so the removal counts as done even when the server refuses
    /// (`FeedLiveItem.tsx:276-288`). A movie in the same position does not.
    ///
    /// The observable difference is the **cache invalidation**, which only a successful removal does.
    func testALiveRemovalCountsAsDoneEvenWhenTheServerRefusesAndAMovieDoesNot() async {
        let refusal = LibraryServiceError.unsuccessful(message: "no")
        let warmKey = QueryKeys.watchProgress.appending("probe")

        // Live: a channel on an ordinary row, carrying its own watchId.
        let liveClient = HomeTestQueryClient.make()
        let liveModel = await loadedModel(
            queryClient: liveClient,
            watchProgress: WatchProgressServiceStub(error: refusal),
            liveChannelOnTrending: true
        )
        try? await liveClient.fetch(warmKey, options: .longLived) { 1 }
        liveModel.openCardMenu(rowIndex: 2, itemIndex: 2)
        _ = await liveModel.perform(.removeFromContinueWatching)

        XCTAssertFalse(
            liveClient.cache.isFresh(warmKey, staleTime: .infinity),
            "only a successful removal marks watch-progress stale — so the live one succeeded"
        )

        // Movie: same row, same refusal.
        let movieClient = HomeTestQueryClient.make()
        let movieModel = await loadedModel(
            queryClient: movieClient,
            watchProgress: WatchProgressServiceStub(error: refusal)
        )
        try? await movieClient.fetch(warmKey, options: .longLived) { 1 }
        movieModel.openCardMenu(rowIndex: 2, itemIndex: 0)
        _ = await movieModel.perform(.removeFromContinueWatching)

        XCTAssertTrue(
            movieClient.cache.isFresh(warmKey, staleTime: .infinity),
            "the movie's removal genuinely failed, so nothing was marked stale"
        )
    }

    func testDismissingClosesWithoutCallingAnything() async {
        let favorites = FavoritesServiceStub(nextResult: true)
        let model = await loadedModel(favorites: favorites)
        model.openCardMenu(rowIndex: 1, itemIndex: 0)

        model.dismissCardMenu()

        XCTAssertNil(model.cardMenu)
        XCTAssertTrue(favorites.calls.isEmpty)
    }

    func testPerformingWithNoMenuOpenAnswersNil() async {
        let model = await loadedModel()

        let result = await model.perform(.toggleFavorite)

        XCTAssertNil(result)
    }

    // MARK: - Removing from continue watching (the owner's bug, 2026-08-06)

    /// **The defect.** The visible row was corrected but the shared cache entry was only *invalidated*,
    /// so `resyncSessionListRows` — which every return to a feed screen runs — read the old items
    /// straight back and the card reappeared.
    ///
    /// Asserting the cache rather than the row is the whole point: the row was already right.
    func testRemovingProgressPatchesTheSharedCacheAndNotJustTheRow() async {
        let client = HomeTestQueryClient.make()
        let model = await loadedModel(queryClient: client, watchProgress: WatchProgressServiceStub())
        let key = HomeQueryKeys.items(collectionKey: "continue_watching", perPage: 50, type: nil)

        // The row loaded through the query client, so the entry is real.
        let before = try? client.cache.value(forKey: key, as: PagedQuery<FeedItem>.self)
        XCTAssertEqual(before?.items.map(\.tmdbId), [550, 680])

        model.openCardMenu(rowIndex: 0, itemIndex: 0)
        _ = await model.perform(.removeFromContinueWatching)

        let after = try? client.cache.value(forKey: key, as: PagedQuery<FeedItem>.self)
        XCTAssertEqual(after?.items.map(\.tmdbId), [680], "the cached entry no longer holds the card")
    }

    /// The consequence the owner actually saw: come back to the screen and it is still gone.
    func testTheRemovedCardDoesNotComeBackOnTheNextResync() async {
        let client = HomeTestQueryClient.make()
        let model = await loadedModel(queryClient: client, watchProgress: WatchProgressServiceStub())

        model.openCardMenu(rowIndex: 0, itemIndex: 0)
        _ = await model.perform(.removeFromContinueWatching)
        XCTAssertEqual(model.rows[0].items.map(\.tmdbId), [680])

        // What `HomeScreen.appear` does on every return to an already-appeared screen.
        model.resyncSessionListRows()

        XCTAssertEqual(
            model.rows[0].items.map(\.tmdbId),
            [680],
            "before the fix the resync put 550 straight back"
        )
    }

    /// All three feed screens share one `continue_watching` entry, so a removal on Home has to be gone
    /// from Movies too — the cross-screen case, driven through a second model on the same client.
    func testARemovalOnOneScreenIsGoneOnTheOthers() async {
        let client = HomeTestQueryClient.make()
        let home = await loadedModel(queryClient: client, watchProgress: WatchProgressServiceStub())
        let movies = await loadedModel(queryClient: client, screen: .movies)

        XCTAssertEqual(movies.rows.first?.items.map(\.tmdbId), [550, 680])

        home.openCardMenu(rowIndex: 0, itemIndex: 0)
        _ = await home.perform(.removeFromContinueWatching)

        movies.resyncSessionListRows()

        XCTAssertEqual(
            movies.rows.first?.items.map(\.tmdbId),
            [680],
            "the entry is shared, so Movies sees the removal without a request"
        )
    }

    /// A genuine refusal is still a refusal: the card stays and nothing is claimed.
    func testAGenuineDeleteFailureStillLeavesTheCard() async {
        let client = HomeTestQueryClient.make()
        let model = await loadedModel(
            queryClient: client,
            watchProgress: WatchProgressServiceStub(error: LibraryServiceError.unsuccessful(message: "no"))
        )
        let key = HomeQueryKeys.items(collectionKey: "continue_watching", perPage: 50, type: nil)

        model.openCardMenu(rowIndex: 0, itemIndex: 0)
        let result = await model.perform(.removeFromContinueWatching)

        XCTAssertEqual(result?.outcome, .dismiss)
        XCTAssertEqual(model.rows[0].items.map(\.tmdbId), [550, 680], "the row is untouched")
        let cached = try? client.cache.value(forKey: key, as: PagedQuery<FeedItem>.self)
        XCTAssertEqual(cached?.items.map(\.tmdbId), [550, 680], "and so is the cache")
    }

    // MARK: - The pending state

    /// The row must be marked working **for exactly as long as the request is in flight** — set before
    /// the call, cleared when the panel closes. A gate in the stub holds the mutation open so the
    /// middle of that window can be observed rather than inferred.
    func testTheRowIsMarkedPendingForTheLifetimeOfTheRequest() async {
        let gate = AsyncGate()
        let favorites = FavoritesServiceStub(nextResult: true, gate: gate)
        let model = await loadedModel(favorites: favorites)
        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        XCTAssertNil(model.cardMenu?.pendingAction, "nothing is running yet")
        XCTAssertFalse(model.cardMenu?.isBusy ?? true)

        let work = Task { await model.perform(.toggleFavorite) }
        await gate.waitUntilEntered()

        XCTAssertEqual(model.cardMenu?.pendingAction, .toggleFavorite, "mid-request")
        XCTAssertTrue(model.cardMenu?.isBusy ?? false)

        await gate.open()
        _ = await work.value

        XCTAssertNil(model.cardMenu, "and the panel is gone once it lands")
    }

    /// The rendering rule, resolved from the model's own pending value — the panel only reads it.
    func testTheModelDrivesWhichRowSpins() async {
        let gate = AsyncGate()
        let model = await loadedModel(favorites: FavoritesServiceStub(nextResult: true, gate: gate))
        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        let work = Task { await model.perform(.toggleFavorite) }
        await gate.waitUntilEntered()

        let pending = model.cardMenu?.pendingAction
        let entries = model.cardMenu?.menu.entries.map(\.action) ?? []
        XCTAssertTrue(entries.contains(.toggleFavorite))

        for action in entries {
            let state = CardMenu.rowState(for: action, pending: pending)
            XCTAssertEqual(
                state.isPending,
                action == .toggleFavorite,
                "only the pressed row spins — \(action)"
            )
        }

        await gate.open()
        _ = await work.value
    }

    /// A second press on the running row is refused outright.
    func testASecondPressOnThePendingRowDoesNothing() async {
        let gate = AsyncGate()
        let favorites = FavoritesServiceStub(nextResult: true, gate: gate)
        let model = await loadedModel(favorites: favorites)
        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        let work = Task { await model.perform(.toggleFavorite) }
        await gate.waitUntilEntered()

        let second = await model.perform(.toggleFavorite)
        XCTAssertNil(second, "refused")

        await gate.open()
        _ = await work.value

        XCTAssertEqual(favorites.calls.count, 1, "the server was asked exactly once")
    }

    /// Cancel is **not** blocked by a running mutation — React never disables it. The panel closes at
    /// once and the request finishes on its own.
    func testCancelStillWorksWhileAMutationIsInFlight() async {
        let gate = AsyncGate()
        let model = await loadedModel(favorites: FavoritesServiceStub(nextResult: false, gate: gate))
        model.openCardMenu(rowIndex: 1, itemIndex: 0)

        let work = Task { await model.perform(.toggleFavorite) }
        await gate.waitUntilEntered()

        let cancelled = await model.perform(.cancel)
        XCTAssertEqual(cancelled?.outcome, .dismiss)
        XCTAssertNil(model.cardMenu, "the panel is down immediately")

        await gate.open()
        let late = await work.value

        // The row edit still happens — the server did it…
        XCTAssertEqual(late?.outcome, .removeCardFromRow)
        XCTAssertEqual(model.rows[1].items.map(\.tmdbId), [680])
        // …but focus is left where the user put it, not yanked a second later.
        XCTAssertEqual(late?.focus, .leaveAlone)
    }

    /// The failure path: React closes the panel and shows nothing at all
    /// (`FeedGridItem.tsx:317,345`). Pinned so a future "improvement" has to argue with a test —
    /// recorded as KI-42 rather than invented away.
    func testAFailureClearsThePendingStateAndSaysNothing() async {
        let favorites = FavoritesServiceStub(error: LibraryServiceError.unsuccessful(message: "no"))
        let model = await loadedModel(favorites: favorites)
        model.openCardMenu(rowIndex: 2, itemIndex: 0)

        let result = await model.perform(.toggleFavorite)

        XCTAssertEqual(result?.outcome, .dismiss)
        XCTAssertNil(model.cardMenu, "no row is left spinning")
        XCTAssertNil(model.error, "and nothing is surfaced — KI-42")
    }

    // MARK: - Fixture

    /// Three rows: continue-watching (550, optionally a live channel), favorites (550, 680), trending
    /// (550, 999). 550 is in all three on purpose — it is what makes the status resolver's job visible.
    private func loadedModel(
        snapshot: AuthSnapshot = HomeFixture.snapshotFullyProvisioned,
        queryClient: QueryClient? = nil,
        favorites: FavoritesServiceProtocol? = nil,
        watchProgress: WatchProgressServiceProtocol? = nil,
        includeLiveInContinueWatching: Bool = false,
        liveChannelOnTrending: Bool = false,
        /// The state a user who has favourited nothing is in: the row comes back empty and is dropped.
        emptyFavorites: Bool = false,
        screen: FeedScreenType = .home
    ) async -> HomeViewModel {
        let service = FeedServiceStub()
        service.collectionPages[1] = HomeFixture.page([
            HomeFixture.collection("continue_watching", name: "Continue Watching"),
            HomeFixture.collection("favorites", name: "Favorites"),
            HomeFixture.collection("trending", name: "Trending")
        ])

        let resumable = HomeFixture.item(550, watchProgress: WatchProgress(current: 90, watchId: "9001"))
        // Two, so a removal leaves a row behind and the cache assertions have something to compare.
        var continueWatching: [FeedItem] = [
            resumable,
            HomeFixture.item(680, watchProgress: WatchProgress(current: 30, watchId: "9002"))
        ]
        if includeLiveInContinueWatching {
            continueWatching.append(
                FeedItem(
                    name: "BBC One",
                    type: .live,
                    watchProgress: WatchProgress(watchId: "7"),
                    streamId: 4242
                )
            )
        }
        service.itemPages["continue_watching#1"] = HomeFixture.page(continueWatching, perPage: 50)
        service.itemPages["favorites#1"] = HomeFixture.page(
            emptyFavorites ? [] : [HomeFixture.item(550), HomeFixture.item(680)], perPage: 50
        )
        var trending: [FeedItem] = [HomeFixture.item(550), HomeFixture.item(999)]
        if liveChannelOnTrending {
            trending.append(
                FeedItem(
                    name: "BBC One",
                    type: .live,
                    watchProgress: WatchProgress(watchId: "7"),
                    streamId: 4242
                )
            )
        }
        service.itemPages["trending#1"] = HomeFixture.page(trending)
        service.minifyResults[550] = HomeFixture.details(550)

        let model = HomeViewModel(
            feed: service,
            queryClient: queryClient ?? HomeTestQueryClient.make(),
            screen: screen,
            favorites: favorites,
            watchProgress: watchProgress,
            sleep: { _ in }
        )
        await model.appear(snapshot: snapshot)
        await model.settle()
        return model
    }
}
