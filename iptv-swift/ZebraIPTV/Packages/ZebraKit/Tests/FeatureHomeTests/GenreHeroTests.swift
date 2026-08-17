import XCTest
import ZebraCore
import ZebraHero
@testable import FeatureHome

/// A focused genre tile drives the hero, like every other card.
///
/// It was excluded, and the exclusion had a plausible-looking reason: the gate was `drivesHero`, which
/// really asks *"does this kind have a `/minify` endpoint"*. True of what the content hero needs, and
/// the wrong question for a genre — which needs no request at all. React writes the hero from
/// `FeedGenreItem.handleFocus` (`:93-96`) behind the same debounce as every other card.
///
/// **These run on the Movies screen, because Home has no genre row.** That is the owner's decision of
/// 2026-08-05, enforced in `applyCollections` via `FeedScreenType.showsGenreRows` — so a Home fixture
/// with a genre collection silently loses the row, which is what the first version of this file did.
@MainActor
final class GenreHeroTests: XCTestCase {

    private func loadedModel(_ feed: FeedServiceStub) async -> HomeViewModel {
        feed.collectionPages[1] = HomeFixture.page(
            [
                HomeFixture.collection("genres", name: "Genres"),
                HomeFixture.collection("trending", name: "Trending")
            ],
            perPage: 5
        )
        feed.itemPages["genres#1"] = HomeFixture.page([
            FeedItem(tmdbId: 28, name: "Action", poster: "https://cdn.example.com/g28.jpg", type: .genre, description: "Things explode.")
        ])
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(550)])
        feed.minifyResults[550] = MinifyContentDetails(tmdbId: 550, type: "movie", title: "Fight Club")

        let model = HomeViewModel(
            feed: feed,
            queryClient: HomeTestQueryClient.make(),
            screen: .movies,
            heroDebounce: 0,
            sleep: { _ in }
        )
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        return model
    }

    private func genre(in model: HomeViewModel) -> FeedItem {
        model.rows[0].items[0]
    }

    // MARK: - It drives the hero at all

    func testFocusingAGenreTileMakesItTheHero() async {
        let model = await loadedModel(FeedServiceStub())
        let tile = genre(in: model)

        model.focusChanged(rowIndex: 0, itemIndex: 0, item: tile)
        await model.settle()

        XCTAssertEqual(model.heroMode.genreItem?.tmdbId, 28)
    }

    /// **No request.** Everything the genre hero draws is already on the card, so a `/minify` call would
    /// be asking for a payload this kind does not have.
    func testItAsksTheServerForNothing() async {
        let feed = FeedServiceStub()
        let model = await loadedModel(feed)

        model.focusChanged(rowIndex: 0, itemIndex: 0, item: genre(in: model))
        await model.settle()

        XCTAssertTrue(feed.minifyCalls.isEmpty)
    }

    // MARK: - Crossing the boundary

    /// Moving from a genre tile onto a film has to take the hero back — the swap goes both ways, and
    /// `display` used to refuse anything that was not already `.content`.
    func testMovingFromAGenreToAFilmReturnsTheContentHero() async {
        let model = await loadedModel(FeedServiceStub())
        model.focusChanged(rowIndex: 0, itemIndex: 0, item: genre(in: model))
        await model.settle()
        XCTAssertNotNil(model.heroMode.genreItem)

        model.focusChanged(rowIndex: 1, itemIndex: 0, item: model.rows[1].items[0])
        await model.settle()

        XCTAssertEqual(model.heroMode.subject?.item.tmdbId, 550)
        XCTAssertNil(model.heroMode.genreItem)
    }

    func testMovingFromAFilmOntoAGenreSwapsTheOtherWay() async {
        let model = await loadedModel(FeedServiceStub())
        model.focusChanged(rowIndex: 1, itemIndex: 0, item: model.rows[1].items[0])
        await model.settle()
        XCTAssertNotNil(model.heroMode.subject)

        model.focusChanged(rowIndex: 0, itemIndex: 0, item: genre(in: model))
        await model.settle()

        XCTAssertEqual(model.heroMode.genreItem?.tmdbId, 28)
        XCTAssertNil(model.heroMode.subject)
    }

    /// Re-focusing the tile already on screen is not a change — the same guard the content hero has, and
    /// what stops a hero re-animating when focus returns to where it was.
    func testRefocusingTheSameTileIsNotAChange() async {
        let model = await loadedModel(FeedServiceStub())
        let tile = genre(in: model)

        model.focusChanged(rowIndex: 0, itemIndex: 0, item: tile)
        await model.settle()
        let first = model.heroMode

        model.focusChanged(rowIndex: 0, itemIndex: 0, item: tile)
        await model.settle()

        XCTAssertEqual(model.heroMode, first)
    }

    // MARK: - What the hero draws

    /// The backdrop comes from the tile itself, in the same order a film's cover does
    /// (`genreData.backdrop || genreData.poster`). Absolute, because `FeedImageURL` refuses a relative
    /// path on purpose — the server sends absolute URLs and inventing a base would invent a contract.
    func testTheBackdropComesFromTheTile() async {
        let model = await loadedModel(FeedServiceStub())
        model.focusChanged(rowIndex: 0, itemIndex: 0, item: genre(in: model))
        await model.settle()

        guard case let .cover(url) = resolveHeroBackdropSource(model.heroMode) else {
            return XCTFail("a focused genre must have a cover, not a shimmer")
        }
        XCTAssertEqual(url?.absoluteString.contains("g28.jpg"), true)
    }

    /// A genre with no description still has a hero — the description is optional in React too.
    func testADescriptionlessGenreStillShows() {
        let column = GenreHeroColumn(
            item: FeedItem(tmdbId: 12, name: "Adventure", type: .genre)
        )

        XCTAssertNotNil(column)
    }
}
