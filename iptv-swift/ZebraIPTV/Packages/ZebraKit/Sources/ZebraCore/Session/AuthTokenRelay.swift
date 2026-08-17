import Foundation

/// A thread-safe hand-off of the current bearer token, from the main-actor `SessionStore` to
/// `APIClient`'s `@Sendable` token provider.
///
/// `APIClient.send` is a plain `async` method: it runs on whatever executor the caller gives it,
/// which for `AuthService` is the generic pool, not the main actor. Reading
/// `SessionStore.token` from there is not possible without an `await` the provider signature has no
/// room for (and `MainActor.assumeIsolated` would trap). So the store *pushes* into this box every
/// time the token changes, and the provider reads it under a lock.
///
/// Write-only from the session's side; nothing else may call `set`.
public final class AuthTokenRelay: @unchecked Sendable {
    // @unchecked because the invariant is enforced by `lock`, which the compiler cannot see.
    private let lock = NSLock()
    private var token: String?

    public init(token: String? = nil) {
        self.token = token
    }

    public var current: String? {
        lock.lock()
        defer { lock.unlock() }
        return token
    }

    /// Called by `SessionStore` on every transition that changes the token.
    public func set(_ token: String?) {
        lock.lock()
        self.token = token
        lock.unlock()
    }

    /// Ready to hand to `APIClient(tokenProvider:)`.
    public var provider: @Sendable () -> String? {
        { [self] in current }
    }
}
