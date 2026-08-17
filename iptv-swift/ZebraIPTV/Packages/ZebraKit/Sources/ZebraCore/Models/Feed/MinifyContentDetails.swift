import Foundation

/// A genre reference on a minify payload.
public struct FeedGenre: Codable, Equatable, Sendable, Identifiable {
    public let id: Int?
    public let name: String

    public init(id: Int? = nil, name: String) {
        self.id = id
        self.name = name
    }

    private enum CodingKeys: String, CodingKey { case id, name }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.decodeLenientOptionalInt(forKey: .id)
        name = container.decodeLenientString(forKey: .name)
    }
}

/// The episode a series resumes on.
public struct MinifyDefaultEpisode: Codable, Equatable, Sendable {
    public let tmdbId: Int?
    public let name: String?
    public let overview: String?
    public let airDate: String?
    public let stillPath: String?
    public let runtime: Int?
    public let voteAverage: Double?

    public init(
        tmdbId: Int? = nil,
        name: String? = nil,
        overview: String? = nil,
        airDate: String? = nil,
        stillPath: String? = nil,
        runtime: Int? = nil,
        voteAverage: Double? = nil
    ) {
        self.tmdbId = tmdbId
        self.name = name
        self.overview = overview
        self.airDate = airDate
        self.stillPath = stillPath
        self.runtime = runtime
        self.voteAverage = voteAverage
    }

    private enum CodingKeys: String, CodingKey {
        case tmdbId, name, overview, airDate, stillPath, runtime, voteAverage
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tmdbId = container.decodeLenientOptionalInt(forKey: .tmdbId)
        name = container.decodeLenientOptionalString(forKey: .name)
        overview = container.decodeLenientOptionalString(forKey: .overview)
        airDate = container.decodeLenientOptionalString(forKey: .airDate)
        stillPath = container.decodeLenientOptionalString(forKey: .stillPath)
        runtime = container.decodeLenientOptionalInt(forKey: .runtime)
        voteAverage = container.decodeLenientOptionalDouble(forKey: .voteAverage)
    }
}

/// `GET /v2/contents/{movies|series}/{tmdbId}/minify` — the hero's subject detail.
///
/// **One type for both variants.** Everything is optional except `tmdbId` and `type` (S2 §3.1),
/// because the movie and series payloads are the same object with different halves filled in.
///
/// ⚠️ **The movie variant carries no `watchProgress`** — only the series one does. For movies the
/// progress bar comes from the feed item's own `watchProgress` (i.e. from the continue-watching row's
/// payload, which the cache holds), never from here. That is why `watchProgress` is optional and why
/// `HeroPresentation` takes the item as well as the details.
public struct MinifyContentDetails: Codable, Equatable, Sendable {
    public let tmdbId: Int
    /// `"movie"` | `"series"` | `"genre"` | `"live"` — kept as a `String` because the genre and live
    /// minify endpoints reuse this shape with values `FeedItemKind` would have to guess at.
    public let type: String
    public let title: String?
    public let overview: String?
    public let backdropPath: String?
    public let posterPath: String?
    public let originalLanguage: String?
    /// **May arrive as a number or a string** — decoded leniently either way (S2 §3.1).
    public let voteAverage: Double?
    public let genres: [FeedGenre]
    public let releaseDate: String?
    public let year: Int?
    /// Minutes. Movies only.
    public let runtime: Int?
    public let firstAirDate: String?
    public let numberOfSeasons: Int?
    public let numberOfEpisodes: Int?
    public let defaultEpisode: MinifyDefaultEpisode?
    /// Series only — see the type doc.
    public let watchProgress: WatchProgress?

    public init(
        tmdbId: Int,
        type: String,
        title: String? = nil,
        overview: String? = nil,
        backdropPath: String? = nil,
        posterPath: String? = nil,
        originalLanguage: String? = nil,
        voteAverage: Double? = nil,
        genres: [FeedGenre] = [],
        releaseDate: String? = nil,
        year: Int? = nil,
        runtime: Int? = nil,
        firstAirDate: String? = nil,
        numberOfSeasons: Int? = nil,
        numberOfEpisodes: Int? = nil,
        defaultEpisode: MinifyDefaultEpisode? = nil,
        watchProgress: WatchProgress? = nil
    ) {
        self.tmdbId = tmdbId
        self.type = type
        self.title = title
        self.overview = overview
        self.backdropPath = backdropPath
        self.posterPath = posterPath
        self.originalLanguage = originalLanguage
        self.voteAverage = voteAverage
        self.genres = genres
        self.releaseDate = releaseDate
        self.year = year
        self.runtime = runtime
        self.firstAirDate = firstAirDate
        self.numberOfSeasons = numberOfSeasons
        self.numberOfEpisodes = numberOfEpisodes
        self.defaultEpisode = defaultEpisode
        self.watchProgress = watchProgress
    }

    /// A copy carrying a different watch position.
    ///
    /// Everything here is `let`, which is right for a decoded payload — but the hero's progress bar reads
    /// this entry, and after the player reports a position the cached copy is stale until something
    /// rewrites it. `WatchProgressCachePatch` does that rewrite; this is how.
    public func replacingWatchProgress(_ watchProgress: WatchProgress?) -> MinifyContentDetails {
        MinifyContentDetails(
            tmdbId: tmdbId,
            type: type,
            title: title,
            overview: overview,
            backdropPath: backdropPath,
            posterPath: posterPath,
            originalLanguage: originalLanguage,
            voteAverage: voteAverage,
            genres: genres,
            releaseDate: releaseDate,
            year: year,
            runtime: runtime,
            firstAirDate: firstAirDate,
            numberOfSeasons: numberOfSeasons,
            numberOfEpisodes: numberOfEpisodes,
            defaultEpisode: defaultEpisode,
            watchProgress: watchProgress
        )
    }

    private enum CodingKeys: String, CodingKey {
        case tmdbId, type, title, name, overview, description
        case backdropPath, posterPath, backdrop, poster
        case originalLanguage, voteAverage, genres, releaseDate, year, runtime
        case firstAirDate, numberOfSeasons, numberOfEpisodes, defaultEpisode, watchProgress
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        guard let tmdbId = container.decodeLenientOptionalInt(forKey: .tmdbId) else {
            throw DecodingError.dataCorruptedError(
                forKey: .tmdbId,
                in: container,
                debugDescription: "minify details without a tmdbId identify nothing"
            )
        }
        guard let type = container.decodeLenientOptionalString(forKey: .type)?.nilIfEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "minify details without a type cannot be laid out"
            )
        }
        self.tmdbId = tmdbId
        self.type = type

        // The genre endpoint reuses this shape with `name`/`description`/`poster`/`backdrop`.
        title = container.decodeLenientOptionalString(forKey: .title)
            ?? container.decodeLenientOptionalString(forKey: .name)
        overview = container.decodeLenientOptionalString(forKey: .overview)
            ?? container.decodeLenientOptionalString(forKey: .description)
        backdropPath = container.decodeLenientOptionalString(forKey: .backdropPath)
            ?? container.decodeLenientOptionalString(forKey: .backdrop)
        posterPath = container.decodeLenientOptionalString(forKey: .posterPath)
            ?? container.decodeLenientOptionalString(forKey: .poster)
        originalLanguage = container.decodeLenientOptionalString(forKey: .originalLanguage)
        voteAverage = container.decodeLenientOptionalDouble(forKey: .voteAverage)
        genres = (try? container.decodeIfPresent(LossyDecodedArray<FeedGenre>.self, forKey: .genres))?
            .elements ?? []
        releaseDate = container.decodeLenientOptionalString(forKey: .releaseDate)
        year = container.decodeLenientOptionalInt(forKey: .year)
        runtime = container.decodeLenientOptionalInt(forKey: .runtime)
        firstAirDate = container.decodeLenientOptionalString(forKey: .firstAirDate)
        numberOfSeasons = container.decodeLenientOptionalInt(forKey: .numberOfSeasons)
        numberOfEpisodes = container.decodeLenientOptionalInt(forKey: .numberOfEpisodes)
        defaultEpisode = container.decodeLenientNested(MinifyDefaultEpisode.self, forKey: .defaultEpisode)
        watchProgress = container.decodeLenientNested(WatchProgress.self, forKey: .watchProgress)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tmdbId, forKey: .tmdbId)
        try container.encode(type, forKey: .type)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(overview, forKey: .overview)
        try container.encodeIfPresent(backdropPath, forKey: .backdropPath)
        try container.encodeIfPresent(posterPath, forKey: .posterPath)
        try container.encodeIfPresent(originalLanguage, forKey: .originalLanguage)
        try container.encodeIfPresent(voteAverage, forKey: .voteAverage)
        try container.encode(genres, forKey: .genres)
        try container.encodeIfPresent(releaseDate, forKey: .releaseDate)
        try container.encodeIfPresent(year, forKey: .year)
        try container.encodeIfPresent(runtime, forKey: .runtime)
        try container.encodeIfPresent(firstAirDate, forKey: .firstAirDate)
        try container.encodeIfPresent(numberOfSeasons, forKey: .numberOfSeasons)
        try container.encodeIfPresent(numberOfEpisodes, forKey: .numberOfEpisodes)
        try container.encodeIfPresent(defaultEpisode, forKey: .defaultEpisode)
        try container.encodeIfPresent(watchProgress, forKey: .watchProgress)
    }

    // MARK: - Derived

    public var isSeries: Bool { type.lowercased().contains("series") }

    /// `year`, else the four leading digits of whichever date the payload carries.
    public var resolvedYear: Int? {
        if let year { return year }
        for candidate in [releaseDate, firstAirDate] {
            guard let prefix = candidate?.prefix(4), let value = Int(prefix) else { continue }
            return value
        }
        return nil
    }

    public var coverPath: String? { backdropPath ?? posterPath }
}
