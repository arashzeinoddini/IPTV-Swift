import XCTest
import ZebraCore
import ZebraHero
@testable import FeatureHome

/// The hero pipeline the Person screen borrows from Home.
///
/// React reuses the *same* `ActiveHero` on both screens, driven by the same store
/// (`PersonHero.tsx:20-30`), so arrowing across a person's credits has to look exactly like arrowing
/// across Home: same debounce, same `/minify`, same refusal to blank a hero that already has content.
/// `HeroSubjectLoader` is that behaviour extracted; this pins it.
///
/// Lives here rather than in a `FeaturePersonTests` target because the type is `ZebraHero`'s and this
/// target already owns the hero's other tests.
@MainActor
final class HeroSubjectLoaderTests: XCTestCase {

    private var feed: FeedServiceStub!
    private var client: QueryClient!

    override func setUp() async throws {
        feed = FeedServiceStub()
        client = HomeTestQueryClient.make()
        feed.minifyResults[550] = MinifyContentDetails(tmdbId: 550, type: "movie", title: "Fight Club")
    }

    private func makeLoader() -> HeroSubjectLoader {
        HeroSubjectLoader(feed: feed, queryClient: client, debounce: 0, sleep: { _ in })
    }

    private let film = HomeFixture.item(550)

    // MARK: - The happy path

    func testFocusingACreditFetchesItsDetails() async {
        let loader = makeLoader()

        loader.focus(film)
        await loader.settle()

        XCTAssertEqual(loader.subject?.item.tmdbId, 550)
        XCTAssertEqual(loader.subject?.details?.title, "Fight Club")
        XCTAssertEqual(feed.minifyCalls, [550])
    }

    /// Nothing focused is the caller's own resting state — on Person that is the person hero, which is
    /// why this is `nil` rather than a placeholder subject.
    func testItStartsWithNoSubject() {
        XCTAssertNil(makeLoader().subject)
    }

    func testClearingReturnsToNoSubject() async {
        let loader = makeLoader()
        loader.focus(film)
        await loader.settle()
        XCTAssertNotNil(loader.subject)

        loader.clear()

        XCTAssertNil(loader.subject)
    }

    /// Re-focusing the card already on screen is not a change, and must not re-request.
    func testRefocusingTheSameCardAsksAgainForNothing() async {
        let loader = makeLoader()
        loader.focus(film)
        await loader.settle()

        loader.focus(film)
        await loader.settle()

        XCTAssertEqual(feed.minifyCalls, [550])
    }

    // MARK: - What must not happen

    /// **A person card in a credits row must not blank the hero on its way past.** Kinds with no
    /// `/minify` endpoint are ignored, not cleared — clearing would make the hero flicker back to the
    /// person and out again while the user crosses a row.
    func testACardWithNoDetailsEndpointIsIgnoredRatherThanClearing() async {
        let loader = makeLoader()
        loader.focus(film)
        await loader.settle()

        loader.focus(HomeFixture.item(99, kind: .person))
        await loader.settle()

        XCTAssertEqual(loader.subject?.item.tmdbId, 550, "the film stays")
    }

    /// **Never blank a hero that has content.** A failed request leaves the previous subject on screen
    /// rather than replacing it with a skeleton or a half-filled card.
    func testAFailedFetchLeavesTheHeroAsItWas() async {
        let loader = makeLoader()
        loader.focus(film)
        await loader.settle()

        loader.focus(HomeFixture.item(680))  // no minify scripted → throws
        await loader.settle()

        XCTAssertEqual(loader.subject?.item.tmdbId, 550)
    }

    /// But an *empty* hero may fall back to the card itself — otherwise a failure leaves it shimmering
    /// for ever. This is the only case that produces a subject with no details.
    func testAFailedFirstFetchFallsBackToTheCard() async {
        let loader = makeLoader()

        loader.focus(HomeFixture.item(680))
        await loader.settle()

        XCTAssertEqual(loader.subject?.item.tmdbId, 680)
        XCTAssertNil(loader.subject?.details)
    }

    // MARK: - Races

    /// A superseded fetch must lose, however late it finishes. Without the token the slower of two
    /// requests wins by arriving second, and the hero shows a card the user has already left.
    func testASupersededFetchCannotWinTheRace() async {
        feed.minifyResults[680] = MinifyContentDetails(tmdbId: 680, type: "movie", title: "Pulp Fiction")
        let loader = makeLoader()

        loader.focus(film)
        loader.focus(HomeFixture.item(680))
        await loader.settle()

        XCTAssertEqual(loader.subject?.item.tmdbId, 680)
    }

    /// Clearing while a fetch is in flight must not be undone when that fetch lands.
    func testClearingCancelsAnInFlightFetch() async {
        let loader = makeLoader()

        loader.focus(film)
        loader.clear()
        await loader.settle()

        XCTAssertNil(loader.subject)
    }

    // MARK: - The cache

    /// A second visit renders from the cache with no request — the same rule Home's hero has.
    func testACachedTitleNeedsNoRequest() async {
        let first = makeLoader()
        first.focus(film)
        await first.settle()
        XCTAssertEqual(feed.minifyCalls.count, 1)

        let second = makeLoader()
        second.focus(film)
        await second.settle()

        XCTAssertEqual(feed.minifyCalls.count, 1, "the cache answered")
        XCTAssertEqual(second.subject?.details?.title, "Fight Club")
    }
}
