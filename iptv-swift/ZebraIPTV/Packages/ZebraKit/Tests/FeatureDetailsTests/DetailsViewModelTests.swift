import XCTest
import ZebraCore
@testable import FeatureDetails

@MainActor
final class DetailsViewModelTests: XCTestCase {

    private let credentials = PlaylistCredentials(
        providerUrl: "http://provider.example/", username: "u", password: "p"
    )

    private func makeModel(
        kind: ContentKind = .movie,
        gate: AuthSnapshot = Fx.gate(),
        credentials: PlaylistCredentials? = nil,
        content: ContentServiceStub,
        provider: ProviderSeriesServiceStub? = nil,
        favorites: FavoritesServiceStub? = nil,
        youtube: YouTubeMetadataServiceStub? = nil,
        client: QueryClient? = nil,
        isPlayableHint: Bool? = nil,
        isFavoriteHint: Bool? = nil
    ) -> DetailsViewModel {
        DetailsViewModel(
            tmdbId: 550,
            kind: kind,
            isPlayableHint: isPlayableHint,
            isFavoriteHint: isFavoriteHint,
            gate: gate,
            credentials: credentials ?? self.credentials,
            contentService: content,
            providerSeries: provider ?? ProviderSeriesServiceStub(),
            favorites: favorites ?? FavoritesServiceStub(),
            youtube: youtube ?? YouTubeMetadataServiceStub(),
            queryClient: client ?? DetailsTestQueryClient.make()
        )
    }

    private func providerInfo(seasons: [String: [Int]]) -> ProviderSeriesInfo {
        let json = seasons.mapValues { numbers in
            numbers.map { """
            {"id":"\(5000 + $0)","episode_num":\($0),"title":"Provider \($0)","container_extension":"mkv"}
            """ }.joined(separator: ",")
        }
        let body = json.map { "\"\($0.key)\":[\($0.value)]" }.joined(separator: ",")
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(
            ProviderSeriesInfo.self, from: Data("{\"episodes\":{\(body)}}".utf8)
        )
    }

    // MARK: - Phase 1

    func testAMovieMakesExactlyTwoRequestsAndNoWatchProgressRequest() async {
        let service = ContentServiceStub()
        service.versionsResult = .success([Fx.movieVersion()])
        let model = makeModel(content: service)

        await model.appear()

        XCTAssertEqual(service.staticCalls, [550])
        XCTAssertEqual(service.versionsCalls, [550])
        XCTAssertTrue(service.seasonsCalls.isEmpty)
        // There is no watch-progress endpoint on `ContentServiceProtocol` at all — the value comes from
        // the cache the session prefetch warms (S7 §2.1). This asserts the *shape* of that decision.
        XCTAssertTrue(service.castCrewCalls.isEmpty, "cast & crew is fetched on tab focus, never on appear")
        XCTAssertTrue(service.similarCalls.isEmpty)
    }

    func testGuestsMakeNoVersionsSeasonsOrProviderRequestAndAreNeverPlayable() async {
        let service = ContentServiceStub()
        service.staticResult = .success(Fx.content(kind: .series))
        let provider = ProviderSeriesServiceStub()
        let model = makeModel(kind: .series, gate: Fx.gate(isGuest: true), content: service, provider: provider)

        await model.appear()

        XCTAssertEqual(service.staticCalls, [550])
        XCTAssertTrue(service.versionsCalls.isEmpty)
        XCTAssertTrue(service.seasonsCalls.isEmpty)
        XCTAssertTrue(provider.calls.isEmpty)
        XCTAssertFalse(model.isPlayable)
        XCTAssertEqual(model.playAction.label, "Add your first playlist")
    }

    /// `VersionSelection` rung 2: loaded and empty is a stronger statement than "not playable yet".
    func testAnEmptyVersionsPayloadFlipsIsPlayableFalse() async {
        let service = ContentServiceStub()
        service.versionsResult = .success([])
        let model = makeModel(content: service, isPlayableHint: true)

        await model.appear()

        XCTAssertFalse(model.isPlayable)
        XCTAssertNil(model.selectedVersion)
        XCTAssertEqual(model.playAction.label, "Manage your playlists")
    }

    func testTheDefaultVersionIsTheOneTheServerMarkedSelected() async {
        let service = ContentServiceStub()
        service.versionsResult = .success([
            Fx.movieVersion(streamId: 1, title: "A"),
            Fx.movieVersion(streamId: 2, title: "B", isSelected: true)
        ])
        let model = makeModel(content: service)

        await model.appear()

        XCTAssertEqual(model.selectedVersion?.handle, .stream(2))
    }

    /// **KI-46, pinned.** A failed `/static` leaves the skeleton up forever — no message, no retry.
    /// If this test ever fails because someone added an error state, that is a *fix*, and it needs the
    /// owner's ruling first.
    func testKI46AFailedStaticRequestLeavesTheSkeletonUpForever() async {
        let service = ContentServiceStub()
        service.staticResult = .failure(ContentServiceError.unsuccessful(message: "boom"))
        let model = makeModel(content: service)

        await model.appear()

        XCTAssertNil(model.content)
        XCTAssertTrue(model.isShowingSkeleton)
    }

    // MARK: - Phase 2

    func testASeriesMergesTheProviderAndTmdbHalvesAndCachesTheResult() async {
        let service = ContentServiceStub()
        service.staticResult = .success(Fx.content(kind: .series, runtime: nil))
        service.versionsResult = .success([Fx.seriesVersion(seriesId: 77)])
        service.seasonsResult = .success([Fx.season(1)])
        let provider = ProviderSeriesServiceStub()
        provider.result = .success(providerInfo(seasons: ["1": [1, 2]]))
        let client = DetailsTestQueryClient.make()
        let model = makeModel(kind: .series, content: service, provider: provider, client: client)

        await model.appear()

        XCTAssertEqual(provider.calls, [77])
        XCTAssertEqual(model.seasons.map(\.seasonNumber), [1])
        XCTAssertEqual(model.seasons.first?.episodes.count, 2)
        // The *merged* value is what is cached, under the (tmdbId, seriesId, providerUrl) key.
        let key = DetailsQueryKeys.seasons(tmdbId: 550, seriesId: 77, providerUrl: "http://provider.example")
        XCTAssertNotNil(try? client.cache.value(forKey: key, as: [ContentSeason].self) ?? nil)
    }

    /// **KI-47.** A provider that cannot be reached, three exhausted retries and "not carried" all end
    /// here: zero seasons, no message.
    func testKI47AProviderFailureIsIndistinguishableFromNotCarryingTheSeries() async {
        let service = ContentServiceStub()
        service.staticResult = .success(Fx.content(kind: .series))
        service.versionsResult = .success([Fx.seriesVersion(seriesId: 77)])
        service.seasonsResult = .success([Fx.season(1)])
        let provider = ProviderSeriesServiceStub()
        provider.result = .failure(ProviderSeriesError.unavailable)
        let model = makeModel(kind: .series, content: service, provider: provider)

        await model.appear()

        XCTAssertTrue(model.seasons.isEmpty)
        XCTAssertEqual(model.playAction.label, "No episodes available")
        XCTAssertEqual(model.playSubLine, "Episode not available in this version. Choose another version.")
    }

    func testASeriesWithNoUsablePlaylistNeverCallsTheProvider() async {
        let service = ContentServiceStub()
        service.staticResult = .success(Fx.content(kind: .series))
        service.versionsResult = .success([Fx.seriesVersion(seriesId: 77)])
        let provider = ProviderSeriesServiceStub()
        let model = makeModel(kind: .series, credentials: nil, content: service, provider: provider)
        // `credentials: nil` is what `PlaylistCredentials(playlist)` returns for a blank playlist.
        _ = model

        let bare = DetailsViewModel(
            tmdbId: 550, kind: .series, gate: Fx.gate(), credentials: nil,
            contentService: service, providerSeries: provider,
            favorites: FavoritesServiceStub(), youtube: YouTubeMetadataServiceStub(),
            queryClient: DetailsTestQueryClient.make()
        )
        await bare.appear()

        XCTAssertTrue(provider.calls.isEmpty)
        XCTAssertTrue(bare.seasons.isEmpty)
    }

    // MARK: - Version re-selection

    func testAVersionSwitchClearsTheSeasonsAndReKeysTheSeasonsQuery() async {
        let service = ContentServiceStub()
        service.staticResult = .success(Fx.content(kind: .series))
        service.versionsResult = .success([
            Fx.seriesVersion(seriesId: 77, isSelected: true),
            Fx.seriesVersion(seriesId: 88, title: "Backup")
        ])
        service.seasonsResult = .success([Fx.season(1)])
        let provider = ProviderSeriesServiceStub()
        provider.result = .success(providerInfo(seasons: ["1": [1]]))
        let model = makeModel(kind: .series, content: service, provider: provider)
        await model.appear()
        XCTAssertEqual(provider.calls, [77])

        await model.select(Fx.seriesVersion(seriesId: 88, title: "Backup"))

        XCTAssertEqual(model.selectedVersionHandle, .series(88))
        XCTAssertEqual(provider.calls, [77, 88], "the merge re-runs against the new provider series id")
        XCTAssertEqual(model.selectedSeasonNumber, 1)
        XCTAssertNil(model.selectedEpisodeStreamID)
    }

    /// **KI-48, pinned.** The toast fires before the request and a failure is never surfaced: no
    /// rollback, no error toast, client and server left disagreeing.
    ///
    /// ⚠️ S7 §6 asks for a test named "a failed `selectVersion` rolls back", which contradicts §3.6 and
    /// the KI-48 ledger. The ledger wins — a rollback would be a *fix*, and D4 says reproduce.
    func testKI48AFailedVersionSwitchIsSilentAndIsNotRolledBack() async {
        let service = ContentServiceStub()
        service.versionsResult = .success([
            Fx.movieVersion(streamId: 1, title: "A", isSelected: true),
            Fx.movieVersion(streamId: 2, title: "B")
        ])
        service.selectVersionError = ContentServiceError.unsuccessful(message: "nope")
        let model = makeModel(content: service)
        await model.appear()

        await model.select(Fx.movieVersion(streamId: 2, title: "B"))

        XCTAssertEqual(model.selectedVersionHandle, .stream(2), "the local choice stands")
        XCTAssertEqual(model.toast, "Version switched to: B", "…and the success toast was already shown")
        XCTAssertEqual(service.selectVersionCalls.count, 1)
    }

    /// **KI-43's other half.** React writes the optimistic patch under a numeric id while the query reads
    /// a string one, so it lands on nothing. Our `QueryKey` components are all `String`, so it lands —
    /// which is why the React-visible symptom (the version reverting when you come back to the title)
    /// does not reproduce. Noted rather than faked.
    func testTheSelectVersionCachePatchLandsOnTheEntryTheQueryReads() async {
        let service = ContentServiceStub()
        service.versionsResult = .success([
            Fx.movieVersion(streamId: 1, title: "A", isSelected: true),
            Fx.movieVersion(streamId: 2, title: "B")
        ])
        let client = DetailsTestQueryClient.make()
        let model = makeModel(content: service, client: client)
        await model.appear()

        await model.select(Fx.movieVersion(streamId: 2, title: "B"))

        let cached = try? client.cache.value(
            forKey: DetailsQueryKeys.versions(kind: .movie, tmdbId: 550), as: [ContentVersion].self
        ) ?? nil
        XCTAssertEqual(cached?.first(where: \.isSelected)?.handle, .stream(2))
    }

    // MARK: - The Player round-trip

    /// The selection survives the screen coming back, and the button switches to `Resume …` because the
    /// player wrote the per-title watch-progress entry the resolver reads.
    func testTheSelectionSurvivesAPlayerRoundTripAndResumeAppears() async throws {
        let service = ContentServiceStub()
        service.versionsResult = .success([
            Fx.movieVersion(streamId: 1, title: "A", isSelected: true),
            Fx.movieVersion(streamId: 2, title: "B")
        ])
        let client = DetailsTestQueryClient.make()
        let model = makeModel(content: service, client: client)
        await model.appear()
        await model.select(Fx.movieVersion(streamId: 2, title: "B"))

        // What the player does on exit.
        try client.cache.setValue(
            WatchProgress(current: 600, duration: 3_000, streamId: 2),
            forKey: ContentStatusResolver.watchProgressKey(tmdbId: 550, kind: .movie),
            updatedAt: Date(),
            gcTime: 86_400,
            persist: false
        )

        model.reappear()

        XCTAssertEqual(model.selectedVersionHandle, .stream(2), "the chosen version is not reset")
        XCTAssertEqual(model.playAction.label, "Resume (40m Left)")
        XCTAssertTrue(model.showsPlayFromBeginning)
    }

    // MARK: - Favourites

    func testFavouriteIsOptimisticAndRollsBackOnFailure() async {
        let service = ContentServiceStub()
        let favorites = FavoritesServiceStub()
        favorites.result = .failure(ContentServiceError.unsuccessful(message: "offline"))
        let model = makeModel(content: service, favorites: favorites)
        await model.appear()
        XCTAssertFalse(model.isFavorite)

        await model.toggleFavorite()

        XCTAssertFalse(model.isFavorite, "a failed toggle returns to where it was")
        XCTAssertEqual(favorites.calls.count, 1)
    }

    func testGuestsHaveNoFavouriteButtonAndCannotToggle() async {
        let service = ContentServiceStub()
        let favorites = FavoritesServiceStub()
        let model = makeModel(gate: Fx.gate(isGuest: true), content: service, favorites: favorites)
        await model.appear()

        await model.toggleFavorite()

        XCTAssertTrue(favorites.calls.isEmpty)
    }

    // MARK: - Tab payloads

    func testCastCrewAndSimilarAreFetchedOnceEachAndOnlyOnDemand() async {
        let service = ContentServiceStub()
        let model = makeModel(content: service)
        await model.appear()
        XCTAssertTrue(service.castCrewCalls.isEmpty)

        await model.loadCastCrewIfNeeded()
        await model.loadCastCrewIfNeeded()
        await model.loadSimilarIfNeeded()
        await model.loadSimilarIfNeeded()

        XCTAssertEqual(service.castCrewCalls, [550])
        XCTAssertEqual(service.similarCalls, [550])
    }

    // MARK: - Trailers

    func testTheTrailerWindowStartsAtThreeAndGrowsByThree() async {
        let service = ContentServiceStub()
        service.staticResult = .success(
            ContentStatic(
                tmdbId: 550, type: .movie, title: "Fight Club",
                trailers: (1...8).map { "https://youtu.be/id\($0)" }
            )
        )
        let model = makeModel(content: service)
        await model.appear()

        XCTAssertEqual(model.visibleTrailerURLs.count, 3)
        model.trailerRowAppeared(index: 2)
        XCTAssertEqual(model.visibleTrailerURLs.count, 6)
        model.trailerRowAppeared(index: 5)
        XCTAssertEqual(model.visibleTrailerURLs.count, 8, "clamped to what there is")
        model.trailerRowAppeared(index: 7)
        XCTAssertEqual(model.visibleTrailerURLs.count, 8)
    }
}
