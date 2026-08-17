import Foundation

/// Every user-facing string on the Details screen, in one place.
///
/// `skills/swift-conventions.md` asks for "`ZebraCore` localization, keys mirroring React copy". There is
/// **no localization layer in the package yet** — no `Localizable.strings`, no lookup helper, and the
/// screens that have already landed (`HomeErrorView`, `FavoritesScreen`, the auth wizard) all keep their
/// copy in `static let`s exactly like this. So this file follows the shipped precedent rather than
/// inventing a second convention for one slice: the strings are centralised, none is inlined in a view,
/// and when the localization layer lands this is the one file that has to change. Recorded in the
/// deviations log.
public enum DetailsStrings {

    // MARK: Play button (S7 §5.1)

    public static let addFirstPlaylist = "Add your first playlist"
    public static let subscribeToWatch = "Subscribe to watch"
    public static let managePlaylists = "Manage your playlists"
    public static let loading = "Loading..."
    public static let loadingSeasons = "Loading Seasons..."
    public static let play = "Play"
    public static let noEpisodesAvailable = "No episodes available"
    /// `DetailsActionButtons.tsx:415`, verbatim.
    public static let playFromBeginning = "Play from Beginning"

    /// `Resume (21m Left)` — a movie.
    public static func resumeMovie(remaining: String) -> String {
        "Resume (\(remaining) Left)"
    }

    /// `Resume S02 • E01 (21m Left)` — note the `•`, and the **real** two-digit pad, which is where
    /// this disagrees with the episode badge (**KI-45**).
    public static func resumeSeries(season: Int, episode: Int, remaining: String) -> String {
        "Resume S\(SeasonEpisodeLabel.paddedForButton(season)) • E\(SeasonEpisodeLabel.paddedForButton(episode)) (\(remaining) Left)"
    }

    public static func playSeasonEpisode(season: Int, episode: Int) -> String {
        "Play Season \(season), Episode \(episode)"
    }

    /// The sub-line under Play when a playable series resolves no episode in this version.
    ///
    /// `DetailsActionButtons.tsx:383-385`, verbatim — capital `Choose`.
    public static let episodeNotInThisVersion =
        "Episode not available in this version. Choose another version."

    // MARK: Favorites

    /// `DetailsActionButtons.tsx:399-401`, verbatim. The board capitalises both words; React does not,
    /// and React is what the screen must say.
    public static let addToFavorites = "Add to Favorites"
    public static let removeFromFavorites = "Remove from Favorites"

    // MARK: Tabs

    public static let availableVersions = "Available Versions"
    public static let trailers = "Trailers"
    public static let castAndCrew = "Cast & Crew"
    public static let moreLikeThis = "More Like This"

    public static func versionCount(_ n: Int) -> String {
        n == 1 ? "1 version" : "\(n) versions"
    }

    public static func seasonTitle(_ n: Int) -> String { "Season \(n)" }

    /// `${season.episodeCount} episodes` (`DetailsTabs.tsx:106`) — **always plural**, including at one.
    /// The board's `10 episode` was read off a screenshot; React is what the screen says.
    public static func episodeCount(_ n: Int) -> String { "\(n) episodes" }

    // MARK: Panels

    public static let currentVersion = "Current Version"
    /// `Other Versions (${otherVersions.length})` (`Versions.tsx:188-189`). The count is React's; the
    /// board drops it, and the board is not the authority on what is there.
    public static func otherVersions(_ n: Int) -> String { "Other Versions (\(n))" }
    /// `'Version switched to: ' + item.title` (`Versions.tsx:132`) — one line, and `Version`, not
    /// `Server`. The board's two-line `Server switched to:` was a board reading.
    public static func versionSwitched(to title: String) -> String { "Version switched to: \(title)" }
    public static let notAvailableForPlayback = "This content is not available for playback."
    public static let noTrailers = "No trailers available."
    public static let noSimilar = "No similar content available."
    public static let noCastCrew = "No cast or crew information available."
    public static func noEpisodesForSeason(_ n: Int) -> String {
        "No episodes available for Season \(n)."
    }
    public static let playTrailer = "Play Trailer"

    /// An episode row with no title of its own.
    public static func episodeFallbackTitle(season: Int, episode: Int) -> String {
        "Season \(season) Episode \(episode)"
    }
}

/// Season/episode numbers as text — **the one place the KI-45 discrepancy lives**.
///
/// React pads with `n > 10 ? n : '0' + n`, so at exactly 10 the ternary takes the false branch and prints
/// `010`. The Play button instead uses a real `padStart(2, '0')` and prints `10`. Same title, two
/// renderings, at the same time (`HeroCommonUi.tsx:239-247`, `EpisodesList.tsx:137-138` vs
/// `DetailsActionButtons.tsx:142-143`).
///
/// Owner ruling D4: **reproduce, do not fix.** Both spellings are here, next to each other, with the
/// comparison written out once — so when the owner sweeps KI-45 it is a one-character edit in one file
/// rather than a hunt through five views.
public enum SeasonEpisodeLabel {

    /// The badge and the hero. `9 → "09"`, **`10 → "010"`**, `11 → "11"`. — KI-45
    public static func paddedForBadge(_ n: Int) -> String {
        n > 10 ? "\(n)" : "0\(n)"
    }

    /// The Play button. `9 → "09"`, `10 → "10"`, `11 → "11"`. The correct one.
    public static func paddedForButton(_ n: Int) -> String {
        n < 10 ? "0\(n)" : "\(n)"
    }

    /// `S02:E01` — the episode row's badge. Uses the badge padding, so season 10 reads `S010:E01`. — KI-45
    public static func episodeBadge(season: Int, episode: Int) -> String {
        "S\(paddedForBadge(season)):E\(paddedForBadge(episode))"
    }

    /// `S02 , E01` — the hero's progress line. Badge padding again. — KI-45
    public static func heroProgressLabel(season: Int, episode: Int) -> String {
        "S\(paddedForBadge(season)) , E\(paddedForBadge(episode))"
    }
}
