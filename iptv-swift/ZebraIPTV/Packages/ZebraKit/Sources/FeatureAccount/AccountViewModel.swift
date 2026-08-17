import Foundation
import Observation
import ZebraCore
import os

/// Who is signed in, and the two ways to stop being them.
///
/// ## Logging out has to drop the query cache, and that is not automatic
///
/// React clears the cache **before** it clears the session — `resetAllCachesOnPlaylistSwitch(queryClient)`
/// then `logout()` then `replace({ name: 'login' })` (`AccountSetting.screen.tsx:49-53`), and the
/// delete path does the same three in the same order (`DeleteAccountConfirmModal.tsx:41-46`).
///
/// `SessionStore.logout()` does not do it. It resets the session fields, drops the stored blob, clears
/// the legacy mirror and forgets the last-login email (`SessionStore.swift:188-206`) — all of it
/// session state, none of it *content*. The home feed, favourites, continue-watching and playlist
/// entries the previous account filled the `QueryClient` with survive it.
///
/// In practice `QueryClient.adoptSession` would drop them on the next appearance of Home, because the
/// identity has changed. But "in practice, one screen later" is not the same as "on logout": between
/// the two, anything that reads the cache reads the previous user's data. So this calls
/// `adoptSession(.noSession)` itself, which is the *narrow* form of the wipe — it discards memory
/// synchronously and deletes the disk snapshot behind it, so nothing is left for even one render.
@MainActor
@Observable
public final class AccountViewModel {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "account")

    /// **Read through to the session, never copied.**
    ///
    /// These were stored properties, filled in `init` and refreshed only by `refresh()` — which had no
    /// caller anywhere outside `logOut()`. So the profile screen showed whoever was signed in when the
    /// view model was built, and a login that happened while it was on screen changed nothing. The owner
    /// hit exactly that: sign in from the profile section, and the profile does not update.
    ///
    /// `SessionStore` is `@Observable`, so a computed property reading it makes the *view* depend on the
    /// session directly. There is no copy left to go stale, which is a stronger guarantee than any
    /// refresh call — the class of bug is gone rather than patched.
    public var email: String? { session.user?.email }
    public var isGuest: Bool { session.isGuest }

    public private(set) var isDeleting = false
    /// A failed deletion leaves the sheet up and this set, so the screen can say why. React only
    /// `console.error`s it (`DeleteAccountConfirmModal.tsx:51`).
    public private(set) var deleteFailed = false

    private let session: SessionStore
    private let auth: AuthServiceProtocol
    private let queryClient: QueryClient

    public init(session: SessionStore, auth: AuthServiceProtocol, queryClient: QueryClient) {
        self.session = session
        self.auth = auth
        self.queryClient = queryClient
    }

    /// Cache first, then session — React's order, and the safe one either way round.
    ///
    /// No refresh afterwards: `email` and `isGuest` read the session, so clearing it *is* the update.
    public func logOut() {
        clearContentCache()
        session.logout()
    }

    /// - Returns: `true` when the account is gone. `false` leaves the sheet up, which is React's
    ///   deliberate choice so the user can retry or cancel (`DeleteAccountConfirmModal.tsx:48-52`).
    @discardableResult
    public func deleteAccount() async -> Bool {
        guard !isDeleting else { return false }
        isDeleting = true
        deleteFailed = false
        defer { isDeleting = false }

        do {
            try await auth.deleteAccount()
        } catch {
            Self.logger.error("delete account failed: \(String(describing: error))")
            deleteFailed = true
            return false
        }

        clearContentCache()
        session.logout()
        return true
    }

    /// See the type doc. `adoptSession` rather than `clear()` because it is synchronous in the half
    /// that matters — the in-memory cache is empty before the next render, and the disk copy is
    /// deleted behind it.
    private func clearContentCache() {
        queryClient.adoptSession(.noSession)
    }
}
