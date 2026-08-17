import XCTest
import ZebraCore
@testable import FeatureDetails

/// React builds the player's parameters at five sites with five different field sets (research §5.5).
/// One builder, five behaviours, one test each — so a future "tidy-up" that makes them uniform fails a
/// test that says why they are not.
final class PlayerHandoffTests: XCTestCase {

    // MARK: - Movie

    func testMoviePlayButtonCarriesTheVersionTitleAndTheBackdrop() {
        let handoff = PlayerHandoff.make(
            source: .playButton,
            content: Fx.content(),
            version: Fx.movieVersion(streamId: 11, title: "1080p Source"),
            episode: nil,
            watchProgress: Fx.progress(current: 900, duration: 3_000)
        )
        XCTAssertEqual(handoff?.videoURL, "http://provider/movie/u/p/11.mp4")
        XCTAssertEqual(handoff?.subtitle, "1080p Source")
        XCTAssertEqual(handoff?.backdrop, "https://img.example/backdrop.jpg")
        XCTAssertEqual(handoff?.streamId, 11)
        XCTAssertNil(handoff?.seriesId)
        XCTAssertEqual(handoff?.initialTimeSeconds, 900)
    }

    /// A movie's position is **title-scoped**: it survives a version switch, because it is the same film
    /// (`resume.ts:30-34`). No season/episode matching is attempted.
    func testMovieResumesEvenWhenTheProgressCameFromAnotherVersion() {
        let handoff = PlayerHandoff.make(
            source: .playButton,
            content: Fx.content(),
            version: Fx.movieVersion(streamId: 22),
            episode: nil,
            watchProgress: Fx.progress(current: 120, duration: 3_000, streamId: 11)
        )
        XCTAssertEqual(handoff?.initialTimeSeconds, 120)
    }

    func testMovieFromBeginningDropsSubtitleAndBackdropAndStartsAtZero() {
        let handoff = PlayerHandoff.make(
            source: .playFromBeginning,
            content: Fx.content(),
            version: Fx.movieVersion(),
            episode: nil,
            watchProgress: Fx.progress(current: 900, duration: 3_000)
        )
        XCTAssertNil(handoff?.subtitle)
        XCTAssertNil(handoff?.backdrop)
        XCTAssertEqual(handoff?.poster, "https://img.example/poster.jpg")
        XCTAssertEqual(handoff?.streamId, 11)
        XCTAssertEqual(handoff?.initialTimeSeconds, 0)
    }

    func testAMovieWithNoPlaybackURLProducesNothing() {
        XCTAssertNil(
            PlayerHandoff.make(
                source: .playButton,
                content: Fx.content(),
                version: Fx.movieVersion(url: nil),
                episode: nil,
                watchProgress: nil
            )
        )
        XCTAssertNil(
            PlayerHandoff.make(
                source: .playButton, content: Fx.content(), version: nil, episode: nil, watchProgress: nil
            )
        )
    }

    // MARK: - Series

    /// The series play path carries `seriesId`, `season`, `episode` and `episodeName` — and **no
    /// `streamId`** (`DetailsActionButtons.tsx:228-251`).
    func testSeriesPlayButtonOmitsStreamIdAndCarriesTheEpisodeIdentity() {
        let handoff = PlayerHandoff.make(
            source: .playButton,
            content: Fx.content(kind: .series, title: "Severance", runtime: nil),
            version: Fx.seriesVersion(seriesId: 77),
            episode: Fx.episode(season: 2, number: 4, title: "Woe's Hollow"),
            watchProgress: Fx.progress(current: 300, duration: 2_400, season: 2, episode: 4)
        )
        XCTAssertNil(handoff?.streamId)
        XCTAssertEqual(handoff?.seriesId, 77)
        XCTAssertEqual(handoff?.season, 2)
        XCTAssertEqual(handoff?.episode, 4)
        XCTAssertEqual(handoff?.episodeName, "Woe's Hollow")
        XCTAssertEqual(handoff?.subtitle, "S2 · E4 — “Woe's Hollow”")
        XCTAssertEqual(handoff?.initialTimeSeconds, 300)
    }

    /// A series resumes **only** when the season and the episode both match (`resume.ts:35-39`).
    func testSeriesDoesNotResumeAnotherEpisodesPosition() {
        let handoff = PlayerHandoff.make(
            source: .playButton,
            content: Fx.content(kind: .series),
            version: Fx.seriesVersion(),
            episode: Fx.episode(season: 2, number: 5),
            watchProgress: Fx.progress(current: 300, duration: 2_400, season: 2, episode: 4)
        )
        XCTAssertEqual(handoff?.initialTimeSeconds, 0)
    }

    func testSeriesFromBeginningDropsBackdropSeriesIdAndEpisodeName() {
        let handoff = PlayerHandoff.make(
            source: .playFromBeginning,
            content: Fx.content(kind: .series),
            version: Fx.seriesVersion(seriesId: 77),
            episode: Fx.episode(season: 2, number: 4),
            watchProgress: Fx.progress(current: 300, duration: 2_400, season: 2, episode: 4)
        )
        XCTAssertNil(handoff?.subtitle)
        XCTAssertNil(handoff?.backdrop)
        XCTAssertNil(handoff?.seriesId)
        XCTAssertNil(handoff?.episodeName)
        XCTAssertEqual(handoff?.season, 2)
        XCTAssertEqual(handoff?.initialTimeSeconds, 0)
    }

    /// **The owner's report, and the one place this stops following React.**
    ///
    /// *"I press play on an episode and it doesn't resume, it plays from the start."* React pushes
    /// `initialTime: 0` from the list and `usePlayerEngine` only seeks above zero, so it genuinely
    /// restarts — this used to reproduce that (KI-11 / research Q-11). It also hands the progress to
    /// `playerEpisodes.store` on the same path, where only the *next* episode's start time ever reads it.
    ///
    /// The bar the list now draws settles it: a still showing where the user got to that restarts when
    /// pressed is incoherent. The row resumes, like the Play button.
    func testAnEpisodeWithProgressResumesFromTheRowJustAsItDoesFromTheButton() {
        let progress = Fx.progress(current: 300, duration: 2_400, season: 2, episode: 4)
        let fromRow = PlayerHandoff.make(
            source: .episodeRow,
            content: Fx.content(kind: .series),
            version: Fx.seriesVersion(seriesId: 77),
            episode: Fx.episode(season: 2, number: 4),
            watchProgress: progress
        )
        let fromButton = PlayerHandoff.make(
            source: .playButton,
            content: Fx.content(kind: .series),
            version: Fx.seriesVersion(seriesId: 77),
            episode: Fx.episode(season: 2, number: 4),
            watchProgress: progress
        )
        XCTAssertEqual(fromRow?.initialTimeSeconds, 300)
        XCTAssertEqual(fromButton?.initialTimeSeconds, 300)
        // …and the row still keeps the subtitle and backdrop the "from beginning" path drops, while
        // omitting `seriesId` and `streamId`. Only the start time changed.
        XCTAssertNotNil(fromRow?.subtitle)
        XCTAssertNotNil(fromRow?.backdrop)
        XCTAssertNil(fromRow?.seriesId)
        XCTAssertNil(fromRow?.streamId)
    }

    /// **Another episode of the same series still starts at 0.** `ResumeTime` refuses to resume an
    /// episode the progress does not name, which is what keeps the seek agreeing with the bar: a row with
    /// no bar starts from the beginning.
    func testAnEpisodeTheProgressDoesNotNameStartsAtZero() {
        let handoff = PlayerHandoff.make(
            source: .episodeRow,
            content: Fx.content(kind: .series),
            version: Fx.seriesVersion(seriesId: 77),
            episode: Fx.episode(season: 2, number: 5),
            watchProgress: Fx.progress(current: 300, duration: 2_400, season: 2, episode: 4)
        )
        XCTAssertEqual(handoff?.initialTimeSeconds, 0)
    }

    /// And "Play from Beginning" is untouched — it is the one path that must never resume.
    func testPlayFromBeginningStillStartsAtZeroWithProgressOnThatEpisode() {
        let handoff = PlayerHandoff.make(
            source: .playFromBeginning,
            content: Fx.content(kind: .series),
            version: Fx.seriesVersion(seriesId: 77),
            episode: Fx.episode(season: 2, number: 4),
            watchProgress: Fx.progress(current: 300, duration: 2_400, season: 2, episode: 4)
        )
        XCTAssertEqual(handoff?.initialTimeSeconds, 0)
    }

    func testAnEpisodeWithNoPlaybackURLProducesNothing() {
        XCTAssertNil(
            PlayerHandoff.make(
                source: .episodeRow,
                content: Fx.content(kind: .series),
                version: Fx.seriesVersion(),
                episode: Fx.episode(streamId: nil, url: nil),
                watchProgress: nil
            )
        )
    }
}
