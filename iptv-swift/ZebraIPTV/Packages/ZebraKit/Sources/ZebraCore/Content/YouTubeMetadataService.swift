import Foundation

/// One trailer's title, author and thumbnail, from YouTube's public oEmbed endpoint.
///
/// React fetches the same three fields per visible trailer card (`Trailers.tsx:230`,
/// `useGetYouTubeMetadataQuery`); the trailer URLs themselves arrive inline in `/static` and are not a
/// request of their own.
public struct YouTubeMetadata: Codable, Equatable, Sendable {
    public let title: String?
    public let authorName: String?
    public let thumbnailUrl: String?

    public init(title: String? = nil, authorName: String? = nil, thumbnailUrl: String? = nil) {
        self.title = title
        self.authorName = authorName
        self.thumbnailUrl = thumbnailUrl
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case authorName = "author_name"
        case thumbnailUrl = "thumbnail_url"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.decodeLenientOptionalString(forKey: .title)
        authorName = c.decodeLenientOptionalString(forKey: .authorName)
        thumbnailUrl = c.decodeLenientOptionalString(forKey: .thumbnailUrl)
    }
}

public protocol YouTubeMetadataServiceProtocol: Sendable {
    func metadata(for videoURL: String) async throws -> YouTubeMetadata
}

/// `GET https://www.youtube.com/oembed?url=…&format=json`.
///
/// Like `ProviderSeriesService`, this builds its own token-free `APIClient`: youtube.com is a third
/// party and our bearer token has no business being sent there.
public struct YouTubeMetadataService: YouTubeMetadataServiceProtocol {
    public static let host = "https://www.youtube.com"

    private let client: APIClientProtocol

    public init(client: APIClientProtocol? = nil) {
        self.client = client ?? APIClient(configuration: APIConfiguration(baseURL: Self.host))
    }

    public func metadata(for videoURL: String) async throws -> YouTubeMetadata {
        try await client.send(
            APIRequest(
                path: "/oembed",
                queryItems: [
                    URLQueryItem(name: "url", value: videoURL),
                    URLQueryItem(name: "format", value: "json")
                ]
            )
        )
    }
}

// MARK: - Video ids

public enum YouTubeVideoID {
    /// The eleven-character id inside a `watch?v=`, `youtu.be/`, `embed/` or `shorts/` URL.
    ///
    /// Used for the poster fallback: oEmbed can be slow or rate-limited, and a thumbnail derived from
    /// the id needs no request at all.
    public static func extract(from urlString: String) -> String? {
        guard let components = URLComponents(string: urlString.trimmingCharacters(in: .whitespaces))
        else { return nil }

        if let queryID = components.queryItems?.first(where: { $0.name == "v" })?.value,
           !queryID.isEmpty {
            return queryID
        }

        let segments = components.path.split(separator: "/").map(String.init)
        if let last = segments.last, !last.isEmpty, last != "watch" {
            return last
        }
        return nil
    }

    /// `https://img.youtube.com/vi/{id}/hqdefault.jpg`.
    public static func thumbnailURL(for urlString: String) -> String? {
        guard let id = extract(from: urlString) else { return nil }
        return "https://img.youtube.com/vi/\(id)/hqdefault.jpg"
    }
}
