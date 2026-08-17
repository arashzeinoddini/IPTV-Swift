import Foundation
import ZebraCore

/// What the Play button says, what glyph it wears, and where pressing it goes.
///
/// **One button whose label, icon and action all change together** — which is exactly why this is a value
/// and not three computed properties on a view. React evaluates the same ladder top-down in
/// `DetailsActionButtons.tsx:110-152` (label), `:353-357` (icon) and `:297-315` (routing), in three
/// separate places that must agree; here they cannot disagree, and every rung has a test.
public enum PlayIcon: String, Equatable, Sendable {
    case play
    case plus

    /// SF Symbols. `plus.circle` is the shipped glyph for the "you cannot play this yet" states
    /// (`DetailActionButtonsView.swift:180-183`).
    public var systemName: String {
        switch self {
        case .play: return "play.fill"
        case .plus: return "plus.circle"
        }
    }
}

public enum PlayRoute: Equatable, Sendable {
    case play
    case playlists
    case subscription
    /// The button is inert — a loading or unavailable state. It is still **focusable**: a dead-looking
    /// button that cannot be focused would strand the remote on entry (focus-playbook rule 4's converse).
    case none
}

public struct PlayActionResult: Equatable, Sendable {
    public let label: String
    public let icon: PlayIcon
    public let route: PlayRoute

    public init(label: String, icon: PlayIcon, route: PlayRoute) {
        self.label = label
        self.icon = icon
        self.route = route
    }

    public var isEnabled: Bool { route != .none }
}

public enum PlayAction {

    /// The ladder of S7 §5.1, evaluated top-down.
    ///
    /// - Parameters:
    ///   - gate: `isGuest` and `subscriptionActive` — the latter from `AuthSnapshot`, which already counts
    ///     trials, deliberately rather than a raw status check (a trial user must not be told to
    ///     subscribe).
    ///   - hasVersion: a version has been *resolved*, not merely fetched. Before that the button cannot
    ///     know what it would play.
    ///   - episode: `EpisodeResolution.current(…)`.
    public static func resolve(
        gate: AuthSnapshot,
        isPlayable: Bool,
        hasVersion: Bool,
        kind: ContentKind,
        seasonsLoading: Bool,
        watchProgress: WatchProgress?,
        episode: SeasonEpisode?,
        selectedSeason: Int
    ) -> PlayActionResult {
        if gate.isGuest {
            return PlayActionResult(label: DetailsStrings.addFirstPlaylist, icon: .plus, route: .playlists)
        }
        if !gate.subscriptionActive {
            return PlayActionResult(label: DetailsStrings.subscribeToWatch, icon: .plus, route: .subscription)
        }
        // **No usable playlist — and React never got here.**
        //
        // The owner: *"my playlist is expired and I can still see Play on the details page."* He could, and
        // so can React's user. Its `defaultPlayable` computation gates on `isGuest` and then says, in a
        // comment, what it does not do (`useDetailsContent.ts:158-160`):
        //
        //     // Additional check: If user has expired playlist, could set to false
        //     // (this would need playlist expiry state from auth store if available)
        //
        // What usually covers for that is a rung further down: when the versions call returns an empty
        // list, `isPlayable` goes false (`:180-184`, and `DetailsViewModel.readStatusFromCache`'s rung 4
        // here). That is a *consequence* of having no usable playlist rather than the fact itself, so it
        // fails exactly when the backend still answers with versions — which is what he is looking at.
        //
        // The state React said it lacked is `AuthSnapshot.playlistExpired`, which this app computes on
        // every snapshot. So this is React's stated intent, with the input it was missing.
        //
        // ⚠️ **`!hasPlaylist` used to be folded in here, and it had to come out.** The reasoning was that a
        // subscriber with no playlist at all is in the same position — true of the *user*, and not true of
        // the *flag*. `hasPlaylist` is an absence, and an absence has two causes: the account really has
        // no playlist, or the session has not been told about the one it has. The second happens: a login
        // stores only the playlist its WS push carried, and `hasValidSelectedPlaylist` rejects a payload
        // missing any of `id` / `providerUrl` / `username`. The owner hit it after signing back in —
        // device log, 2026-08-09:
        //
        //     🎬 [DETAILS] guest=false sub=true hasPlaylist=false expired=false
        //                  isPlayable=true cacheKnew=true versions=1 → Manage your playlists
        //
        // A title the cache calls playable, with a version resolved and ready, refused because of a flag
        // about the session. `expired` is different in kind: it is a **positive** statement that the
        // playlist will not work, so it can carry a refusal. An absence cannot.
        //
        // What still covers "no playlist at all" is React's own rung below: with no playlist there are no
        // versions, `isPlayable` goes false, and the same message appears — from evidence about the title
        // rather than from a flag that may simply be uninformed.
        //
        // Below `subscriptionActive` on purpose: a lapsed subscription outranks a lapsed playlist, which is
        // the order `resolveHomeHeaderCard` uses too (renew before manage). There is no point sending
        // someone to fix a playlist he cannot watch with.
        if gate.playlistExpired {
            return PlayActionResult(label: DetailsStrings.managePlaylists, icon: .plus, route: .playlists)
        }
        if !isPlayable {
            return PlayActionResult(label: DetailsStrings.managePlaylists, icon: .plus, route: .playlists)
        }
        if !hasVersion {
            return PlayActionResult(label: DetailsStrings.loading, icon: .play, route: .none)
        }

        let remaining = remainingText(watchProgress)

        switch kind {
        case .movie:
            if let remaining {
                return PlayActionResult(
                    label: DetailsStrings.resumeMovie(remaining: remaining), icon: .play, route: .play
                )
            }
            return PlayActionResult(label: DetailsStrings.play, icon: .play, route: .play)

        case .series:
            if seasonsLoading {
                return PlayActionResult(label: DetailsStrings.loadingSeasons, icon: .play, route: .none)
            }
            if let remaining,
               let season = watchProgress?.season,
               let episodeNumber = watchProgress?.episode {
                return PlayActionResult(
                    label: DetailsStrings.resumeSeries(
                        season: season, episode: episodeNumber, remaining: remaining
                    ),
                    icon: .play,
                    route: .play
                )
            }
            if let episode {
                return PlayActionResult(
                    label: DetailsStrings.playSeasonEpisode(
                        season: selectedSeason, episode: episode.episodeNumber
                    ),
                    icon: .play,
                    route: .play
                )
            }
            return PlayActionResult(label: DetailsStrings.noEpisodesAvailable, icon: .play, route: .none)
        }
    }

    /// The sub-line under the button: shown only for a playable, non-guest **series** that resolved no
    /// episode in the chosen version (`DetailsActionButtons.tsx:382-386`).
    public static func subLine(
        gate: AuthSnapshot,
        isPlayable: Bool,
        kind: ContentKind,
        episode: SeasonEpisode?
    ) -> String? {
        guard !gate.isGuest, isPlayable, kind == .series, episode == nil else { return nil }
        return DetailsStrings.episodeNotInThisVersion
    }

    // MARK: - Remaining time

    /// `nil` when there is no usable progress; otherwise `"{h}h {m}m"` or `"{m}m"`.
    static func remainingText(_ watchProgress: WatchProgress?) -> String? {
        guard let watchProgress,
              let current = watchProgress.current, current > 0,
              let duration = watchProgress.duration, duration > 0
        else { return nil }
        return formatRemaining(seconds: max(0, duration - current))
    }

    /// ⚠️ **The boundary is `> 60`, not `>= 60`** (`DetailsActionButtons.tsx:97-107`), so exactly one hour
    /// left prints `"60m"` rather than `"1h"`. Reproduced; it is cosmetic and it is React's.
    public static func formatRemaining(seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        guard minutes > 60 else { return "\(minutes)m" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }
}
