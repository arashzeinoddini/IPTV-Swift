import Foundation

/// Where playback should start, in seconds.
///
/// Three layers, in this order (React's `lib/watching/resume.ts:11-43`):
///
/// 1. **"Play from beginning" wins outright** — it is an instruction, not a preference.
/// 2. **The local crash-recovery position.** React keeps the most recent title's position in memory and
///    in a single `watchProgress_current` localStorage key, cleared on a successful sync
///    (`watchProgress.store.ts:329`). It is a buffer for "the app died mid-playback", not a store, so it
///    arrives here as a parameter rather than as a dependency — the player owns it, and until the player
///    slice hands one over every caller passes `nil` and the ladder falls straight through to layer 3.
/// 3. **The API / cache watch progress**, with one asymmetry that is deliberate on both sides:
///    * a **movie** resumes *title-scoped* — switching to another version of the same film keeps the
///      position, because it is the same film (`resume.ts:30-34`);
///    * a **series** resumes only when the season **and** the episode both match, because a position
///      from episode 3 means nothing on episode 4 (`:35-39`).
public enum ResumeTime {

    /// - Parameters:
    ///   - kind: movie or series — it selects which matching rule layer 3 uses.
    ///   - season/episode: what is *about* to be played. Compared against the progress record for a
    ///     series; ignored for a movie.
    ///   - fromBeginning: the "Play from Beginning" button. **Only that one** — the episode-row path
    ///     used to set it too, and no longer does (`PlayerHandoff.series`, owner report 2026-08-09).
    ///   - localPosition: layer 2. The player's crash-recovery buffer, or `nil`.
    ///   - watchProgress: layer 3.
    /// - Returns: seconds, or `nil` when nothing says where to start (the caller then starts at 0 without
    ///   claiming it is a *resume*, which is what makes the Play button's label and the seek agree).
    public static func resolve(
        kind: ContentKind,
        season: Int? = nil,
        episode: Int? = nil,
        fromBeginning: Bool = false,
        localPosition: Double? = nil,
        watchProgress: WatchProgress?
    ) -> Double? {
        if fromBeginning { return 0 }

        if let localPosition, localPosition > 0 { return localPosition }

        guard let watchProgress, let current = watchProgress.current, current > 0 else { return nil }

        switch kind {
        case .movie:
            return current
        case .series:
            // Both must match. `nil` on either side is not a match: a progress record with no episode
            // cannot say which episode it belongs to, and guessing would resume the wrong one.
            guard let season, let episode,
                  watchProgress.season == season,
                  watchProgress.episode == episode
            else { return nil }
            return current
        }
    }
}
