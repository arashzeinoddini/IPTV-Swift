import Foundation

/// The Details screen's endpoints. `APIConfiguration` bakes `/api` into the base URL, so every path
/// starts at `/v2/`. Nothing here caches or retries — `QueryClient` owns both, exactly as in
/// `FeedService`.
///
/// **Two endpoints React implements and never calls are deliberately absent:** `/counts`
/// (`versionsCount` is `versions.count`) and `/watch-progress` (the value comes from the cache the
/// session prefetch warms — S7 §2.1). The shipped tvOS app calls both only because it has neither a
/// session prefetch nor a persisted cache.
public protocol ContentServiceProtocol: Sendable {
    /// `GET /v2/contents/{movies|series}/{tmdbId}/static` — the one request the screen blocks on.
    func staticData(tmdbId: Int, kind: ContentKind) async throws -> ContentStatic

    /// `GET /v2/contents/{movies|series}/{tmdbId}/versions-with-report`. Signed-in users only.
    func versions(tmdbId: Int, kind: ContentKind) async throws -> [ContentVersion]

    /// `GET /v2/contents/series/{tmdbId}/seasons`.
    ///
    /// Takes **only** `tmdbId`: the version's `seriesId` is never sent to our backend, so this half of
    /// the merge is identical for every version of a series. Switching version changes only the
    /// provider half (`SeasonMerge`).
    func seasons(tmdbId: Int) async throws -> [ContentSeason]

    /// `GET /v2/contents/{movies|series}/{tmdbId}/cast-crew`.
    func castCrew(tmdbId: Int, kind: ContentKind) async throws -> CastCrew

    /// `GET /v2/contents/{movies|series}/{tmdbId}/similar`.
    func similar(tmdbId: Int, kind: ContentKind) async throws -> [SimilarContent]

    /// `POST /v2/contents/select-version`. The response body is ignored by both apps — the local
    /// patch is what updates the UI — so this returns nothing but can throw.
    func selectVersion(_ request: SelectVersionRequest) async throws
}

public enum ContentServiceError: Error, Equatable, Sendable {
    /// `success == false`, or `success == true` with the payload missing.
    case unsuccessful(message: String?)
}

public struct ContentService: ContentServiceProtocol {
    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    public func staticData(tmdbId: Int, kind: ContentKind) async throws -> ContentStatic {
        let response: APIResponse<ContentStatic> = try await client.send(
            APIRequest(path: path(kind, tmdbId, "static"))
        )
        return try unwrap(response)
    }

    public func versions(tmdbId: Int, kind: ContentKind) async throws -> [ContentVersion] {
        let response: APIResponse<LossyDecodedArray<ContentVersion>> = try await client.send(
            APIRequest(path: path(kind, tmdbId, "versions-with-report"))
        )
        return try unwrap(response).elements
    }

    public func seasons(tmdbId: Int) async throws -> [ContentSeason] {
        let response: APIResponse<ContentSeason.Payload> = try await client.send(
            APIRequest(path: "/v2/contents/series/\(tmdbId)/seasons")
        )
        return try unwrap(response).seasons
    }

    public func castCrew(tmdbId: Int, kind: ContentKind) async throws -> CastCrew {
        let response: APIResponse<CastCrew> = try await client.send(
            APIRequest(path: path(kind, tmdbId, "cast-crew"))
        )
        return try unwrap(response)
    }

    public func similar(tmdbId: Int, kind: ContentKind) async throws -> [SimilarContent] {
        let response: APIResponse<LossyDecodedArray<SimilarContent>> = try await client.send(
            APIRequest(path: path(kind, tmdbId, "similar"))
        )
        return try unwrap(response).elements
    }

    public func selectVersion(_ request: SelectVersionRequest) async throws {
        let response: APIResponse<SelectVersionResult> = try await client.send(
            APIRequest(path: "/v2/contents/select-version", method: .post, jsonBody: request)
        )
        guard response.success else {
            throw ContentServiceError.unsuccessful(message: response.message)
        }
    }

    // MARK: -

    private func path(_ kind: ContentKind, _ tmdbId: Int, _ suffix: String) -> String {
        "/v2/contents/\(kind.pathSegment)/\(tmdbId)/\(suffix)"
    }

    /// `LossyDecodedArray` is `Decodable` only, so the bound here is `Decodable`, not `Codable` —
    /// nothing in this file re-encodes a response.
    private func unwrap<T: Decodable & Sendable>(_ response: APIResponse<T>) throws -> T {
        guard response.success, let data = response.results?.data else {
            throw ContentServiceError.unsuccessful(message: response.message)
        }
        return data
    }

    /// The select-version response payload. Decoded so a malformed body still counts as a refusal
    /// rather than a transport error, but neither app reads the returned ids.
    private struct SelectVersionResult: Codable, Sendable {
        let streamId: Int?
        let seriesId: Int?
    }
}
