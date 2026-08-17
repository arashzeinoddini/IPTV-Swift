import Foundation
import os

/// Launch-time session validation: decides where a cold start lands, and whether the stored session
/// survives it.
///
/// This replaces the hand-rolled `URLSession` block that used to live in `tvOSApp.swift:137-233`
/// together with its four private envelope types. It exists as a separate, host-testable type for one
/// reason: the table below **is** the slice (S1c §3.3), and a table that only runs on an Apple TV is a
/// table nobody checks.
///
/// ## Outcome table — tvOS semantics, deliberately *not* React's
///
/// | Outcome                              | Session   | Destination                |
/// |--------------------------------------|-----------|----------------------------|
/// | no token                             | —         | `.login`                   |
/// | `401` / `403`                        | **cleared** | `.login`                 |
/// | any other HTTP status (500, 404…)    | kept      | `.home`                    |
/// | thrown error (offline, timeout)      | kept      | `.home`                    |
/// | `success: false` (HTTP 200)          | kept      | `.home`                    |
/// | success                              | updated   | `resolveAuthDestination(…)` |
/// | guest session                        | kept      | `resolveAuthDestination(…)` → `.home` |
///
/// `.choosePlan` is a destination this type reports but no build can currently *show*: S9 owns the plan
/// chooser, so `tvOSApp` maps `.choosePlan` to the main app alongside `.home` (planner ruling
/// 2026-08-05 — a signed-in account with no plan is still signed in, and the shipping app has no such
/// gate). Do not fold that decision into `resolveAuthDestination`: it answers *what the session needs*,
/// which is what S9 will read.
///
/// ⚠️ **The three "kept" rows are the whole point.** React's splash logs out on any thrown error and
/// on `success: false` (`Splash.screen.tsx:89-103`); the shipping tvOS app deliberately does not
/// (comments at the old `tvOSApp.swift:172-173`, `225-226`). Copying React here would mean a user who
/// cold-launches without a network gets signed out — an offline-logout regression. tvOS's behaviour
/// wins, and the divergence is a declared deviation in the S1c spec's §8. Do not "align with React".
///
/// A decode failure is in the same bucket: `APIError.kind == .decoding` never clears the session
/// (**KI-23**, and T1.2b's lenient decoding means a partial `/v1/me` decodes anyway).
@MainActor
public final class SessionBootstrapper {

    /// What the launch check concluded.
    public struct Outcome: Equatable, Sendable {
        public let destination: AuthDestination
        /// `true` only on the 401/403 path — the one case that calls `SessionStore.logout()`.
        public let didClearSession: Bool

        public init(destination: AuthDestination, didClearSession: Bool = false) {
            self.destination = destination
            self.didClearSession = didClearSession
        }
    }

    /// Receives the playlist `/v1/me` reported, so the host can push it into the places `ZebraCore`
    /// must not know about — `PlaylistManager` and the KMP `UserPlaylist` cache, which the old parser
    /// wrote at `tvOSApp.swift:184-217`. Not called when the payload has no playlist.
    public typealias PlaylistSink = @MainActor (UserSelectedPlaylist) -> Void

    private let sessionStore: SessionStore
    private let authService: any AuthServiceProtocol
    private let onServerPlaylist: PlaylistSink?

    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "boot")

    public init(
        sessionStore: SessionStore,
        authService: any AuthServiceProtocol,
        onServerPlaylist: PlaylistSink? = nil
    ) {
        self.sessionStore = sessionStore
        self.authService = authService
        self.onServerPlaylist = onServerPlaylist
    }

    /// Validates the restored session and reports where to go.
    ///
    /// **Call `SessionStore.loadSession()` first.** The two are separate on purpose: S1c §3.1 fixes the
    /// launch order as `loadSession()` → legacy mirror → KMP `DIHelper.initialize` → content view
    /// models, and the DI step has to sit between them. Calling `loadSession()` twice is not
    /// equivalent — its race guard only covers a real account, so a second call would discard a guest.
    public func resolve(now: Date = Date()) async -> Outcome {
        // Row 1: no token at all. Nothing to validate, nothing to clear.
        guard let token = sessionStore.token, !token.isEmpty else {
            Self.logger.info("boot: no token → login")
            return Outcome(destination: .login)
        }

        // A guest never had a server-side session to validate; `/v1/me` with `Bearer guest_token`
        // would only produce a 401 and sign the guest out of a session they just chose. React skips
        // it too (its splash only runs for a real account).
        if sessionStore.isGuest {
            let destination = resolveAuthDestination(sessionStore.authSnapshot(now: now))
            Self.logger.info("boot: guest session → \(destination.rawValue, privacy: .public)")
            return Outcome(destination: destination)
        }

        do {
            let user = try await authService.currentUser()
            apply(user, token: token)
            let destination = resolveAuthDestination(sessionStore.authSnapshot(now: now))
            Self.logger.info("boot: /v1/me ok → \(destination.rawValue, privacy: .public)")
            return Outcome(destination: destination)
        } catch let error as APIError where Self.isAuthRejection(error) {
            // The only path that signs anyone out. The server said this token is not ours.
            Self.logger.info("boot: /v1/me rejected the token (\(error.status ?? -1)) → clearing session")
            sessionStore.logout()
            return Outcome(destination: .login, didClearSession: true)
        } catch {
            // Every other failure keeps the session and enters the app: other HTTP statuses,
            // transport failures, decode failures, and `AuthServiceError.unsuccessful`. See the table.
            Self.logger.info("boot: /v1/me failed without rejecting the token → keeping session, entering the app")
            return Outcome(destination: .home)
        }
    }

    /// Re-read `/v1/me` mid-session, because the server has changed something under us.
    ///
    /// The one caller is a playlist switch. **The backend decides which playlist is selected**, so after a
    /// successful `PUT` the client cannot know the new state — React re-fetches and writes the answer into
    /// its auth store (`Playlist.screen.tsx:96-98`). Without this the session, the Home header, the expiry
    /// banner and the EPG credentials all keep describing the playlist the user just left.
    ///
    /// **Failures are swallowed, including a 401.** `resolve` signs a rejected token out because it is
    /// deciding where to send the user at launch; this is not, and dropping someone out of the app because
    /// a refresh call failed after they tapped a playlist would be a worse answer than a stale header.
    /// React's handler is a `console.error` and nothing else (`:105-107`).
    @discardableResult
    public func refreshSession() async -> Bool {
        // **Every outcome says so out loud.** This is the only thing that repairs a session whose login
        // payload was thinner than `/v1/me` — and when it silently declines, the symptom appears three
        // screens away as `hasPlaylist == false`. A device log with the call wired in showed no
        // `🎫 [SESSION]` line at all after an in-session login, which is either of the two quiet paths
        // below; guessing which cost a round.
        guard let token = sessionStore.token, !token.isEmpty, !sessionStore.isGuest else {
            print("🎫 [SESSION] refresh declined — token=\(sessionStore.token?.isEmpty == false) "
                  + "guest=\(sessionStore.isGuest)")
            return false
        }
        do {
            let user = try await authService.currentUser()
            apply(user, token: token)
            return true
        } catch {
            print("🎫 [SESSION] refresh failed — \(String(describing: error))")
            Self.logger.error("session refresh failed — state may be stale")
            return false
        }
    }

    // MARK: - Success

    /// Folds the `/v1/me` payload into the session, exactly as a fresh login would.
    ///
    /// The token is carried over rather than re-read: `/v1/me` does not return one, and the stored
    /// token is the one that just authenticated the call.
    ///
    /// The server's playlist is put through `hasValidSelectedPlaylist` before it is stored, which is
    /// what all three of React's `/v1/me` sync paths do — `Splash.screen.tsx:56-58`,
    /// `useAuthRefresh.ts:51-53`, `sync-auth-from-current-user.ts:28-30` all compute
    /// `hasValidSelectedPlaylist(data.selectedPlaylist) ? data.selectedPlaylist : null/undefined` and
    /// hand *that* to `login`. A placeholder record therefore has to clear the stored playlist rather
    /// than become it, or the next launch would compare against a placeholder and the legacy
    /// `PlaylistManager` sink below would be handed one.
    private func apply(_ user: CurrentUserData, token: String) {
        let serverPlaylist = hasValidSelectedPlaylist(user.selectedPlaylist) ? user.selectedPlaylist : nil

        // **Says which of the three fields sank it.** `hasValidSelectedPlaylist` is all-or-nothing, and a
        // rejection here is invisible everywhere downstream except as `hasPlaylist == false` — which cost
        // several rounds of chasing the *screen* that reported it. `id` / `providerUrl` / `username` are
        // identifiers, not secrets; the password is never printed.
        if let incoming = user.selectedPlaylist, serverPlaylist == nil {
            print("🎫 [SESSION] /v1/me playlist rejected — "
                  + "id=\(incoming.id.isEmpty ? "empty" : "ok") "
                  + "providerUrl=\(incoming.providerUrl.isEmpty ? "empty" : "ok") "
                  + "username=\(incoming.username.isEmpty ? "empty" : "ok")")
        } else if serverPlaylist == nil {
            print("🎫 [SESSION] /v1/me carried no selectedPlaylist at all")
        } else {
            print("🎫 [SESSION] /v1/me playlist accepted")
        }

        sessionStore.login(
            user: SessionUser(
                email: user.email,
                firstName: user.firstName,
                lastName: user.lastName ?? ""
            ),
            token: token,
            isFirstTimeLogin: user.isFirstTimeLogin,
            selectedPlaylist: serverPlaylist,
            subscriptionPlan: .set(user.subscription),
            isOnFreeTrial: user.isOnFreeTrial,
            hasUsedFreeTrial: user.hasUsedFreeTrial
        )

        if let serverPlaylist {
            onServerPlaylist?(serverPlaylist)
        }
    }

    /// 401 and 403 only. A 500 is the server having a bad day, not a verdict on the token.
    private static func isAuthRejection(_ error: APIError) -> Bool {
        guard error.kind == .http, let status = error.status else { return false }
        return status == 401 || status == 403
    }
}
