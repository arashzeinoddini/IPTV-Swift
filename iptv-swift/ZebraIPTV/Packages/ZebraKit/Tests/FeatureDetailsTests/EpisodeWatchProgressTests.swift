import XCTest
import ZebraCore
@testable import FeatureDetails

/// The bar across an episode's still — which row draws one, and how full it is.
///
/// Ported from React's `EpisodesList.tsx` (`8dee2cc`). A series has **one** watch progress and it names
/// the season and episode it belongs to, so the list draws at most one bar: the episode the user would
/// resume.
final class EpisodeWatchProgressTests: XCTestCase {

    private func progress(
        season: Int? = 1,
        episode: Int? = 2,
        current: Double? = 900,
        duration: Double? = 1_800
    ) -> WatchProgress {
        WatchProgress(current: current, duration: duration, season: season, episode: episode)
    }

    // MARK: - Which row

    /// The episode the progress names gets the bar.
    func testTheEpisodeTheProgressBelongsToDrawsABar() {
        let fraction = EpisodeWatchProgress.fraction(
            for: Fx.episode(season: 1, number: 2),
            progress: progress()
        )

        XCTAssertEqual(try XCTUnwrap(fraction), 0.5, accuracy: 0.0001)
    }

    /// **And no other row does** — this is the whole reason the rule takes the episode rather than just
    /// the progress. Without the match every still in the season would wear the same bar.
    func testAnotherEpisodeInTheSameSeasonDrawsNothing() {
        XCTAssertNil(
            EpisodeWatchProgress.fraction(for: Fx.episode(season: 1, number: 3), progress: progress())
        )
    }

    /// The same episode number in another season is a different episode.
    func testTheSameNumberInAnotherSeasonDrawsNothing() {
        XCTAssertNil(
            EpisodeWatchProgress.fraction(for: Fx.episode(season: 2, number: 2), progress: progress())
        )
    }

    /// A movie's progress carries no season or episode, and a series watched before the server started
    /// recording them carries neither. `Int? == Int` is `false` there, exactly as React's
    /// `undefined === 2` is.
    func testProgressWithNoSeasonOrEpisodeDrawsNothing() {
        XCTAssertNil(
            EpisodeWatchProgress.fraction(
                for: Fx.episode(season: 1, number: 2),
                progress: progress(season: nil, episode: nil)
            )
        )
    }

    /// Nothing watched, nothing drawn.
    func testNoProgressAtAllDrawsNothing() {
        XCTAssertNil(EpisodeWatchProgress.fraction(for: Fx.episode(), progress: nil))
    }

    // MARK: - How full

    /// **React would draw a full bar here and this draws none.** Its expression yields `NaN`, the browser
    /// rejects `width: NaN%`, and the `w-full` underneath paints the whole track — a finished episode, for
    /// a payload that never said how long the episode was.
    func testAMissingDurationDrawsNothingRatherThanAFullBar() {
        XCTAssertNil(
            EpisodeWatchProgress.fraction(
                for: Fx.episode(season: 1, number: 2),
                progress: progress(duration: nil)
            )
        )
        XCTAssertNil(
            EpisodeWatchProgress.fraction(
                for: Fx.episode(season: 1, number: 2),
                progress: progress(duration: 0)
            )
        )
    }

    /// **The provider's unit muddle**, which React divides straight through: a `duration` under 200 that
    /// is smaller than the elapsed time is minutes. 900 s of a 30-minute episode is half, not 30 times
    /// over — the same heuristic the hero's bar has always used.
    func testADurationInMinutesIsNormalised() {
        let fraction = EpisodeWatchProgress.fraction(
            for: Fx.episode(season: 1, number: 2),
            progress: progress(current: 900, duration: 30)
        )

        XCTAssertEqual(try XCTUnwrap(fraction), 0.5, accuracy: 0.0001)
    }

    /// Watched past the end — the player reports a little over on a stream whose duration was short —
    /// stops at a full bar rather than overflowing the track.
    func testAnOverrunClampsToFull() {
        let fraction = EpisodeWatchProgress.fraction(
            for: Fx.episode(season: 1, number: 2),
            progress: progress(current: 2_000, duration: 1_800)
        )

        XCTAssertEqual(try XCTUnwrap(fraction), 1)
    }

    /// An untouched episode is a legitimate zero, not an absence: it keeps its empty track, which is what
    /// React's `isWatched` does with `current: 0` too.
    func testAZeroPositionIsStillABar() {
        let fraction = EpisodeWatchProgress.fraction(
            for: Fx.episode(season: 1, number: 2),
            progress: progress(current: 0)
        )

        XCTAssertEqual(try XCTUnwrap(fraction), 0)
    }
}
