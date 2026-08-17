import Foundation
import ZebraCore

/// **The slice boundary.** Everything Details knows that the player needs, as one value.
///
/// React builds this at five sites with five different field sets (research §5.5) and the differences
/// are not accidents of refactoring — they are what each path means. So this is one function with a
/// `source`, reproducing each field set, each pinned by a test. Nothing under `Player/**` changes; the
/// app-target wiring turns this into the player's own parameter list, which keeps `FeatureDetails` free
/// of the player dependency and compiling on macOS.
public struct PlayerHandoff: Equatable, Sendable {
    public let videoURL: String
    public let title: String
    /// Movie: the version's title. Series: `S{s} · E{e} — "{episode title}"`. Omitted on the
    /// "from beginning" paths, which is React's asymmetry, not ours.
    public let subtitle: String?
    public let poster: String?
    public let backdrop: String?
    public let kind: ContentKind
    public let tmdbId: Int
    public let streamId: Int?
    public let seriesId: Int?
    public let season: Int?
    public let episode: Int?
    public let episodeName: String?
    /// Seconds. `0` means "from the beginning".
    public let initialTimeSeconds: Double

    public init(
        videoURL: String,
        title: String,
        subtitle: String? = nil,
        poster: String? = nil,
        backdrop: String? = nil,
        kind: ContentKind,
        tmdbId: Int,
        streamId: Int? = nil,
        seriesId: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        episodeName: String? = nil,
        initialTimeSeconds: Double = 0
    ) {
        self.videoURL = videoURL
        self.title = title
        self.subtitle = subtitle
        self.poster = poster
        self.backdrop = backdrop
        self.kind = kind
        self.tmdbId = tmdbId
        self.streamId = streamId
        self.seriesId = seriesId
        self.season = season
        self.episode = episode
        self.episodeName = episodeName
        self.initialTimeSeconds = initialTimeSeconds
    }

    /// Which of React's five push sites this is.
    public enum Source: Equatable, Sendable {
        /// The Play button. Resumes.
        case playButton
        /// "Play from Beginning". Drops `subtitle` and `backdrop`, and for a series also `seriesId` and
        /// `episodeName` (`DetailsActionButtons.tsx:263-293`).
        case playFromBeginning
        /// Enter on an episode row. Drops `seriesId` and `streamId`, keeps `subtitle`/`backdrop`, and
        /// **resumes** — see the note on `series(source:…)`, which is where this stopped following React.
        case episodeRow
        /// **Next Episode**, from inside the player. React's widest field set: everything the Play button
        /// sends *plus* the episode's `streamId` (`usePlayerNextEpisode.ts:40-69`), and it resumes — but
        /// only if the remembered position belongs to the episode being started, which for a next episode
        /// it almost never does. Movies never reach it.
        case nextEpisode
    }

    /// The one builder.
    ///
    /// - Parameters:
    ///   - version: the resolved version. A movie takes its `playbackUrl` and `streamId` from here; a
    ///     series takes only its `seriesId`, because the URL comes from the merged episode.
    ///   - episode: required for a series, ignored for a movie.
    ///   - localPosition: the player's crash-recovery buffer, threaded through `ResumeTime`.
    /// - Returns: `nil` when there is nothing playable — no URL, or a series with no episode. The Play
    ///   button is already inert in those states (`PlayAction`), so this is belt and braces.
    public static func make(
        source: Source,
        content: ContentStatic,
        version: ContentVersion?,
        episode: SeasonEpisode?,
        watchProgress: WatchProgress?,
        localPosition: Double? = nil
    ) -> PlayerHandoff? {
        switch content.type {
        case .movie:
            return movie(
                source: source,
                content: content,
                version: version,
                watchProgress: watchProgress,
                localPosition: localPosition
            )
        case .series:
            return series(
                source: source,
                content: content,
                version: version,
                episode: episode,
                watchProgress: watchProgress,
                localPosition: localPosition
            )
        }
    }

    // MARK: -

    private static func movie(
        source: Source,
        content: ContentStatic,
        version: ContentVersion?,
        watchProgress: WatchProgress?,
        localPosition: Double?
    ) -> PlayerHandoff? {
        guard let version, let url = version.playbackUrl, !url.isEmpty else { return nil }
        let streamId: Int? = {
            if case let .stream(id) = version.handle { return id }
            return nil
        }()

        // `.nextEpisode` never reaches here — a movie has no episodes — but it resumes like the Play
        // button if it ever did.
        let fromBeginning = source == .playFromBeginning
        let start = ResumeTime.resolve(
            kind: .movie,
            fromBeginning: fromBeginning,
            localPosition: fromBeginning ? nil : localPosition,
            watchProgress: watchProgress
        ) ?? 0

        return PlayerHandoff(
            videoURL: url,
            title: content.title,
            // "Play from Beginning" sends no subtitle and no backdrop.
            subtitle: source == .playButton ? version.title : nil,
            poster: content.posterPath,
            backdrop: source == .playButton ? content.backdropPath : nil,
            kind: .movie,
            tmdbId: content.tmdbId,
            streamId: streamId,
            initialTimeSeconds: start
        )
    }

    private static func series(
        source: Source,
        content: ContentStatic,
        version: ContentVersion?,
        episode: SeasonEpisode?,
        watchProgress: WatchProgress?,
        localPosition: Double?
    ) -> PlayerHandoff? {
        guard let episode, let url = episode.playbackUrl, !url.isEmpty else { return nil }
        let seriesId: Int? = {
            if case let .series(id) = version?.handle { return id }
            return nil
        }()

        let fromBeginning = source == .playFromBeginning
        let start = ResumeTime.resolve(
            kind: .series,
            season: episode.seasonNumber,
            episode: episode.episodeNumber,
            fromBeginning: fromBeginning,
            localPosition: fromBeginning ? nil : localPosition,
            watchProgress: watchProgress
        ) ?? 0

        let subtitle = "S\(episode.seasonNumber) · E\(episode.episodeNumber) — “\(episode.title)”"

        switch source {
        case .playButton:
            return PlayerHandoff(
                videoURL: url,
                title: content.title,
                subtitle: subtitle,
                poster: content.posterPath,
                backdrop: content.backdropPath,
                kind: .series,
                tmdbId: content.tmdbId,
                // No `streamId` on this path — React omits it (`DetailsActionButtons.tsx:228-251`).
                streamId: nil,
                seriesId: seriesId,
                season: episode.seasonNumber,
                episode: episode.episodeNumber,
                episodeName: episode.title,
                initialTimeSeconds: start
            )

        case .playFromBeginning:
            // No backdrop, no seriesId, no episodeName, no subtitle (`:281-293`).
            return PlayerHandoff(
                videoURL: url,
                title: content.title,
                poster: content.posterPath,
                kind: .series,
                tmdbId: content.tmdbId,
                season: episode.seasonNumber,
                episode: episode.episodeNumber,
                initialTimeSeconds: 0
            )

        case .nextEpisode:
            // The Play button's payload plus the episode's own `streamId`, which React sends here and
            // nowhere else. `start` is `ResumeTime`'s answer for **this** episode, so a next episode the
            // user has never opened begins at 0 without anything having to say so.
            return PlayerHandoff(
                videoURL: url,
                title: content.title,
                subtitle: subtitle,
                poster: content.posterPath,
                backdrop: content.backdropPath,
                kind: .series,
                tmdbId: content.tmdbId,
                streamId: episode.streamId,
                seriesId: seriesId,
                season: episode.seasonNumber,
                episode: episode.episodeNumber,
                episodeName: episode.title,
                initialTimeSeconds: start
            )

        case .episodeRow:
            // **Resumes, where React restarts.** Owner, 2026-08-09: *"I press play on an episode and it
            // doesn't resume, it plays from the start."*
            //
            // React really does restart here, and this really did reproduce it (KI-11 / research Q-11):
            // `EpisodesList.tsx` pushes `initialTime: 0`, and `usePlayerEngine` only seeks when
            // `initialTime > 0`. What it *also* does on that path is call `setPlayerWatchProgress(…)`,
            // and that store is read by `usePlayerNextEpisode` alone — for the **next** episode's start
            // time, never the current one. So the progress is carried to the player and then not used
            // by it, which reads much more like an unfinished path than an intention.
            //
            // The bar this list now draws is what settles it: an episode showing where the user got to,
            // which restarts the moment they press it, is incoherent on its face. `ResumeTime` already
            // refuses to resume an episode the progress does not name, so a row with no bar still
            // starts at 0 — the bar and the seek now say the same thing.
            //
            // Everything else on this path stays React's: subtitle and backdrop kept, `seriesId` and
            // `streamId` dropped.
            return PlayerHandoff(
                videoURL: url,
                title: content.title,
                subtitle: subtitle,
                poster: content.posterPath,
                backdrop: content.backdropPath,
                kind: .series,
                tmdbId: content.tmdbId,
                season: episode.seasonNumber,
                episode: episode.episodeNumber,
                episodeName: episode.title,
                initialTimeSeconds: start
            )
        }
    }
}
