import Foundation

/// Everything the app needs to know about "who is this and what may they see", reduced to six
/// booleans.
///
/// ⚠️ `isAuthenticated` here is **not** `SessionStore.isAuthenticated`. The store's flag is `true` for
/// guests (a guest *is* logged in as far as the store is concerned); the snapshot's is
/// `token != nil && !isGuest`, i.e. **`false`** for guests, because every gate downstream means
/// "a real account" when it asks. Both meanings exist in the web client and both have to survive
/// (T1.3 §3.1).
public struct AuthSnapshot: Equatable, Sendable {
    /// A real, non-guest account with a token.
    public let isAuthenticated: Bool
    public let isGuest: Bool
    public let subscriptionActive: Bool
    public let hasUsedFreeTrial: Bool
    public let hasPlaylist: Bool
    public let playlistExpired: Bool

    public init(
        isAuthenticated: Bool,
        isGuest: Bool,
        subscriptionActive: Bool,
        hasUsedFreeTrial: Bool,
        hasPlaylist: Bool,
        playlistExpired: Bool
    ) {
        self.isAuthenticated = isAuthenticated
        self.isGuest = isGuest
        self.subscriptionActive = subscriptionActive
        self.hasUsedFreeTrial = hasUsedFreeTrial
        self.hasPlaylist = hasPlaylist
        self.playlistExpired = playlistExpired
    }
}

/// Reduces raw session state to an `AuthSnapshot`. Pure — the only time input is the injected `now`.
///
/// `isOnFreeTrial` is an *override*: it grants access even when `subscription` is `nil`, which is how
/// a trial that has been granted but not yet reflected in the subscription payload still unlocks the
/// app.
public func buildAuthSnapshot(
    token: String?,
    isGuest: Bool,
    subscription: SubscriptionData?,
    selectedPlaylist: UserSelectedPlaylist?,
    isOnFreeTrial: Bool = false,
    now: Date = Date()
) -> AuthSnapshot {
    let hasToken = !(token ?? "").isEmpty
    let hasPlaylist = hasValidSelectedPlaylist(selectedPlaylist)

    return AuthSnapshot(
        isAuthenticated: hasToken && !isGuest,
        isGuest: isGuest,
        subscriptionActive: hasActiveSubscriptionAccess(subscription, isOnFreeTrial: isOnFreeTrial),
        hasUsedFreeTrial: subscription?.hasUsedFreeTrial ?? false,
        hasPlaylist: hasPlaylist,
        // Only meaningful for a playlist we would actually use; a placeholder is "not expired".
        playlistExpired: hasPlaylist
            ? formatExpiration(selectedPlaylist?.expireAt, now: now).isExpired
            : false
    )
}

// MARK: - Predicates

/// Whether the user may watch anything at all.
///
/// Four independent grants, any one of which is enough — the backend has historically disagreed with
/// itself about which field expresses an active trial, so all of them are honoured.
public func hasActiveSubscriptionAccess(
    _ subscription: SubscriptionData?,
    isOnFreeTrial: Bool = false
) -> Bool {
    guard let subscription else { return isOnFreeTrial }
    if subscription.hasActiveSubscription { return true }
    if subscription.isOnFreeTrial || isOnFreeTrial { return true }
    if subscription.status == "active" || subscription.status == "trialing" { return true }
    return false
}

/// Whether the stored playlist is a real one rather than a placeholder.
///
/// Only the three fields needed to *reach* the provider are checked, after trimming: `id`,
/// `providerUrl`, `username`. `password`, `expireAt`, `isSelected` and `status` are deliberately not
/// checked — an expired playlist is still a playlist (`playlistExpired` is what reports on that).
public func hasValidSelectedPlaylist(_ playlist: UserSelectedPlaylist?) -> Bool {
    guard let playlist else { return false }
    return [playlist.id, playlist.providerUrl, playlist.username].allSatisfy {
        !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Whether the server's playlist is a *different* playlist than the cached one, i.e. the user
/// switched providers elsewhere and the local cache must be dropped.
///
/// Compares `providerUrl` and `username` **only** — never `id`, which is re-minted server-side when a
/// playlist is re-synced and would report drift on every refresh. No cached playlist means nothing to
/// drift from.
public func hasPlaylistChanged(
    cached: UserSelectedPlaylist?,
    server: UserSelectedPlaylist?
) -> Bool {
    guard let cached else { return false }
    guard let server else { return true }
    return cached.providerUrl != server.providerUrl || cached.username != server.username
}

// MARK: - Destinations and UI decisions

/// Where the app sends the user after the session resolves.
public enum AuthDestination: String, Sendable {
    case login
    case choosePlan
    case home

    /// Route names the navigation layer uses. Note `choosePlan` maps to `wizard-login`, **not**
    /// `choose-plan` — the plan chooser lives inside the login wizard route.
    public static let routeName: [AuthDestination: String] = [
        .login: "login",
        .choosePlan: "wizard-login",
        .home: "home"
    ]
}

/// ⚠️ Order is load-bearing: the guest check comes **first**, so a guest goes `.home` even though
/// `isAuthenticated` is `false` for guests. Reordering these would send every guest to the login
/// screen.
public func resolveAuthDestination(_ snapshot: AuthSnapshot) -> AuthDestination {
    if snapshot.isGuest { return .home }
    if !snapshot.isAuthenticated { return .login }
    if snapshot.subscriptionActive { return .home }
    return .choosePlan
}

/// Which copy the plan chooser shows: a first-run trial pitch, or a renew-after-expiry pitch.
public enum ChoosePlanVariant: String, Sendable {
    case freeTrial
    case expired
}

public func resolveChoosePlanVariant(_ snapshot: AuthSnapshot) -> ChoosePlanVariant {
    snapshot.hasUsedFreeTrial ? .expired : .freeTrial
}

/// Whether the plan chooser refuses to be dismissed — a real account with no access and an unused
/// trial has to make a choice before it can go anywhere.
public func isChoosePlanLocked(_ snapshot: AuthSnapshot) -> Bool {
    snapshot.isAuthenticated
        && !snapshot.isGuest
        && !snapshot.subscriptionActive
        && !snapshot.hasUsedFreeTrial
}

/// The call-to-action card at the top of Home. `.none` means the header shows nothing.
public enum HomeHeaderCard: String, Sendable {
    case none
    case getStarted
    case addPlaylist
    case managePlaylist
    case renewPlan
}

/// ⚠️ Order is load-bearing. A guest always sees "get started" (never a renew prompt), and a lapsed
/// subscription outranks a missing playlist — there is no point asking for a playlist the user cannot
/// watch.
public func resolveHomeHeaderCard(_ snapshot: AuthSnapshot) -> HomeHeaderCard {
    if snapshot.isGuest { return .getStarted }
    if !snapshot.subscriptionActive { return .renewPlan }
    if !snapshot.hasPlaylist { return .addPlaylist }
    if snapshot.playlistExpired { return .managePlaylist }
    return .none
}

/// The "welcome back" toast fires only for a fully set-up real account: everything the app needs is
/// present, so there is nothing to nag about.
public func qualifiesForWelcomeBackToast(_ snapshot: AuthSnapshot) -> Bool {
    snapshot.isAuthenticated
        && !snapshot.isGuest
        && snapshot.subscriptionActive
        && snapshot.hasPlaylist
        && !snapshot.playlistExpired
}
