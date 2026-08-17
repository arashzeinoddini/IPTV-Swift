import Foundation

/// Everything the login socket can tell its caller.
public enum CentrifugoEvent: Sendable {
    /// The server answered the connect frame.
    case connected
    /// The login push arrived; the socket is closed immediately afterwards.
    case loginSucceeded(LoginPushData)
    /// A `playlist_create_status` push — the build is asynchronous and this is how it reports.
    ///
    /// Unlike the login push this does **not** close the socket: the build sends many of these and only
    /// `success` or `failed` ends it. See `CentrifugoClient.handlePush`.
    case playlistProgress(PlaylistProgressUpdate)
    /// A user-visible error string. Not terminal on its own — the socket may still be open.
    case failed(String)
    /// The socket is gone. Terminal: the event stream finishes right after this.
    case closed(code: Int)
}

extension CentrifugoEvent: Equatable {
    /// `LoginPushData` (T1.2) is not `Equatable` and is not ours to change, so two login pushes are
    /// the same event when they carry the same token for the same user.
    public static func == (lhs: CentrifugoEvent, rhs: CentrifugoEvent) -> Bool {
        switch (lhs, rhs) {
        case (.connected, .connected):
            return true
        case let (.playlistProgress(lhs), .playlistProgress(rhs)):
            return lhs == rhs
        case let (.loginSucceeded(lhsPush), .loginSucceeded(rhsPush)):
            return lhsPush.type == rhsPush.type
                && lhsPush.token == rhsPush.token
                && lhsPush.user.id == rhsPush.user.id
                && lhsPush.user.email == rhsPush.user.email
        case let (.failed(lhsMessage), .failed(rhsMessage)):
            return lhsMessage == rhsMessage
        case let (.closed(lhsCode), .closed(rhsCode)):
            return lhsCode == rhsCode
        case (.connected, _), (.loginSucceeded, _), (.playlistProgress, _), (.failed, _), (.closed, _):
            return false
        }
    }
}

/// The `push.pub.data.type` values that mean "the user clicked the magic link".
///
/// ⚠️ **Two spellings, not one.** The web client only ever tests `type === 'login'`
/// (`useCentrifugoLogin.ts`), and porting that literally is what lost a real login on a real device:
/// the shipped tvOS client accepted **both**, case-insensitively —
///
/// ```swift
/// let eventType = payload.type?.lowercased()
/// if eventType == "login_success" || eventType == "login" {
/// ```
///
/// (`appleApp-tvOS/Managers/CentrifugoLoginService.swift`, `CentrifugoRealtimeClient.handle(message:)`).
/// Ground rule 4 applies: the shipped client is the reference, and it is deliberately the more
/// tolerant of the two. Do not narrow this back to a single string.
public enum CentrifugoPushType {
    /// The web client's spelling.
    public static let login = "login"
    /// The spelling the shipped tvOS client accepted alongside it.
    public static let loginSuccess = "login_success"

    /// Both accepted spellings, lowercased.
    public static let loginSpellings: Set<String> = [login, loginSuccess]

    /// The playlist build's push type (`usePlaylistProgress.ts:104-107`).
    public static let playlistCreateStatus = "playlist_create_status"

    /// Whether `raw` is a build-progress push.
    public static func isPlaylistProgress(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == playlistCreateStatus
    }

    /// Whether `raw` is a login push. Trimmed and lowercased first, exactly as the legacy client's
    /// `payload.type?.lowercased()` was; a missing `type` is **not** a login.
    public static func isLogin(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return loginSpellings.contains(normalized)
    }
}

/// The error strings the login socket produces, verbatim from the web client.
///
/// They are literals rather than localization keys because the web client ships them as literals;
/// moving the flow onto localized copy is **KI-30**, not this slice.
public enum CentrifugoErrorMessage {
    /// Close code 3012 — the server gave up waiting for a pong.
    public static let noPongResponse = "Connection lost - No pong response"
    /// Close codes 3500 / 3501.
    public static let invalidOrExpiredToken = "Invalid or expired token"
    /// The socket errored (the web client's `onerror`).
    public static let connectionError = "WebSocket connection error"
    /// Opening the socket threw.
    public static let connectFailed = "Failed to connect to real-time service"
    /// A frame that is not JSON.
    public static let parseFailure = "Failed to parse WebSocket message"
    /// Fallback for an `error` frame with no `message`.
    public static let genericError = "Connection error"
}

/// Close-code → user-visible error string.
///
/// Only three codes say anything. **Every** other code — including `1000` and `1006` — is silent:
/// the wizard shows no error and simply stops, which is exactly the dead end logged as **KI-26**.
/// Do not add codes here.
public enum CentrifugoCloseCode {
    public static let noPongResponse = 3012
    public static let invalidToken = 3500
    public static let expiredToken = 3501

    public static func errorMessage(for code: Int) -> String? {
        switch code {
        case noPongResponse:
            return CentrifugoErrorMessage.noPongResponse
        case invalidToken, expiredToken:
            return CentrifugoErrorMessage.invalidOrExpiredToken
        default:
            return nil
        }
    }
}
