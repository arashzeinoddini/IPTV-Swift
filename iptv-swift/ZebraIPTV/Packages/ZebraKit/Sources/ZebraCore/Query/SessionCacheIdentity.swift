import CryptoKit
import Foundation

/// *Whose* data a persisted query snapshot holds.
///
/// ## Why this exists (KI-41)
///
/// `PersistedCache` used to bust on `version` and `maxAge` only. Nothing tied a snapshot to a session,
/// so a guest's Home — six public collections — survived a sign-in and was served from disk within a
/// millisecond of launch, before the account's own ten-row feed could get a word in. Worse, the same
/// hole would show one account's feed to another. This value is recorded in the snapshot and compared
/// on restore, exactly the way `version` already is: a mismatch discards the whole file.
///
/// ## Why it is safe to write to a plain file
///
/// `FileQueryPersister` writes unencrypted JSON to Application Support. **No token and no secret may
/// ever reach it**, so the identity is derived, never copied:
///
/// * `SessionSnapshot` carries no user id — `SessionUser` is `email` / `firstName` / `lastName`, and an
///   email is exactly the kind of personal data that must not be written in clear. (`selectedPlaylist`
///   does carry a `userId`, but only once a playlist has been chosen, so it cannot identify every
///   account.)
/// * So an account's identity is a **SHA-256 digest of its bearer token**, hex-encoded. A digest is
///   one-way: it distinguishes two sessions without letting anyone reconstruct either token.
/// * The digest is taken over a **domain separator** plus the token, so the value in our file can never
///   coincide with a `sha256(token)` used as a lookup key anywhere else — a leaked cache file is then
///   useless even as a correlation handle.
/// * A guest and "no session at all" never hash anything: they get their own constants. A guest's
///   bearer token is the shared `SessionStore.guestToken`, so every guest legitimately shares one
///   cache identity.
///
/// The digest changes if the token ever changes for the same user. That direction is the safe one: an
/// unnecessary bust costs one refetch, a missed bust is the bug being fixed here.
public struct SessionCacheIdentity: Sendable, Equatable, Hashable, CustomStringConvertible {

    /// The value written to disk. Opaque on purpose — read it only to compare.
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// No persisted session and not a guest either: signed out, or before the first sign-in.
    ///
    /// Deliberately **not** named `none`: `PersistedCache.session` is an `Optional`, and `.none` there
    /// would silently mean `Optional.none` instead of this.
    public static let noSession = SessionCacheIdentity(rawValue: "none")

    /// Every guest shares one identity — they all send the same `SessionStore.guestToken` and so all
    /// see the same public feed.
    public static let guest = SessionCacheIdentity(rawValue: "guest")

    /// Domain separation, versioned so a future change of scheme busts every existing snapshot.
    private static let domainSeparator = "zebra.query-cache.session.v1:"

    /// An account's identity: `SHA-256(domainSeparator + token)`, hex.
    public static func account(token: String) -> SessionCacheIdentity {
        let digest = SHA256.hash(data: Data((domainSeparator + token).utf8))
        return SessionCacheIdentity(rawValue: digest.map { String(format: "%02x", $0) }.joined())
    }

    /// The identity for the token the app is currently sending — the one thing every caller has.
    ///
    /// `nil` or empty is `.noSession`; `SessionStore.guestToken` is `.guest`; anything else is an
    /// account.
    public init(token: String?) {
        guard let token, !token.isEmpty else {
            self = .noSession
            return
        }
        self = token == SessionStore.guestToken ? .guest : .account(token: token)
    }

    /// The identity of a persisted session blob. A blob with no usable token is `.noSession` — a guest
    /// is never persisted, so a guest never arrives this way.
    public init(session: SessionSnapshot?) {
        self.init(token: session?.token)
    }

    public var description: String { rawValue }
}

// Encoded as a bare string, not as `{"rawValue": …}`: the snapshot's `session` field should read like
// the `version` field next to it.
extension SessionCacheIdentity: Codable {
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
