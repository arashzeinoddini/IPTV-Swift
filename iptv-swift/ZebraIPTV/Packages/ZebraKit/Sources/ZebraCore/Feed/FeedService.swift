import Foundation
import os

/// The three feed endpoints Home needs.
///
/// `APIConfiguration` bakes `/api` into the base URL, so every path here starts at `/v2/`. Nothing in
/// this file caches, retries or mutates state — `QueryClient` owns all three (S2 §3.2).
public protocol FeedServiceProtocol: Sendable {
    /// `GET /v2/feed/home` — the row descriptors. `perPage` is always `FeedPageSize.collections` (5).
    func collections(page: Int, type: String?, genreId: String?) async throws -> Page<FeedCollection>

    /// `GET /v2/feed/home/{key}` — one row's cards.
    func items(
        collectionKey: String,
        page: Int,
        perPage: Int,
        type: String?,
        genreId: String?
    ) async throws -> Page<FeedItem>

    /// `GET /v2/contents/{movies|series}/{tmdbId}/minify` — the hero's subject detail.
    func minify(tmdbId: Int, kind: FeedItemKind) async throws -> MinifyContentDetails
}

/// "HTTP 200, but the envelope refuses" — the same shape `AuthServiceError` has, for the same reason:
/// a caller must be able to tell a well-formed refusal from a transport or HTTP failure.
public enum FeedServiceError: Error, Equatable, Sendable {
    /// `success == false`, or `success == true` with the payload missing.
    case unsuccessful(message: String?)
    /// The requested kind has no minify endpoint (genre, live, person) — a programming error, not a
    /// server one. `FeedItem.drivesHero` is the guard that keeps it unreachable.
    case unsupportedMinifyKind(FeedItemKind)
}

/// `APIClient`-backed implementation.
public struct FeedService: FeedServiceProtocol {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "feed-service")

    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    // MARK: - Collections

    public func collections(
        page: Int = PageDefaults.initialPageParam,
        type: String? = nil,
        genreId: String? = nil
    ) async throws -> Page<FeedCollection> {
        var query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "perPage", value: String(FeedPageSize.collections))
        ]
        appendIfPresent(&query, name: "type", value: type)
        appendIfPresent(&query, name: "genre_id", value: genreId)

        let response: APIResponse<LossyDecodedArray<FeedCollection>> = try await client.send(
            APIRequest(path: Path.collections, queryItems: query)
        )
        return try makePage(from: response, area: "collections")
    }

    // MARK: - Items

    public func items(
        collectionKey: String,
        page: Int = PageDefaults.initialPageParam,
        perPage: Int = FeedPageSize.items,
        type: String? = nil,
        genreId: String? = nil
    ) async throws -> Page<FeedItem> {
        var query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "perPage", value: String(perPage))
        ]
        appendIfPresent(&query, name: "type", value: type)
        appendIfPresent(&query, name: "genre_id", value: genreId)

        let escapedKey = collectionKey.addingPercentEncoding(
            withAllowedCharacters: .urlPathAllowed
        ) ?? collectionKey

        let response: APIResponse<LossyDecodedArray<FeedItem>> = try await client.send(
            APIRequest(path: "\(Path.collections)/\(escapedKey)", queryItems: query)
        )
        return try makePage(from: response, area: "items(\(collectionKey))")
    }

    // MARK: - Minify

    public func minify(tmdbId: Int, kind: FeedItemKind) async throws -> MinifyContentDetails {
        guard let segment = kind.minifyPathSegment else {
            throw FeedServiceError.unsupportedMinifyKind(kind)
        }

        let response: APIResponse<MinifyContentDetails> = try await client.send(
            APIRequest(path: "/v2/contents/\(segment)/\(tmdbId)/minify")
        )

        guard response.success, let details = response.results?.data else {
            throw FeedServiceError.unsuccessful(message: response.message)
        }
        return details
    }

    // MARK: - Envelope

    /// Unwraps the standard envelope into a `Page`, keeping the `pagination` block so the caller's
    /// `NextPageRule` has something to read.
    private func makePage<Element: Codable & Sendable>(
        from response: APIResponse<LossyDecodedArray<Element>>,
        area: String
    ) throws -> Page<Element> {
        guard response.success, let results = response.results, let list = results.data else {
            throw FeedServiceError.unsuccessful(message: response.message)
        }
        if list.dropped > 0 {
            Self.logger.debug(
                "feed \(area, privacy: .public): dropped \(list.dropped, privacy: .public) undecodable entries"
            )
        }
        return Page(items: list.elements, pagination: results.pagination)
    }

    private func appendIfPresent(_ query: inout [URLQueryItem], name: String, value: String?) {
        guard let value, !value.isEmpty else { return }
        query.append(URLQueryItem(name: name, value: value))
    }

    private enum Path {
        static let collections = "/v2/feed/home"
    }
}

// MARK: - Paging rules

/// Which `NextPageRule` each feed query uses.
///
/// The two rules are genuinely different and both are real (**KI-18**): the collections list treats
/// `pagination.total` as a **page count**, while the items list trusts `pagination.hasNext`. They read
/// the same object and disagree; naming them here is the only defence against someone "unifying" them.
public enum FeedNextPageRule {
    /// `GET /v2/feed/home` — `total <= 1 || page >= total` means no more rows.
    public static let collections = NextPageRule.totalPages(_:) as @Sendable (Page<FeedCollection>) -> Int?
    /// `GET /v2/feed/home/{key}` — `hasNext` is authoritative ("most reliable", per the web client).
    public static let items = NextPageRule.hasNext(_:) as @Sendable (Page<FeedItem>) -> Int?
}
