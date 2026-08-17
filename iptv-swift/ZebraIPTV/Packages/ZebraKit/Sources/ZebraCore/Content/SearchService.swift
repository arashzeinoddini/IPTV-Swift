import Foundation

// MARK: - Results

/// A movie or series result. Four fields — search returns less than the feed does.
public struct SearchTitle: Codable, Sendable, Equatable, Identifiable {
    public let tmdbId: Int
    public let name: String?
    public let poster: String?
    public let backdrop: String?
    public let type: String?

    public var id: Int { tmdbId }
    public var kind: FeedItemKind { FeedItemKind(rawValue: type ?? "") ?? .movie }
}

/// A live channel result. **A different shape from a title** — `streamId` and `streamLink`, no tmdb id.
///
/// `streamLink` is what makes a live result playable before Live TV has ever been opened: it is the only
/// place the URL arrives outside the channel list.
public struct SearchLiveResult: Codable, Sendable, Equatable, Identifiable {
    public let streamId: Int
    public let name: String?
    public let poster: String?
    public let streamLink: String?
    public let categoryId: String?
    public let categoryName: String?

    public var id: Int { streamId }
}

public struct SearchPerson: Codable, Sendable, Equatable, Identifiable {
    public let tmdbId: Int
    public let name: String?
    public let originalName: String?
    public let profilePath: String?
    public let knownForDepartment: String?

    public var id: Int { tmdbId }
}

/// One search response: four buckets, their totals, and the recents.
///
/// ⚠️ **An empty query is not an empty search.** With no `q` the endpoint returns the user's recent
/// searches (`useSearchQuery.ts:70`), which is why `recents` lives on the same response.
public struct SearchResults: Codable, Sendable, Equatable {
    public let searchId: String?
    public let movie: [SearchTitle]?
    public let series: [SearchTitle]?
    public let persons: [SearchPerson]?
    public let live: [SearchLiveResult]?
    public let movieTotal: Int?
    public let seriesTotal: Int?
    public let personsTotal: Int?
    public let liveTotal: Int?
    public let recents: [String]?

    public static let empty = SearchResults(
        searchId: nil, movie: nil, series: nil, persons: nil, live: nil,
        movieTotal: nil, seriesTotal: nil, personsTotal: nil, liveTotal: nil, recents: nil
    )

    public var isEmpty: Bool {
        (movie?.isEmpty ?? true) && (series?.isEmpty ?? true)
            && (persons?.isEmpty ?? true) && (live?.isEmpty ?? true)
    }
}

// MARK: - The service

public protocol SearchServiceProtocol: Sendable {
    /// - Parameter query: `nil` or empty asks for the recents instead of a search.
    func search(query: String?, limit: Int) async throws -> SearchResults

    /// One more page of **one** band.
    ///
    /// Search *is* paginated, per row, keyed on the `searchId` the first response hands back
    /// (`useSearchCollectionQuery.ts:59-60`). The first response is the first page of every band at once;
    /// this is how the second page of just Movies, or just Live, arrives.
    func collection(
        kind: SearchCollectionKind,
        searchId: String,
        page: Int,
        perPage: Int
    ) async throws -> SearchCollectionPage
}

/// Which band is being paged.
public enum SearchCollectionKind: String, Sendable {
    case movie, series, person, live
}

/// A page of one band.
///
/// The items arrive in whichever of the four shapes the band holds, so this decodes all of them and the
/// caller reads the one it asked for — the same trick React's `SearchCollectionItem` union plays.
public struct SearchCollectionPage: Sendable {
    public let titles: [SearchTitle]
    public let persons: [SearchPerson]
    public let live: [SearchLiveResult]
    public let hasNext: Bool
    public let page: Int

    public init(
        titles: [SearchTitle], persons: [SearchPerson], live: [SearchLiveResult],
        hasNext: Bool, page: Int
    ) {
        self.titles = titles
        self.persons = persons
        self.live = live
        self.hasNext = hasNext
        self.page = page
    }
}

public struct SearchService: SearchServiceProtocol {
    /// `limit: 10` (`Search.screen.tsx:120`).
    public static let defaultLimit = 10

    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    public func search(query: String?, limit: Int = SearchService.defaultLimit) async throws -> SearchResults {
        var items = [URLQueryItem(name: "limit", value: String(limit))]
        // Omitted rather than sent empty — an absent `q` is what asks for the recents.
        if let query, !query.isEmpty { items.append(URLQueryItem(name: "q", value: query)) }

        let response: APIResponse<SearchResults> = try await client.send(
            APIRequest(path: "/v2/search", queryItems: items)
        )
        return response.results?.data ?? .empty
    }

    public func collection(
        kind: SearchCollectionKind,
        searchId: String,
        page: Int,
        perPage: Int = SearchService.defaultLimit
    ) async throws -> SearchCollectionPage {
        let response: APIResponse<SearchCollectionData> = try await client.send(
            APIRequest(
                path: "/v2/search/collection/\(kind.rawValue)/\(searchId)",
                queryItems: [
                    URLQueryItem(name: "page", value: String(page)),
                    URLQueryItem(name: "perPage", value: String(perPage))
                ]
            )
        )
        let data = response.results?.data
        return SearchCollectionPage(
            titles: data?.titles ?? [],
            persons: data?.persons ?? [],
            live: data?.live ?? [],
            // **The server's `hasNext` and nothing else.** React's `getNextPageParam` says so in a
            // comment — *"use hasNext from backend (most reliable)"* — after computing a page number it
            // then ignores (`useSearchCollectionQuery.ts:95-106`).
            hasNext: response.results?.pagination?.hasNext ?? false,
            page: page
        )
    }

    /// `results.data` of a collection page: one `items` array whose element shape depends on the band.
    private struct SearchCollectionData: Decodable {
        let titles: [SearchTitle]
        let persons: [SearchPerson]
        let live: [SearchLiveResult]

        private enum CodingKeys: String, CodingKey { case items }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            // Decoded three ways and the caller keeps the one it asked for. A band of movies produces an
            // empty `persons`, which costs nothing and means the caller needs no type switch.
            titles = (try? container.decode(LossyDecodedArray<SearchTitle>.self, forKey: .items).elements) ?? []
            persons = (try? container.decode(LossyDecodedArray<SearchPerson>.self, forKey: .items).elements) ?? []
            live = (try? container.decode(LossyDecodedArray<SearchLiveResult>.self, forKey: .items).elements) ?? []
        }
    }
}
