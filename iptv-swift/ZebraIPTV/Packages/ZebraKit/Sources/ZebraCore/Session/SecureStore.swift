import Foundation

/// Key-value storage for the session blob.
///
/// The session is the one piece of state that must survive a cold launch *and* must not be readable
/// from a backup or another process, so the production implementation is the Keychain
/// (`KeychainStore`). The protocol exists so `SessionStore` never touches Security.framework
/// directly: tests inject `InMemorySecureStore`, and the same in-memory implementation is the
/// documented fallback when the Keychain is unavailable (T1.3 §4).
///
/// Keys are opaque strings; `SessionStore` uses exactly one (`SessionStore.storageKey`).
public protocol SecureStore: Sendable {
    /// The stored value, or `nil` when the key was never written. A missing key is **not** an error.
    func data(forKey key: String) throws -> Data?
    /// Writes `data`, replacing any previous value for `key` (upsert).
    func set(_ data: Data, forKey key: String) throws
    /// Removes `key`. Removing an absent key is **not** an error.
    func removeValue(forKey key: String) throws
}

/// A thread-safe, dictionary-backed `SecureStore`.
///
/// Used by tests, and by the app as the fallback when `KeychainStore` cannot be reached — in that
/// mode the session simply does not survive a relaunch, which is strictly better than a launch
/// crash.
public final class InMemorySecureStore: SecureStore, @unchecked Sendable {
    // @unchecked because the invariant is enforced by `lock`, which the compiler cannot see.
    private let lock = NSLock()
    private var storage: [String: Data]

    public init(storage: [String: Data] = [:]) {
        self.storage = storage
    }

    public func data(forKey key: String) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    public func set(_ data: Data, forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = data
    }

    public func removeValue(forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: key)
    }
}
