import Foundation
import Security

/// A Security.framework error, carrying the raw `OSStatus` so callers can log something actionable.
///
/// `errSecItemNotFound` never becomes an error: an absent item is a legitimate "no session yet".
public struct KeychainError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The failing operation, for logs: `"read"`, `"write"`, `"delete"`.
    public let operation: String
    public let status: OSStatus

    public init(operation: String, status: OSStatus) {
        self.operation = operation
        self.status = status
    }

    public var description: String {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "unknown"
        return "KeychainError(\(operation), status: \(status) — \(message))"
    }
}

/// The production `SecureStore`: a generic-password item per key, scoped to one service.
///
/// - `kSecAttrService` is always `service` and is present in **every** query, including deletes.
///   This is not cosmetic: KMP's `SecureStorage.ios.kt:83-87` issues a `SecItemDelete` with only
///   `kSecClass` set, which wipes every generic-password item the app owns (**KI-24**). Nothing here
///   may ever be that blunt, and this type never calls the Kotlin `clear()`.
/// - `kSecAttrAccessibleAfterFirstUnlock` so a cold launch can read the session without any user
///   interaction, while the item still stays out of a locked-device dump.
/// - No access group and no keychain-sharing entitlement is assumed — the project ships no
///   `.entitlements` file.
public struct KeychainStore: SecureStore {
    /// The one service every ZebraIPTV session item lives under.
    public static let defaultService = "com.zebraiptv.tvos.session"

    private let service: String

    /// `service` is injectable so tests can use a throwaway namespace; production always uses
    /// `defaultService`.
    public init(service: String = KeychainStore.defaultService) {
        self.service = service
    }

    public func data(forKey key: String) throws -> Data? {
        var query = baseQuery(forKey: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            return result as? Data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(operation: "read", status: status)
        }
    }

    public func set(_ data: Data, forKey key: String) throws {
        let query = baseQuery(forKey: key)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw KeychainError(operation: "write", status: updateStatus)
        }

        var insert = query
        insert.merge(attributes) { _, new in new }
        let addStatus = SecItemAdd(insert as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainError(operation: "write", status: addStatus)
        }
    }

    public func removeValue(forKey key: String) throws {
        let status = SecItemDelete(baseQuery(forKey: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(operation: "delete", status: status)
        }
    }

    /// The only query builder in this type — every call site goes through it, which is what
    /// guarantees `kSecAttrService` scoping (**KI-24**).
    private func baseQuery(forKey key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }
}
