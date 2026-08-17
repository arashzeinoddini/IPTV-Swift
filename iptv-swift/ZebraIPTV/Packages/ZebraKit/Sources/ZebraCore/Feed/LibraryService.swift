import Foundation
import os

// MARK: - Errors

/// "HTTP 200, but the envelope refuses", for the two library mutations.
///
/// Same shape and same reason as `FeedServiceError` and `AuthServiceError`: the caller has to be able
/// to tell a well-formed refusal from a transport or HTTP failure, because only the latter is worth a
/// retry.
public enum LibraryServiceError: Error, Equatable, Sendable {
    case unsuccessful(message: String?)
    /// The item carries neither a `tmdbId` nor a `streamId`, or is a kind the endpoint does not accept
    /// (genre, person). Unreachable through the card menu — `CardMenu.isEnabled(for:isGuest:)` is the
    /// guard — but a programming error rather than a server one if it ever happens.
    case unsupportedItem
}

// MARK: - Favourites

/// The body of `POST /v1/favorites/toggle`.
///
/// Exactly React's `ToggleFavoriteRequest` (`services/favorites/useToggleFavoriteMutation.ts:11-15`):
/// `{ tmdbId?, streamId?, type }`, with `type` one of `movie` | `series` | `live`. The absent id is
/// **omitted**, not sent as null — `encodeIfPresent`, matching axios dropping `undefined`.
public struct FavoriteToggleTarget: Equatable, Sendable, Encodable {
    public let tmdbId: Int?
    public let streamId: Int?
    /// `FeedItemKind.rawValue` already spells these three exactly.
    public let type: String

    public init(tmdbId: Int? = nil, streamId: Int? = nil, type: String) {
        self.tmdbId = tmdbId
        self.streamId = streamId
        self.type = type
    }

    /// The card-menu path. `nil` for anything the endpoint cannot address.
    ///
    /// Mirrors the two call sites' unpacking: movie/series send `tmdbId` only
    /// (`FeedGridItem.tsx:325`), live sends `streamId` only (`FeedLiveItem.tsx:252`). Sending both
    /// would be a third shape neither app produces.
    public init?(item: FeedItem) {
        switch item.type {
        case .movie, .series:
            guard let tmdbId = item.tmdbId else { return nil }
            self.init(tmdbId: tmdbId, type: item.type.rawValue)
        case .live:
            guard let streamId = item.streamId else { return nil }
            self.init(streamId: streamId, type: item.type.rawValue)
        case .genre, .person:
            return nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case tmdbId, streamId, type
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(tmdbId, forKey: .tmdbId)
        try container.encodeIfPresent(streamId, forKey: .streamId)
        try container.encode(type, forKey: .type)
    }
}

/// `results.data` of the toggle response.
struct FavoriteToggleResult: Decodable, Sendable {
    let isFavorite: Bool

    private enum CodingKeys: String, CodingKey { case isFavorite }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Lenient in the T1.2b style: a provider that answers `"true"` must not fail the whole call,
        // because the caller has already mutated the server state by the time it decodes.
        isFavorite = container.decodeProviderBool(forKey: .isFavorite, default: false)
    }
}

public protocol FavoritesServiceProtocol: Sendable {
    /// `POST /v1/favorites/toggle`. Returns the item's **new** favourite state, which is what decides
    /// whether the card leaves the favorites row (`CardMenu.outcome(after:…)`).
    func toggle(_ target: FavoriteToggleTarget) async throws -> Bool
}

public struct FavoritesService: FavoritesServiceProtocol {
    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    public func toggle(_ target: FavoriteToggleTarget) async throws -> Bool {
        let response: APIResponse<FavoriteToggleResult> = try await client.send(
            APIRequest(path: Path.toggleFavorite, method: .post, jsonBody: target)
        )
        guard response.success, let data = response.results?.data else {
            throw LibraryServiceError.unsuccessful(message: response.message)
        }
        return data.isFavorite
    }

    private enum Path {
        static let toggleFavorite = "/v1/favorites/toggle"
    }
}

// MARK: - Watch progress

public protocol WatchProgressServiceProtocol: Sendable {
    /// `POST /v1/watching` — where the position comes from, and it is the player's business.
    ///
    /// This used to say posting progress "stays there", meaning in the player, on the strength of React
    /// keeping it in `postWatchingProgress`. React keeps the *call* there; the endpoint is the same one as
    /// the delete below, and it had no Swift implementation at all — so **nothing has written watch
    /// progress since S7**. See `WatchProgressReporter`, which decides when to call this.
    ///
    /// - Returns: the server's `watchId` when it gives one (`results.data.id`), `nil` for both "accepted
    ///   without an id" and "refused". The caller has nothing different to do in either case.
    ///
    /// Note the version: **v1**, not v2. Every other content endpoint here is `/api/v2/…`, and this
    /// slice's planning notes guessed `POST /api/v2/watching`; React posts to `/v1/watching`
    /// (`watching.api.ts:66`).
    func report(_ payload: WatchingPayload) async -> Int?

    /// `DELETE /v1/watching/{watchId}` — *remove from continue watching*, from the card menu.
    func deleteProgress(watchID: String) async throws
}

public struct WatchProgressService: WatchProgressServiceProtocol {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "watch-progress")

    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    public func report(_ payload: WatchingPayload) async -> Int? {
        do {
            let response: APIResponse<WatchId> = try await client.send(
                APIRequest(path: Path.watching, method: .post, jsonBody: payload)
            )
            return response.results?.data?.id
        } catch {
            // **Swallowed, as React swallows it** (`watching.api.ts:67-70`). A failed progress write must
            // not surface anywhere: the user is watching something and there is nothing they could do
            // about it. The next tick, or the exit report, carries the position instead.
            Self.logger.warning("progress report failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// `res.data?.results?.data?.id` (`watching.api.ts:67`).
    public struct WatchId: Decodable, Sendable {
        public let id: Int?
    }

    public func deleteProgress(watchID: String) async throws {
        let trimmed = watchID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LibraryServiceError.unsupportedItem }
        let escaped = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmed

        let request = APIRequest(path: "\(Path.watching)/\(escaped)", method: .delete)
        do {
            let response: APIStatusResponse = try await client.send(request)
            guard response.success else {
                Self.logger.debug(
                    "watch-progress delete refused: \(response.message ?? "", privacy: .public)"
                )
                throw LibraryServiceError.unsuccessful(message: response.message)
            }
        } catch let error as APIError where error.kind == .decoding {
            // **A 2xx with a body we cannot read is a success, not a failure.**
            //
            // `APIClient.responseData` validates the status *before* decoding, so `.decoding` here means
            // the server accepted the delete and answered with something that is not our envelope — a
            // `204 No Content`, an empty body, a bare `"true"`. Treating that as a failure is what made
            // a perfectly good removal silently do nothing.
            //
            // React cannot hit this: `deleteWatchingProgress` (`lib/watching/watching.api.ts:105-111`)
            // just returns `response.data`, axios only rejects on a non-2xx, and
            // `useDeleteWatchProgressMutation` never inspects the envelope — so **any 2xx runs
            // `onSuccess`**. The envelope check above is ours, kept because a server that does answer
            // `success: false` should still be believed; this branch is what stops it inventing a
            // failure the web client would never have reported.
            Self.logger.debug("watch-progress delete: 2xx with no readable envelope, treated as done")
        }
    }

    private enum Path {
        static let watching = "/v1/watching"
    }
}
