import XCTest
import ZebraCore
import ZebraHero
@testable import FeatureHome

/// The hero's genres line when the feed is filtered to a genre — the badge, and what is left beside it.
///
/// React: `HeroCommonUi.tsx:102-126` (the split) and `:276-284` (the render).
/// Shipped tvOS: `FocusedItemDetailsView.swift:151-196`.
final class HeroGenreLineTests: XCTestCase {

    private func details(_ genres: [String]) -> MinifyContentDetails {
        HomeFixture.details(1, genres: genres)
    }

    private func line(_ genres: [String], active: String?) -> HeroGenreLine {
        HeroPresentation.genreLine(details(genres), activeGenreName: active)
    }

    // MARK: - No filter: exactly as before

    /// The whole of "Details must render as it does today": with no active genre the split is the old
    /// `genresText` and nothing else.
    func testWithNoActiveGenreThereIsNoBadgeAndTheListIsUnchanged() {
        let result = line(["Drama", "Thriller"], active: nil)

        XCTAssertNil(result.active)
        XCTAssertEqual(result.remainder, "Drama, Thriller")
        XCTAssertEqual(result.remainder, HeroPresentation.genresText(details(["Drama", "Thriller"])))
    }

    func testAnEmptyGenreListStillYieldsNilRatherThanAnEmptyString() {
        let result = line([], active: "Comedy")

        XCTAssertNil(result.active)
        XCTAssertNil(result.remainder, "an empty genre list is no genre row — the slot stays at opacity 0")
    }

    func testABlankActiveNameIsNoFilter() {
        for name in ["", "   "] {
            XCTAssertNil(line(["Drama"], active: name).active, "\(name.debugDescription)")
        }
    }

    // MARK: - The split

    /// The badge comes out of the list; the rest keep their order and the promoted one is not repeated.
    func testTheActiveGenreIsLiftedOutAndTheRestKeepTheirOrder() {
        let result = line(["Drama", "Comedy", "Thriller"], active: "Comedy")

        XCTAssertEqual(result.active, "Comedy")
        XCTAssertEqual(result.remainder, "Drama, Thriller")
    }

    /// React filters **by value** precisely so no other genre is dropped — its own comment records the
    /// bug that came from sorting instead (`HeroCommonUi.tsx:107-118`). The first genre is the one that
    /// used to disappear, so it is the one pinned here.
    func testPromotingTheFirstGenreDoesNotDropTheSecond() {
        let result = line(["Drama", "Comedy"], active: "Drama")

        XCTAssertEqual(result.active, "Drama")
        XCTAssertEqual(result.remainder, "Comedy")
    }

    func testTheOnlyGenreLeavesNothingBesideTheBadge() {
        let result = line(["Comedy"], active: "Comedy")

        XCTAssertEqual(result.active, "Comedy")
        XCTAssertNil(result.remainder)
    }

    // MARK: - Matching

    /// The badge shows the **title's** spelling, not the route's — React reads
    /// `contentData.genres.find(…)?.name` (`:115`) and tvOS promotes its own array entry (`:159-162`).
    func testTheBadgeShowsTheTitlesSpellingNotTheRoutes() {
        XCTAssertEqual(line(["Science Fiction"], active: "science fiction").active, "Science Fiction")
    }

    /// Trimmed and case-insensitive — the shipped app's normalization
    /// (`FocusedItemDetailsView.swift:154`). React's raw `includes` is case-sensitive; that is
    /// incidental, not a decision.
    func testMatchingIsTrimmedAndCaseInsensitive() {
        XCTAssertEqual(line(["Comedy"], active: "  comedy  ").active, "Comedy")
        XCTAssertEqual(line([" Comedy "], active: "COMEDY").active, " Comedy ")
    }

    /// Containment, not equality: React's rule (`genre.name.includes(activeGenreName)`, `:115`), which
    /// is the forgiving half of the two references. A route saying `Action` still badges a title tagged
    /// `Action & Adventure`.
    func testAContainedNameMatches() {
        XCTAssertEqual(line(["Action & Adventure"], active: "Action").active, "Action & Adventure")
    }

    /// The direction matters: the *title's* genre contains the route's name, not the other way round.
    func testTheMatchIsNotReversed() {
        XCTAssertNil(line(["Action"], active: "Action & Adventure").active)
    }

    /// **No match, no badge** — and the full list, untouched. This is a real case, not a defensive one:
    /// the server's genre filter is looser than a title's own `genres` array, so a filtered feed happily
    /// returns titles that are not tagged with it.
    func testATitleThatDoesNotCarryTheGenreShowsNoBadgeAndKeepsEveryGenre() {
        let result = line(["Drama", "Thriller"], active: "Comedy")

        XCTAssertNil(result.active)
        XCTAssertEqual(result.remainder, "Drama, Thriller")
    }

    /// `find` takes the first (`:115`).
    func testTheFirstMatchWins() {
        XCTAssertEqual(line(["Action", "Action & Adventure"], active: "Action").active, "Action")
    }

    // MARK: - Through the presentation

    func testThePresentationCarriesTheSplit() {
        let presentation = HeroPresentation(
            subject: HeroSubject(
                item: HomeFixture.item(1),
                details: details(["Drama", "Comedy"])
            ),
            activeGenreName: "Comedy"
        )

        XCTAssertEqual(presentation.activeGenre, "Comedy")
        XCTAssertEqual(presentation.genresText, "Drama")
    }

    /// The default argument is what keeps Details — and every unfiltered feed screen — exactly as it was.
    func testThePresentationHasNoActiveGenreByDefault() {
        let presentation = HeroPresentation(
            subject: HeroSubject(item: HomeFixture.item(1), details: details(["Drama", "Comedy"]))
        )

        XCTAssertNil(presentation.activeGenre)
        XCTAssertEqual(presentation.genresText, "Drama, Comedy")
    }

    /// The badge is part of the value the hero animates on, so moving focus between a title that carries
    /// the genre and one that does not is a visible change rather than a silent one.
    func testTheBadgeParticipatesInPresentationEquality() {
        let subject = HeroSubject(item: HomeFixture.item(1), details: details(["Drama", "Comedy"]))

        XCTAssertNotEqual(
            HeroPresentation(subject: subject, activeGenreName: "Comedy"),
            HeroPresentation(subject: subject, activeGenreName: nil)
        )
    }
}
