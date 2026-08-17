import XCTest
import ZebraCore
@testable import FeatureHome

/// The genre filter, end to end below the view: the value that goes on the wire, the rows it applies to,
/// and the cache keys that keep a filtered feed from answering an unfiltered screen's question.
///
/// React refs: `Home.screen.tsx:59` (collections), `HomeFeedRow.tsx:66-74` (items),
/// `useGetFeedCollectionItemsQuery.ts:103-116` (key + params), `FeedGenreItem.tsx:111-117` (the press).
@MainActor
final class HomeGenreFilterTests: XCTestCase {

    // MARK: - The cache key

    /// Without this the filter is a lie: the two requests return different lists, and one key would hand
    /// whichever landed first to both screens.
    func testAFilteredRowAndAnUnfilteredRowAreTwoCacheEntries() {
        let unfiltered = HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: "movie")
        let filtered = HomeQueryKeys.items(
            collectionKey: "trending",
            perPage: 10,
            type: "movie",
            genreId: "35"
        )

        XCTAssertNotEqual(unfiltered, filtered)
    }

    /// Two genres are two entries too — Comedy's rows must not answer Horror's.
    func testTwoGenresAreTwoCacheEntries() {
        XCTAssertNotEqual(
            HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: "movie", genreId: "35"),
            HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: "movie", genreId: "27")
        )
    }

    /// The genre component is **appended only when present**, so every entry written before this change
    /// keeps its key — React's own reasoning (`useGetFeedCollectionItemsQuery.ts:103-105`), and worth more
    /// here because our cache is persisted to disk between launches.
    func testAnUnfilteredKeyIsUnchangedByTheFilterParameter() {
        XCTAssertEqual(
            HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: "movie"),
            HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: "movie", genreId: nil)
        )
        XCTAssertEqual(
            HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: "movie").components.count,
            HomeQueryKeys.items(collectionKey: "trending", perPage: 10, type: nil).components.count,
            "the absent-type placeholder is the only padding; genre adds none"
        )
    }

    /// The screen's own list of rows is already keyed by genre (`collections(type:genreId:)`), so Movies
    /// and Movies-filtered-to-Comedy do not share a row list either.
    func testTheCollectionsKeyVariesByGenre() {
        XCTAssertNotEqual(
            HomeQueryKeys.collections(type: "movie", genreId: nil),
            HomeQueryKeys.collections(type: "movie", genreId: "35")
        )
    }

    // MARK: - The requests

    /// Both endpoints carry it: `GET /v2/feed/home?genre_id=…` **and** every
    /// `GET /v2/feed/home/{key}?genre_id=…` beneath it. Filtering only the row list would leave each row
    /// full of unfiltered titles.
    func testEveryRequestOnAFilteredScreenCarriesTheGenre() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("trending"), HomeFixture.collection("new_releases")],
            perPage: 5
        )
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])
        feed.itemPages["new_releases#1"] = HomeFixture.page([HomeFixture.item(2)])

        let model = makeModel(feed: feed, screen: .movies, genreId: "35")
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(feed.collectionsCalls, [.init(page: 1, type: "movie", genreId: "35")])
        XCTAssertEqual(feed.itemsCalls.map(\.genreId), ["35", "35"])
    }

    /// Including the single-page rows. React passes `genreId` unconditionally while discarding `type` for
    /// those two (`HomeFeedRow.tsx:72-73`), so a filtered screen's continue-watching row is its own
    /// request and its own cache entry — *not* the one the three unfiltered screens share.
    func testTheSessionListRowsAreFilteredToo() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("continue_watching"), HomeFixture.collection("favorites")],
            perPage: 5
        )
        feed.itemPages["continue_watching#1"] = HomeFixture.page([HomeFixture.item(1)])
        feed.itemPages["favorites#1"] = HomeFixture.page([HomeFixture.item(2)])

        let model = makeModel(feed: feed, screen: .movies, genreId: "35")
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(
            feed.itemsCalls,
            [
                .init(key: "continue_watching", page: 1, perPage: 50, type: nil, genreId: "35"),
                .init(key: "favorites", page: 1, perPage: 50, type: nil, genreId: "35")
            ],
            "no type — the lists are cross-type — but the genre still applies"
        )
    }

    /// The point of the keys, demonstrated against one shared `QueryClient`: the filtered screen does not
    /// silently render the parent screen's already-cached rows, and the parent does not later render the
    /// filtered ones.
    func testAFilteredScreenAndItsParentDoNotShareRowsThroughTheCache() async {
        let client = HomeTestQueryClient.make()

        let unfilteredFeed = FeedServiceStub()
        unfilteredFeed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("trending")],
            perPage: 5
        )
        unfilteredFeed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(1)])

        let unfiltered = makeModel(feed: unfilteredFeed, client: client, screen: .movies)
        await unfiltered.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        let filteredFeed = FeedServiceStub()
        filteredFeed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("trending")],
            perPage: 5
        )
        filteredFeed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(2)])

        let filtered = makeModel(feed: filteredFeed, client: client, screen: .movies, genreId: "35")
        await filtered.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertEqual(
            filteredFeed.itemsCalls.count,
            1,
            "a cache hit on the unfiltered entry would have skipped the request entirely"
        )
        XCTAssertEqual(filtered.rows.first?.items.map(\.tmdbId), [2])
        XCTAssertEqual(unfiltered.rows.first?.items.map(\.tmdbId), [1])
    }

    /// The session-list re-read on a return to the screen has to look under the same key it wrote, or a
    /// filtered screen would quietly adopt the unfiltered continue-watching list.
    func testTheSessionListResyncReadsTheFilteredEntry() async {
        let client = HomeTestQueryClient.make()

        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("continue_watching")],
            perPage: 5
        )
        feed.itemPages["continue_watching#1"] = HomeFixture.page([HomeFixture.item(1)])

        let model = makeModel(feed: feed, client: client, screen: .movies, genreId: "35")
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        XCTAssertEqual(model.rows.first?.items.map(\.tmdbId), [1])

        // Something patches the *unfiltered* entry — a favourite toggled on the parent screen.
        var other = PagedQuery<FeedItem>()
        other.append(HomeFixture.page([HomeFixture.item(99)]))
        try? client.cache.setValue(
            other,
            forKey: HomeQueryKeys.items(collectionKey: "continue_watching", perPage: 50, type: nil),
            updatedAt: Date()
        )

        model.resyncSessionListRows()

        XCTAssertEqual(
            model.rows.first?.items.map(\.tmdbId),
            [1],
            "the filtered screen keeps its own list"
        )
    }

    // MARK: - The screen list itself

    /// The name travels with the id all the way to the model, because the hero needs it: it is what
    /// `HeroPresentation.genreLine` matches against the focused title's genres to place the badge.
    func testTheModelCarriesTheGenresNameForTheHero() {
        let model = makeModel(feed: FeedServiceStub(), screen: .movies, genreId: "35", genreName: "Comedy")

        XCTAssertEqual(model.activeGenre, GenreFilter(id: "35", name: "Comedy"))
    }

    /// An unfiltered screen has none, which is what makes its hero — and Details' — render as before.
    func testAnUnfilteredScreenHasNoActiveGenre() {
        XCTAssertNil(makeModel(feed: FeedServiceStub(), screen: .movies).activeGenre)
    }

    /// Genre rows are not suppressed on a filtered screen: React's `typesToShow` still contains `genre`
    /// there (`Home.screen.tsx:318-323` reads `params.type`, never `params.genreId`), so a second genre is
    /// pressable from inside the first. Pinned because it is the thing most likely to be "tidied up".
    func testAFilteredMoviesScreenStillShowsGenreCards() {
        XCTAssertTrue(FeedScreenType.movies.showsGenreRows)
        XCTAssertEqual(FeedScreenType.movies.acceptedItemKinds, [.movie, .genre])
    }

    // MARK: - Helper

    private func makeModel(
        feed: FeedServiceStub,
        client: QueryClient? = nil,
        screen: FeedScreenType = .home,
        genreId: String? = nil,
        genreName: String? = nil
    ) -> HomeViewModel {
        HomeViewModel(
            feed: feed,
            queryClient: client ?? HomeTestQueryClient.make(),
            screen: screen,
            genre: genreId.map { GenreFilter(id: $0, name: genreName) },
            heroDebounce: 0,
            sleep: { _ in }
        )
    }
}
