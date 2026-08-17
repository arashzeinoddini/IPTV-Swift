import Foundation
import Observation
import os

/// How a `login` call treats the subscription argument.
///
/// The web client's `login` takes `subscriptionPlan?: SubscriptionData | null`, which is genuinely
/// tri-state: `undefined` keeps whatever is in the store, `null` clears it (this is what guest login
/// does), a value replaces it. A single Swift optional collapses the first two, hence this enum
/// (T1.3 §3.6 / §8).
public enum SubscriptionUpdate: Sendable {
    /// Argument omitted — keep the current value.
    case keep
    /// Explicit clear.
    case clear
    /// Replace. `.set(nil)` behaves as `.clear`.
    case set(SubscriptionData?)
}

/// The session: who is signed in, with what token, on what plan, with which playlist — plus its
/// persistence.
///
/// A faithful port of the Zustand auth store: same fields, same actions, same persist/skip rules,
/// same load-time race guard. The store never fetches anything; callers hand it data they already
/// have.
///
/// **The Keychain is the single source of truth.** There is no migration from the old
/// `UserDefaults` session (there are no real users yet) — see §8. A `LegacyKMPTokenBridge` used to
/// mirror the token into `zebraiptv_auth_token` for Kotlin to read directly (**KI-24**); it went with
/// Kotlin, and nothing outside this store holds a copy of the token now.
///
/// No singleton: the app composes one in `tvOSApp.swift` and hands it down through `AppEnvironment`.
@MainActor
@Observable
public final class SessionStore {
    /// The token the web client sends for a guest — a real bearer token as far as the backend is
    /// concerned.
    ///
    /// `nonisolated` so the off-main-actor code that has to compare against it can, which is what
    /// `APIClient.tokenProvider` does.
    public nonisolated static let guestToken = "guest_token"
    /// The e-mail a guest session carries.
    public nonisolated static let guestEmail = "guest@example.com"
    /// The single `SecureStore` key holding the whole `SessionSnapshot` as JSON.
    ///
    /// `nonisolated` for the same reason `guestToken` is: an immutable `Sendable` constant that a
    /// non-main-actor reader (`PersistedSessionReader`) has to name.
    public nonisolated static let storageKey = "session"

    // MARK: - State (initial values are load-bearing — T1.3 §3.1)

    public private(set) var user: SessionUser?
    public private(set) var token: String?
    public private(set) var selectedPlaylist: UserSelectedPlaylist?
    /// ⚠️ `true` for guests as well — see `AuthSnapshot.isAuthenticated` for the *other* meaning.
    public private(set) var isAuthenticated = false
    public private(set) var isGuest = false
    /// Starts `true`: the UI must show a splash, not a login screen, until `loadSession()` finishes.
    public private(set) var isLoading = true
    public private(set) var isFirstTimeLogin = false
    public private(set) var subscriptionPlan: SubscriptionData?
    public private(set) var isOnFreeTrial = false
    public private(set) var hasUsedFreeTrial = false

    @ObservationIgnored private let secureStore: any SecureStore
    @ObservationIgnored private let relay: AuthTokenRelay
    @ObservationIgnored private let lastLoginEmail: LastLoginEmailStore
    @ObservationIgnored private let encoder = JSONEncoder()
    @ObservationIgnored private let decoder = JSONDecoder()
    @ObservationIgnored private static let logger = Logger(
        subsystem: "com.zebraiptv.tvos",
        category: "session"
    )

    public init(
        secureStore: any SecureStore = KeychainStore(),
        tokenRelay: AuthTokenRelay = AuthTokenRelay(),
        lastLoginEmail: LastLoginEmailStore = LastLoginEmailStore()
    ) {
        self.secureStore = secureStore
        self.relay = tokenRelay
        self.lastLoginEmail = lastLoginEmail
    }

    /// The token source `APIClient(tokenProvider:)` wants. Reads the relay, not `token`, so it is safe
    /// to call from any executor — see `AuthTokenRelay`.
    public nonisolated var tokenProvider: @Sendable () -> String? { relay.provider }

    // MARK: - Actions

    /// Restores the persisted session. Ends with `isLoading == false` on **every** path, and never
    /// throws: an unreadable or absent blob is simply "no session".
    public func loadSession() async {
        isLoading = true

        // Read off the main actor — the Keychain call is synchronous and can block.
        let store = secureStore
        let key = Self.storageKey
        let data = await Task.detached { try? store.data(forKey: key) }.value

        // Race guard: a `login` that completed while the read was in flight must win. Without this,
        // a slow Keychain read would overwrite a fresh session with a stale one (or with nothing).
        if isAuthenticated, token != nil, !isGuest {
            isLoading = false
            return
        }

        guard let data, let snapshot = try? decoder.decode(SessionSnapshot.self, from: data) else {
            applyUnauthenticatedState()
            return
        }

        // A persisted guest is not a session worth restoring. Unreachable for blobs *this* build
        // writes (guest logins skip persistence), but it is the web client's behavior and it costs
        // nothing to keep — a blob written by an older build would otherwise resurrect a guest.
        if Self.isGuestSession(token: snapshot.token, email: snapshot.user?.email) {
            deleteStoredSession()
            applyUnauthenticatedState()
            return
        }

        user = snapshot.user
        token = snapshot.token
        selectedPlaylist = snapshot.selectedPlaylist
        isFirstTimeLogin = snapshot.isFirstTimeLogin
        subscriptionPlan = snapshot.subscriptionPlan
        isOnFreeTrial = snapshot.isOnFreeTrial
        hasUsedFreeTrial = snapshot.hasUsedFreeTrial
        isAuthenticated = snapshot.user != nil && snapshot.token != nil
        isGuest = Self.isGuestSession(token: token, email: user?.email)
        isLoading = false

        relay.set(token)
    }

    /// Establishes a session.
    ///
    /// - `selectedPlaylist` **replaces**, including with `nil`: omitting it wipes the current playlist
    ///   (the web client does `selectedPlaylist || null`). It is not a merge.
    /// - `isOnFreeTrial` / `hasUsedFreeTrial`: `nil` keeps the current value.
    /// - `isAuthenticated` is set unconditionally, guests included.
    /// - No normalization and no merging happens here; only `updateSubscriptionPlan` merges.
    /// - The result is persisted unless it is a guest session — that guard lives in `persist()`, which
    ///   is what makes it apply to every other action too.
    public func login(
        user: SessionUser,
        token: String,
        isFirstTimeLogin: Bool = false,
        selectedPlaylist: UserSelectedPlaylist? = nil,
        subscriptionPlan: SubscriptionUpdate = .keep,
        isOnFreeTrial: Bool? = nil,
        hasUsedFreeTrial: Bool? = nil
    ) {
        self.user = user
        self.token = token
        self.isFirstTimeLogin = isFirstTimeLogin
        self.selectedPlaylist = selectedPlaylist

        switch subscriptionPlan {
        case .keep:
            break
        case .clear:
            self.subscriptionPlan = nil
        case .set(let incoming):
            self.subscriptionPlan = incoming
        }

        if let isOnFreeTrial { self.isOnFreeTrial = isOnFreeTrial }
        if let hasUsedFreeTrial { self.hasUsedFreeTrial = hasUsedFreeTrial }

        isAuthenticated = true
        isGuest = Self.isGuestSession(token: token, email: user.email)
        isLoading = false

        relay.set(token)

        persist()
    }

    /// Resets every field to its initial value **except** `isLoading`, which ends `false` — logging out
    /// is a finished state, not a loading one — and drops the stored blob.
    public func logout() {
        user = nil
        token = nil
        selectedPlaylist = nil
        isAuthenticated = false
        isGuest = false
        isLoading = false
        isFirstTimeLogin = false
        subscriptionPlan = nil
        isOnFreeTrial = false
        hasUsedFreeTrial = false

        relay.set(nil)
        deleteStoredSession()
        // KI-36's substitute is a login-screen convenience, not session state: a deliberate logout
        // drops it so the next user of the TV does not find the previous one's address in the field.
        lastLoginEmail.clear()
    }

    public func setSelectedPlaylist(_ playlist: UserSelectedPlaylist?) {
        selectedPlaylist = playlist
        persist()
    }

    /// Patches the two fields the hourly Xtream status refresh produces. A no-op when no playlist is
    /// selected.
    ///
    /// ⚠️ **Deliberately not persisted** — in-memory only. The web client's `updateSelectedPlaylist`
    /// does not write through either, so the patch is lost on restart. This is faithful, not an
    /// oversight (T1.3 §3.3 / §8); do not add a `persist()` here.
    public func updateSelectedPlaylist(expireAt: String? = nil, status: String? = nil) {
        guard let current = selectedPlaylist else { return }
        selectedPlaylist = current.patched(expireAt: expireAt, status: status)
    }

    /// Folds `incoming` over the stored subscription (see `mergeSubscription` for the quirks) and
    /// re-derives the two trial flags from the result, keeping the current value when the merge is
    /// `nil`.
    public func updateSubscriptionPlan(_ incoming: SubscriptionData?) {
        let merged = mergeSubscription(primary: incoming, fallback: subscriptionPlan)
        subscriptionPlan = merged
        isOnFreeTrial = merged?.isOnFreeTrial ?? isOnFreeTrial
        hasUsedFreeTrial = merged?.hasUsedFreeTrial ?? hasUsedFreeTrial
        persist()
    }

    public func setIsFirstTimeLogin(_ value: Bool) {
        isFirstTimeLogin = value
        persist()
    }

    // MARK: - Derivation

    /// The `AuthSnapshot` for the current state — the reduction every gate in the app reads instead of
    /// poking at `token` (S1c §4.1). Reading it inside a SwiftUI `body` registers observation on each
    /// field it touches, so the gate updates when the session does.
    public func authSnapshot(now: Date = Date()) -> AuthSnapshot {
        buildAuthSnapshot(
            token: token,
            isGuest: isGuest,
            subscription: subscriptionPlan,
            selectedPlaylist: selectedPlaylist,
            isOnFreeTrial: isOnFreeTrial,
            now: now
        )
    }

    /// `authSnapshot()` reduced to the two booleans the migrated call sites need.
    public func authGate(now: Date = Date()) -> AuthGate {
        AuthGate(authSnapshot(now: now))
    }

    /// The one guest predicate, used by both `login` and `loadSession`.
    private static func isGuestSession(token: String?, email: String?) -> Bool {
        token == guestToken || email == guestEmail
    }

    /// The full unauthenticated reset used by the two "no usable session" load paths. `isGuest` is
    /// explicitly `false`: a discarded guest blob must not leave the flag set.
    private func applyUnauthenticatedState() {
        user = nil
        token = nil
        selectedPlaylist = nil
        isAuthenticated = false
        isGuest = false
        isFirstTimeLogin = false
        subscriptionPlan = nil
        isOnFreeTrial = false
        hasUsedFreeTrial = false
        isLoading = false

        relay.set(nil)
    }

    // MARK: - Persistence (fire-and-forget)

    /// Writes the snapshot. Failures are logged and swallowed, matching the web client's
    /// `.catch(console.error)`: persistence must never throw into a caller or block a state change.
    ///
    /// **A guest session is never written.** The guard lives here rather than at the call sites
    /// because that is where the web client puts it — `saveAuthStateToIndexedDB` early-returns on
    /// `state.isGuest` — so *no* action can persist a guest: not `login`, not `setSelectedPlaylist`,
    /// not `setIsFirstTimeLogin`, not `updateSubscriptionPlan`. The legacy bridge is a separate
    /// concern and is still mirrored unconditionally (**KI-24**).
    private func persist() {
        guard !isGuest else { return }

        let snapshot = SessionSnapshot(
            user: user,
            token: token,
            selectedPlaylist: selectedPlaylist,
            isFirstTimeLogin: isFirstTimeLogin,
            subscriptionPlan: subscriptionPlan,
            isOnFreeTrial: isOnFreeTrial,
            hasUsedFreeTrial: hasUsedFreeTrial
        )
        do {
            try secureStore.set(try encoder.encode(snapshot), forKey: Self.storageKey)
        } catch {
            Self.logger.error("Session persist failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func deleteStoredSession() {
        do {
            try secureStore.removeValue(forKey: Self.storageKey)
        } catch {
            Self.logger.error("Session delete failed: \(String(describing: error), privacy: .public)")
        }
    }
}
