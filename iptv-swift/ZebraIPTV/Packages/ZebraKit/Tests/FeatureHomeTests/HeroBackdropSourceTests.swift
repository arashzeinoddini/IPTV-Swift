import XCTest
import ZebraCore
@testable import FeatureHome
import ZebraHero

/// The hero's artwork is a function of `HeroMode` alone, and these pin the half of that function the
/// owner reported: **whenever the hero shows a header card, it also shows a picture.**
///
/// The two are made to agree by construction — `resolveHeroBackdropSource` switches over the same
/// `HeroMode` the card itself comes from, so there is no state in which one says "card" and the other
/// says "nothing to draw". The tests below are what makes that claim checkable rather than asserted.
///
/// React does the same thing in its own idiom: `PublicHero` is the only hero that renders a card and it
/// paints `./public-backdrop.png` unconditionally (`PublicHero.tsx:124-139`), while `ActiveHero` paints
/// the subject's backdrop (`ActiveHero.tsx:108`).
final class HeroBackdropSourceTests: XCTestCase {

    // MARK: - Every header-card branch gets the default backdrop

    /// One case per `HomeHeaderCard`, `.none` included: `HeroMode.headerCard(.none)` is reachable
    /// (`HomeViewModel.appear` keeps the resolved value even when it does not show it), and it must not
    /// be the one branch that draws nothing.
    func testEveryHeaderCardBranchUsesTheDefaultBackdrop() {
        let cards: [HomeHeaderCard] = [.none, .getStarted, .addPlaylist, .managePlaylist, .renewPlan]

        for card in cards {
            XCTAssertEqual(
                resolveHeroBackdropSource(.headerCard(card)),
                .defaultBackdrop,
                "a header card must never sit on bare background — \(card.rawValue)"
            )
        }
    }

    // MARK: - The content branches never use it

    func testContentWithASubjectUsesTheSubjectsCover() {
        // The server sends absolute URLs — `FeedImageURL.make` rejects anything else.
        let item = FeedItem(
            tmdbId: 7,
            name: "Some Film",
            backdrop: "https://images.example.com/backdrop.jpg",
            type: .movie
        )
        let expected = FeedImageURL.make(from: HeroPresentation(subject: HeroSubject(item: item)).coverPath)

        XCTAssertNotNil(expected, "the fixture has to produce a URL or the test proves nothing")
        XCTAssertEqual(resolveHeroBackdropSource(.content(HeroSubject(item: item))), .cover(expected))
    }

    /// Nothing focused yet: **the hero shimmers**, and the default backdrop is still not substituted —
    /// that belongs to the card state, not to "no artwork".
    ///
    /// This asserted `.cover(nil)` until the owner asked for the shimmer to stay up until content
    /// actually arrives. `.cover(nil)` draws nothing, so the window between "the rows are here" and
    /// "the first one has a subject" was a blank hero — which reads as broken rather than as loading.
    /// The `isAwaiting` flag used to gate this, and it could be false in exactly that window.
    func testContentWithoutASubjectShimmers() {
        XCTAssertEqual(
            resolveHeroBackdropSource(.content(nil)), .loading,
            "no subject is no content, and there is no flag that can say otherwise"
        )
    }

    /// A subject with no artwork at all is still a content state.
    func testContentWithAnImagelessSubjectDoesNotFallBackToTheDefault() {
        let item = FeedItem(tmdbId: 8, name: "No Art", type: .movie)

        XCTAssertEqual(resolveHeroBackdropSource(.content(HeroSubject(item: item))), .cover(nil))
    }
}
