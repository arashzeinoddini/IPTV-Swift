import Foundation
import ZebraCore
import ZebraDesignSystem

/// The hero, seen from the Details screen.
///
/// ## Why this is an initializer and not a second hero
///
/// **The Details hero is the feed hero** — research §1.3a, confirmed by the owner: *"the hero on the
/// details page is the same as the hero on Home or Series or Movies — so we do have a progress bar and
/// continue watching."* In React that is literal: `DetailsHero.tsx:87` and `ActiveHero.tsx:110` both
/// render `HeroCommonUi`. So the only thing S7 adds is a second way to *fill* the same value: Home builds
/// it from a `FeedItem` + `MinifyContentDetails`, Details from a `ContentStatic` + whatever the cache
/// knows about progress. Same fields, same four slots, same `HeroTextColumn`.
///
/// ## The two states, and why the second one reuses the slots rather than adding any
///
/// While the Play button holds focus **and** there is progress **and** it is a series, React replaces the
/// meta row / genres / overview with the episode line, the episode name and the episode's overview
/// (`HeroCommonUi.tsx:96, 163-168, 233-266`), and swaps the artwork to the episode still (`:322`). That is
/// exactly a re-fill of the same four slots — meta ← `S02 , E01`, genres ← episode name, overview ←
/// episode overview — so it costs no new geometry and the swap animates in place under the column's one
/// `.easeInOut(0.25)` driver. Adding slots would have made the two states different heights, which is the
/// jump `HeroMetrics` exists to prevent.
public extension HeroPresentation {

    /// - Parameters:
    ///   - content: `/static`.
    ///   - watchProgress: from `ContentStatusResolver` — the cache, never a request (S7 §3.7).
    ///   - showProgress: **the Play button holds focus.** Both apps gate the progress treatment on it,
    ///     deliberately: the episode still and the bar are an answer to *"what happens if I press this"*,
    ///     so they appear exactly when the user is about to press it
    ///     (`DetailsActionButtons.tsx:370-375`).
    ///   - episode: the episode Play would play. Only read in the progress state.
    ///   - isPlayable: `false` draws the "not available in your current playlist" line, same as the feed.
    init(
        content: ContentStatic,
        watchProgress: WatchProgress?,
        showProgress: Bool,
        episode: SeasonEpisode?,
        isPlayable: Bool
    ) {
        let isSeries = content.type == .series
        let progress = Self.progress(from: watchProgress, runtimeMinutes: content.runtime)
        // The progress *treatment* — not merely the bar — needs all three.
        let showsEpisodeTreatment = showProgress && progress != nil && isSeries

        let seasonNumber = watchProgress?.season ?? episode?.seasonNumber
        let episodeNumber = watchProgress?.episode ?? episode?.episodeNumber

        let metaSegments: [MetaSegment]
        if showsEpisodeTreatment, let seasonNumber, let episodeNumber {
            // `S02 , E01` on the meta line, with the bar and the remainder after it — which is where
            // `HeroTextColumn.progressInline` already puts them. — KI-45 padding.
            metaSegments = [
                MetaSegment(
                    text: SeasonEpisodeLabelText.heroProgressLabel(season: seasonNumber, episode: episodeNumber),
                    isNumeric: true
                )
            ]
        } else {
            metaSegments = Self.detailsMetaSegments(content)
        }

        let genresText: String?
        let overview: String?
        if showsEpisodeTreatment {
            genresText = episode?.title.nilIfBlank
            overview = (episode?.brief?.nilIfBlank) ?? (episode?.plot?.nilIfBlank) ?? content.overview?.nilIfBlank
        } else {
            genresText = Self.detailsGenresText(content)
            overview = content.overview?.nilIfBlank
        }

        let coverPath: String? = showsEpisodeTreatment
            ? (episode?.backdropPath?.nilIfBlank ?? content.backdropPath)
            : (content.backdropPath?.nilIfBlank ?? content.posterPath)

        self.init(
            title: content.title,
            titleStyle: Self.titleStyle(for: content.title),
            metaSegments: metaSegments,
            genresText: genresText,
            // The rating shares its slot with the genres; in the episode state the slot is the episode
            // name, so the star goes with it.
            ratingText: showsEpisodeTreatment ? nil : Self.detailsRatingText(content),
            overview: overview,
            progress: showProgress ? progress : nil,
            coverPath: coverPath,
            isPlayable: isPlayable
        )
    }

    // MARK: - Meta row

    /// Year (or `"{first} - {last}"` for a series) · Movie/TV Series · runtime or seasons/episodes ·
    /// language — the same row `HeroCommonUi.tsx:174-226` builds, from the `/static` payload instead of
    /// the minify one.
    static func detailsMetaSegments(_ content: ContentStatic) -> [MetaSegment] {
        var segments: [MetaSegment] = []
        let isSeries = content.type == .series

        if let years = detailsYearText(content) {
            segments.append(MetaSegment(text: years, isNumeric: true))
        }

        segments.append(MetaSegment(text: isSeries ? seriesLabel : movieLabel, isNumeric: false))

        if isSeries {
            if let seasons = content.numberOfSeasons, seasons > 0 {
                segments.append(
                    MetaSegment(
                        text: seasonsText(seasons: seasons, episodes: content.numberOfEpisodes),
                        isNumeric: true
                    )
                )
            }
        } else if let runtime = content.runtime, runtime > 0 {
            segments.append(MetaSegment(text: formatMinutes(runtime), isNumeric: true))
        }

        if let language = content.originalLanguage?.nilIfBlank {
            segments.append(MetaSegment(text: language.uppercased(), isNumeric: false))
        }

        return segments
    }

    /// A movie prints its year; a series prints `"2019 - 2023"`, or just the start year when it is still
    /// running (`HeroCommonUi.tsx:180-190`).
    static func detailsYearText(_ content: ContentStatic) -> String? {
        if content.type == .movie {
            if let year = content.year, year > 0 { return String(year) }
            return year(from: content.releaseDate).map(String.init)
        }
        guard let start = year(from: content.firstAirDate) else {
            return (content.year?.description)
        }
        guard let end = year(from: content.lastAirDate), end != start else { return String(start) }
        return "\(start) - \(end)"
    }

    /// The leading four digits of an ISO date. Nothing here parses a `Date`: the field is display text
    /// and the server has sent `""` for it before.
    static func year(from date: String?) -> Int? {
        guard let date = date?.trimmingCharacters(in: .whitespaces), date.count >= 4 else { return nil }
        return Int(date.prefix(4))
    }

    static func detailsGenresText(_ content: ContentStatic) -> String? {
        let names = content.genres.map(\.name).compactMap(\.nilIfBlank)
        guard !names.isEmpty else { return nil }
        return names.joined(separator: ", ")
    }

    static func detailsRatingText(_ content: ContentStatic) -> String? {
        guard let rating = content.voteAverage, rating > 0 else { return nil }
        return String(format: "%.1f", rating)
    }

    // MARK: - Progress

    /// The bar, from a `WatchProgress` rather than from a feed item.
    ///
    /// Reuses `normalizedDuration` — the shipped unit heuristic for a provider that cannot decide whether
    /// `duration` is seconds or minutes — so the Details bar and the Home bar cannot disagree about the
    /// same payload.
    static func progress(from watchProgress: WatchProgress?, runtimeMinutes: Int?) -> HeroProgress? {
        guard let watchProgress, let elapsed = watchProgress.current, elapsed > 0 else { return nil }
        let raw = watchProgress.duration ?? runtimeMinutes.map { Double($0) * 60 }
        guard let duration = normalizedDuration(elapsed: elapsed, raw: raw), duration > 0 else { return nil }
        return HeroProgress(
            fraction: min(1, elapsed / duration),
            remainingText: remainingText(seconds: max(0, duration - elapsed))
        )
    }
}

/// The badge padding, duplicated here **on purpose**.
///
/// `SeasonEpisodeLabel` lives in `FeatureDetails`, and `ZebraHero` may not depend on a feature. The rule
/// is three characters long and it is a *bug being reproduced* (**KI-45**), so the two copies are pinned
/// by tests that name the KI on both sides; when the owner sweeps it, the test failures point at both.
enum SeasonEpisodeLabelText {
    /// `n > 10`, so 10 renders `010`. — KI-45
    static func paddedForBadge(_ n: Int) -> String { n > 10 ? "\(n)" : "0\(n)" }

    static func heroProgressLabel(season: Int, episode: Int) -> String {
        "S\(paddedForBadge(season)) , E\(paddedForBadge(episode))"
    }
}
