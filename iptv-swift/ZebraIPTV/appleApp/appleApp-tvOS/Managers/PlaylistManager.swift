import Foundation
import ZebraCore

/// The selected playlist's **provider credentials**, in memory, for the two callers that need them.
///
/// Live TV's EPG (`LiveTVPageView:1220`) and the hourly expiry check (`SidebarNavigationView:26`) both
/// talk straight to the user's Xtream provider, and neither can use our session token. This is where the
/// base URL, user and password they need live.
///
/// ## What it used to be
///
/// 278 lines over `Shared.UserPlaylist`, a 22-field Kotlin type. Four of its nine methods —
/// `loadPlaylists`, `getPlaylistCredentials(id:)`, `addPlaylist`, `selectPlaylist` — had **no callers at
/// all**, and the ones that did rebuilt that 22-field object by hand at three separate sites to carry
/// three strings. Nothing in it ever came from Kotlin: the playlist arrives from `/v1/me`, and the two
/// readers here want a URL, a username and a password.
///
/// **One account, not a table.** Keying by playlist id existed for `getPlaylistCredentials(id:)`, which
/// nobody called. Only the *selected* playlist is ever read, so only the selected playlist is held.
@MainActor
final class PlaylistManager {
    static let shared = PlaylistManager()

    private var account: XtreamAccount?

    private init() {}

    /// The selected playlist's provider login, as `/v1/me` reported it.
    ///
    /// **A blank password does not overwrite a known one.** `/v1/me` carries the provider password, but
    /// the playlist *list* endpoint deliberately omits it, and a login push can arrive without it. Letting
    /// an empty string win is how the EPG stops working after a refresh with nothing in the log to say
    /// why — so when the account is the same one, a blank is ignored rather than stored.
    func remember(url: String, username: String, password: String) {
        let base = Self.baseURL(of: url) ?? url
        let isSameAccount = account?.providerUrl == base && account?.username == username
        let resolved = password.isEmpty && isSameAccount ? (account?.password ?? "") : password
        account = XtreamAccount(providerUrl: base, username: username, password: resolved)
    }

    /// The credentials to call the provider with, or `nil` when there is nothing usable.
    ///
    /// The URL and the user are what React's `hasValidSelectedPlaylist` requires; the password is not,
    /// because a provider can be configured without one.
    func selectedAccount() -> XtreamAccount? {
        guard let account, !account.providerUrl.isEmpty, !account.username.isEmpty else { return nil }
        return account
    }

    func clear() {
        account = nil
    }

    /// Scheme, host and port. The provider's `player_api.php` is addressed from the base, not from
    /// whatever path or query string the stored URL happens to carry.
    private static func baseURL(of raw: String) -> String? {
        guard let components = URLComponents(string: raw), let host = components.host else { return nil }
        var base = ""
        if let scheme = components.scheme { base += "\(scheme)://" }
        base += host
        if let port = components.port { base += ":\(port)" }
        return base
    }
}
