import Foundation
import ZebraCore
import ZebraHero

/// How far through **one** episode of a series the user got, for the bar drawn across its still.
///
/// React, `EpisodesList.tsx` (`8dee2cc`, *"Enhance EpisodesList component with watch progress
/// indicator"*):
///
/// ```tsx
/// const isWatched = watchProgress?.episode === episode?.episodeNumber
///   && watchProgress?.season === seasonNumber
/// …
/// {isWatched && (
///   <div className="w-11/12 … bottom-1.5 … bg-black/80 … h-2 …">
///     <div className="h-2 bg-white" style={{ width: `${watchProgress?.current / watchProgress?.duration * 100}%` }} />
///   </div>
/// )}
/// ```
///
/// A title has **one** watch progress, and it names the season and episode it belongs to, so at most one
/// row in the list ever draws a bar — the one the user would resume. That is the whole rule: it is not
/// per-episode history, and an episode the user finished last month shows nothing once they have started
/// another.
///
/// ## Two departures from that JSX, both deliberate
///
/// **The duration is normalised.** React divides the two numbers as they arrive. The provider disagrees
/// with itself about the unit — a `duration` under 200 that is smaller than the elapsed time is minutes —
/// and this app already copes with that everywhere else it draws a bar
/// (`HeroPresentation.normalizedDuration`, ported from the shipped tvOS app). Dividing raw would draw a
/// full bar on the payloads that heuristic exists for.
///
/// **A missing or zero duration draws nothing.** React's expression yields `NaN` there, the browser
/// rejects `width: NaN%`, and the inner `w-full` it falls back on paints the bar **completely full** — a
/// finished episode, for a payload that said nothing at all. The absent bar is the honest reading, and it
/// is the same guard `PlayAction.remainingText` and `HeroPresentation.progress` already make.
enum EpisodeWatchProgress {

    /// `0…1` for the one episode this progress belongs to, `nil` for every other row.
    static func fraction(for episode: SeasonEpisode, progress: WatchProgress?) -> Double? {
        guard let progress,
              // `Int? == Int` — an absent season or episode simply does not match, which is also what
              // React's `undefined === 3` does.
              progress.season == episode.seasonNumber,
              progress.episode == episode.episodeNumber,
              let elapsed = progress.current, elapsed >= 0,
              let duration = HeroPresentation.normalizedDuration(elapsed: elapsed, raw: progress.duration),
              duration > 0
        else { return nil }

        return min(1, elapsed / duration)
    }
}
