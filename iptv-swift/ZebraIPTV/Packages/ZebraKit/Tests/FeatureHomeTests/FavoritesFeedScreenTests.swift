import XCTest
import ZebraCore
@testable import FeatureHome

/// The Favorites screen as a *feed screen*: what it reads, what it never asks for, and what unfavouriting
/// from inside it leaves behind.
///
/// Every test here starts by letting a **Home** view model fetch, because that is the owner's premise
/// — *"we've cached all the favourites from Home, and it never happens that the user opens the favorites
/// page before the home page"* — and because it is the only honest way to prove the two screens share one
/// entry: if they did not, the Favorites model would find nothing.
@MainActor
final class FavoritesFeedScreenTests: XCTestCase {

    // MARK: - Fixtures

    private func channel(_ streamId: Int) -> FeedItem {
        FeedItem(name: "Channel \(streamId)", type: .live, streamId: streamId)
    }

    /// The favourites list the device's own `query-cache.json` holds: movies, a series, and a channel.
    private var favouriteItems: [FeedItem] {
        [
            HomeFixture.item(1, kind: .movie),
            HomeFixture.item(2, kind: .series),
            HomeFixture.item(3, kind: .movie),
            channel(500),
        ]
    }

    /// A feed with one favourites row and one ordinary row, fetched by Home into `client`'s cache.
    @discardableResult
    private func warmFromHome(
        _ client: QueryClient,
        favourites: [FeedItem]? = nil,
        favoritesService: FavoritesServiceProtocol? = nil
    ) async -> (model: HomeViewModel, feed: FeedServiceStub) {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page([
            HomeFixture.collection("favorites", name: "My Favorites"),
            HomeFixture.collection("trending", name: "Trending"),
        ])
        feed.itemPages["favorites#1"] = HomeFixture.page(favourites ?? favouriteItems, perPage: 50)
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(90)])

        let model = makeModel(feed: feed, client: client, screen: .home, favorites: favoritesService)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        await model.settle()
        return (model, feed)
    }

    private func makeModel(
        feed: FeedServiceStub,
        client: QueryClient,
        screen: FeedScreenType,
        favorites: FavoritesServiceProtocol? = nil
    ) -> HomeViewModel {
        HomeViewModel(
            feed: feed,
            queryClient: client,
            screen: screen,
            favorites: favorites,
            heroDebounce: 0,
            sleep: { _ in }
        )
    }

    /// A Favorites view model over the same graph, with its own (unused) feed stub so the test can prove
    /// it is unused.
    private func makeFavoritesModel(
        client: QueryClient,
        favorites: FavoritesServiceProtocol? = nil
    ) -> (model: HomeViewModel, feed: FeedServiceStub) {
        let feed = FeedServiceStub()
        return (makeModel(feed: feed, client: client, screen: .favorites, favorites: favorites), feed)
    }

    // MARK: - It reads the cache, and only the cache

    /// The heart of the slice. Opening Favorites issues **no** collections call and **no** items call —
    /// the rows come out of the entry Home already filled.
    func testFavoritesBuildsItsRowsFromTheCacheWithoutAnyRequest() async {
        let client = HomeTestQueryClient.make()
        await warmFromHome(client)

        let (model, feed) = makeFavoritesModel(client: client)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        await model.settle()

        XCTAssertTrue(feed.collectionsCalls.isEmpty, "the Favorites screen must not fetch collections")
        XCTAssertTrue(feed.itemsCalls.isEmpty, "the Favorites screen must not fetch row items")
        XCTAssertEqual(model.rows.map(\.title), ["Favorite Movies", "Favorite Series", "Favorite Live TV"])
        XCTAssertEqual(model.rows[0].items.map(\.tmdbId), [1, 3])
        XCTAssertFalse(model.isLoadingCollections)
        XCTAssertNil(model.error)
    }

    /// The same entry, read two ways: Home hides the channel, Favorites shows it. This is the pair the
    /// owner's two instructions produce, and it only works because the filter is per screen
    /// (`FeedScreenType.allowsLiveInSessionLists`) rather than per list.
    func testTheChannelIsHiddenOnHomeAndShownOnFavorites() async {
        let client = HomeTestQueryClient.make()
        let (home, _) = await warmFromHome(client)

        let homeFavouritesRow = home.rows.first { $0.collection.isFavorites }
        XCTAssertEqual(homeFavouritesRow?.items.map(\.tmdbId), [1, 2, 3])
        XCTAssertFalse(homeFavouritesRow?.items.contains { $0.type == .live } ?? true)

        let (favorites, _) = makeFavoritesModel(client: client)
        await favorites.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        XCTAssertEqual(favorites.rows.last?.items.map(\.streamId), [500])
    }

    /// Nothing cached — the case the owner says cannot happen, kept honest anyway. No rows, no error, no
    /// request: the wrapper turns this into the empty state rather than a spinner that never resolves.
    func testAnEmptyCacheProducesNoRowsAndNoError() async {
        let client = HomeTestQueryClient.make()
        let (model, feed) = makeFavoritesModel(client: client)

        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isLoadingCollections)
        XCTAssertTrue(feed.collectionsCalls.isEmpty)
    }

    /// A stale entry is still read. `QueryCache.invalidate` keeps the data and only marks it for a refetch
    /// — and this screen makes none, so the last thing Home saw is the right answer.
    func testAnInvalidatedEntryIsStillTheAnswer() async {
        let client = HomeTestQueryClient.make()
        await warmFromHome(client)
        client.invalidate(prefix: QueryKeys.feedCollectionItems)

        let (model, feed) = makeFavoritesModel(client: client)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(model.rows.count, 3)
        XCTAssertTrue(feed.itemsCalls.isEmpty)
    }

    // MARK: - Unfavouriting from the screen itself

    /// The row a card is in on this screen **is** the favourites list, so removing it has to leave both
    /// the row and the cache right — not one of the two, which is the defect the S2/S3 rounds kept hitting.
    func testUnfavouritingRemovesTheCardFromTheRowAndFromTheCache() async {
        let client = HomeTestQueryClient.make()
        await warmFromHome(client)

        let service = FavoritesServiceStub(nextResult: false)
        let (model, _) = makeFavoritesModel(client: client, favorites: service)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        // The first card of *Favorite Movies*.
        model.openCardMenu(rowIndex: 0, itemIndex: 0)
        XCTAssertEqual(model.cardMenu?.role, .favorites, "the row's own existence proves the card is saved")

        let result = await model.perform(.toggleFavorite)

        XCTAssertEqual(result?.outcome, .removeCardFromRow)
        XCTAssertEqual(service.calls.map(\.tmdbId), [1])
        XCTAssertEqual(model.rows[0].items.map(\.tmdbId), [3], "the card is gone from the visible row")

        // And from the one cached entry the three feed screens read.
        let cached = cachedFavourites(client)
        XCTAssertFalse(cached.contains { $0.tmdbId == 1 && $0.type == .movie })
        XCTAssertEqual(cached.count, 3)
    }

    /// The last movie: the whole *Favorite Movies* row goes with it, and the two rows below move up one.
    /// The focus tag the menu was about to restore is re-numbered to match.
    func testUnfavouritingTheLastCardOfARowRemovesTheRow() async {
        let client = HomeTestQueryClient.make()
        await warmFromHome(client, favourites: [
            HomeFixture.item(1, kind: .movie),
            HomeFixture.item(2, kind: .series),
            channel(500),
        ])

        let (model, _) = makeFavoritesModel(client: client, favorites: FavoritesServiceStub(nextResult: false))
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        XCTAssertEqual(model.rows.count, 3)

        model.openCardMenu(rowIndex: 0, itemIndex: 0)
        let result = await model.perform(.toggleFavorite)

        XCTAssertEqual(model.rows.map(\.id), ["favorites-series", "favorites-live"])
        XCTAssertEqual(result?.outcome, .removeCardFromRow)
        // Row 0 emptied, so focus goes to what is now row 0 — the series row's first card.
        XCTAssertEqual(result?.focus, .move(.card(rowIndex: 0, itemIndex: 0)))
    }

    /// The last favourite of all. The screen has nothing left to show, and `FavoritesScreenState` turns
    /// that into React's *"No favorites yet"* rather than an empty feed with a hero over it.
    func testUnfavouritingTheLastFavouriteEmptiesTheScreen() async {
        let client = HomeTestQueryClient.make()
        await warmFromHome(client, favourites: [HomeFixture.item(1, kind: .movie)])

        let (model, _) = makeFavoritesModel(client: client, favorites: FavoritesServiceStub(nextResult: false))
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        model.openCardMenu(rowIndex: 0, itemIndex: 0)
        let result = await model.perform(.toggleFavorite)

        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertEqual(result?.focus, .fallBackToEntryRule)
        XCTAssertEqual(
            FavoritesScreenState.resolve(
                snapshot: HomeFixture.snapshotFullyProvisioned,
                rowCount: model.rows.count
            ),
            .empty
        )
    }

    /// A channel unfavourited from *Favorite Live TV* must leave from **that** row.
    ///
    /// This is the case a splice would get wrong: `FavoritesRowPatch` finds "the favorites row" by taking
    /// the first one whose collection says `isFavorites`, and on this screen that is *Favorite Movies*.
    /// Rebuilding from the patched cache is what puts each card in its own bucket.
    func testUnfavouritingAChannelTouchesOnlyTheLiveRow() async {
        let client = HomeTestQueryClient.make()
        await warmFromHome(client)

        let (model, _) = makeFavoritesModel(client: client, favorites: FavoritesServiceStub(nextResult: false))
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        model.openCardMenu(rowIndex: 2, itemIndex: 0)
        _ = await model.perform(.toggleFavorite)

        XCTAssertEqual(model.rows.map(\.id), ["favorites-movies", "favorites-series"])
        XCTAssertEqual(model.rows[0].items.map(\.tmdbId), [1, 3], "the movie row is untouched")
        XCTAssertFalse(cachedFavourites(client).contains { $0.streamId == 500 })
    }

    // MARK: - Agreeing with the other three screens

    /// A favourite added on **Home** is on Favorites the moment the user switches to it — no request, just
    /// the shared entry re-read. This is `HomeScreen`'s `resyncSessionListRows()` on return, which on this
    /// screen rebuilds everything.
    func testAFavouriteAddedOnHomeAppearsHereOnTheNextVisit() async {
        let client = HomeTestQueryClient.make()
        let (home, _) = await warmFromHome(
            client,
            favoritesService: FavoritesServiceStub(nextResult: true)
        )

        let (favorites, feed) = makeFavoritesModel(client: client)
        await favorites.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        XCTAssertEqual(favorites.rows[0].items.map(\.tmdbId), [1, 3])

        // Home favourites a title from its Trending row — row 1, the row that is not favourites.
        home.openCardMenu(rowIndex: 1, itemIndex: 0)
        _ = await home.perform(.toggleFavorite)

        favorites.resyncSessionListRows()

        XCTAssertEqual(favorites.rows[0].items.map(\.tmdbId), [90, 1, 3], "newest favourite first")
        XCTAssertTrue(feed.itemsCalls.isEmpty, "still no request")
    }

    /// And the other direction: unfavouriting here is visible on Home when the user goes back, because
    /// both screens re-read the entry this screen's toggle patched.
    func testAnUnfavouriteHereIsVisibleOnHomeOnTheNextVisit() async {
        let client = HomeTestQueryClient.make()
        let (home, homeFeed) = await warmFromHome(client)

        let (favorites, _) = makeFavoritesModel(client: client, favorites: FavoritesServiceStub(nextResult: false))
        await favorites.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        favorites.openCardMenu(rowIndex: 0, itemIndex: 0)
        _ = await favorites.perform(.toggleFavorite)

        let callsBefore = homeFeed.itemsCalls.count
        home.resyncSessionListRows()

        let row = home.rows.first { $0.collection.isFavorites }
        XCTAssertEqual(row?.items.map(\.tmdbId), [2, 3])
        XCTAssertEqual(homeFeed.itemsCalls.count, callsBefore, "a re-read, not a refetch")
    }

    // MARK: - Surviving the tab switch

    /// `SidebarNavigationView` wraps its content in `.id(selectionCounter)`, so returning to Favorites
    /// destroys the view and every `@State` it held — including the session the screen decides its state
    /// from. `HomeEnvironment` caches it so the return does not begin in `.loading` and paint a black
    /// rectangle over rows it already has.
    func testTheEnvironmentRemembersTheLastAuthSnapshot() {
        let environment = HomeEnvironment(
            screen: .favorites,
            graph: FeedGraph(persister: InMemoryQueryPersister())
        )

        XCTAssertNil(environment.lastAuthSnapshot, "nothing has asked yet")

        let answered = environment.authSnapshot()
        XCTAssertEqual(environment.lastAuthSnapshot, answered)
    }

    // MARK: - Helpers

    private func cachedFavourites(_ client: QueryClient) -> [FeedItem] {
        client.cache.keys(matching: QueryKeys.feedCollectionItems)
            .filter(FeedRowPatch.isFavoritesRow)
            .compactMap { try? client.cache.value(forKey: $0, as: PagedQuery<FeedItem>.self) }
            .flatMap(\.items)
    }
}
