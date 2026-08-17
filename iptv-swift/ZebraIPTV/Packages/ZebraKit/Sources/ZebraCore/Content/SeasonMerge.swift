import Foundation

/// Merges our backend's TMDB seasons with the user's own Xtream provider.
///
/// ## The rule, and whose rule it is
///
/// **The provider gates the list.** Only seasons the provider carries are shown; TMDB decorates them.
/// Owner ruling 2026-08-06 — *"exactly like React's logic"* — chosen over the shipped tvOS app's
/// opposite rule, where our backend's version object gates the list and episodes the provider lacks
/// are listed with no playback URL (`DetailSeriesInfoLoader.swift:200-273`). React's answer produces
/// a shorter list in which **every row plays**, which is worth more on a TV than a complete list with
/// dead rows.
///
/// Source: `useGetSeriesSeasonsVersionsQuery.ts:189-359`.
///
/// ## Who wins on a conflict
///
/// | | wins |
/// |---|---|
/// | text (title, plot, air date, rating, still) | **TMDB**, when the episode exists in both |
/// | playability (`streamId`, `playbackUrl`) | **the provider**, always — it is the only source |
/// | which seasons exist | **the provider** |
/// | which episodes exist | **the provider** |
/// | `episodeCount` | recomputed from the merged list, never TMDB's number |
///
/// ## The failure mode this cannot detect — KI-49
///
/// Episodes are keyed on TMDB `episodeNumber` == provider `episode_num`. A provider that numbers
/// 0-based, uses absolute numbering across seasons, or offsets for specials produces **two disjoint
/// sets**: every TMDB episode is dropped as unavailable, every provider episode is appended as a
/// stranger, and the season renders with a plausible count but provider-only metadata — no plot, no
/// air date, `averageVote` 0, titles reading `"Episode 3"`. Ported as-is per the owner's ruling and
/// pinned by `testTotalEpisodeNumberMismatchYieldsProviderOnlyMetadata`. The episodes still *play*;
/// it is a degraded-metadata state, not data loss.
public enum SeasonMerge {
    /// - Parameters:
    ///   - tmdb: `GET /v2/contents/series/{tmdbId}/seasons`. Note the endpoint takes only `tmdbId`, so
    ///     this half is **identical for every version** of a series — switching version changes only
    ///     the provider half.
    ///   - provider: `action=get_series_info`, or `nil` when the provider could not be reached, has no
    ///     credentials, or exhausted its retries. All three collapse to the same result (**KI-47**).
    ///   - credentials: used only to build playback URLs.
    public static func merge(
        tmdb: [ContentSeason],
        provider: ProviderSeriesInfo?,
        credentials: PlaylistCredentials
    ) -> [ContentSeason] {
        // Rule 1. No provider data → no seasons. Not the TMDB list: a season the user cannot watch is
        // not a season, and this is the same value a provider that genuinely lacks the show returns.
        guard let provider, !provider.episodes.isEmpty else { return [] }

        let tmdbByNumber = Dictionary(
            tmdb.map { ($0.seasonNumber, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // Rule 2. The provider's season numbers are the list. Unparseable keys are dropped here.
        let providerSeasonNumbers = provider.episodes.keys
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            .sorted()

        var merged: [ContentSeason] = []

        for seasonNumber in providerSeasonNumbers {
            let providerEpisodes = provider.episodes[String(seasonNumber)] ?? []
            // Rule 3. A season the provider lists but leaves empty is not a season.
            if providerEpisodes.isEmpty { continue }

            if let tmdbSeason = tmdbByNumber[seasonNumber] {
                merged.append(
                    mergeSeason(
                        tmdb: tmdbSeason,
                        providerEpisodes: providerEpisodes,
                        seasonNumber: seasonNumber,
                        credentials: credentials
                    )
                )
            } else {
                // Rule 4b. The provider has a season TMDB has never heard of — build it from the
                // provider alone.
                merged.append(
                    providerOnlySeason(
                        providerEpisodes: providerEpisodes,
                        seasonNumber: seasonNumber,
                        credentials: credentials
                    )
                )
            }
        }

        // Rule 6.
        return merged.sorted { $0.seasonNumber < $1.seasonNumber }
    }

    // MARK: - One season present in both

    private static func mergeSeason(
        tmdb: ContentSeason,
        providerEpisodes: [ProviderEpisode],
        seasonNumber: Int,
        credentials: PlaylistCredentials
    ) -> ContentSeason {
        let providerByNumber = Dictionary(
            providerEpisodes.map { ($0.episodeNum, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // Rule 4a-i. TMDB episodes the provider carries: TMDB text + provider playability.
        // Rule 4a-ii. TMDB episodes the provider does not carry: **dropped, silently** (owner ruling
        // D2). React computes `isAvailable: false` and then filters on it
        // (`useGetSeriesSeasonsVersionsQuery.ts:266-274`); the intermediate flag has no other reader,
        // so there is nothing to model.
        var episodes: [SeasonEpisode] = tmdb.episodes.compactMap { tmdbEpisode in
            guard let match = providerByNumber[tmdbEpisode.episodeNumber] else { return nil }
            let stream = streamID(of: match)
            return tmdbEpisode
                .withSeasonNumber(seasonNumber)
                .withPlayback(
                    streamId: stream,
                    playbackUrl: playbackURL(streamId: stream, episode: match, credentials: credentials)
                )
        }

        // Rule 4a-iii. Provider episodes TMDB has never heard of, appended with provider metadata.
        let tmdbNumbers = Set(tmdb.episodes.map(\.episodeNumber))
        for providerEpisode in providerEpisodes where !tmdbNumbers.contains(providerEpisode.episodeNum) {
            episodes.append(
                episode(from: providerEpisode, seasonNumber: seasonNumber, credentials: credentials)
            )
        }

        // Rule 5.
        episodes.sort { $0.episodeNumber < $1.episodeNumber }

        return ContentSeason(
            seasonNumber: seasonNumber,
            name: tmdb.name,
            episodeCount: episodes.count,
            episodes: episodes,
            tmdbId: tmdb.tmdbId,
            cover: tmdb.cover
        )
    }

    // MARK: - One season only the provider has

    private static func providerOnlySeason(
        providerEpisodes: [ProviderEpisode],
        seasonNumber: Int,
        credentials: PlaylistCredentials
    ) -> ContentSeason {
        let episodes = providerEpisodes
            .map { episode(from: $0, seasonNumber: seasonNumber, credentials: credentials) }
            .sorted { $0.episodeNumber < $1.episodeNumber }

        return ContentSeason(
            seasonNumber: seasonNumber,
            name: "Season \(seasonNumber)",
            episodeCount: episodes.count,
            episodes: episodes,
            tmdbId: "",
            // React takes the cover from the *first element of the raw array*, not the first by
            // episode number (`:347`). Kept, because the two differ only for an unordered provider
            // and picking a different still would be an invisible divergence with no upside.
            cover: providerEpisodes.first?.info?.movieImage ?? ""
        )
    }

    // MARK: - Field-by-field construction from the provider

    private static func episode(
        from providerEpisode: ProviderEpisode,
        seasonNumber: Int,
        credentials: PlaylistCredentials
    ) -> SeasonEpisode {
        let stream = streamID(of: providerEpisode)
        let plot = providerEpisode.info?.plot
        return SeasonEpisode(
            seasonNumber: seasonNumber,
            episodeNumber: providerEpisode.episodeNum,
            title: providerEpisode.title.flatMap { $0.isEmpty ? nil : $0 }
                ?? "Episode \(providerEpisode.episodeNum)",
            tmdbId: providerEpisode.info?.tmdbId.map(String.init) ?? "",
            duration: providerEpisode.info?.duration ?? "",
            // React fills `plot` and `brief` from the same field (`:292-293`) — the provider has only
            // one blob of text and the UI reads `brief ?? plot`.
            plot: plot ?? "",
            brief: plot ?? "",
            averageVote: providerEpisode.info?.rating ?? 0,
            airDate: providerEpisode.info?.releasedate ?? "",
            backdropPath: providerEpisode.info?.movieImage ?? "",
            streamId: stream,
            playbackUrl: playbackURL(streamId: stream, episode: providerEpisode, credentials: credentials)
        )
    }

    private static func streamID(of episode: ProviderEpisode) -> Int? {
        Int(episode.id.trimmingCharacters(in: .whitespaces))
    }

    /// `{providerUrl}/series/{username}/{password}/{streamId}.{ext}`, default extension **`mp4`**.
    ///
    /// Two notes on the constant. The `mp4` default is React's (`:255`); the shipped tvOS app defaults
    /// to `ts` (`DetailActionHandler.swift:346`) and is the outlier. And when the provider's `id` will
    /// not parse as an integer, React's `parseInt` yields `NaN` and it builds the literal string
    /// `".../NaN.mp4"`; we return `nil` instead, which leaves the episode listed and unplayable —
    /// the same visible outcome without inventing a URL out of a JavaScript artefact.
    private static func playbackURL(
        streamId: Int?,
        episode: ProviderEpisode,
        credentials: PlaylistCredentials
    ) -> String? {
        guard let streamId else { return nil }
        let ext = episode.containerExtension.flatMap { $0.isEmpty ? nil : $0 } ?? "mp4"
        return "\(credentials.normalizedProviderUrl)"
            + "/series/\(credentials.username)/\(credentials.password)/\(streamId).\(ext)"
    }
}
