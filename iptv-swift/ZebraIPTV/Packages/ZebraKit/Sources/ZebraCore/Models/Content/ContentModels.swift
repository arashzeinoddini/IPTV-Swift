import Foundation

/// The two kinds of title the Details screen serves. Narrower than `FeedItemKind` on purpose: genre,
/// live and person have no `/static`, no versions and no seasons, so they cannot reach this screen.
public enum ContentKind: String, Codable, Sendable, CaseIterable {
    case movie
    case series

    /// The path segment `/v2/contents/{…}/{tmdbId}/…` wants.
    public var pathSegment: String {
        switch self {
        case .movie: return "movies"
        case .series: return "series"
        }
    }

    public init?(_ feedKind: FeedItemKind) {
        switch feedKind {
        case .movie: self = .movie
        case .series: self = .series
        case .genre, .live, .person: return nil
        }
    }
}

// MARK: - Static (TMDB) payload

public struct ContentNetwork: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let logoPath: String?

    public init(id: Int, name: String, logoPath: String? = nil) {
        self.id = id
        self.name = name
        self.logoPath = logoPath
    }

    private enum CodingKeys: String, CodingKey { case id, name, logoPath }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLenientInt(forKey: .id)
        name = c.decodeLenientString(forKey: .name)
        logoPath = c.decodeLenientOptionalString(forKey: .logoPath)
    }
}

/// `GET /v2/contents/{movies|series}/{tmdbId}/static` — the one request the screen blocks on.
///
/// One type for both wire shapes, the way `MinifyContentDetails` is: the movie half carries
/// `releaseDate`/`year`/`runtime`, the series half `firstAirDate`/`lastAirDate`/`numberOfSeasons`/
/// `numberOfEpisodes`/`networks`/`seriesType`, and `type` says which to read. Everything optional
/// except `tmdbId`, `type` and `title` — a payload without those describes no screen.
public struct ContentStatic: Codable, Equatable, Sendable {
    public let tmdbId: Int
    public let type: ContentKind
    public let title: String
    public let originalTitle: String?
    public let overview: String?
    public let posterPath: String?
    public let backdropPath: String?
    /// Number **or** string on the wire, like every other `voteAverage` in this app (S2 §3.1).
    public let voteAverage: Double?
    public let voteCount: Int?
    public let genres: [FeedGenre]
    /// YouTube URLs, inline in this payload — the Trailers tab makes no request of its own for them.
    public let trailers: [String]
    public let originalLanguage: String?
    public let status: String?
    public let imdbId: String?
    // movie
    public let releaseDate: String?
    public let year: Int?
    public let runtime: Int?
    // series
    public let firstAirDate: String?
    public let lastAirDate: String?
    public let numberOfSeasons: Int?
    public let numberOfEpisodes: Int?
    public let networks: [ContentNetwork]
    public let seriesType: String?

    public init(
        tmdbId: Int,
        type: ContentKind,
        title: String,
        originalTitle: String? = nil,
        overview: String? = nil,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        voteAverage: Double? = nil,
        voteCount: Int? = nil,
        genres: [FeedGenre] = [],
        trailers: [String] = [],
        originalLanguage: String? = nil,
        status: String? = nil,
        imdbId: String? = nil,
        releaseDate: String? = nil,
        year: Int? = nil,
        runtime: Int? = nil,
        firstAirDate: String? = nil,
        lastAirDate: String? = nil,
        numberOfSeasons: Int? = nil,
        numberOfEpisodes: Int? = nil,
        networks: [ContentNetwork] = [],
        seriesType: String? = nil
    ) {
        self.tmdbId = tmdbId
        self.type = type
        self.title = title
        self.originalTitle = originalTitle
        self.overview = overview
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.voteAverage = voteAverage
        self.voteCount = voteCount
        self.genres = genres
        self.trailers = trailers
        self.originalLanguage = originalLanguage
        self.status = status
        self.imdbId = imdbId
        self.releaseDate = releaseDate
        self.year = year
        self.runtime = runtime
        self.firstAirDate = firstAirDate
        self.lastAirDate = lastAirDate
        self.numberOfSeasons = numberOfSeasons
        self.numberOfEpisodes = numberOfEpisodes
        self.networks = networks
        self.seriesType = seriesType
    }

    private enum CodingKeys: String, CodingKey {
        case tmdbId, type, title, originalTitle, overview, posterPath, backdropPath
        case voteAverage, voteCount, genres, trailers, originalLanguage, status, imdbId
        case releaseDate, year, runtime
        case firstAirDate, lastAirDate, numberOfSeasons, numberOfEpisodes, networks, seriesType
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tmdbId = c.decodeLenientInt(forKey: .tmdbId)
        let rawType = c.decodeLenientString(forKey: .type)
        guard let kind = FeedItemKind(wireValue: rawType).flatMap(ContentKind.init) else {
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: c, debugDescription: "unsupported content type '\(rawType)'"
            )
        }
        type = kind
        title = c.decodeLenientString(forKey: .title)
        originalTitle = c.decodeLenientOptionalString(forKey: .originalTitle)
        overview = c.decodeLenientOptionalString(forKey: .overview)
        posterPath = c.decodeLenientOptionalString(forKey: .posterPath)
        backdropPath = c.decodeLenientOptionalString(forKey: .backdropPath)
        voteAverage = c.decodeLenientOptionalDouble(forKey: .voteAverage)
        voteCount = c.decodeLenientOptionalInt(forKey: .voteCount)
        genres = (try? c.decodeIfPresent(LossyDecodedArray<FeedGenre>.self, forKey: .genres))?
            .elements ?? []
        trailers = c.decodeLenientStringArray(forKey: .trailers)
        originalLanguage = c.decodeLenientOptionalString(forKey: .originalLanguage)
        status = c.decodeLenientOptionalString(forKey: .status)
        imdbId = c.decodeLenientOptionalString(forKey: .imdbId)
        releaseDate = c.decodeLenientOptionalString(forKey: .releaseDate)
        year = c.decodeLenientOptionalInt(forKey: .year)
        runtime = c.decodeLenientOptionalInt(forKey: .runtime)
        firstAirDate = c.decodeLenientOptionalString(forKey: .firstAirDate)
        lastAirDate = c.decodeLenientOptionalString(forKey: .lastAirDate)
        numberOfSeasons = c.decodeLenientOptionalInt(forKey: .numberOfSeasons)
        numberOfEpisodes = c.decodeLenientOptionalInt(forKey: .numberOfEpisodes)
        networks = (try? c.decodeIfPresent(LossyDecodedArray<ContentNetwork>.self, forKey: .networks))?
            .elements ?? []
        seriesType = c.decodeLenientOptionalString(forKey: .seriesType)
    }
}

// MARK: - Versions

/// The quality summary shown on a version card. `healthy` is `nil` when the server does not know,
/// which hides the badge rather than drawing a 0 % one.
public struct VersionReport: Codable, Equatable, Sendable {
    public let healthy: Int?
    public let audios: [String]
    public let codecs: [String]
    public let languages: [String]
    public let subtitles: [String]
    public let videoQualities: [String]

    public init(
        healthy: Int? = nil,
        audios: [String] = [],
        codecs: [String] = [],
        languages: [String] = [],
        subtitles: [String] = [],
        videoQualities: [String] = []
    ) {
        self.healthy = healthy
        self.audios = audios
        self.codecs = codecs
        self.languages = languages
        self.subtitles = subtitles
        self.videoQualities = videoQualities
    }

    private enum CodingKeys: String, CodingKey {
        case healthy, audios, codecs, languages, subtitles, videoQualities
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        healthy = c.decodeLenientOptionalInt(forKey: .healthy)
        audios = c.decodeLenientStringArray(forKey: .audios)
        codecs = c.decodeLenientStringArray(forKey: .codecs)
        languages = c.decodeLenientStringArray(forKey: .languages)
        subtitles = c.decodeLenientStringArray(forKey: .subtitles)
        videoQualities = c.decodeLenientStringArray(forKey: .videoQualities)
    }
}

/// **One copy of this title in one of the user's provider sources.**
///
/// That is the whole definition of a "version" in this product, and it is why the list is empty for a
/// user whose playlists do not carry the title — the backend has already reconciled the provider
/// against TMDB to produce this array.
///
/// A movie version *is* a stream and carries its own `playbackUrl`. A series version is the
/// provider's id for the *show*; its episodes only exist after `SeasonMerge`, so it has no URL.
///
/// `isDefault` is in the payload and is read by nothing in either app — deliberately not modelled
/// (research §3.1).
public struct ContentVersion: Codable, Equatable, Sendable, Identifiable {
    /// The discriminated id. Modelling it as an enum rather than two optional `Int`s is what stops
    /// a movie's `streamId` from ever being compared against a series' `seriesId` — the two id spaces
    /// overlap numerically, exactly as they do for live channels vs. titles in `FeedRowPatch`.
    public enum Handle: Codable, Equatable, Sendable, Hashable {
        case stream(Int)
        case series(Int)

        public var rawID: Int {
            switch self {
            case .stream(let id), .series(let id): return id
            }
        }
    }

    public var id: Handle { handle }
    public let handle: Handle
    /// The provider's own name for this copy — the only thing distinguishing two versions to the user.
    public let title: String
    /// Movies only. `nil` for a series version.
    public let playbackUrl: String?
    public let isSelected: Bool
    public let report: VersionReport?

    public init(
        handle: Handle,
        title: String,
        playbackUrl: String? = nil,
        isSelected: Bool = false,
        report: VersionReport? = nil
    ) {
        self.handle = handle
        self.title = title
        self.playbackUrl = playbackUrl
        self.isSelected = isSelected
        self.report = report
    }

    private enum CodingKeys: String, CodingKey {
        case streamId, seriesId, title, playbackUrl, isSelected, report
    }

    /// `streamId` present → a movie version; `seriesId` present → a series version. React discriminates
    /// the same way (`'seriesId' in item`), just structurally rather than by a field.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let streamId = c.decodeLenientOptionalInt(forKey: .streamId) {
            handle = .stream(streamId)
        } else if let seriesId = c.decodeLenientOptionalInt(forKey: .seriesId) {
            handle = .series(seriesId)
        } else {
            throw DecodingError.dataCorruptedError(
                forKey: .title, in: c,
                debugDescription: "a version has neither streamId nor seriesId"
            )
        }
        title = c.decodeLenientString(forKey: .title)
        playbackUrl = c.decodeLenientOptionalString(forKey: .playbackUrl)
        isSelected = c.decodeLenientBool(forKey: .isSelected)
        report = c.decodeLenientNested(VersionReport.self, forKey: .report)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch handle {
        case .stream(let id): try c.encode(id, forKey: .streamId)
        case .series(let id): try c.encode(id, forKey: .seriesId)
        }
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(playbackUrl, forKey: .playbackUrl)
        try c.encode(isSelected, forKey: .isSelected)
        try c.encodeIfPresent(report, forKey: .report)
    }

    /// A copy with `isSelected` recomputed against `selection` — the local patch applied after
    /// `POST /v2/contents/select-version` returns. See `SeasonMerge` note on **KI-43**: React writes
    /// this patch under a key no query owns, so it never lands; ours does, because `QueryKey`
    /// components are all `String`.
    public func selecting(_ selection: Handle) -> ContentVersion {
        ContentVersion(
            handle: handle,
            title: title,
            playbackUrl: playbackUrl,
            isSelected: handle == selection,
            report: report
        )
    }
}

// MARK: - Seasons and episodes

/// One episode, after the merge. `streamId` and `playbackUrl` are **never** on the wire — they are
/// what the provider contributes in `SeasonMerge`.
public struct SeasonEpisode: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(seasonNumber)-\(episodeNumber)" }
    public let seasonNumber: Int
    public let episodeNumber: Int
    public let title: String
    /// A `String` on the wire, unlike every other `tmdbId` in the app.
    public let tmdbId: String?
    /// A `String` on the wire (e.g. `"42"`, `"00:42:00"`), so it is kept as text.
    public let duration: String?
    public let plot: String?
    public let brief: String?
    public let averageVote: Double?
    public let airDate: String?
    public let backdropPath: String?
    public let streamId: Int?
    public let playbackUrl: String?

    public init(
        seasonNumber: Int,
        episodeNumber: Int,
        title: String,
        tmdbId: String? = nil,
        duration: String? = nil,
        plot: String? = nil,
        brief: String? = nil,
        averageVote: Double? = nil,
        airDate: String? = nil,
        backdropPath: String? = nil,
        streamId: Int? = nil,
        playbackUrl: String? = nil
    ) {
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.title = title
        self.tmdbId = tmdbId
        self.duration = duration
        self.plot = plot
        self.brief = brief
        self.averageVote = averageVote
        self.airDate = airDate
        self.backdropPath = backdropPath
        self.streamId = streamId
        self.playbackUrl = playbackUrl
    }

    private enum CodingKeys: String, CodingKey {
        case seasonNumber, episodeNumber, title, tmdbId, duration, plot, brief
        case averageVote, airDate, backdropPath, streamId, playbackUrl
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // The `/seasons` payload nests episodes inside a season, which supplies the number; when it
        // does not, 0 is the honest answer and the merge will not match it to anything.
        seasonNumber = c.decodeLenientInt(forKey: .seasonNumber)
        episodeNumber = c.decodeLenientInt(forKey: .episodeNumber)
        title = c.decodeLenientString(forKey: .title)
        tmdbId = c.decodeLenientOptionalString(forKey: .tmdbId)
        duration = c.decodeLenientOptionalString(forKey: .duration)
        plot = c.decodeLenientOptionalString(forKey: .plot)
        brief = c.decodeLenientOptionalString(forKey: .brief)
        averageVote = c.decodeLenientOptionalDouble(forKey: .averageVote)
        airDate = c.decodeLenientOptionalString(forKey: .airDate)
        backdropPath = c.decodeLenientOptionalString(forKey: .backdropPath)
        streamId = c.decodeLenientOptionalInt(forKey: .streamId)
        playbackUrl = c.decodeLenientOptionalString(forKey: .playbackUrl)
    }

    /// The merged copy: TMDB text kept verbatim, the provider's playability written over it.
    func withPlayback(streamId: Int?, playbackUrl: String?) -> SeasonEpisode {
        SeasonEpisode(
            seasonNumber: seasonNumber,
            episodeNumber: episodeNumber,
            title: title,
            tmdbId: tmdbId,
            duration: duration,
            plot: plot,
            brief: brief,
            averageVote: averageVote,
            airDate: airDate,
            backdropPath: backdropPath,
            streamId: streamId,
            playbackUrl: playbackUrl
        )
    }

    func withSeasonNumber(_ number: Int) -> SeasonEpisode {
        SeasonEpisode(
            seasonNumber: number,
            episodeNumber: episodeNumber,
            title: title,
            tmdbId: tmdbId,
            duration: duration,
            plot: plot,
            brief: brief,
            averageVote: averageVote,
            airDate: airDate,
            backdropPath: backdropPath,
            streamId: streamId,
            playbackUrl: playbackUrl
        )
    }
}

public struct ContentSeason: Codable, Equatable, Sendable, Identifiable {
    public var id: Int { seasonNumber }
    public let seasonNumber: Int
    public let name: String
    /// **Recomputed by the merge**, never trusted from the wire — the wire count describes TMDB's
    /// idea of the season, and after the merge the list is the provider's.
    public let episodeCount: Int
    public let episodes: [SeasonEpisode]
    public let tmdbId: String?
    public let cover: String?

    public init(
        seasonNumber: Int,
        name: String,
        episodeCount: Int,
        episodes: [SeasonEpisode],
        tmdbId: String? = nil,
        cover: String? = nil
    ) {
        self.seasonNumber = seasonNumber
        self.name = name
        self.episodeCount = episodeCount
        self.episodes = episodes
        self.tmdbId = tmdbId
        self.cover = cover
    }

    private enum CodingKeys: String, CodingKey {
        case seasonNumber, name, episodeCount, episodes, tmdbId, cover
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let number = c.decodeLenientInt(forKey: .seasonNumber)
        seasonNumber = number
        name = c.decodeLenientString(forKey: .name)
        let decoded = (try? c.decodeIfPresent(LossyDecodedArray<SeasonEpisode>.self, forKey: .episodes))?
            .elements ?? []
        // The wire nests episodes under the season, so most of them carry no `seasonNumber` of their
        // own. Stamp it here, once, so nothing downstream has to remember to.
        episodes = decoded.map { $0.seasonNumber == 0 ? $0.withSeasonNumber(number) : $0 }
        episodeCount = c.decodeLenientOptionalInt(forKey: .episodeCount) ?? episodes.count
        tmdbId = c.decodeLenientOptionalString(forKey: .tmdbId)
        cover = c.decodeLenientOptionalString(forKey: .cover)
    }

    /// `GET /v2/contents/series/{tmdbId}/seasons` wraps the array in an object.
    public struct Payload: Codable, Equatable, Sendable {
        public let tmdbId: Int?
        public let seasons: [ContentSeason]

        public init(tmdbId: Int? = nil, seasons: [ContentSeason]) {
            self.tmdbId = tmdbId
            self.seasons = seasons
        }

        private enum CodingKeys: String, CodingKey { case tmdbId, seasons }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tmdbId = c.decodeLenientOptionalInt(forKey: .tmdbId)
            seasons = (try? c.decodeIfPresent(LossyDecodedArray<ContentSeason>.self, forKey: .seasons))?
                .elements ?? []
        }
    }
}

// MARK: - Cast, crew, similar

public struct CastMember: Codable, Equatable, Sendable, Identifiable {
    public var id: Int { tmdbId }
    public let tmdbId: Int
    public let name: String
    public let character: String?
    public let profilePath: String?
    public let order: Int?

    public init(tmdbId: Int, name: String, character: String? = nil, profilePath: String? = nil, order: Int? = nil) {
        self.tmdbId = tmdbId
        self.name = name
        self.character = character
        self.profilePath = profilePath
        self.order = order
    }

    private enum CodingKeys: String, CodingKey { case tmdbId, name, character, profilePath, order }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tmdbId = c.decodeLenientInt(forKey: .tmdbId)
        name = c.decodeLenientString(forKey: .name)
        character = c.decodeLenientOptionalString(forKey: .character)
        profilePath = c.decodeLenientOptionalString(forKey: .profilePath)
        order = c.decodeLenientOptionalInt(forKey: .order)
    }
}

public struct CrewMember: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(tmdbId)-\(job ?? "")" }
    public let tmdbId: Int
    public let name: String
    public let job: String?
    public let department: String?
    public let profilePath: String?

    public init(tmdbId: Int, name: String, job: String? = nil, department: String? = nil, profilePath: String? = nil) {
        self.tmdbId = tmdbId
        self.name = name
        self.job = job
        self.department = department
        self.profilePath = profilePath
    }

    private enum CodingKeys: String, CodingKey { case tmdbId, name, job, department, profilePath }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tmdbId = c.decodeLenientInt(forKey: .tmdbId)
        name = c.decodeLenientString(forKey: .name)
        job = c.decodeLenientOptionalString(forKey: .job)
        department = c.decodeLenientOptionalString(forKey: .department)
        profilePath = c.decodeLenientOptionalString(forKey: .profilePath)
    }

    /// React renders `"{job} · {department}"`, dropping the separator when there is no department
    /// (`CastCrew.tsx:90`).
    public var roleLabel: String {
        guard let department, !department.isEmpty else { return job ?? "" }
        return "\(job ?? "") · \(department)"
    }
}

public struct CastCrew: Codable, Equatable, Sendable {
    public let cast: [CastMember]
    public let crew: [CrewMember]

    public init(cast: [CastMember] = [], crew: [CrewMember] = []) {
        self.cast = cast
        self.crew = crew
    }

    private enum CodingKeys: String, CodingKey { case cast, crew }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cast = (try? c.decodeIfPresent(LossyDecodedArray<CastMember>.self, forKey: .cast))?.elements ?? []
        crew = (try? c.decodeIfPresent(LossyDecodedArray<CrewMember>.self, forKey: .crew))?.elements ?? []
    }

    public var isEmpty: Bool { cast.isEmpty && crew.isEmpty }
}

public struct SimilarContent: Codable, Equatable, Sendable, Identifiable {
    public var id: Int { tmdbId }
    public let tmdbId: Int
    public let title: String
    public let brief: String?
    public let backdropPath: String?
    public let posterPath: String?

    public init(tmdbId: Int, title: String, brief: String? = nil, backdropPath: String? = nil, posterPath: String? = nil) {
        self.tmdbId = tmdbId
        self.title = title
        self.brief = brief
        self.backdropPath = backdropPath
        self.posterPath = posterPath
    }

    private enum CodingKeys: String, CodingKey { case tmdbId, title, brief, backdropPath, posterPath }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tmdbId = c.decodeLenientInt(forKey: .tmdbId)
        title = c.decodeLenientString(forKey: .title)
        brief = c.decodeLenientOptionalString(forKey: .brief)
        backdropPath = c.decodeLenientOptionalString(forKey: .backdropPath)
        posterPath = c.decodeLenientOptionalString(forKey: .posterPath)
    }
}

// MARK: - Select version

public struct SelectVersionRequest: Encodable, Equatable, Sendable {
    public let tmdbId: Int
    public let type: ContentKind
    public let streamId: Int?
    public let seriesId: Int?
    /// React hard-codes `false` at its only call site (`Versions.tsx:116`).
    public let resetWatch: Bool

    public init(tmdbId: Int, type: ContentKind, handle: ContentVersion.Handle, resetWatch: Bool = false) {
        self.tmdbId = tmdbId
        self.type = type
        switch handle {
        case .stream(let id):
            streamId = id
            seriesId = nil
        case .series(let id):
            streamId = nil
            seriesId = id
        }
        self.resetWatch = resetWatch
    }

    private enum CodingKeys: String, CodingKey {
        case tmdbId, type, streamId, seriesId
        case resetWatch = "reset_watch"
    }
}
