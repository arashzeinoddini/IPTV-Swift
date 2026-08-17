import Foundation

/// Remembers the last e-mail submitted to the login wizard so a returning user finds the field
/// pre-filled.
///
/// This is the **substitute for `poll-login-status`** (KI-36). The shipping tvOS app could finish an
/// abandoned login by polling the backend with a stored `loginRequestId`; that flow is racy (research
/// R4) and React never calls the endpoint, so it was dropped. What it actually bought the user was
/// not having to re-type an address on a TV remote — which this delivers without the race.
///
/// One key, `UserDefaults`, no session data: the address is not a credential and survives a logout
/// only until the next successful login clears it.
/// `@unchecked` only because `UserDefaults` is not annotated `Sendable`; it is documented as
/// thread-safe, and this type never mutates anything else — the same reasoning as
/// the session store.
public struct LastLoginEmailStore: @unchecked Sendable {
    public static let storageKey = "zebra_last_login_email"

    private let defaults: UserDefaults

    /// Injectable so tests can point at a throwaway `UserDefaults(suiteName:)`.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The stored address, or `nil` when nothing was stored (an empty string reads as `nil`).
    public var email: String? {
        guard let value = defaults.string(forKey: Self.storageKey), !value.isEmpty else { return nil }
        return value
    }

    /// Stores `email`, or clears the key when it is blank.
    public func save(_ email: String) {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            clear()
        } else {
            defaults.set(trimmed, forKey: Self.storageKey)
        }
    }

    public func clear() {
        defaults.removeObject(forKey: Self.storageKey)
    }
}
