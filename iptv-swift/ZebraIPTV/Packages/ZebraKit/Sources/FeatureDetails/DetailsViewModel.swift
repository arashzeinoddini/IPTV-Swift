import Foundation
import Observation
import ZebraCore
import os

/// Everything the Details screen knows.
///
/// ## What is *not* here
///
/// No decision about which version is default, which episode Play would play, what the Play button says,
/// which tabs exist, or what the player is handed. Every one of those is a pure function in `ZebraCore`
/// or next door in this target, and this class only supplies them with values and stores the answers.
/// **If an `if` about merging or playability appears in this file or in a view, one of those functions
/// has been missed.**
///
/// ## The request plan (S7 §3.6)
///
/// * **Phase 1, parallel on appear:** `/static` (the one request the screen blocks on) and, for signed-in
///   non-guests, `/versions-with-report`. **No third request** — playability, favourite and watch
///   progress are read *synchronously off the cache* by `ContentStatusResolver`, because the cache is
///   warmed once per session by `SessionListsPrefetch` and persisted to disk. There is no
///   `/watch-progress` endpoint call anywhere on this screen, and that is not an omission: it is the
///   design (research §1.3a).
/// * **Phase 2, dependent:** a series with a resolved `.series(seriesId)` handle and real playlist
///   credentials fetches `/seasons` **and** the provider's `get_series_info` in parallel, then
///   `SeasonMerge`. The *merged* value is what is cached.
/// * **On tab focus, once each:** cast & crew, similar. Never prefetched.
/// * **Guests:** none of it. `isPlayable = false`.
@MainActor
@Observable
public final class DetailsViewModel {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "details")

    // MARK: - Identity

    public let tmdbId: Int
    public let kind: ContentKind

    // MARK: - Phase 1

    public private(set) var content: ContentStatic?
    public private(set) var versions: [ContentVersion] = []
    /// **KI-46.** A failed `/static` leaves this `true` forever, so the skeleton never yields — React's
    /// error branch is unreachable for exactly the same reason (`Details.screen.tsx:63-73`). Reproduced
    /// on the owner's D4 ruling; the guard that does it is in `loadStaticData`.
    public private(set) var isLoadingStatic = true
    public private(set) var isLoadingVersions = false

    // MARK: - Phase 2

    public private(set) var seasons: [ContentSeason] = []
    public private(set) var isLoadingSeasons = false

    // MARK: - Status, from the cache

    public private(set) var isPlayable = true
    public private(set) var isFavorite = false
    public private(set) var watchProgress: WatchProgress?
    public private(set) var isTogglingFavorite = false

    // MARK: - Selection — survives a Player round-trip

    /// Reset **only** when `(tmdbId, kind)` changes, which in SwiftUI means "when the destination is
    /// rebuilt for another title". That is what keeps the user's chosen version and season across a trip
    /// through the player, and it is pinned by a test rather than left to the view hierarchy.
    public private(set) var selectedVersionHandle: ContentVersion.Handle?
    public private(set) var selectedSeasonNumber = 1
    /// **A `streamId`, always.** React writes three different kinds of value into the equivalent slot and
    /// its single reader compares against `streamId` (**KI-44**); the name is the guard.
    public private(set) var selectedEpisodeStreamID: Int?

    // MARK: - Tab payloads

    public private(set) var castCrew: CastCrew?
    public private(set) var similar: [SimilarContent]?
    public private(set) var isLoadingCastCrew = false
    public private(set) var isLoadingSimilar = false

    /// Trailer URLs arrive inside `/static`; only their titles are fetched, and only for visible rows.
    public private(set) var trailerMetadata: [String: YouTubeMetadata] = [:]
    /// React's lazy window: 3, then +3 as the list nears its end (`Trailers.tsx:31-54`).
    public private(set) var visibleTrailerCount = trailerPageSize
    public static let trailerPageSize = 3

    // MARK: - Toast

    public private(set) var toast: String?

    // MARK: - Dependencies

    private let contentService: ContentServiceProtocol
    private let providerSeries: ProviderSeriesServiceProtocol
    private let favorites: FavoritesServiceProtocol
    private let youtube: YouTubeMetadataServiceProtocol
    private let queryClient: QueryClient
    private let credentials: PlaylistCredentials?
    public private(set) var gate: AuthSnapshot

    public init(
        tmdbId: Int,
        kind: ContentKind,
        isPlayableHint: Bool? = nil,
        watchProgressHint: WatchProgress? = nil,
        isFavoriteHint: Bool? = nil,
        gate: AuthSnapshot,
        credentials: PlaylistCredentials?,
        contentService: ContentServiceProtocol,
        providerSeries: ProviderSeriesServiceProtocol,
        favorites: FavoritesServiceProtocol,
        youtube: YouTubeMetadataServiceProtocol,
        queryClient: QueryClient
    ) {
        self.tmdbId = tmdbId
        self.kind = kind
        self.isPlayableHint = isPlayableHint
        self.watchProgressHint = watchProgressHint
        self.isFavoriteHint = isFavoriteHint
        self.gate = gate
        self.credentials = credentials
        self.contentService = contentService
        self.providerSeries = providerSeries
        self.favorites = favorites
        self.youtube = youtube
        self.queryClient = queryClient
    }

    private let isPlayableHint: Bool?
    /// The progress the card that opened this screen was already drawing.
    ///
    /// **Not a duplicate of the cache — the answer to a race the cache cannot win.** Progress is resolved
    /// from the shared query cache (`ContentStatusResolver`), which is right, and empty for a beat after
    /// the cache is dropped — every login drops it. The owner opened a film from Continue Watching in that
    /// window and the button said *Play* instead of *Resume*: the position existed on the server, it
    /// existed on the card he pressed, and the only copy this screen consulted was the one that had just
    /// been thrown away.
    ///
    /// Used only when the cache has nothing, exactly like `isPlayableHint`. The cache still wins when it
    /// knows, because it carries `streamId`/`seriesId` and is the newer of the two.
    private let watchProgressHint: WatchProgress?
    private let isFavoriteHint: Bool?
    private var hasAppeared = false

    // MARK: - Derived values the screen reads

    /// The version Play would use.
    public var selectedVersion: ContentVersion? {
        guard let selectedVersionHandle else { return nil }
        return versions.first { $0.handle == selectedVersionHandle }
    }

    /// The episode Play would play.
    public var currentEpisode: SeasonEpisode? {
        EpisodeResolution.current(
            seasons: seasons,
            selectedSeason: selectedSeasonNumber,
            selectedEpisodeStreamID: selectedEpisodeStreamID,
            watchProgress: watchProgress
        )
    }

    public var playAction: PlayActionResult {
        PlayAction.resolve(
            gate: gate,
            isPlayable: isPlayable,
            hasVersion: selectedVersion != nil,
            kind: kind,
            seasonsLoading: isLoadingSeasons,
            watchProgress: watchProgress,
            episode: currentEpisode,
            selectedSeason: selectedSeasonNumber
        )
    }

    public var playSubLine: String? {
        PlayAction.subLine(gate: gate, isPlayable: isPlayable, kind: kind, episode: currentEpisode)
    }

    public var tabs: [DetailsTab] {
        DetailsTabs.resolve(
            kind: kind,
            isPlayable: isPlayable,
            hasVersion: selectedVersion != nil,
            isGuest: gate.isGuest,
            versionsCount: versions.count,
            seasons: seasons,
            seasonsLoading: isLoadingSeasons
        )
    }

    /// "Play from Beginning" exists only with progress, and never for a guest
    /// (`DetailsActionButtons.tsx:405`).
    public var showsPlayFromBeginning: Bool {
        !gate.isGuest && (watchProgress?.isMeaningful ?? false)
    }

    /// The whole-screen skeleton's gate. **KI-46** lives here: a failed `/static` never clears it.
    public var isShowingSkeleton: Bool { isLoadingStatic || content == nil }

    public var trailerURLs: [String] { content?.trailers ?? [] }

    public var visibleTrailerURLs: [String] { Array(trailerURLs.prefix(visibleTrailerCount)) }

    public var season: ContentSeason? {
        seasons.first { $0.seasonNumber == selectedSeasonNumber }
    }

    // MARK: - Appearance

    /// First appearance: Phase 1, then Phase 2.
    public func appear() async {
        readStatusFromCache()
        guard !hasAppeared else { return }
        hasAppeared = true

        async let staticData: Void = loadStaticData()
        async let versionsData: Void = loadVersions()
        _ = await (staticData, versionsData)

        resolveDefaultVersion()
        await loadSeasonsIfNeeded()
    }

    /// Coming back — from the player, or from the Person screen.
    ///
    /// Re-reading the cache is the whole of it, and it is what makes the button say `Resume …` after a
    /// playback round-trip: the player writes the continue-watching row and the per-title entry on exit,
    /// and this reads them back. No request.
    public func reappear() {
        readStatusFromCache()
    }

    /// The session changed while this screen was up — a mid-session login, a playlist arriving, a
    /// subscription renewed.
    ///
    /// ⚠️ **The gate used to be frozen at construction**, and `DetailsScreenHost` builds the model once in
    /// a `.task`. So a screen opened in the seconds between "the token arrived" and "the selected playlist
    /// finished loading" kept `hasPlaylist == false` for as long as it stayed open, and `PlayAction`'s
    /// third rung answered *Manage your playlists* to a user who has one. The owner hit it by signing back
    /// in from the profile screen: log out, sign in, open a title, and the Play button asks for a playlist
    /// that is already there.
    ///
    /// `readStatusFromCache` is re-run because `isPlayable` is derived from `gate.isGuest` — a stale gate
    /// leaves a stale answer behind it.
    public func updateGate(_ snapshot: AuthSnapshot) {
        guard gate != snapshot else { return }
        gate = snapshot
        readStatusFromCache()
    }

    // MARK: - Status

    /// `isPlayable` / `isFavorite` / `watchProgress`, in the priority order of S7 §3.6.
    private func readStatusFromCache() {
        let status = ContentStatusResolver.status(tmdbId: tmdbId, kind: kind, in: queryClient.cache)

        if let cached = status.isPlayable {
            // The cache knows this title: both flags come from it.
            isPlayable = cached
            isFavorite = status.isFavorite
        } else {
            isPlayable = isPlayableHint ?? true
            isFavorite = isFavoriteHint ?? false
        }
        if gate.isGuest { isPlayable = false }

        // Rung 4: an empty versions list overrides everything above (`VersionSelection` rung 2).
        if !isLoadingVersions, hasLoadedVersions, versions.isEmpty { isPlayable = false }

        // The cache first, then the card that opened the screen — see `watchProgressHint`.
        watchProgress = status.watchProgress ?? watchProgressHint

        // **A diagnostic, because two rungs print one string.** `PlayAction`'s third rung
        // (`!hasPlaylist || playlistExpired`) and its fourth (`!isPlayable`) both say *Manage your
        // playlists*, so a screenshot cannot tell them apart — and the two have nothing to do with each
        // other. The third is ours and reads the session; the fourth is React's and reads the cache and
        // the versions list. The owner has reported this message twice with a working playlist, and
        // guessing which rung it was has cost two rounds.
        print("🎬 [DETAILS] guest=\(gate.isGuest) sub=\(gate.subscriptionActive) "
              + "hasPlaylist=\(gate.hasPlaylist) expired=\(gate.playlistExpired) "
              + "isPlayable=\(isPlayable) cacheKnew=\(status.isPlayable != nil) "
              + "versions=\(versions.count) loaded=\(hasLoadedVersions) → \(playAction.label)")
    }

    private var hasLoadedVersions = false

    // MARK: - Phase 1

    private func loadStaticData() async {
        isLoadingStatic = true
        do {
            let value: ContentStatic = try await queryClient.fetch(
                DetailsQueryKeys.staticData(kind: kind, tmdbId: tmdbId),
                options: DetailsQueryKeys.dayLong
            ) { [contentService, tmdbId, kind] in
                try await contentService.staticData(tmdbId: tmdbId, kind: kind)
            }
            content = value
            isLoadingStatic = false
        } catch {
            // **KI-46, deliberately.** `isLoadingStatic` stays `true`, so `isShowingSkeleton` stays true
            // and the screen shimmers forever with no message and no retry — React's behaviour, whose
            // error branch sits *after* an early return it can never get past. Owner ruling D4:
            // reproduce, do not fix. The one improvement is that it is logged.
            Self.logger.error(
                "details /static failed for \(self.tmdbId): \(error.localizedDescription, privacy: .public) — KI-46: the skeleton stays up"
            )
        }
    }

    private func loadVersions() async {
        // Guests get no versions request at all (`useDetailsContent.ts:81`).
        guard !gate.isGuest else { return }
        isLoadingVersions = true
        defer { isLoadingVersions = false }
        do {
            versions = try await queryClient.fetch(
                DetailsQueryKeys.versions(kind: kind, tmdbId: tmdbId),
                options: DetailsQueryKeys.dayLong
            ) { [contentService, tmdbId, kind] in
                try await contentService.versions(tmdbId: tmdbId, kind: kind)
            }
            hasLoadedVersions = true
        } catch {
            Self.logger.debug("details /versions failed for \(self.tmdbId)")
        }
    }

    private func resolveDefaultVersion() {
        let outcome = VersionSelection.resolveDefault(
            versions: versions,
            watchProgress: watchProgress,
            existingSelection: selectedVersionHandle
        )
        selectedVersionHandle = outcome.version?.handle ?? selectedVersionHandle
        if let override = outcome.isPlayableOverride { isPlayable = override }

        // A series whose progress names a season and an episode opens on them
        // (`useDetailsContent.ts:231-246`).
        if kind == .series, let progress = watchProgress, let season = progress.season, progress.episode != nil {
            selectedSeasonNumber = season
            selectedEpisodeStreamID = progress.streamId
        }
    }

    // MARK: - Phase 2 — the merge

    private func loadSeasonsIfNeeded() async {
        guard kind == .series, !gate.isGuest else { return }
        guard case let .series(seriesId)? = selectedVersionHandle else { return }
        guard let credentials else {
            // No usable playlist. React lands in the same place — `seasons: []`, silently (**KI-47**).
            return
        }

        isLoadingSeasons = true
        defer { isLoadingSeasons = false }

        do {
            seasons = try await queryClient.fetch(
                DetailsQueryKeys.seasons(
                    tmdbId: tmdbId, seriesId: seriesId, providerUrl: credentials.normalizedProviderUrl
                ),
                options: DetailsQueryKeys.dayLong
            ) { [contentService, providerSeries, tmdbId] in
                // Both halves in parallel; the merge runs *inside* the query function, so the cached
                // value is the merged list (research §2).
                async let tmdb = contentService.seasons(tmdbId: tmdbId)
                async let provider = Self.providerInfo(
                    providerSeries, seriesId: seriesId, credentials: credentials
                )
                return SeasonMerge.merge(
                    tmdb: (try? await tmdb) ?? [],
                    provider: await provider,
                    credentials: credentials
                )
            }
        } catch {
            Self.logger.debug("details seasons failed for \(self.tmdbId)")
            seasons = []
        }

        // The season the user lands on has to exist. After a version switch the previous season number
        // may be gone, and a tab list with nothing selected would leave the right panel empty.
        if !seasons.contains(where: { $0.seasonNumber == selectedSeasonNumber }),
           let first = seasons.first {
            selectedSeasonNumber = first.seasonNumber
        }
    }

    /// **KI-47.** A provider outage, three exhausted retries, and "this provider does not carry the
    /// series" all become the same `nil`, which `SeasonMerge` turns into zero seasons with no message.
    /// `ProviderSeriesError.unavailable` is *typed* distinctly so a future slice can tell them apart —
    /// but nothing tells them apart today, on purpose.
    private nonisolated static func providerInfo(
        _ service: ProviderSeriesServiceProtocol,
        seriesId: Int,
        credentials: PlaylistCredentials
    ) async -> ProviderSeriesInfo? {
        try? await service.seriesInfo(seriesId: seriesId, credentials: credentials)
    }

    // MARK: - Version re-selection

    /// React's order, and React's silence (**KI-48**).
    ///
    /// 1. write the local selection — which clears the seasons, so the tabs fall back to their shimmer;
    /// 2. the caller moves focus to Play (it owns `@FocusState`);
    /// 3. fire the POST;
    /// 4. patch the cached versions array;
    /// 5. show the toast.
    ///
    /// Steps 3 and 5 are **not** ordered against each other in React: the toast is shown before the
    /// request resolves and a failure is never surfaced — no rollback, no error toast. Reproduced.
    public func select(_ version: ContentVersion) async {
        guard version.handle != selectedVersionHandle else { return }

        selectedVersionHandle = version.handle
        seasons = []
        selectedSeasonNumber = 1
        selectedEpisodeStreamID = nil

        // KI-48 — the toast fires now, not after the request.
        toast = DetailsStrings.versionSwitched(to: version.title)

        // The optimistic patch. React writes it under a numeric id while the query reads a string one, so
        // it lands on nothing (**KI-43**); our `QueryKey` components are all `String`, so this one lands.
        // That difference is *not* faked back in — the reproduced thing would be a stale `isSelected`
        // reverting the user's choice on a later visit, which is a defect, not a behaviour.
        versions = versions.map { $0.selecting(version.handle) }
        try? queryClient.mutate(
            forKey: DetailsQueryKeys.versions(kind: kind, tmdbId: tmdbId),
            as: [ContentVersion].self
        ) { cached in
            cached = cached.map { $0.selecting(version.handle) }
        }

        async let seasonsReload: Void = loadSeasonsIfNeeded()

        do {
            try await contentService.selectVersion(
                SelectVersionRequest(tmdbId: tmdbId, type: kind, handle: version.handle)
            )
        } catch {
            // KI-48: silent. The local UI keeps the new version and the server keeps the old one.
            Self.logger.error(
                "select-version failed for \(self.tmdbId) — KI-48: not surfaced to the user"
            )
        }

        await seasonsReload
    }

    public func dismissToast() { toast = nil }

    // MARK: - Season / episode selection

    /// Focusing a season tab selects it — there is no Enter handler, in either app.
    public func selectSeason(_ number: Int) {
        guard selectedSeasonNumber != number else { return }
        selectedSeasonNumber = number
        selectedEpisodeStreamID = nil
    }

    public func selectEpisode(_ episode: SeasonEpisode) {
        selectedEpisodeStreamID = episode.streamId
    }

    // MARK: - Favourites

    /// Optimistic, with a rollback the web app also has (`DetailsActionButtons.tsx:324-346`).
    public func toggleFavorite() async {
        guard !gate.isGuest, !isTogglingFavorite else { return }
        let previous = isFavorite
        isFavorite.toggle()
        isTogglingFavorite = true
        defer { isTogglingFavorite = false }

        do {
            let target = FavoriteToggleTarget(tmdbId: tmdbId, type: kind.rawValue)
            isFavorite = try await favorites.toggle(target)
        } catch {
            isFavorite = previous
        }
    }

    // MARK: - Tab payloads, fetched on focus

    public func loadCastCrewIfNeeded() async {
        guard castCrew == nil, !isLoadingCastCrew else { return }
        isLoadingCastCrew = true
        defer { isLoadingCastCrew = false }
        castCrew = try? await queryClient.fetch(
            DetailsQueryKeys.castCrew(kind: kind, tmdbId: tmdbId)
        ) { [contentService, tmdbId, kind] in
            try await contentService.castCrew(tmdbId: tmdbId, kind: kind)
        }
    }

    public func loadSimilarIfNeeded() async {
        guard similar == nil, !isLoadingSimilar else { return }
        isLoadingSimilar = true
        defer { isLoadingSimilar = false }
        similar = try? await queryClient.fetch(
            DetailsQueryKeys.similar(kind: kind, tmdbId: tmdbId)
        ) { [contentService, tmdbId, kind] in
            try await contentService.similar(tmdbId: tmdbId, kind: kind)
        }
    }

    // MARK: - Trailers

    public func loadTrailerMetadataIfNeeded(url: String) async {
        guard trailerMetadata[url] == nil else { return }
        let metadata: YouTubeMetadata? = try? await queryClient.fetch(
            DetailsQueryKeys.trailerMetadata(url: url),
            options: DetailsQueryKeys.dayLong
        ) { [youtube] in
            try await youtube.metadata(for: url)
        }
        guard let metadata else { return }
        trailerMetadata[url] = metadata
    }

    /// The row at `index` came into view; extend the window if it is near the end.
    public func trailerRowAppeared(index: Int) {
        guard visibleTrailerCount < trailerURLs.count, index >= visibleTrailerCount - 1 else { return }
        visibleTrailerCount = min(trailerURLs.count, visibleTrailerCount + Self.trailerPageSize)
    }

    // MARK: - Playing

    public func handoff(source: PlayerHandoff.Source, episode: SeasonEpisode? = nil) -> PlayerHandoff? {
        guard let content else { return nil }
        return PlayerHandoff.make(
            source: source,
            content: content,
            version: selectedVersion,
            episode: episode ?? currentEpisode,
            watchProgress: watchProgress
        )
    }
}
