import Foundation

// MARK: - Models

/// A live category. `channelCount` is what the list prints beside the name.
public struct LiveCategory: Codable, Sendable, Equatable, Identifiable {
    public let id: Int
    public let categoryId: Int
    public let categoryName: String
    public let channelCount: Int
    /// The server's own "recently watched" bucket, which is a category like any other.
    public let isRecentlyWatched: Bool?

    public init(
        id: Int, categoryId: Int, categoryName: String, channelCount: Int, isRecentlyWatched: Bool? = nil
    ) {
        self.id = id
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.channelCount = channelCount
        self.isRecentlyWatched = isRecentlyWatched
    }
}

/// A channel.
///
/// ⚠️ **`categoryId` is a `String` here and an `Int` on the category** — the server's own inconsistency
/// (`useGetLiveCategoryChannelsQuery.ts:14-47` against `useGetLiveCategoriesQuery.ts:25-39`). Kept as it
/// arrives; `LiveChannel.categoryIdValue` is where the two meet.
public struct LiveChannel: Codable, Sendable, Equatable, Identifiable {
    public let streamId: Int
    public let name: String
    public let isPlayable: Bool
    public let categoryId: String?
    public let categoryName: String?
    public let poster: String?
    public let image: String?
    public let posterPath: String?
    public let isFavorite: Bool?
    /// The server's own URL for the stream. Preferred over `streamLink` because it is the one the
    /// backend built for this account.
    public let playbackUrl: String?
    public let streamLink: String?

    public init(
        streamId: Int, name: String, isPlayable: Bool, categoryId: String?, categoryName: String?,
        poster: String?, image: String?, posterPath: String?, isFavorite: Bool?,
        playbackUrl: String?, streamLink: String?
    ) {
        self.streamId = streamId
        self.name = name
        self.isPlayable = isPlayable
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.poster = poster
        self.image = image
        self.posterPath = posterPath
        self.isFavorite = isFavorite
        self.playbackUrl = playbackUrl
        self.streamLink = streamLink
    }

    public var id: Int { streamId }

    /// The category as a number, for comparing against `LiveCategory.categoryId`.
    public var categoryIdValue: Int? { categoryId.flatMap(Int.init) }

    /// What to play. `playbackUrl` first — see its note.
    public var streamURL: String? {
        if let playbackUrl, !playbackUrl.isEmpty { return playbackUrl }
        if let streamLink, !streamLink.isEmpty { return streamLink }
        return nil
    }
}

/// One programme from the provider's `get_short_epg`.
///
/// ⚠️ **`title` and `description` are base64** (`useGetEpgQuery.ts:12-24`). `LiveEPGEntry.decodedTitle`
/// is where that is undone, because a raw base64 string in a UI is the kind of bug that ships.
public struct LiveEPGEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String?
    public let title: String?
    public let description: String?
    public let start: String?
    public let end: String?
    public let startTimestamp: Int?
    public let stopTimestamp: Int?

    private enum CodingKeys: String, CodingKey {
        case id, title, description, start, end
        case startTimestamp = "start_timestamp"
        case stopTimestamp = "stop_timestamp"
    }

    public var decodedTitle: String { Self.decode(title) }
    public var decodedDescription: String { Self.decode(description) }

    public var startsAt: Date? { startTimestamp.map { Date(timeIntervalSince1970: TimeInterval($0)) } }
    public var endsAt: Date? { stopTimestamp.map { Date(timeIntervalSince1970: TimeInterval($0)) } }

    /// A provider timestamp as `HH:mm` in the viewer's own zone, or the input unchanged when it is not a
    /// number.
    ///
    /// `public`, and here rather than in the view, because the Live TV screen had **two identical copies**
    /// of it in one file — and each built a `DateFormatter` per call, inside a list. One cached formatter
    /// is the whole difference.
    public static func clockTime(_ timestamp: String) -> String {
        guard let seconds = Int(timestamp) else { return timestamp }
        return clockFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    /// `nonisolated(unsafe)`: `DateFormatter` is not `Sendable`, and this one is written once and only
    /// ever read. The alternative — a fresh formatter per row — is what this replaces.
    private nonisolated(unsafe) static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = .current
        return formatter
    }()

    /// Base64, or the string itself when it is not.
    ///
    /// Providers are inconsistent about this and a failed decode must not blank the row — the fallback is
    /// the raw value, which at worst looks odd and at best is already plain text.
    ///
    /// `public` because the Live TV screen decodes the same fields off its own EPG model. It had **three
    /// copies of this**, and all three were missing both guards below: without `.ignoreUnknownCharacters`
    /// a provider that wraps or pads its base64 fails to decode at all, and without the `isEmpty` check a
    /// decode that yields nothing blanks the row instead of falling back — which is the whole point of the
    /// paragraph above.
    public static func decode(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        guard let data = Data(base64Encoded: raw, options: .ignoreUnknownCharacters),
              let decoded = String(data: data, encoding: .utf8),
              !decoded.isEmpty
        else { return raw }
        return decoded
    }
}

// MARK: - The service

public protocol LiveTVServiceProtocol: Sendable {
    func categories(page: Int, perPage: Int) async throws -> PagedQuery<LiveCategory>
    func channels(categoryId: Int, page: Int, perPage: Int) async throws -> PagedQuery<LiveChannel>
    /// **The provider, not our backend** — see `PlaylistsService.providerStatus` for why that matters.
    func epg(providerUrl: String, username: String, password: String, streamId: Int) async throws -> [LiveEPGEntry]
}

public struct LiveTVService: LiveTVServiceProtocol {
    private static let base = "/v1/lives"

    private let client: APIClientProtocol
    private let session: URLSession

    public init(client: APIClientProtocol, session: URLSession = .shared) {
        self.client = client
        self.session = session
    }

    public func categories(page: Int, perPage: Int) async throws -> PagedQuery<LiveCategory> {
        let response: APIResponse<LossyDecodedArray<LiveCategory>> = try await client.send(
            APIRequest(
                path: "\(Self.base)/categories",
                queryItems: [
                    URLQueryItem(name: "page", value: String(page)),
                    URLQueryItem(name: "perPage", value: String(perPage))
                ]
            )
        )
        return PagedQuery(pages: [
            Page(items: response.results?.data?.elements ?? [], pagination: response.results?.pagination)
        ])
    }

    public func channels(categoryId: Int, page: Int, perPage: Int) async throws -> PagedQuery<LiveChannel> {
        let response: APIResponse<LossyDecodedArray<LiveChannel>> = try await client.send(
            APIRequest(
                path: "\(Self.base)/categories/\(categoryId)/channels",
                queryItems: [
                    URLQueryItem(name: "page", value: String(page)),
                    URLQueryItem(name: "perPage", value: String(perPage))
                ]
            )
        )
        return PagedQuery(pages: [
            Page(items: response.results?.data?.elements ?? [], pagination: response.results?.pagination)
        ])
    }

    /// `GET {providerUrl}/player_api.php?username&password&action=get_short_epg&stream_id=`.
    ///
    /// No `limit`: React sends none and takes whatever the provider's default is
    /// (`useGetEpgQuery.ts:79-96`). The shipped tvOS app sends `limit=7`, which is a divergence the
    /// research flagged — React wins, per the standing rule.
    public func epg(
        providerUrl: String,
        username: String,
        password: String,
        streamId: Int
    ) async throws -> [LiveEPGEntry] {
        guard var components = URLComponents(string: providerUrl) else {
            throw LiveTVServiceError.badProviderURL
        }
        components.path = "/player_api.php"
        components.queryItems = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "password", value: password),
            URLQueryItem(name: "action", value: "get_short_epg"),
            URLQueryItem(name: "stream_id", value: String(streamId))
        ]
        guard let url = components.url else { throw LiveTVServiceError.badProviderURL }

        let (data, _) = try await session.data(from: url)
        let envelope = try JSONDecoder().decode(EPGEnvelope.self, from: data)
        return envelope.epgListings ?? []
    }

    private struct EPGEnvelope: Decodable {
        let epgListings: [LiveEPGEntry]?

        private enum CodingKeys: String, CodingKey {
            case epgListings = "epg_listings"
        }
    }
}

public enum LiveTVServiceError: Error, Equatable {
    case badProviderURL
}
