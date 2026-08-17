import Foundation
import OSLog

/// The five playlist calls, and the sixth that is not ours.
///
/// `/v1/hybrid-playlist` throughout — the playlists feature never moved to v2.
public protocol PlaylistsServiceProtocol: Sendable {
    func list(page: Int, perPage: Int) async throws -> PagedQuery<UserSelectedPlaylist>
    func details(id: String) async throws -> PlaylistDetails
    func create(_ request: CreatePlaylistRequest) async throws -> PlaylistCreation
    /// `PUT`, **no body** (`useSelectPlaylistMutation.ts:45-57`). The response carries `{id, isSelected}`
    /// and React never reads it, so neither does this.
    func select(id: String) async throws
    func delete(id: String) async throws
    /// The provider's own status, straight from its Xtream endpoint.
    func providerStatus(providerUrl: String, username: String, password: String) async throws -> ProviderAccountStatus
}

public struct PlaylistsService: PlaylistsServiceProtocol {
    private static let base = "/v1/hybrid-playlist"
    private static let logger = Logger(subsystem: "com.zebraiptv.tvOS", category: "playlists")

    private let client: APIClientProtocol
    /// The provider call bypasses `APIClient` entirely — see `providerStatus`.
    private let session: URLSession

    public init(client: APIClientProtocol, session: URLSession = .shared) {
        self.client = client
        self.session = session
    }

    public func list(page: Int, perPage: Int) async throws -> PagedQuery<UserSelectedPlaylist> {
        let response: APIResponse<LossyDecodedArray<UserSelectedPlaylist>> = try await client.send(
            APIRequest(
                path: Self.base,
                queryItems: [
                    URLQueryItem(name: "page", value: String(page)),
                    URLQueryItem(name: "perPage", value: String(perPage))
                ]
            )
        )
        return PagedQuery(pages: [
            Page(
                items: response.results?.data?.elements ?? [],
                pagination: response.results?.pagination
            )
        ])
    }

    public func details(id: String) async throws -> PlaylistDetails {
        let response: APIResponse<PlaylistDetails> = try await client.send(
            APIRequest(path: "\(Self.base)/\(id)")
        )
        guard let details = response.results?.data else {
            throw PlaylistsServiceError.unsuccessful(message: response.message)
        }
        return details
    }

    public func create(_ request: CreatePlaylistRequest) async throws -> PlaylistCreation {
        // **`APIRawResultsResponse`, not `APIResponse`.** This endpoint puts the playlist directly in
        // `results` with no `data` wrapper — the only one in the API that does.
        let response: APIRawResultsResponse<PlaylistCreation> = try await client.send(
            APIRequest(path: Self.base, method: .post, jsonBody: request)
        )
        guard let creation = response.results else {
            throw PlaylistsServiceError.unsuccessful(message: response.message)
        }
        return creation
    }

    public func select(id: String) async throws {
        let response: APIStatusResponse = try await client.send(
            APIRequest(path: "\(Self.base)/\(id)", method: .put)
        )
        guard response.success else {
            throw PlaylistsServiceError.unsuccessful(message: response.message)
        }
    }

    public func delete(id: String) async throws {
        do {
            let response: APIStatusResponse = try await client.send(
                APIRequest(path: "\(Self.base)/\(id)", method: .delete)
            )
            guard response.success else {
                throw PlaylistsServiceError.unsuccessful(message: response.message)
            }
        } catch let error as APIError where error.kind == .decoding {
            // **A 2xx we cannot read is a success.** `APIClient` validates the status before decoding, so
            // `.decoding` here means the delete was accepted and answered with something that is not our
            // envelope — a `204`, an empty body, a bare `true`. `WatchProgressService.deleteProgress`
            // records the same finding, from the same class of endpoint.
            Self.logger.debug("playlist delete accepted with an unreadable body — treated as success")
        }
    }

    /// **Not our backend, and deliberately not through `APIClient`.**
    ///
    /// React uses a bare `axios` for this (`useGetPlaylistStatusFromProviderQuery.ts:1,74`): no base URL,
    /// no `Authorization` header, no interceptors. Sending our bearer token to a third-party IPTV provider
    /// would hand it our session, so the bypass is the point, not an oversight.
    ///
    /// The body is `user_info` when the provider wraps it and the whole document when it does not (`:83`).
    public func providerStatus(
        providerUrl: String,
        username: String,
        password: String
    ) async throws -> ProviderAccountStatus {
        guard var components = URLComponents(string: providerUrl) else {
            throw PlaylistsServiceError.badProviderURL
        }
        components.path = "/player_api.php"
        components.queryItems = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "password", value: password)
        ]
        guard let url = components.url else { throw PlaylistsServiceError.badProviderURL }

        let (data, _) = try await session.data(from: url)
        let decoder = JSONDecoder()
        if let wrapper = try? decoder.decode(ProviderStatusWrapper.self, from: data),
           let info = wrapper.userInfo {
            return info
        }
        return try decoder.decode(ProviderAccountStatus.self, from: data)
    }

    private struct ProviderStatusWrapper: Decodable {
        let userInfo: ProviderAccountStatus?

        private enum CodingKeys: String, CodingKey {
            case userInfo = "user_info"
        }
    }
}

public enum PlaylistsServiceError: Error, Equatable {
    case unsuccessful(message: String?)
    case badProviderURL
}
