import XCTest
import ZebraCore
@testable import FeatureDetails

/// One test per row of S7 §5.1, top to bottom, plus the two numeric edges the spec calls out.
final class PlayActionTests: XCTestCase {

    private func resolve(
        gate: AuthSnapshot = Fx.gate(),
        isPlayable: Bool = true,
        hasVersion: Bool = true,
        kind: ContentKind = .movie,
        seasonsLoading: Bool = false,
        watchProgress: WatchProgress? = nil,
        episode: SeasonEpisode? = nil,
        selectedSeason: Int = 1
    ) -> PlayActionResult {
        PlayAction.resolve(
            gate: gate,
            isPlayable: isPlayable,
            hasVersion: hasVersion,
            kind: kind,
            seasonsLoading: seasonsLoading,
            watchProgress: watchProgress,
            episode: episode,
            selectedSeason: selectedSeason
        )
    }

    // MARK: - The ladder, in order

    func testGuestIsSentToPlaylists() {
        let result = resolve(gate: Fx.gate(isGuest: true))
        XCTAssertEqual(result.label, "Add your first playlist")
        XCTAssertEqual(result.icon, .plus)
        XCTAssertEqual(result.route, .playlists)
    }

    /// A guest with no subscription still reads "Add your first playlist": the rungs are ordered, and
    /// telling someone who has not signed in to subscribe is the wrong first step.
    func testGuestBeatsTheSubscriptionRung() {
        let result = resolve(gate: Fx.gate(isGuest: true, subscriptionActive: false))
        XCTAssertEqual(result.label, "Add your first playlist")
    }

    /// The owner's report: *"my playlist is expired and I can still see Play on the details page."*
    ///
    /// React cannot answer this — its `defaultPlayable` gates on `isGuest` and a comment records the rest
    /// as undone for want of the expiry state (`useDetailsContent.ts:158-160`). What normally covers for it
    /// is the empty-versions rung, which is a *consequence* of having no usable playlist rather than the
    /// fact, and so misses whenever the backend still answers with versions.
    func testAnExpiredPlaylistCannotPlay() {
        let result = resolve(gate: Fx.gate(playlistExpired: true))
        XCTAssertEqual(result.label, "Manage your playlists")
        XCTAssertEqual(result.icon, .plus)
        XCTAssertEqual(result.route, .playlists, "the press must not reach the player")
    }

    /// ⚠️ **`hasPlaylist == false` on its own no longer refuses, and that is the fix, not a regression.**
    ///
    /// It used to. The reasoning was that a subscriber with no playlist is in the same position as one
    /// whose playlist expired — true of the *user*, false of the *flag*. `hasPlaylist` is an absence, and
    /// an absence has two causes: the account really has none, or the session has not been told about the
    /// one it has. The second happens — a login stores only the playlist its WS push carried, and
    /// `hasValidSelectedPlaylist` rejects a payload missing any of `id` / `providerUrl` / `username` — and
    /// the owner hit it after signing back in. Device log, 2026-08-09:
    ///
    ///     hasPlaylist=false expired=false isPlayable=true versions=1 → Manage your playlists
    ///
    /// A title the cache called playable, with a version resolved, refused over a flag about the session.
    ///
    /// A genuinely absent playlist is still caught, one rung down: no playlist means no versions, which
    /// makes `isPlayable` false — evidence about the title rather than an uninformed flag. That is the
    /// case below.
    func testAMissingPlaylistFlagAloneDoesNotRefuseAPlayableTitle() {
        let result = resolve(gate: Fx.gate(hasPlaylist: false))
        XCTAssertEqual(result.label, "Play")
        XCTAssertEqual(result.route, .play)
    }

    /// And what a genuinely missing playlist looks like: nothing to play, so nothing plays.
    func testNothingPlayableStillSendsThemToThePlaylists() {
        let result = resolve(gate: Fx.gate(hasPlaylist: false), isPlayable: false)
        XCTAssertEqual(result.label, "Manage your playlists")
        XCTAssertEqual(result.route, .playlists)
    }

    /// Order, and it matters: there is no point sending someone to fix a playlist he could not watch with
    /// anyway. `resolveHomeHeaderCard` puts renew before manage for the same reason.
    func testALapsedSubscriptionOutranksALapsedPlaylist() {
        let result = resolve(gate: Fx.gate(subscriptionActive: false, playlistExpired: true))
        XCTAssertEqual(result.label, "Subscribe to watch")
        XCTAssertEqual(result.route, .subscription)
    }

    /// And a guest outranks both — he has no playlist and no subscription by construction, and telling him
    /// to manage playlists would be nonsense.
    func testGuestOutranksThePlaylistRung() {
        let result = resolve(gate: Fx.gate(isGuest: true, hasPlaylist: false, playlistExpired: true))
        XCTAssertEqual(result.label, "Add your first playlist")
    }

    func testNoSubscriptionIsSentToSubscription() {
        let result = resolve(gate: Fx.gate(subscriptionActive: false))
        XCTAssertEqual(result.label, "Subscribe to watch")
        XCTAssertEqual(result.icon, .plus)
        XCTAssertEqual(result.route, .subscription)
    }

    func testNotPlayableIsSentToPlaylists() {
        let result = resolve(isPlayable: false)
        XCTAssertEqual(result.label, "Manage your playlists")
        XCTAssertEqual(result.route, .playlists)
    }

    func testNoVersionYetIsInert() {
        let result = resolve(hasVersion: false)
        XCTAssertEqual(result.label, "Loading...")
        XCTAssertEqual(result.icon, .play)
        XCTAssertEqual(result.route, .none)
        XCTAssertFalse(result.isEnabled)
    }

    func testMovieWithProgressResumes() {
        let result = resolve(watchProgress: Fx.progress(current: 600, duration: 3_000))
        XCTAssertEqual(result.label, "Resume (40m Left)")
        XCTAssertEqual(result.route, .play)
    }

    func testMovieWithoutProgressPlays() {
        XCTAssertEqual(resolve().label, "Play")
        XCTAssertEqual(resolve().route, .play)
    }

    func testSeriesWhileSeasonsLoadIsInert() {
        let result = resolve(kind: .series, seasonsLoading: true)
        XCTAssertEqual(result.label, "Loading Seasons...")
        XCTAssertEqual(result.route, .none)
    }

    func testSeriesWithProgressResumesOnItsEpisode() {
        let result = resolve(
            kind: .series,
            watchProgress: Fx.progress(current: 600, duration: 3_000, season: 2, episode: 1)
        )
        XCTAssertEqual(result.label, "Resume S02 • E01 (40m Left)")
        XCTAssertEqual(result.route, .play)
    }

    /// Progress that does not say which episode it belongs to cannot produce a Resume label — it falls
    /// through to the resolved episode, which is React's behaviour and the same rung order.
    func testSeriesProgressWithoutSeasonOrEpisodeFallsThrough() {
        let result = resolve(
            kind: .series,
            watchProgress: Fx.progress(current: 600, duration: 3_000),
            episode: Fx.episode(season: 1, number: 3),
            selectedSeason: 1
        )
        XCTAssertEqual(result.label, "Play Season 1, Episode 3")
    }

    func testSeriesWithAResolvedEpisodePlaysIt() {
        let result = resolve(kind: .series, episode: Fx.episode(season: 3, number: 7), selectedSeason: 3)
        XCTAssertEqual(result.label, "Play Season 3, Episode 7")
        XCTAssertEqual(result.route, .play)
    }

    func testSeriesWithNoEpisodeIsInert() {
        let result = resolve(kind: .series)
        XCTAssertEqual(result.label, "No episodes available")
        XCTAssertEqual(result.route, .none)
    }

    // MARK: - The sub-line

    func testSubLineOnlyForAPlayableSeriesWithNoEpisode() {
        XCTAssertEqual(
            PlayAction.subLine(gate: Fx.gate(), isPlayable: true, kind: .series, episode: nil),
            "Episode not available in this version. Choose another version."
        )
        XCTAssertNil(PlayAction.subLine(gate: Fx.gate(), isPlayable: true, kind: .movie, episode: nil))
        XCTAssertNil(PlayAction.subLine(gate: Fx.gate(), isPlayable: false, kind: .series, episode: nil))
        XCTAssertNil(PlayAction.subLine(gate: Fx.gate(isGuest: true), isPlayable: true, kind: .series, episode: nil))
        XCTAssertNil(
            PlayAction.subLine(gate: Fx.gate(), isPlayable: true, kind: .series, episode: Fx.episode())
        )
    }

    // MARK: - durationLeft

    /// The four values S7 §6 names. **3600 s prints `"60m"`, not `"1h"`** — the boundary is `> 60`
    /// minutes, reproduced from `DetailsActionButtons.tsx:97-107`.
    func testRemainingTimeFormattingAtTheBoundaries() {
        XCTAssertEqual(PlayAction.formatRemaining(seconds: 59), "0m")
        XCTAssertEqual(PlayAction.formatRemaining(seconds: 60), "1m")
        XCTAssertEqual(PlayAction.formatRemaining(seconds: 61), "1m")
        XCTAssertEqual(PlayAction.formatRemaining(seconds: 3_600), "60m")
        XCTAssertEqual(PlayAction.formatRemaining(seconds: 3_660), "1h 1m")
        XCTAssertEqual(PlayAction.formatRemaining(seconds: 7_200), "2h 0m")
    }

    func testRemainingTimeIsNeverNegative() {
        XCTAssertEqual(
            PlayAction.remainingText(Fx.progress(current: 4_000, duration: 3_000)), "0m"
        )
    }

    func testNoRemainingTimeWithoutBothHalves() {
        XCTAssertNil(PlayAction.remainingText(Fx.progress(current: 0, duration: 3_000)))
        XCTAssertNil(PlayAction.remainingText(Fx.progress(current: 600, duration: nil)))
        XCTAssertNil(PlayAction.remainingText(nil))
    }

    // MARK: - KI-45

    /// The Play button pads correctly and the badge does not. Same title, two spellings, on purpose.
    func testKI45TheButtonPadsCorrectlyWhileTheBadgeDoesNot() {
        let button = resolve(
            kind: .series,
            watchProgress: Fx.progress(current: 60, duration: 3_060, season: 10, episode: 9)
        )
        XCTAssertEqual(button.label, "Resume S10 • E09 (50m Left)")
        XCTAssertEqual(SeasonEpisodeLabel.episodeBadge(season: 10, episode: 9), "S010:E09")
        XCTAssertEqual(SeasonEpisodeLabel.paddedForButton(9), "09")
        XCTAssertEqual(SeasonEpisodeLabel.paddedForButton(10), "10")
        XCTAssertEqual(SeasonEpisodeLabel.paddedForBadge(9), "09")
        XCTAssertEqual(SeasonEpisodeLabel.paddedForBadge(10), "010")
        XCTAssertEqual(SeasonEpisodeLabel.paddedForBadge(11), "11")
    }
}
