import Foundation
import ZebraCore
import ZebraDesignSystem

// MARK: - Subject

/// What the hero is currently *about*: the focused card, plus its minify details once they exist.
///
/// Both halves are needed. The card carries the continue-watching `watchProgress` (the **movie** minify
/// payload has none — S2 §3.1), while the details carry everything else. Keeping them together in one
/// `Equatable` value is also what lets the view animate on a single `value:`.
public struct HeroSubject: Equatable, Sendable {
    public let item: FeedItem
    /// `nil` only for the very first subject, before its details land — never for a later one, because
    /// `HomeViewModel` refuses to replace a displayed subject until the new details are in hand
    /// (S2 §4.3.2, "never blank the hero once it has content").
    public let details: MinifyContentDetails?

    public init(item: FeedItem, details: MinifyContentDetails? = nil) {
        self.item = item
        self.details = details
    }
}

// MARK: - Progress

/// The hero's progress block, when there is one.
public struct HeroProgress: Equatable, Sendable {
    /// 0…1.
    public let fraction: Double
    /// React's phrasing: the remaining time followed by `"Left"`, or `"Finished"`.
    public let remainingText: String

    public init(fraction: Double, remainingText: String) {
        self.fraction = fraction
        self.remainingText = remainingText
    }
}

// MARK: - Genres

/// A title's genres, split into the one the screen is filtered to and the rest.
///
/// A value rather than a tuple so the split is assertable on its own — see
/// `HeroPresentation.genreLine(_:activeGenreName:)`, which is where the rule lives.
public struct HeroGenreLine: Equatable, Sendable {
    /// The badge, or `nil`.
    public let active: String?
    /// Everything else, comma-separated, or `nil` when there is nothing else.
    public let remainder: String?

    public init(active: String?, remainder: String?) {
        self.active = active
        self.remainder = remainder
    }
}

private extension String {
    /// Trimmed and lower-cased — the comparison form for genre matching. See `genreLine`'s ⚠️ note.
    var normalizedForGenreMatch: String {
        trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

private extension [String] {
    /// `nil` rather than `""` when empty, so the view's `opacity(0)` slot rule still applies.
    var joinedGenres: String? {
        isEmpty ? nil : joined(separator: ", ")
    }
}

// MARK: - Presentation

/// The pure mapping *subject → displayed values*, which is the seam S2 §4.3.3 asks for.
///
/// Everything the hero draws is a field of this value, and the view's `body` does nothing but read
/// them. Two consequences, both deliberate:
///
/// 1. The whole presentation is `Equatable`, so the hero can drive **one** `.animation(_:value:)` over
///    a value that changes exactly when something visible changes — no per-field observation, no
///    view rebuild.
/// 2. Every layout decision (which title size, whether a progress block exists, what the meta row
///    reads) is assertable in a unit test without a snapshot.
public struct HeroPresentation: Equatable, Sendable {
    public let title: String
    /// 76 pt at or below `titleLengthThreshold` characters, 56 pt above it.
    public let titleStyle: ZebraTextStyle
    /// The `•`-separated row: year · Movie/TV Series · runtime or seasons/episodes · language.
    /// Kept as parts so the view can place separators itself and give the numeric parts a
    /// `numericText` content transition.
    public let metaSegments: [MetaSegment]
    /// The genre this screen is filtered to, **as this title spells it**, or `nil`.
    ///
    /// Rendered as a badge ahead of `genresText`, which excludes it. `nil` whenever there is no filter
    /// (every Details screen, every unfiltered feed screen) *and* whenever the focused title simply does
    /// not carry the filtered genre — the badge is a statement about this title, not about the screen.
    public let activeGenre: String?
    /// Every other genre, comma-separated. The active one is not repeated here.
    public let genresText: String?
    /// Formatted `"%.1f"`, or `nil` when unrated.
    public let ratingText: String?
    public let overview: String?
    /// Present **only** when the item is in continue-watching (S2 §4.4).
    public let progress: HeroProgress?
    public let coverPath: String?
    /// `false` shows the "not available in your current playlist" line.
    public let isPlayable: Bool

    /// One cell of the meta row.
    public struct MetaSegment: Equatable, Sendable {
        public let text: String
        /// `true` for a segment whose value is mostly digits, so the view can roll it with
        /// `.contentTransition(.numericText())` instead of cross-fading it.
        public let isNumeric: Bool

        public init(text: String, isNumeric: Bool) {
            self.text = text
            self.isNumeric = isNumeric
        }
    }

    // MARK: Tunables
    //
    // Planner's call per the owner (S2 §4.4). Kept together, and kept here rather than in the view,
    // precisely so they are tunable in one place.

    /// At or below this many characters the title renders at 76 pt; above it, 56 pt.
    public static let titleLengthThreshold = 25
    /// Hard clamp, with tail truncation.
    public static let titleLineLimit = 2
    /// Overview clamp.
    public static let overviewLineLimit = 3
    /// Placeholder title when the payload has none. Never shown for real content.
    public static let missingTitle = ""
    /// Shown instead of the meta row when the playlist cannot play this item.
    public static let unavailableText = "Not available in your current playlist"

    public init(
        title: String,
        titleStyle: ZebraTextStyle,
        metaSegments: [MetaSegment],
        genresText: String?,
        activeGenre: String? = nil,
        ratingText: String?,
        overview: String?,
        progress: HeroProgress?,
        coverPath: String?,
        isPlayable: Bool
    ) {
        self.title = title
        self.titleStyle = titleStyle
        self.metaSegments = metaSegments
        self.activeGenre = activeGenre
        self.genresText = genresText
        self.ratingText = ratingText
        self.overview = overview
        self.progress = progress
        self.coverPath = coverPath
        self.isPlayable = isPlayable
    }

    // MARK: - The mapping

    /// - Parameter activeGenreName: the genre the screen is filtered to, from the route. `nil` on every
    ///   unfiltered screen and on Details, which is what keeps the badge off them entirely.
    public init(subject: HeroSubject, activeGenreName: String? = nil) {
        let item = subject.item
        let details = subject.details

        let resolvedTitle = (details?.title?.nilIfBlank)
            ?? (item.name?.nilIfBlank)
            ?? (item.originalName?.nilIfBlank)
            ?? Self.missingTitle

        let genres = Self.genreLine(details, activeGenreName: activeGenreName)

        self.init(
            title: resolvedTitle,
            titleStyle: Self.titleStyle(for: resolvedTitle),
            metaSegments: Self.metaSegments(item: item, details: details),
            genresText: genres.remainder,
            activeGenre: genres.active,
            ratingText: Self.ratingText(details),
            overview: (details?.overview?.nilIfBlank) ?? (item.description?.nilIfBlank),
            progress: Self.progress(item: item, details: details),
            coverPath: (details?.coverPath?.nilIfBlank) ?? item.coverPath,
            isPlayable: item.isPlayable
        )
    }

    // MARK: - Title

    /// Long titles shrink one step. Nothing else about the title changes, so the two sizes are the
    /// entire rule.
    public static func titleStyle(for title: String) -> ZebraTextStyle {
        title.count <= titleLengthThreshold
            ? ZebraTypography.heroTitleLarge
            : ZebraTypography.heroTitle
    }

    // MARK: - Meta row

    public static func metaSegments(item: FeedItem, details: MinifyContentDetails?) -> [MetaSegment] {
        var segments: [MetaSegment] = []

        if let year = details?.resolvedYear {
            segments.append(MetaSegment(text: String(year), isNumeric: true))
        }

        let isSeries = details?.isSeries ?? (item.type == .series)
        segments.append(MetaSegment(text: isSeries ? seriesLabel : movieLabel, isNumeric: false))

        if isSeries {
            if let seasons = details?.numberOfSeasons, seasons > 0 {
                segments.append(
                    MetaSegment(text: seasonsText(seasons: seasons, episodes: details?.numberOfEpisodes),
                                isNumeric: true)
                )
            }
        } else if let runtime = details?.runtime, runtime > 0 {
            segments.append(MetaSegment(text: formatMinutes(runtime), isNumeric: true))
        }

        if let language = details?.originalLanguage?.nilIfBlank {
            segments.append(MetaSegment(text: language.uppercased(), isNumeric: false))
        }

        return segments
    }

    /// `"3 Seasons (24 Episodes)"`, or just the seasons half when the episode count is missing.
    public static func seasonsText(seasons: Int, episodes: Int?) -> String {
        let seasonsPart = "\(seasons) \(seasons == 1 ? "Season" : "Seasons")"
        guard let episodes, episodes > 0 else { return seasonsPart }
        return "\(seasonsPart) (\(episodes) \(episodes == 1 ? "Episode" : "Episodes"))"
    }

    /// `"1h 24m"` / `"2h"` / `"48m"` — the shipped `formatMinutes`
    /// (`CurrentlyPlayingFocusedItemView.swift:258-266`).
    public static func formatMinutes(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours > 0, remainder > 0 { return "\(hours)h \(remainder)m" }
        if hours > 0 { return "\(hours)h" }
        return "\(remainder)m"
    }

    public static let movieLabel = "Movie"
    public static let seriesLabel = "TV Series"

    // MARK: - Genres and rating

    public static func genresText(_ details: MinifyContentDetails?) -> String? {
        genreLine(details, activeGenreName: nil).remainder
    }

    /// The genres line, split into the badge and the rest.
    ///
    /// ## What it is for
    ///
    /// When the feed is filtered to a genre, the hero says which one by lifting it out of the focused
    /// title's genre list and rendering it as a badge ahead of the others. It is the only "a filter is
    /// active" signal either app has, and the owner asked for it by name.
    ///
    /// ## The rule, and where each half of it comes from
    ///
    /// * **The badge shows the *title's* spelling, not the route's.** React reads
    ///   `contentData.genres?.find(…)?.name` (`HeroCommonUi.tsx:112-118`) and the shipped tvOS hero moves
    ///   the matched entry of its own `genres` array to the front (`FocusedItemDetailsView.swift:155-164`).
    ///   Both display what the *content* is tagged with, so a route reading `Sci-Fi` against a title
    ///   tagged `Science Fiction` shows `Science Fiction`.
    /// * **No match, no badge.** A title that does not carry the filtered genre renders its genres exactly
    ///   as an unfiltered screen would — React's `activeGenreMatch` is simply `undefined`
    ///   (`:112-118`, `:276`). This happens for real: the server's genre filter is looser than the
    ///   per-title `genres` array.
    /// * **The remainder keeps its order**, minus the promoted entry. React filters by value so no other
    ///   genre is accidentally dropped (`:120-126` — the comment there records the bug that came from
    ///   sorting instead); the shipped app removes-and-inserts, same result.
    ///
    /// ⚠️ **The two references disagree on matching and this takes the union.** React uses
    /// `genre.name.includes(activeGenreName)` — a case-*sensitive* substring, so `Action` matches
    /// `Action & Adventure`; the shipped app uses trimmed, lower-cased **equality**, so it does not.
    /// Here it is trimmed, case-insensitive **containment**: React's forgiveness with tvOS's
    /// normalization, which is a superset of both and cannot fail where either succeeded. Flagged for the
    /// owner rather than silently chosen.
    public static func genreLine(
        _ details: MinifyContentDetails?,
        activeGenreName: String?
    ) -> HeroGenreLine {
        let names = (details?.genres ?? []).map(\.name).compactMap(\.nilIfBlank)

        guard let needle = activeGenreName?.nilIfBlank?.normalizedForGenreMatch,
              let index = names.firstIndex(where: { $0.normalizedForGenreMatch.contains(needle) }) else {
            return HeroGenreLine(active: nil, remainder: names.joinedGenres)
        }

        var remainder = names
        let active = remainder.remove(at: index)
        return HeroGenreLine(active: active, remainder: remainder.joinedGenres)
    }

    public static func ratingText(_ details: MinifyContentDetails?) -> String? {
        guard let rating = details?.voteAverage, rating > 0 else { return nil }
        return String(format: "%.1f", rating)
    }

    // MARK: - Progress

    /// The progress block, or `nil`.
    ///
    /// Gate order matters: the **item's** progress wins, because that is the continue-watching row's
    /// own payload and the movie minify has none at all. The minify progress is the fallback for
    /// series, where it is the only place a `duration` appears.
    public static func progress(item: FeedItem, details: MinifyContentDetails?) -> HeroProgress? {
        guard item.hasWatchProgress || (details?.watchProgress?.isMeaningful ?? false) else {
            return nil
        }

        let elapsed = item.watchProgress?.current ?? details?.watchProgress?.current
        let rawDuration = item.watchProgress?.duration
            ?? details?.watchProgress?.duration
            ?? details?.runtime.map { Double($0) * 60 }

        guard let elapsed, elapsed >= 0, let duration = normalizedDuration(elapsed: elapsed, raw: rawDuration),
              duration > 0 else {
            return nil
        }

        let fraction = min(1, elapsed / duration)
        let remainingSeconds = max(0, duration - elapsed)
        return HeroProgress(fraction: fraction, remainingText: remainingText(seconds: remainingSeconds))
    }

    /// The shipped unit heuristic (`CurrentlyPlayingFocusedItemView.swift:96-101`): a `duration` under
    /// 200 that is *smaller* than the elapsed time is minutes, not seconds. The provider disagrees with
    /// itself about the unit and this is how the shipping app copes; porting it keeps the bar honest
    /// for the same payloads.
    public static func normalizedDuration(elapsed: Double, raw: Double?) -> Double? {
        guard let raw, raw > 0 else { return nil }
        return (raw < 200 && elapsed > raw) ? raw * 60 : raw
    }

    /// React's phrasing — the remaining time followed by `"Left"`. `"Finished"` at zero.
    public static func remainingText(seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        guard minutes > 0 else { return finishedText }
        return "\(formatMinutes(minutes)) \(leftSuffix)"
    }

    public static let finishedText = "Finished"
    public static let leftSuffix = "Left"
}

public extension String {
    /// `nil` when the string is empty or whitespace only.
    var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
