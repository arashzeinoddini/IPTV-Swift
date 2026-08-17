import XCTest
import ZebraCore
@testable import FeatureDetails

/// The session can change while this screen is open, and the screen has to notice.
///
/// `DetailsScreenHost` builds its model once, in a `.task`. The gate used to be whatever
/// `session.authSnapshot()` returned at that instant and was never read again — so a title opened in the
/// seconds between "the token arrived" and "the selected playlist finished loading" kept
/// `hasPlaylist == false` for as long as it stayed open, and `PlayAction`'s third rung answered *Manage
/// your playlists* to a user who has one.
///
/// The owner found it by signing back in from the profile screen: log out, sign in, open a title, and the
/// Play button asks for a playlist that is already there.
@MainActor
final class DetailsGateFreshnessTests: XCTestCase {

    private let credentials = PlaylistCredentials(
        providerUrl: "http://example.com", username: "u", password: "p"
    )

    private func makeModel(gate: AuthSnapshot) -> DetailsViewModel {
        DetailsViewModel(
            tmdbId: 550,
            kind: .movie,
            gate: gate,
            credentials: credentials,
            contentService: ContentServiceStub(),
            providerSeries: ProviderSeriesServiceStub(),
            favorites: FavoritesServiceStub(),
            youtube: YouTubeMetadataServiceStub(),
            queryClient: DetailsTestQueryClient.make()
        )
    }

    // MARK: - The reported bug

    /// A playlist renewed after the screen opened turns the call to action back into Play.
    ///
    /// Expiry rather than `hasPlaylist`, because a missing-playlist *flag* no longer refuses on its own —
    /// see `PlayActionTests.testAMissingPlaylistFlagAloneDoesNotRefuseAPlayableTitle`.
    func testARenewedPlaylistAfterTheScreenOpenedIsNoticed() {
        let model = makeModel(gate: Fx.gate(playlistExpired: true))
        XCTAssertEqual(model.playAction.label, DetailsStrings.managePlaylists)

        model.updateGate(Fx.gate())

        XCTAssertNotEqual(model.playAction.label, DetailsStrings.managePlaylists)
    }

    /// Signing in while the screen is up stops it asking a guest to add a playlist.
    func testSigningInWhileTheScreenIsUpIsNoticed() {
        let model = makeModel(gate: Fx.gate(isGuest: true))
        XCTAssertEqual(model.playAction.label, DetailsStrings.addFirstPlaylist)

        model.updateGate(Fx.gate())

        XCTAssertNotEqual(model.playAction.label, DetailsStrings.addFirstPlaylist)
    }

    /// And a subscription renewed elsewhere.
    func testARenewedSubscriptionIsNoticed() {
        let model = makeModel(gate: Fx.gate(subscriptionActive: false))
        XCTAssertEqual(model.playAction.label, DetailsStrings.subscribeToWatch)

        model.updateGate(Fx.gate())

        XCTAssertNotEqual(model.playAction.label, DetailsStrings.subscribeToWatch)
    }

    // MARK: - It works in both directions

    /// Logging out while a title is open must take Play away, not leave it there to fail.
    ///
    /// The signed-in side asserts the *absence* of a call to action rather than `.play`: no version has
    /// been resolved in this fixture, so the button is legitimately `Loading…` — which is still a button
    /// that will play, and the thing under test is that it is not asking for an account.
    func testLoggingOutWhileTheScreenIsUpTakesPlayAway() {
        let model = makeModel(gate: Fx.gate())
        XCTAssertNotEqual(model.playAction.route, .playlists)

        model.updateGate(Fx.gate(isGuest: true))

        XCTAssertEqual(model.playAction.route, .playlists)
        XCTAssertEqual(model.playAction.label, DetailsStrings.addFirstPlaylist)
    }

    /// `isPlayable` is derived from `gate.isGuest`, so a gate change has to re-resolve it — a stale gate
    /// would otherwise leave a stale answer behind it.
    func testBecomingAGuestMakesTheTitleUnplayable() {
        let model = makeModel(gate: Fx.gate())
        XCTAssertTrue(model.isPlayable)

        model.updateGate(Fx.gate(isGuest: true))

        XCTAssertFalse(model.isPlayable)
    }

    // MARK: - Cheapness

    /// The host hands over a snapshot on every session change, and most of them are the same one. An
    /// unchanged gate must not re-run the cache read.
    func testAnUnchangedGateIsIgnored() {
        let gate = Fx.gate()
        let model = makeModel(gate: gate)

        let before = model.playAction

        model.updateGate(gate)

        XCTAssertEqual(model.gate, gate)
        XCTAssertEqual(model.playAction, before)
    }
}

/// The resume position the card already had.
///
/// Progress is resolved from the shared query cache, which is right — and empty for a beat after the cache
/// is dropped, which every login does. The owner opened a film from Continue Watching in that window and
/// the button said *Play* instead of *Resume*: the position existed on the server, it existed on the card
/// he pressed, and the only copy this screen consulted was the one that had just been thrown away.
@MainActor
final class DetailsWatchProgressHintTests: XCTestCase {

    private let credentials = PlaylistCredentials(
        providerUrl: "http://example.com", username: "u", password: "p"
    )

    private func makeModel(
        hint: WatchProgress?,
        client: QueryClient? = nil
    ) -> DetailsViewModel {
        DetailsViewModel(
            tmdbId: 550,
            kind: .movie,
            isPlayableHint: true,
            watchProgressHint: hint,
            gate: Fx.gate(),
            credentials: credentials,
            contentService: ContentServiceStub(),
            providerSeries: ProviderSeriesServiceStub(),
            favorites: FavoritesServiceStub(),
            youtube: YouTubeMetadataServiceStub(),
            queryClient: client ?? DetailsTestQueryClient.make()
        )
    }

    private let halfway = WatchProgress(current: 3_600, duration: 7_200)

    /// **The reported bug.** A cold cache used to mean no progress at all.
    ///
    /// `reappear()` because that is what resolves the status — the screen reads it on appearance, not in
    /// `init`, and it is also the call the player's dismissal makes.
    func testTheCardsProgressIsUsedWhenTheCacheHasNone() {
        let model = makeModel(hint: halfway)

        model.reappear()

        XCTAssertEqual(model.watchProgress?.current, 3_600)
    }

    /// No hint and no cache is still no progress — the hint adds a source, it does not invent one.
    func testWithoutAHintThereIsStillNoProgress() {
        let model = makeModel(hint: nil)

        model.reappear()

        XCTAssertNil(model.watchProgress)
        XCTAssertFalse(model.playAction.label.hasPrefix("Resume"))
    }

    /// **The cache wins when it knows.** It is the newer of the two and it carries `streamId`/`seriesId`,
    /// which `VersionSelection`'s third rung needs to resume on the right version.
    func testTheCacheOutranksTheHint() throws {
        let client = DetailsTestQueryClient.make()
        try client.cache.setValue(
            WatchProgress(current: 60, duration: 7_200, streamId: 4242),
            forKey: ContentStatusResolver.watchProgressKey(tmdbId: 550, kind: .movie),
            updatedAt: Date()
        )

        let model = makeModel(hint: halfway, client: client)
        model.reappear()

        XCTAssertEqual(model.watchProgress?.current, 60)
        XCTAssertEqual(model.watchProgress?.streamId, 4242)
    }
}
