import XCTest
import ZebraCore
import ZebraDesignSystem
@testable import FeatureHome
import ZebraHero

/// S2 §5 bullet 14 — the pure *subject → displayed values* mapping.
///
/// This is the seam that makes the value-in-place animation reviewable: if every field the hero draws
/// is a property of one `Equatable` value, the animation is "animate on this value" and the layout is
/// "read these fields", both of which are assertable without a snapshot.
final class HeroPresentationTests: XCTestCase {

    // MARK: - Title sizing at the 25-character boundary

    func testTitleSizeStepsDownPastTwentyFiveCharacters() {
        let boundary = String(repeating: "a", count: HeroPresentation.titleLengthThreshold)
        let overBoundary = boundary + "a"

        XCTAssertEqual(boundary.count, 25)
        XCTAssertEqual(HeroPresentation.titleStyle(for: boundary), ZebraTypography.heroTitleLarge)
        XCTAssertEqual(HeroPresentation.titleStyle(for: boundary).size, 76)
        XCTAssertEqual(HeroPresentation.titleStyle(for: overBoundary), ZebraTypography.heroTitle)
        XCTAssertEqual(HeroPresentation.titleStyle(for: overBoundary).size, 56)
    }

    func testTitleFallsBackFromDetailsToTheCard() {
        let item = FeedItem(tmdbId: 1, name: "Card Name", type: .movie, originalName: "Original")

        XCTAssertEqual(HeroPresentation(subject: HeroSubject(item: item)).title, "Card Name")
        XCTAssertEqual(
            HeroPresentation(
                subject: HeroSubject(item: item, details: HomeFixture.details(1, title: "Detail Title"))
            ).title,
            "Detail Title"
        )

        let nameless = FeedItem(tmdbId: 1, name: "   ", type: .movie, originalName: "Original")
        XCTAssertEqual(
            HeroPresentation(subject: HeroSubject(item: nameless)).title,
            "Original",
            "a whitespace-only name is not a name"
        )
    }

    // MARK: - Meta row

    func testMovieMetaRowIsYearTypeRuntimeLanguage() {
        let presentation = HeroPresentation(
            subject: HeroSubject(
                item: HomeFixture.item(1),
                details: HomeFixture.details(1, runtime: 139, year: 1999, language: "en")
            )
        )

        XCTAssertEqual(
            presentation.metaSegments.map(\.text),
            ["1999", "Movie", "2h 19m", "EN"]
        )
        XCTAssertEqual(
            presentation.metaSegments.map(\.isNumeric),
            [true, false, true, false],
            "only the numeric cells get a numericText content transition"
        )
    }

    func testSeriesMetaRowIsSeasonsAndEpisodes() {
        let presentation = HeroPresentation(
            subject: HeroSubject(
                item: HomeFixture.item(2, kind: .series),
                details: HomeFixture.details(
                    2, type: "series", runtime: nil, seasons: 8, episodes: 73, year: 2011
                )
            )
        )

        XCTAssertEqual(
            presentation.metaSegments.map(\.text),
            ["2011", "TV Series", "8 Seasons (73 Episodes)", "EN"]
        )
    }

    func testSeasonsTextSingularizes() {
        XCTAssertEqual(HeroPresentation.seasonsText(seasons: 1, episodes: 1), "1 Season (1 Episode)")
        XCTAssertEqual(HeroPresentation.seasonsText(seasons: 2, episodes: 20), "2 Seasons (20 Episodes)")
        XCTAssertEqual(
            HeroPresentation.seasonsText(seasons: 3, episodes: nil),
            "3 Seasons",
            "no episode count → no parenthetical"
        )
    }

    func testRuntimeFormatting() {
        XCTAssertEqual(HeroPresentation.formatMinutes(139), "2h 19m")
        XCTAssertEqual(HeroPresentation.formatMinutes(120), "2h")
        XCTAssertEqual(HeroPresentation.formatMinutes(48), "48m")
        XCTAssertEqual(HeroPresentation.formatMinutes(0), "0m")
    }

    func testMetaRowDegradesToTheTypeAloneWithNoDetails() {
        let presentation = HeroPresentation(subject: HeroSubject(item: HomeFixture.item(1)))

        XCTAssertEqual(
            presentation.metaSegments.map(\.text),
            ["Movie"],
            "the card knows its kind and nothing else — the row shrinks rather than emptying"
        )
    }

    func testASeriesCardKeepsTheSeriesLabelBeforeItsDetailsArrive() {
        let presentation = HeroPresentation(
            subject: HeroSubject(item: HomeFixture.item(9, kind: .series))
        )

        XCTAssertEqual(presentation.metaSegments.map(\.text), ["TV Series"])
    }

    // MARK: - Genres and rating

    func testGenresAreJoinedAndRatingIsOneDecimal() {
        let presentation = HeroPresentation(
            subject: HeroSubject(
                item: HomeFixture.item(1),
                details: HomeFixture.details(1, voteAverage: 8.44, genres: ["Drama", "Thriller"])
            )
        )

        XCTAssertEqual(presentation.genresText, "Drama, Thriller")
        XCTAssertEqual(presentation.ratingText, "8.4")
    }

    func testAnUnratedItemHasNoRatingText() {
        for rating in [nil, 0.0] as [Double?] {
            let presentation = HeroPresentation(
                subject: HeroSubject(
                    item: HomeFixture.item(1),
                    details: HomeFixture.details(1, voteAverage: rating, genres: [])
                )
            )
            XCTAssertNil(presentation.ratingText, "\(String(describing: rating))")
            XCTAssertNil(presentation.genresText, "an empty genre list is no genre row")
        }
    }

    // MARK: - Progress: shown only for continue-watching

    func testProgressIsAbsentWithoutWatchProgress() {
        let presentation = HeroPresentation(
            subject: HeroSubject(item: HomeFixture.item(1), details: HomeFixture.details(1))
        )

        XCTAssertNil(presentation.progress, "the bar exists only for a continue-watching item")
    }

    func testProgressComesFromTheCardForAMovie() {
        // The **movie** minify payload has no `watchProgress` at all (S2 §3.1), so the card's own
        // progress is the only source. A 100-minute runtime gives the duration.
        let item = HomeFixture.item(
            1,
            watchProgress: WatchProgress(current: 3000, watchId: "w1")
        )
        let presentation = HeroPresentation(
            subject: HeroSubject(item: item, details: HomeFixture.details(1, runtime: 100))
        )

        let progress = try? XCTUnwrap(presentation.progress)
        XCTAssertEqual(progress?.fraction ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(progress?.remainingText, "50m Left")
    }

    func testProgressComesFromTheMinifyPayloadForASeries() {
        let item = HomeFixture.item(2, kind: .series)
        let details = HomeFixture.details(
            2, type: "series", runtime: nil, seasons: 1, episodes: 10,
            watchProgress: WatchProgress(current: 900, duration: 3600, season: 1, episode: 2)
        )

        let presentation = HeroPresentation(subject: HeroSubject(item: item, details: details))

        let progress = try? XCTUnwrap(presentation.progress)
        XCTAssertEqual(progress?.fraction ?? 0, 0.25, accuracy: 0.001)
        XCTAssertEqual(progress?.remainingText, "45m Left")
    }

    func testAFinishedItemSaysFinished() {
        let item = HomeFixture.item(1, watchProgress: WatchProgress(current: 6000, duration: 6000))
        let presentation = HeroPresentation(
            subject: HeroSubject(item: item, details: HomeFixture.details(1))
        )

        XCTAssertEqual(presentation.progress?.fraction, 1)
        XCTAssertEqual(presentation.progress?.remainingText, "Finished")
    }

    func testProgressClampsPastTheEnd() {
        let item = HomeFixture.item(1, watchProgress: WatchProgress(current: 9000, duration: 6000))
        let presentation = HeroPresentation(
            subject: HeroSubject(item: item, details: HomeFixture.details(1))
        )

        XCTAssertEqual(presentation.progress?.fraction, 1, "never past full")
        XCTAssertEqual(presentation.progress?.remainingText, "Finished")
    }

    /// The shipped unit heuristic: a duration under 200 that is smaller than the elapsed time is
    /// minutes, not seconds (`CurrentlyPlayingFocusedItemView.swift:96-101`).
    func testTheDurationUnitHeuristicIsPorted() {
        XCTAssertEqual(HeroPresentation.normalizedDuration(elapsed: 3000, raw: 100), 6000)
        XCTAssertEqual(
            HeroPresentation.normalizedDuration(elapsed: 50, raw: 100),
            100,
            "elapsed below the duration means the duration is already seconds"
        )
        XCTAssertEqual(
            HeroPresentation.normalizedDuration(elapsed: 9000, raw: 6000),
            6000,
            "200 or more is always seconds"
        )
        XCTAssertNil(HeroPresentation.normalizedDuration(elapsed: 10, raw: 0))
        XCTAssertNil(HeroPresentation.normalizedDuration(elapsed: 10, raw: nil))
    }

    func testProgressIsAbsentWhenNoDurationCanBeResolved() {
        // A continue-watching card with elapsed time but no duration anywhere: the block would have
        // nothing to draw, so it is not shown at all rather than shown at 0 %.
        let item = HomeFixture.item(1, watchProgress: WatchProgress(current: 120, watchId: "w"))
        let presentation = HeroPresentation(
            subject: HeroSubject(item: item, details: HomeFixture.details(1, runtime: nil))
        )

        XCTAssertNil(presentation.progress)
    }

    // MARK: - Cover and availability

    func testCoverPrefersTheDetailsBackdropThenTheCardBackdrop() {
        let item = HomeFixture.item(1)
        XCTAssertEqual(
            HeroPresentation(subject: HeroSubject(item: item)).coverPath,
            "/b1.jpg",
            "the card's backdrop wins over its poster"
        )
        XCTAssertEqual(
            HeroPresentation(
                subject: HeroSubject(item: item, details: HomeFixture.details(1))
            ).coverPath,
            "/backdrop1.jpg"
        )

        let posterOnly = FeedItem(tmdbId: 3, name: "P", poster: "/only-poster.jpg", type: .movie)
        XCTAssertEqual(
            HeroPresentation(subject: HeroSubject(item: posterOnly)).coverPath,
            "/only-poster.jpg"
        )
    }

    func testUnplayableItemsAreFlagged() {
        let item = HomeFixture.item(1, isPlayable: false)
        XCTAssertFalse(HeroPresentation(subject: HeroSubject(item: item)).isPlayable)
        XCTAssertTrue(HeroPresentation(subject: HeroSubject(item: HomeFixture.item(2))).isPlayable)
    }

    // MARK: - Identity

    /// The property the animation rests on: the presentation changes **iff** something visible changed.
    /// A presentation that compared unequal for an invisible reason would make the hero animate for no
    /// reason; one that compared equal for a visible change would make it not animate at all.
    func testEqualityTracksVisibleChangeOnly() {
        let item = HomeFixture.item(1)
        let details = HomeFixture.details(1)

        let first = HeroPresentation(subject: HeroSubject(item: item, details: details))
        let same = HeroPresentation(subject: HeroSubject(item: HomeFixture.item(1), details: details))
        XCTAssertEqual(first, same)

        let otherTitle = HeroPresentation(
            subject: HeroSubject(item: item, details: HomeFixture.details(1, title: "Other"))
        )
        XCTAssertNotEqual(first, otherTitle)

        let otherRating = HeroPresentation(
            subject: HeroSubject(item: item, details: HomeFixture.details(1, voteAverage: 9.1))
        )
        XCTAssertNotEqual(first, otherRating)
    }
}
