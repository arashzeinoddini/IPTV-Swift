import Foundation

/// The two questions the app's scattered guest/auth checks actually ask, as one `Sendable` value.
///
/// Thirteen call sites in `appleApp-tvOS` used to ask `AuthSessionStore.shared.token != nil`
/// (S1c §4.1). Every one of them meant **"a real, non-guest account"**, which is
/// `AuthSnapshot.isAuthenticated` — *not* `SessionStore.isAuthenticated`, which is `true` for a
/// guest. `AuthGate` is the value those sites read instead, so none of them needs a singleton, a
/// `SessionStore` reference, or a main-actor hop.
///
/// `Equatable`, `Sendable`, no behavior. Views receive it through `EnvironmentValues.authGate`
/// (`FeatureAuth`); the handful of non-`View` types that also gate on it take it as a parameter, so the
/// compiler proves nobody forgot to pass it.
///
/// ## It grew, and the reason is in React
///
/// It began as exactly two booleans, because the thirteen sites it replaced asked exactly two questions.
/// The whole-page gates then arrived and they ask more: Live TV refuses a screen on three conditions in
/// order — guest, then no subscription, then no playlist (`Lives.screen.tsx:56-81`) — and Favorites and
/// Playlists gate on subsets of the same three. Splitting that across a second environment value would put
/// two derivations of one session side by side, which is how the favourites cache and the KMP store came
/// to disagree. So this carries the four fields those gates read, all from one `AuthSnapshot`.
public struct AuthGate: Equatable, Sendable {
    /// A real, non-guest account with a token. Mirrors `AuthSnapshot.isAuthenticated`.
    public let isAuthenticated: Bool

    /// A guest session (`guest_token` / `guest@example.com`).
    public let isGuest: Bool

    /// Access, counting a free trial — `AuthSnapshot.subscriptionActive`, deliberately rather than a raw
    /// status check, so a trial user is never told to subscribe.
    public let subscriptionActive: Bool

    /// A playlist the app can actually use: `hasValidSelectedPlaylist`, which requires `id`, `providerUrl`
    /// and `username` all non-blank because the API returns a placeholder object otherwise
    /// (`selected-playlist.ts:7-16`).
    ///
    /// ⚠️ **React's own gates disagree with each other here** and this takes the strict side. Its snapshot
    /// uses this test, but Live TV (`Lives.screen.tsx:74`) and Favorites (`Favorites.screen.tsx:189`) test
    /// the raw object — so a placeholder passes their gate and the user reaches a screen that then has
    /// nothing on it and no explanation. The strict test is the one React's own `auth-flow` calls the
    /// answer.
    public let hasPlaylist: Bool

    public init(
        isAuthenticated: Bool,
        isGuest: Bool,
        subscriptionActive: Bool = false,
        hasPlaylist: Bool = false
    ) {
        self.isAuthenticated = isAuthenticated
        self.isGuest = isGuest
        self.subscriptionActive = subscriptionActive
        self.hasPlaylist = hasPlaylist
    }

    public init(_ snapshot: AuthSnapshot) {
        self.init(
            isAuthenticated: snapshot.isAuthenticated,
            isGuest: snapshot.isGuest,
            subscriptionActive: snapshot.subscriptionActive,
            hasPlaylist: snapshot.hasPlaylist && !snapshot.playlistExpired
        )
    }

    /// What the legacy `token == nil` checks meant: *not* a real account.
    ///
    /// `true` for a guest **and** for no session at all. Inside the app the two are the same thing —
    /// an unauthenticated non-guest never gets past the login screen — which is why the migrated call
    /// sites can read this where they used to read `token == nil`.
    public var isGuestOrAnonymous: Bool { !isAuthenticated }

    /// The default every consumer falls back to when no gate has been injected: locked down.
    public static let unauthenticated = AuthGate(isAuthenticated: false, isGuest: false)
}
