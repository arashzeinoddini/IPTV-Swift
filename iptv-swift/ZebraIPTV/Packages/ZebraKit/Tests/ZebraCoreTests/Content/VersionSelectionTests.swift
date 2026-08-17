import XCTest
@testable import ZebraCore

/// One test per rung of each ladder in `VersionSelection` / `EpisodeResolution` — the order *is* the
/// behaviour, so each rung is asserted both in isolation and against the rung below it.
final class VersionSelectionTests: XCTestCase {

    private func movie(_ streamId: Int, title: String = "v", selected: Bool = false) -> ContentVersion {
        ContentVersion(handle: .stream(streamId), title: title, playbackUrl: "http://x/\(streamId).mp4", isSelected: selected)
    }

    private func series(_ seriesId: Int, title: String = "v", selected: Bool = false) -> ContentVersion {
        ContentVersion(handle: .series(seriesId), title: title, isSelected: selected)
    }

    // MARK: - Rung 1 — an existing selection is never overwritten

    func testExistingSelectionSurvivesANewVersionsPayload() {
        let outcome = VersionSelection.resolveDefault(
            versions: [movie(1, selected: true), movie(2)],
            watchProgress: WatchProgress(current: 100, streamId: 1),
            existingSelection: .stream(2)
        )

        XCTAssertEqual(outcome.version?.handle, .stream(2), "rung 1 beats both isSelected and watch progress")
        XCTAssertNil(outcome.isPlayableOverride)
    }

    func testExistingSelectionThatIsNoLongerInTheListResolvesToNothing() {
        // Can happen after a playlist switch: the handle survives in the view model, the version does not.
        let outcome = VersionSelection.resolveDefault(
            versions: [movie(1)],
            watchProgress: nil,
            existingSelection: .stream(99)
        )

        XCTAssertNil(outcome.version)
        XCTAssertNil(outcome.isPlayableOverride, "not the same statement as 'the list is empty'")
    }

    // MARK: - Rung 2 — empty list

    func testEmptyVersionsForcesTheScreenUnplayable() {
        let outcome = VersionSelection.resolveDefault(versions: [], watchProgress: nil, existingSelection: nil)

        XCTAssertNil(outcome.version)
        XCTAssertEqual(outcome.isPlayableOverride, false)
    }

    // MARK: - Rung 3 — continue watching resumes on its own version

    func testWatchProgressStreamIDBeatsIsSelected() {
        let outcome = VersionSelection.resolveDefault(
            versions: [movie(1, selected: true), movie(2)],
            watchProgress: WatchProgress(current: 300, streamId: 2),
            existingSelection: nil
        )

        XCTAssertEqual(outcome.version?.handle, .stream(2))
    }

    func testWatchProgressSeriesIDBeatsIsSelected() {
        let outcome = VersionSelection.resolveDefault(
            versions: [series(10, selected: true), series(20)],
            watchProgress: WatchProgress(current: 300, seriesId: 20),
            existingSelection: nil
        )

        XCTAssertEqual(outcome.version?.handle, .series(20))
    }

    func testAStreamIDNeverMatchesASeriesVersionWithTheSameNumber() {
        // The two id spaces overlap numerically; the Handle enum is what makes this impossible.
        let outcome = VersionSelection.resolveDefault(
            versions: [series(42), series(7, selected: true)],
            watchProgress: WatchProgress(current: 300, streamId: 42),
            existingSelection: nil
        )

        XCTAssertEqual(outcome.version?.handle, .series(7), "falls through to isSelected, not to series 42")
    }

    func testWatchProgressWithoutVersionIdsFallsThroughToIsSelected() {
        // The continue-watching *feed row* shape carries neither streamId nor seriesId. React has the
        // same hole and the same fall-through.
        let outcome = VersionSelection.resolveDefault(
            versions: [movie(1), movie(2, selected: true)],
            watchProgress: WatchProgress(current: 300, duration: 1000, season: 1, episode: 2),
            existingSelection: nil
        )

        XCTAssertEqual(outcome.version?.handle, .stream(2))
    }

    // MARK: - Rungs 4 and 5

    func testIsSelectedWinsWhenThereIsNoWatchProgress() {
        let outcome = VersionSelection.resolveDefault(
            versions: [movie(1), movie(2, selected: true), movie(3)],
            watchProgress: nil,
            existingSelection: nil
        )

        XCTAssertEqual(outcome.version?.handle, .stream(2))
    }

    func testFirstVersionIsTheLastResort() {
        let outcome = VersionSelection.resolveDefault(
            versions: [movie(9), movie(8)],
            watchProgress: nil,
            existingSelection: nil
        )

        XCTAssertEqual(outcome.version?.handle, .stream(9), "server order is display order")
    }

    // MARK: - The local patch (KI-43 note)

    func testSelectingRecomputesIsSelectedAcrossTheList() {
        let versions = [movie(1, selected: true), movie(2), movie(3)]
        let patched = versions.map { $0.selecting(.stream(3)) }

        XCTAssertEqual(patched.map(\.isSelected), [false, false, true])
        // React writes this patch under a numeric key while the query reads a string one, so it lands
        // on nothing (KI-43). Our QueryKey components are all String, so the patch cannot miss —
        // the user-visible symptom (the version reverting on re-entry) does not reproduce.
    }
}

final class EpisodeResolutionTests: XCTestCase {

    private func episode(_ number: Int, season: Int, streamId: Int?) -> SeasonEpisode {
        SeasonEpisode(
            seasonNumber: season,
            episodeNumber: number,
            title: "S\(season)E\(number)",
            streamId: streamId,
            playbackUrl: streamId.map { "http://x/\($0).mp4" }
        )
    }

    private func season(_ number: Int, episodes: [SeasonEpisode]) -> ContentSeason {
        ContentSeason(seasonNumber: number, name: "S\(number)", episodeCount: episodes.count, episodes: episodes)
    }

    private var twoSeasons: [ContentSeason] {
        [
            season(1, episodes: [episode(1, season: 1, streamId: 11), episode(2, season: 1, streamId: 12)]),
            season(2, episodes: [episode(1, season: 2, streamId: 21), episode(2, season: 2, streamId: 22)])
        ]
    }

    // MARK: - Rung 1

    func testWatchProgressWinsOverTheSeasonTheUserIsLookingAt() {
        let resolved = EpisodeResolution.current(
            seasons: twoSeasons,
            selectedSeason: 1,
            selectedEpisodeStreamID: nil,
            watchProgress: WatchProgress(current: 120, season: 2, episode: 2)
        )

        XCTAssertEqual(resolved?.streamId, 22, "Play means 'carry on', not 'start what's on screen'")
    }

    func testWatchProgressAtZeroDoesNotWin() {
        let resolved = EpisodeResolution.current(
            seasons: twoSeasons,
            selectedSeason: 1,
            selectedEpisodeStreamID: nil,
            watchProgress: WatchProgress(current: 0, season: 2, episode: 2)
        )

        XCTAssertEqual(resolved?.streamId, 11)
    }

    func testWatchProgressPointingAtASeasonThisVersionLacksFallsThrough() {
        // The realistic case: switch to a version whose provider only carries season 1.
        let resolved = EpisodeResolution.current(
            seasons: [twoSeasons[0]],
            selectedSeason: 1,
            selectedEpisodeStreamID: nil,
            watchProgress: WatchProgress(current: 120, season: 2, episode: 2)
        )

        XCTAssertEqual(resolved?.streamId, 11)
    }

    // MARK: - Rungs 2 to 4

    func testSelectedSeasonWithNoEpisodesResolvesToNothing() {
        let resolved = EpisodeResolution.current(
            seasons: [season(1, episodes: [])],
            selectedSeason: 1,
            selectedEpisodeStreamID: nil,
            watchProgress: nil
        )

        XCTAssertNil(resolved)
    }

    func testSelectedEpisodeStreamIDPicksThatEpisode() {
        let resolved = EpisodeResolution.current(
            seasons: twoSeasons,
            selectedSeason: 2,
            selectedEpisodeStreamID: 22,
            watchProgress: nil
        )

        XCTAssertEqual(resolved?.streamId, 22)
    }

    func testAStreamIDThatMatchesNothingFallsBackToTheFirstEpisode() {
        // KI-44: React writes an *episode number* into this slot from the episode list, and the
        // literal 1 on the no-progress reset. Neither matches a streamId, so both land here.
        let resolved = EpisodeResolution.current(
            seasons: twoSeasons,
            selectedSeason: 2,
            selectedEpisodeStreamID: 1,
            watchProgress: nil
        )

        XCTAssertEqual(resolved?.streamId, 21, "KI-44: silent fall-back, reproduced")
    }

    func testNoSelectionResolvesToTheFirstEpisodeOfTheSelectedSeason() {
        let resolved = EpisodeResolution.current(
            seasons: twoSeasons,
            selectedSeason: 2,
            selectedEpisodeStreamID: nil,
            watchProgress: nil
        )

        XCTAssertEqual(resolved?.streamId, 21)
    }

    func testNoSeasonsResolvesToNothing() {
        XCTAssertNil(
            EpisodeResolution.current(seasons: [], selectedSeason: 1, selectedEpisodeStreamID: nil, watchProgress: nil)
        )
    }
}
