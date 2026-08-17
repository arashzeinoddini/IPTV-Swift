import Foundation

/// When to ask the provider whether the selected playlist has expired.
///
/// ## Why this exists at all
///
/// **The backend's `expireAt` goes stale.** It is written when the playlist is created or synced; the
/// user's subscription with their IPTV provider ends on the provider's clock, not ours. React refreshes
/// it by asking the provider directly and writing the answer back over the session's copy
/// (`PlayListXtreamCodeCheckProvider.tsx:64-70`) — and that is the whole reason `exp_date` exists on
/// `ProviderAccountStatus`.
///
/// It was ported and read by nothing, which is the same signal `searchId` gave: a field with no consumer
/// is a behaviour that was missed, not a field the server sends for free.
///
/// ## The rule
///
/// Ask **at most once an hour**, and again immediately whenever the playlist changes
/// (`:53-57`). The identity is the credentials themselves — a different provider, user or password is a
/// different account and its expiry has nothing to do with the last one's.
public struct PlaylistExpiryRefresh: Equatable, Sendable {
    /// `ONE_HOUR_MS` (`:52`).
    public static let interval: TimeInterval = 3600

    /// What was last checked, and when. Persisted by the caller; React keeps it in `localStorage`.
    public struct LastCheck: Codable, Equatable, Sendable {
        public let playlistHash: String
        public let checkedAt: Date

        public init(playlistHash: String, checkedAt: Date) {
            self.playlistHash = playlistHash
            self.checkedAt = checkedAt
        }
    }

    /// The credentials as one comparable value. React hashes the same three fields (`:38-42`).
    public static func hash(_ credentials: XtreamAccount) -> String {
        "\(credentials.providerUrl)|\(credentials.username)|\(credentials.password)"
    }

    /// - Returns: whether to ask the provider now.
    public static func shouldCheck(
        credentials: XtreamAccount,
        last: LastCheck?,
        now: Date
    ) -> Bool {
        guard let last else { return true }
        if last.playlistHash != hash(credentials) { return true }
        return now.timeIntervalSince(last.checkedAt) > interval
    }
}

/// The selected playlist's provider login — what the expiry check and the EPG need, and our own backend
/// never sees.
public struct XtreamAccount: Equatable, Sendable {
    public let providerUrl: String
    public let username: String
    public let password: String

    public init(providerUrl: String, username: String, password: String) {
        self.providerUrl = providerUrl
        self.username = username
        self.password = password
    }
}
