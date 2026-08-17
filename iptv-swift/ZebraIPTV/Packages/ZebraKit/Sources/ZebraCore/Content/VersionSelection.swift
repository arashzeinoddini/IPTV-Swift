import Foundation

/// Which version of a title is the active one, and which episode Play will play.
///
/// Both are pure functions of values the screen already holds, and both have a priority ladder whose
/// *order* is the whole behaviour — so both are here, in `ZebraCore`, with a test per rung, rather
/// than inline in a view model where the order would be a matter of reading comprehension.
///
/// Source: `useDetailsContent.ts:177-215` (versions) and `DetailsActionButtons.tsx:64-86` (episode).
public enum VersionSelection {

    public struct Outcome: Equatable, Sendable {
        public let version: ContentVersion?
        /// Non-nil only in the empty-list case, where the screen must be forced un-playable.
        public let isPlayableOverride: Bool?

        public init(version: ContentVersion?, isPlayableOverride: Bool? = nil) {
            self.version = version
            self.isPlayableOverride = isPlayableOverride
        }
    }

    /// - Parameters:
    ///   - versions: `GET …/versions-with-report`, in server order.
    ///   - watchProgress: whatever `ContentStatusResolver` found in the cache. Its `streamId` /
    ///     `seriesId` are what rung 3 matches on; the feed-row shape carries neither, so a title
    ///     known only from a continue-watching card falls through to rung 4. That is React's
    ///     behaviour too, for the same reason.
    ///   - existingSelection: what the user (or a previous run of this function) already chose.
    public static func resolveDefault(
        versions: [ContentVersion],
        watchProgress: WatchProgress?,
        existingSelection: ContentVersion.Handle?
    ) -> Outcome {
        // Rung 1. A selection already exists — never overwrite it.
        //
        // This is the rung that makes the screen feel stable: it is why the chosen version survives a
        // trip through the player (the screen is torn down and rebuilt, but the selection is not),
        // and why an arriving versions payload cannot yank the list out from under a user who just
        // picked something. React guards on exactly this (`useDetailsContent.ts:188-191`).
        if let existingSelection {
            return Outcome(version: versions.first { $0.handle == existingSelection })
        }

        // Rung 2. Loaded and empty means "no copy of this title in any of your playlists", which is a
        // stronger statement than "not playable yet" — the screen must stop offering a Play state.
        guard !versions.isEmpty else {
            return Outcome(version: nil, isPlayableOverride: false)
        }

        // Rung 3. Continue watching must resume on the version it was watched on.
        let lastWatched = watchProgress.flatMap { progress in
            versions.first { version in
                switch version.handle {
                case .stream(let id): return progress.streamId == id
                case .series(let id): return progress.seriesId == id
                }
            }
        }

        // Rung 4. The server's memory of the last explicit choice. Rung 5. Anything.
        let chosen = lastWatched ?? versions.first(where: \.isSelected) ?? versions[0]
        return Outcome(version: chosen)
    }
}

/// Which episode the Play button will play.
public enum EpisodeResolution {

    /// - Parameters:
    ///   - selectedEpisodeStreamID: **a `streamId`, always.** React writes three different kinds of
    ///     value into this slot — a streamId, an episode number, and the literal `1` — and its single
    ///     reader compares against `streamId`, so two of the three never match and silently fall back
    ///     to the first episode (**KI-44**). The name here is deliberately unambiguous; the fall-back
    ///     behaviour is kept, because that is what a non-matching value does in React too.
    public static func current(
        seasons: [ContentSeason],
        selectedSeason: Int,
        selectedEpisodeStreamID: Int?,
        watchProgress: WatchProgress?
    ) -> SeasonEpisode? {
        guard !seasons.isEmpty else { return nil }

        // Rung 1. Watch progress wins outright, including over the season the user is looking at —
        // pressing Play means "carry on", not "start what's on screen".
        if let progress = watchProgress,
           (progress.current ?? 0) > 0,
           let season = progress.season,
           let episode = progress.episode,
           let match = seasons.first(where: { $0.seasonNumber == season })?
               .episodes.first(where: { $0.episodeNumber == episode }) {
            return match
        }

        // Rung 2.
        guard let season = seasons.first(where: { $0.seasonNumber == selectedSeason }),
              !season.episodes.isEmpty
        else { return nil }

        // Rung 3.
        if let selectedEpisodeStreamID {
            return season.episodes.first { $0.streamId == selectedEpisodeStreamID }
                ?? season.episodes.first
        }

        // Rung 4.
        return season.episodes.first
    }
}
