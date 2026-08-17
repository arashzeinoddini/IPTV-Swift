import SwiftUI
import ZebraCore

// MARK: - Environment

private struct AuthGateKey: EnvironmentKey {
    /// Locked down by default. A screen that never received a gate must behave like a guest, not like
    /// an account — the failure mode of the wrong default is showing paid content to nobody in
    /// particular.
    static let defaultValue = AuthGate.unauthenticated
}

extension EnvironmentValues {
    /// Who is signed in, as far as any gate in the app needs to care (S1c §4.1).
    ///
    /// `tvOSApp` publishes this from its `SessionStore` at the root of the scene, so every screen —
    /// Live TV, Playlists, Details, Favorites — reads the same value without a singleton. Views that
    /// used to ask `AuthSessionStore.shared.token != nil` now read `authGate.isAuthenticated`.
    ///
    /// The environment cannot reach a plain `ObservableObject` view model or a `static func` helper;
    /// those take an `AuthGate` parameter instead, so the compiler catches a missing hand-off.
    public var authGate: AuthGate {
        get { self[AuthGateKey.self] }
        set { self[AuthGateKey.self] = newValue }
    }
}

// MARK: - Modifier

extension View {
    /// Publishes `gate` to this view and everything below it.
    public func authGate(_ gate: AuthGate) -> some View {
        environment(\.authGate, gate)
    }
}
