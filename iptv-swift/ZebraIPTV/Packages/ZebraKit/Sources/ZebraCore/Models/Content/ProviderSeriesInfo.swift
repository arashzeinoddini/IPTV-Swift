import Foundation

/// The user's own Xtream Codes provider, `action=get_series_info`.
///
/// This is the **only** third-party payload the app decodes, and it is the least trustworthy one in
/// the system: it comes from whatever server the user typed into Add Playlist. Every field is
/// optional or lenient except the two the merge cannot work without — `id` and `episode_num`.
public struct ProviderSeriesInfo: Decodable, Equatable, Sendable {
    /// Keyed by season number **as a string** — the provider sends `{"1": [...], "2": [...]}`.
    /// Keys that are not integers are dropped by `SeasonMerge`, not here, so a malformed key is
    /// visible to a test rather than swallowed at decode time.
    public let episodes: [String: [ProviderEpisode]]

    public init(episodes: [String: [ProviderEpisode]]) {
        self.episodes = episodes
    }

    private enum CodingKeys: String, CodingKey { case episodes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? c.decodeIfPresent([String: LossyDecodedArray<ProviderEpisode>].self, forKey: .episodes))
            ?? [:]
        episodes = raw.mapValues(\.elements)
    }

    /// True when the provider answered but told us nothing usable. React treats this as a **failure**
    /// worth retrying, not as an answer (`useGetSeriesSeasonsVersionsQuery.ts:127-145`).
    public var isEmpty: Bool { episodes.isEmpty }
}

public struct ProviderEpisode: Decodable, Equatable, Sendable {
    /// The provider's stream id, as text. Parsed to `Int` in the merge; a value that will not parse
    /// leaves the episode listed but unplayable (spec §3.4).
    public let id: String
    /// **The merge key.** React reads this field (`:249`); the shipped tvOS app reads the array index
    /// instead (`DetailSeriesInfoLoader.swift:180`) and mis-numbers any sparse or unordered array.
    public let episodeNum: Int
    public let title: String?
    public let containerExtension: String?
    public let info: Info?

    public init(
        id: String,
        episodeNum: Int,
        title: String? = nil,
        containerExtension: String? = nil,
        info: Info? = nil
    ) {
        self.id = id
        self.episodeNum = episodeNum
        self.title = title
        self.containerExtension = containerExtension
        self.info = info
    }

    public struct Info: Decodable, Equatable, Sendable {
        public let tmdbId: Int?
        public let releasedate: String?
        public let plot: String?
        public let duration: String?
        public let movieImage: String?
        public let rating: Double?

        public init(
            tmdbId: Int? = nil,
            releasedate: String? = nil,
            plot: String? = nil,
            duration: String? = nil,
            movieImage: String? = nil,
            rating: Double? = nil
        ) {
            self.tmdbId = tmdbId
            self.releasedate = releasedate
            self.plot = plot
            self.duration = duration
            self.movieImage = movieImage
            self.rating = rating
        }

        private enum CodingKeys: String, CodingKey {
            case tmdbId = "tmdb_id"
            case releasedate, plot, duration
            case movieImage = "movie_image"
            case rating
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tmdbId = c.decodeLenientOptionalInt(forKey: .tmdbId)
            releasedate = c.decodeLenientOptionalString(forKey: .releasedate)
            plot = c.decodeLenientOptionalString(forKey: .plot)
            duration = c.decodeLenientOptionalString(forKey: .duration)
            movieImage = c.decodeLenientOptionalString(forKey: .movieImage)
            rating = c.decodeLenientOptionalDouble(forKey: .rating)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case episodeNum = "episode_num"
        case title
        case containerExtension = "container_extension"
        case info
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `id` arrives as a string on every provider we have seen, but a number is cheap to tolerate
        // and expensive to be wrong about — `decodeLenientString` turns `42` into `"42"`.
        id = c.decodeLenientString(forKey: .id)
        // Providers send this as a number or a numeric string; both parse. An episode with no usable
        // number cannot be keyed against TMDB and cannot be ordered, so it fails to decode and
        // `LossyDecodedArray` drops it rather than letting it collide at episode 0.
        guard let number = c.decodeLenientOptionalInt(forKey: .episodeNum) else {
            throw DecodingError.dataCorruptedError(
                forKey: .episodeNum, in: c, debugDescription: "provider episode has no episode_num"
            )
        }
        episodeNum = number
        title = c.decodeLenientOptionalString(forKey: .title)
        containerExtension = c.decodeLenientOptionalString(forKey: .containerExtension)
        info = c.decodeLenientNested(Info.self, forKey: .info)
    }
}

/// What `SeasonMerge` needs to build a playback URL. A separate type from `UserSelectedPlaylist` so
/// the merge is testable without a session, and so a caller cannot accidentally hand it a playlist
/// that has no credentials.
public struct PlaylistCredentials: Equatable, Sendable {
    public let providerUrl: String
    public let username: String
    public let password: String

    public init(providerUrl: String, username: String, password: String) {
        self.providerUrl = providerUrl
        self.username = username
        self.password = password
    }

    /// React's own validity rule for a playlist, `lib/utils/selected-playlist.ts:7-16`: id, provider
    /// URL and username all non-blank. (`id` is checked by the caller, which has the playlist.)
    public init?(_ playlist: UserSelectedPlaylist?) {
        guard let playlist,
              !playlist.id.trimmed.isEmpty,
              !playlist.providerUrl.trimmed.isEmpty,
              !playlist.username.trimmed.isEmpty
        else { return nil }
        self.init(
            providerUrl: playlist.providerUrl.trimmed,
            username: playlist.username,
            password: playlist.password
        )
    }

    /// The provider URL with any trailing slash removed, so composing a path never doubles it.
    public var normalizedProviderUrl: String {
        var url = providerUrl.trimmed
        while url.hasSuffix("/") { url.removeLast() }
        return url
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
