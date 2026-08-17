//  The **pre-boot** reader. Narrower than it was, and narrower on purpose.
//
//  `SessionStore` is the single source of truth and it is composed in `tvOSApp.swift`. This file used to
//  stand in for it wherever the store could not be reached — which was a real constraint, and also a real
//  second reader: it decodes the Keychain blob, and the store deliberately holds state the blob never
//  sees. `updateSelectedPlaylist` patches memory and does not persist (faithfully: React's
//  `updateSelectedPlaylist` calls `set` with no save, unlike its `setSelectedPlaylist`), and it is the only
//  writer of the hourly provider-expiry refresh. So every consumer reading through here judged
//  `playlistExpired` from the `expireAt` the backend recorded at sync time and never saw the provider's
//  live answer.
//
//  Both consumers now read the store: `DetailsScreenHost` takes it from the environment, and `FeedGraph`
//  is handed it by `boot()` via `adopt(session:)`.
//
//  **What is left is the one job the blob is right for.** `FeedGraph.init` runs before `boot()`, so there
//  is no live session yet, and the query cache's identity has to be seeded from *something* — starting at
//  `.noSession` and flipping to the real token would make the first appearance look like a session change
//  and throw away the snapshot the previous launch wrote (**KI-41**). At that instant the blob is the
//  truth. One line, one caller, and `FeedGraphSessionSourceTests` covers both sides of the handover.
//
//  It is read-only and stateless: it never writes, caches or mutates anything.

import Foundation

/// Read-only access to the persisted session, for code that cannot reach the app's `SessionStore`.
public struct PersistedSessionReader: Sendable {
    private let store: any SecureStore
    private let decoder = JSONDecoder()

    /// - Parameter store: the same `KeychainStore` (and the same service) `SessionStore` uses, so this
    ///   reads exactly what that wrote. Injectable for tests.
    public init(store: any SecureStore = KeychainStore()) {
        self.store = store
    }

    /// The persisted blob, or `nil` when there is none (never signed in, logged out, or a guest — guest
    /// logins deliberately skip persistence).
    public func snapshot() -> SessionSnapshot? {
        guard let data = try? store.data(forKey: SessionStore.storageKey) else { return nil }
        return try? decoder.decode(SessionSnapshot.self, from: data)
    }

    /// The bearer token to send.
    ///
    /// A guest has no persisted blob, so `isGuest` supplies `SessionStore.guestToken` — the same real
    /// bearer token the web client sends for a guest (**KI-4**). Without this a guest's feed requests
    /// would go out unauthenticated.
    public func token(isGuest: Bool) -> String? {
        if let token = snapshot()?.token, !token.isEmpty { return token }
        return isGuest ? SessionStore.guestToken : nil
    }

    // MARK: - Inferring the guest flag

    /// `true` when there is no persisted session — which, **inside the app**, means a guest.
    ///
    /// This is the same equivalence `AuthGate.isGuestOrAnonymous` already documents: "inside the app the
    /// two are the same thing — an unauthenticated non-guest never gets past the login screen." A guest
    /// login deliberately skips persistence (`SessionStore.persist`'s guard), so "no blob" is either a
    /// guest or someone `tvOSApp` would have routed to `.login` instead of `.mainApp`.
    ///
    /// It exists so a screen can resolve its own session without the environment carrying `AuthGate` —
    /// `EnvironmentValues.authGate` lives in `FeatureAuth`, and a feature target may not depend on
    /// another feature target. S11 should publish the real `SessionStore` and delete this inference along
    /// with the rest of the file; the explicit `isGuest:` overloads are what it should call.
    public var inferredIsGuest: Bool {
        snapshot()?.token?.isEmpty != false
    }

    /// `token(isGuest:)` with the guest flag inferred.
    public func token() -> String? {
        token(isGuest: inferredIsGuest)
    }

    /// `authSnapshot(isGuest:now:)` with the guest flag inferred.
    public func authSnapshot(now: Date = Date()) -> AuthSnapshot {
        authSnapshot(isGuest: inferredIsGuest, now: now)
    }

    /// The six booleans every gate downstream reads.
    ///
    /// `isGuest` comes from the caller (i.e. from `AuthGate`) rather than from the blob, because a guest
    /// session is never persisted and would otherwise look like "no session at all" — which
    /// `resolveHomeHeaderCard` would answer with `.renewPlan` instead of `.getStarted`.
    public func authSnapshot(isGuest: Bool, now: Date = Date()) -> AuthSnapshot {
        let snapshot = self.snapshot()
        return buildAuthSnapshot(
            token: token(isGuest: isGuest),
            isGuest: isGuest,
            subscription: snapshot?.subscriptionPlan,
            selectedPlaylist: snapshot?.selectedPlaylist,
            isOnFreeTrial: snapshot?.isOnFreeTrial ?? false,
            now: now
        )
    }
}
