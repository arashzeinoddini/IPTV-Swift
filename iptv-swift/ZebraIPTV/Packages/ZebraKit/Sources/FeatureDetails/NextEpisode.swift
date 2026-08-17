import Foundation
import ZebraCore

/// What plays when the episode on screen ends — or when the user presses **Next Episode** in the player.
///
/// A port of React's `playerEpisodes.store.findNextEpisode` (`:120-164`), which is the one place that
/// rule lives on the web: the next episode in this season, and if there is none, the first episode of the
/// next season. Nothing wraps around, and nothing crosses back — the last episode of the last season has
/// no next.
///
/// ## Why this is a value and not a method on the view model
///
/// The player is presented by the shell, not by `DetailsScreen`, so the resolution happens in the app
/// target where nothing is testable. Keeping the rule here means the shell's job is three lines — ask,
/// build a hand-off, swap it in — and every ordering question is answered in a test instead.
///
/// The seasons are **sorted by number** before anything is read from them, exactly as React sorts. The
/// merge that produces them is not guaranteed to hand them over in order, and "the next season" is
/// meaningless against an arbitrary order.
public enum NextEpisode {

    /// The episode after `episode` of `season`, or `nil` at the end of the series.
    ///
    /// - Parameters:
    ///   - seasons: every season the title has, in any order.
    ///   - season: the season playing now.
    ///   - episode: the episode number playing now.
    public static func after(
        season: Int,
        episode: Int,
        in seasons: [ContentSeason]
    ) -> SeasonEpisode? {
        let ordered = seasons.sorted { $0.seasonNumber < $1.seasonNumber }
        guard let index = ordered.firstIndex(where: { $0.seasonNumber == season }) else { return nil }

        let current = ordered[index]
        // **By position in the list, not by `episodeNumber + 1`.** A provider's season legitimately
        // skips numbers — a two-part finale merged into one entry, a special dropped by the merge — and
        // arithmetic would answer "no next episode" for a list that plainly has one. React walks the
        // list too (`findIndex`, then `+ 1`).
        if let position = current.episodes.firstIndex(where: { $0.episodeNumber == episode }),
           position + 1 < current.episodes.count {
            return current.episodes[position + 1]
        }

        // Off the end of this season: the first episode of the next one that has any. React stops at the
        // immediately next season and gives up if it is empty; walking on is the same rule applied
        // honestly, and an empty season in the middle of a series is a merge artefact rather than an end.
        for next in ordered[(index + 1)...] where !next.episodes.isEmpty {
            return next.episodes[0]
        }

        return nil
    }

    /// Whether there is one — what the player's button is shown on.
    public static func exists(season: Int, episode: Int, in seasons: [ContentSeason]) -> Bool {
        after(season: season, episode: episode, in: seasons) != nil
    }
}
