import Foundation
import OSLog

/// Keeps the selected playlist's expiry honest by asking the provider.
///
/// See `PlaylistExpiryRefresh` for why this exists: the backend's `expireAt` is written at sync time and
/// the user's subscription ends on the provider's clock. React runs this on every route change behind an
/// hourly gate (`PlayListXtreamCodeCheckProvider.tsx`); here the app runs it on launch and when the
/// playlist changes, which is the same gate with fewer chances to fire.
///
/// **`SessionStore.updateSelectedPlaylist(expireAt:status:)` already existed and nothing called it.** It
/// is the write this check was missing.
@MainActor
public final class PlaylistExpiryService {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvOS", category: "playlists")
    private static let storageKey = "zebra.playlistStatusLastCheck"

    private let service: any PlaylistsServiceProtocol
    private let session: SessionStore
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date

    public init(
        service: any PlaylistsServiceProtocol,
        session: SessionStore,
        defaults: UserDefaults = .standard,
        now: @Sendable @escaping () -> Date = { Date() }
    ) {
        self.service = service
        self.session = session
        self.defaults = defaults
        self.now = now
    }

    /// Ask the provider, if it is time to. Silent on every failure — this is a background correction and
    /// the user has nothing to do about it, which is React's handling too (`:79-81`).
    public func refreshIfNeeded() async {
        guard let playlist = session.selectedPlaylist,
              !playlist.providerUrl.isEmpty,
              !playlist.username.isEmpty,
              !playlist.password.isEmpty
        else { return }

        let account = XtreamAccount(
            providerUrl: playlist.providerUrl,
            username: playlist.username,
            password: playlist.password
        )
        guard PlaylistExpiryRefresh.shouldCheck(credentials: account, last: lastCheck, now: now()) else {
            return
        }

        do {
            let status = try await service.providerStatus(
                providerUrl: account.providerUrl,
                username: account.username,
                password: account.password
            )
            // Both fields, as React writes them — `status` is what turns a working playlist into an
            // expired one on the screens that read it.
            session.updateSelectedPlaylist(expireAt: status.expDate, status: status.status)
            lastCheck = PlaylistExpiryRefresh.LastCheck(
                playlistHash: PlaylistExpiryRefresh.hash(account),
                checkedAt: now()
            )
        } catch {
            Self.logger.debug("provider status check failed: \(String(describing: error), privacy: .public)")
        }
    }

    private var lastCheck: PlaylistExpiryRefresh.LastCheck? {
        get {
            guard let data = defaults.data(forKey: Self.storageKey) else { return nil }
            return try? JSONDecoder().decode(PlaylistExpiryRefresh.LastCheck.self, from: data)
        }
        set {
            guard let newValue, let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
