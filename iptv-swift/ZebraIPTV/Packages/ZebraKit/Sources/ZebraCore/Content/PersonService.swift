import Foundation

/// The Person screen's two endpoints.
///
/// ## The path is the bug (KI-57)
///
/// **Person details are served on the `/collections/` path, with the trailing slash.** React says so in
/// a comment it clearly earned the hard way (`useGetPersonDetailsQuery.ts:57-59`):
///
/// > backend serves person details on the `/collections/` path; plain `/v2/contents/persons/{id}`
/// > returns 404 (verified against staging).
///
/// The KMP screen calls `"/api/v1/contents/persons/$tmdbId"` (`DetailApi.kt:447`) — the plain path,
/// and `v1`. So its details request 404s, `PersonState.details` stays nil, and
/// `PersonFeedSectionBuilder` turns that into an empty section list, which the feed renders as a
/// skeleton that never resolves. That is the endless spinner the owner hit from Cast & Crew, and it is
/// not a focus or a UI problem: it is one wrong URL, three layers down.
///
/// Nothing here caches or retries — `QueryClient` owns both, exactly as in `ContentService`.
public protocol PersonServiceProtocol: Sendable {
    /// `GET /v2/contents/persons/{tmdbId}/collections/`
    func details(tmdbId: Int) async throws -> PersonDetails

    /// `GET /v2/contents/persons/{tmdbId}/collections/{segment}` — one page of one credit list.
    func collection(
        tmdbId: Int,
        kind: PersonCollectionKind,
        page: Int,
        perPage: Int
    ) async throws -> Page<FeedItem>
}

public struct PersonService: PersonServiceProtocol {
    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    public func details(tmdbId: Int) async throws -> PersonDetails {
        // The trailing slash is load-bearing — see the note above.
        let response: APIResponse<PersonDetails> = try await client.send(
            APIRequest(path: "\(Self.base)/\(tmdbId)/collections/")
        )
        guard response.success, let payload = response.results?.data else {
            throw ContentServiceError.unsuccessful(message: response.message)
        }
        return payload
    }

    public func collection(
        tmdbId: Int,
        kind: PersonCollectionKind,
        page: Int = PageDefaults.initialPageParam,
        perPage: Int = PersonPageSize.items
    ) async throws -> Page<FeedItem> {
        let query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "perPage", value: String(perPage))
        ]
        let response: APIResponse<LossyDecodedArray<FeedItem>> = try await client.send(
            APIRequest(
                path: "\(Self.base)/\(tmdbId)/collections/\(kind.pathSegment)",
                queryItems: query
            )
        )
        guard response.success, let results = response.results else {
            throw ContentServiceError.unsuccessful(message: response.message)
        }
        // An absent `data` is an empty page, not a failure: a credit list can legitimately come back
        // with nothing on a page past the end.
        return Page(items: results.data?.elements ?? [], pagination: results.pagination)
    }

    private static let base = "/v2/contents/persons"
}

public enum PersonPageSize {
    /// `perPage = 10` (`useGetPersonCollectionItemsQuery.ts:66`).
    public static let items = 10
}

/// `hasNext` decides, the same rule the feed's item lists use — React reads
/// `pagination.hasNext` and stops on it (`useGetPersonCollectionItemsQuery.ts:88-93`).
public enum PersonNextPageRule {
    public static let items = NextPageRule.hasNext(_:) as @Sendable (Page<FeedItem>) -> Int?
}
