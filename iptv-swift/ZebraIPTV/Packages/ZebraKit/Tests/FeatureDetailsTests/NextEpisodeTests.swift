import XCTest
import ZebraCore
@testable import FeatureDetails

/// What plays when the user presses **Next Episode** in the player.
///
/// Ported from React's `playerEpisodes.store.findNextEpisode`: the next episode in this season, else the
/// first of the next season, else nothing.
final class NextEpisodeTests: XCTestCase {

    private func season(_ number: Int, episodes: [Int]) -> ContentSeason {
        Fx.season(number, episodes: episodes.map { Fx.episode(season: number, number: $0) })
    }

    private func next(_ season: Int, _ episode: Int, _ seasons: [ContentSeason]) -> SeasonEpisode? {
        NextEpisode.after(season: season, episode: episode, in: seasons)
    }

    // MARK: - Inside a season

    func testTheFollowingEpisodeOfTheSameSeason() {
        let seasons = [season(1, episodes: [1, 2, 3])]

        let episode = next(1, 2, seasons)

        XCTAssertEqual(episode?.seasonNumber, 1)
        XCTAssertEqual(episode?.episodeNumber, 3)
    }

    /// **By position, not by `episodeNumber + 1`.** A provider's season legitimately skips numbers — a
    /// two-part finale merged into one entry, a special the merge dropped — and arithmetic would answer
    /// "no next episode" for a list that plainly has one.
    func testAGapInTheNumberingIsNotTheEndOfTheSeason() {
        let seasons = [season(1, episodes: [1, 2, 7])]

        XCTAssertEqual(next(1, 2, seasons)?.episodeNumber, 7)
    }

    // MARK: - Across seasons

    func testTheLastEpisodeOfASeasonLeadsToTheFirstOfTheNext() {
        let seasons = [season(1, episodes: [1, 2]), season(2, episodes: [1, 2])]

        let episode = next(1, 2, seasons)

        XCTAssertEqual(episode?.seasonNumber, 2)
        XCTAssertEqual(episode?.episodeNumber, 1)
    }

    /// **Seasons are sorted before anything is read.** The merge does not promise an order, and "the next
    /// season" is meaningless against an arbitrary one — unsorted, this would answer season 3.
    func testSeasonsOutOfOrderStillAdvanceByNumber() {
        let seasons = [season(3, episodes: [1]), season(1, episodes: [1]), season(2, episodes: [1])]

        XCTAssertEqual(next(1, 1, seasons)?.seasonNumber, 2)
    }

    /// An empty season in the middle is a merge artefact, not the end of the series. React stops at the
    /// immediately next season and gives up if it is empty; walking on applies the same rule honestly.
    func testAnEmptySeasonInTheMiddleIsSteppedOver() {
        let seasons = [season(1, episodes: [1]), Fx.season(2, episodes: []), season(3, episodes: [4])]

        let episode = next(1, 1, seasons)

        XCTAssertEqual(episode?.seasonNumber, 3)
        XCTAssertEqual(episode?.episodeNumber, 4)
    }

    // MARK: - The ends

    func testTheLastEpisodeOfTheLastSeasonHasNoNext() {
        let seasons = [season(1, episodes: [1, 2]), season(2, episodes: [1, 2])]

        XCTAssertNil(next(2, 2, seasons))
    }

    /// Nothing wraps around: the end of a one-season series does not return to its own first episode.
    func testASingleSeasonDoesNotWrap() {
        XCTAssertNil(next(1, 3, [season(1, episodes: [1, 2, 3])]))
    }

    func testAnUnknownSeasonHasNoNext() {
        XCTAssertNil(next(9, 1, [season(1, episodes: [1, 2])]))
    }

    /// An episode the season does not list — a version switch under a playing episode — falls through to
    /// the next season rather than guessing a position inside this one.
    func testAnEpisodeMissingFromItsSeasonFallsThroughToTheNextSeason() {
        let seasons = [season(1, episodes: [1, 2]), season(2, episodes: [5])]

        XCTAssertEqual(next(1, 99, seasons)?.seasonNumber, 2)
    }

    func testNoSeasonsAtAll() {
        XCTAssertNil(next(1, 1, []))
    }

    // MARK: - What the button is shown on

    /// `exists` is what decides whether the player draws the button at all — `PlayerInfoPanel` shows
    /// `More` in its place when the closure is `nil`.
    func testExistsAgreesWithAfter() {
        let seasons = [season(1, episodes: [1, 2])]

        XCTAssertTrue(NextEpisode.exists(season: 1, episode: 1, in: seasons))
        XCTAssertFalse(NextEpisode.exists(season: 1, episode: 2, in: seasons))
    }
}

/// The hand-off the player is relaunched with.
final class NextEpisodeHandoffTests: XCTestCase {

    private func handoff(watchProgress: WatchProgress?) -> PlayerHandoff? {
        PlayerHandoff.make(
            source: .nextEpisode,
            content: Fx.content(kind: .series),
            version: Fx.seriesVersion(seriesId: 77),
            episode: Fx.episode(season: 2, number: 5, title: "The Blue Comet", streamId: 9001),
            watchProgress: watchProgress
        )
    }

    /// React's widest field set: everything the Play button sends **plus** the episode's own `streamId`,
    /// which it sends here and nowhere else (`usePlayerNextEpisode.ts:40-69`).
    func testItCarriesTheEpisodesOwnStreamId() {
        let next = handoff(watchProgress: nil)

        XCTAssertEqual(next?.streamId, 9001)
        XCTAssertEqual(next?.seriesId, 77)
        XCTAssertEqual(next?.season, 2)
        XCTAssertEqual(next?.episode, 5)
        XCTAssertEqual(next?.episodeName, "The Blue Comet")
        XCTAssertNotNil(next?.subtitle)
        XCTAssertNotNil(next?.backdrop)
    }

    /// **A next episode normally starts at 0**, and nothing has to say so: `ResumeTime` only resumes an
    /// episode the remembered position names, and it names the one just finished.
    func testAnEpisodeTheUserHasNeverOpenedStartsAtZero() {
        let next = handoff(watchProgress: Fx.progress(current: 900, duration: 1_800, season: 2, episode: 4))

        XCTAssertEqual(next?.initialTimeSeconds, 0)
    }

    /// But an episode they had already started — skipping forward to one they abandoned — resumes,
    /// exactly as React's `initialTime: current` does when the progress matches.
    func testAnEpisodeTheUserHadAlreadyStartedResumes() {
        let next = handoff(watchProgress: Fx.progress(current: 900, duration: 1_800, season: 2, episode: 5))

        XCTAssertEqual(next?.initialTimeSeconds, 900)
    }
}
