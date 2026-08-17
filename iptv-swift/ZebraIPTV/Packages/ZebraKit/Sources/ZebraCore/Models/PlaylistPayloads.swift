import Foundation

// MARK: - Details

/// `GET /v1/hybrid-playlist/{id}` — **a different shape from the list**, and knowingly so.
///
/// The list endpoint returns `UserSelectedPlaylist`, the same type `/v1/me` gives for
/// `selectedPlaylist`, with the Xtream credentials as plain `username` / `password`. This one renames the
/// user to `configUsername` and buries the rest in two nested objects
/// (`useGetPlaylistDetailsQuery.ts:11-58`). Both are ported rather than reconciled, because the server
/// sends both and the details modal reads fields that only exist here.
public struct PlaylistDetails: Decodable, Sendable, Equatable {
    public struct ServerInfo: Decodable, Sendable, Equatable {
        public let url: String?
        public let port: String?
        public let timezone: String?

        // `server_protocol` is in the payload and neither app reads it — React types it and never
        // touches it (`useGetPlaylistDetailsQuery.ts:33`). Left undecoded rather than carried: an unread
        // field is either a missed behaviour or noise, and this one is noise.
        private enum CodingKeys: String, CodingKey {
            case url, port, timezone
        }
    }

    public struct AccountInfo: Decodable, Sendable, Equatable {
        public let status: String?
        public let message: String?
        public let expDate: String?
        /// ⚠️ **Typed `String` by the server, and React tests it for truthiness**
        /// (`PlaylistDetailsModal.tsx:126`) — so `"0"` renders as **Yes**. Kept as the string it is; the
        /// view decides, and `PlaylistTrial.isOn` is where that decision is written down.
        public let isTrial: String?
        /// ⚠️ The provider password, in the clear. React prints it (`:122`).
        public let password: String?
        public let username: String?
        public let activeCons: String?
        public let maxConnections: String?

        private enum CodingKeys: String, CodingKey {
            case status, message, password, username
            case expDate = "exp_date"
            case isTrial = "is_trial"
            case activeCons = "active_cons"
            case maxConnections = "max_connections"
        }
    }

    public let id: String
    public let providerUrl: String?
    public let configUsername: String?
    public let title: String?
    public let isSelected: Bool?
    public let status: String?
    public let serverInfo: ServerInfo?
    public let accountInfo: AccountInfo?
    public let expireAt: String?
    public let vodCount: Int?
    public let seriesCount: Int?
    public let liveCount: Int?
    public let errorMessage: String?
    public let lastSyncAt: String?
}

/// How React decides whether to print **Yes**.
///
/// It is `Boolean(accountInfo.is_trial)` on a `String`, so every non-empty value is true — including
/// `"0"` and `"false"`. Reproduced exactly, and named so the next reader sees it is not an oversight.
public enum PlaylistTrial {
    public static func isOn(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return !raw.isEmpty
    }
}

// MARK: - Creation

/// `POST /v1/hybrid-playlist` — the request.
///
/// `title` is omitted when blank rather than sent empty (`useCreatePlaylistMutation.ts:63-68`).
public struct CreatePlaylistRequest: Encodable, Sendable, Equatable {
    public let url: String
    public let username: String
    public let password: String
    public let title: String?

    public init(url: String, username: String, password: String, title: String?) {
        self.url = url
        self.username = username
        self.password = password
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = (trimmed?.isEmpty ?? true) ? nil : trimmed
    }
}

/// The create response.
///
/// ⚠️ **`results` is the playlist object directly, not `results.data`** — the one endpoint in this API
/// that skips the inner envelope (`useCreatePlaylistMutation.ts:16-32`). Decoded with
/// `APIRawResultsResponse` for that reason.
public struct PlaylistCreation: Decodable, Sendable, Equatable {
    public let id: String
    public let title: String?
    public let status: String?
    public let isSelected: Bool?
    public let centrifugoToken: String
    public let centrifugoChannel: String
    public let centrifugoWsUrl: String
}

// MARK: - Progress

/// The `playlist_create_status` push, over the same socket the login flow uses.
///
/// Building a playlist is asynchronous: the POST returns immediately with Centrifugo credentials and the
/// server reports progress over the socket (`usePlaylistProgress.ts:6-19`).
///
/// ⚠️ **React does not check `playlistId` against the one it created** (`:104-107`) — any
/// `playlist_create_status` on the socket is accepted. The Kotlin client *does* compare
/// (`CentrifugoServiceImpl.kt:86`), and so does this: the two clients disagreed, and accepting another
/// playlist's progress would drive this wizard's bar with someone else's numbers.
public struct PlaylistProgressUpdate: Decodable, Sendable, Equatable {
    public let playlistId: String?
    public let status: String?
    /// 0–100. **This is what drives the bar**, not `status` (`BuildingPlaylistStep.tsx:16-21`).
    public let progress: Int?
    public let message: String?
    public let vodCount: Int?
    public let seriesCount: Int?
    public let liveCount: Int?
    public let errorMessage: String?
}

/// Where a build has got to. The four terminal-ish states the server sends.
public enum PlaylistBuildStatus: String, Sendable {
    case pending
    case syncing
    case success
    case failed

    public init(_ raw: String?) {
        self = PlaylistBuildStatus(rawValue: raw?.lowercased() ?? "") ?? .pending
    }

    public var isFinished: Bool { self == .success || self == .failed }
}

// MARK: - The provider's own answer

/// `GET {providerUrl}/player_api.php?username&password` — the provider, not our backend.
///
/// A bare request with no base URL, no auth header and no interceptors
/// (`useGetPlaylistStatusFromProviderQuery.ts:1,74`), and the body is `user_info` when present and the
/// whole document otherwise (`:83`).
public struct ProviderAccountStatus: Decodable, Sendable, Equatable {
    public let status: String?
    public let message: String?
    public let activeCons: String?
    public let maxConnections: String?
    public let expDate: String?
    public let isTrial: String?

    private enum CodingKeys: String, CodingKey {
        case status, message
        case activeCons = "active_cons"
        case maxConnections = "max_connections"
        case expDate = "exp_date"
        case isTrial = "is_trial"
    }
}

/// The Centrifugo envelope around a `playlist_create_status` push.
///
/// The same three levels as `CentrifugoLoginPush` — `push.pub.data` — because it is the same socket.
public struct CentrifugoPlaylistProgressPush: Decodable, Sendable {
    public struct Push: Decodable, Sendable {
        public struct Publication: Decodable, Sendable {
            public let data: PlaylistProgressUpdate
        }

        public let pub: Publication
    }

    public let push: Push
}
