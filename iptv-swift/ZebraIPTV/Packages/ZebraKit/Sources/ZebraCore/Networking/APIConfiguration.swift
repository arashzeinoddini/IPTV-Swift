import Foundation

/// Host + transport settings for `APIClient`.
///
/// There is exactly one API host; there is no dev/prod switch and no separate auth/content/CDN host.
public struct APIConfiguration: Equatable, Sendable {
    /// Absolute base URL string, without a trailing slash. Request paths are appended verbatim,
    /// e.g. `baseURL + "/v1/me"`.
    public let baseURL: String

    /// `URLSessionConfiguration.timeoutIntervalForRequest` applied to every request.
    public let timeout: TimeInterval

    public init(
        baseURL: String = APIConfiguration.stagingBaseURL,
        timeout: TimeInterval = APIConfiguration.defaultTimeout
    ) {
        self.baseURL = baseURL
        self.timeout = timeout
    }

    /// **The bare host, with no `/api`.** Some call sites append `api/v1/...` themselves — the legacy
    /// `AuthSessionStore.baseUrl` that `ContentFeedView:176` reads is one — and crossing them with
    /// `stagingBaseURL` would build `…/api/api/v1/…`. Both spellings now come from this one string, so
    /// there is nothing left to keep in sync.
    public static let host = "https://staging.zebraiptv.com"

    /// The only base URL `APIClient` uses. Paths are appended verbatim.
    public static let stagingBaseURL = "\(host)/api"

    /// Seconds. See the T1.1 spec §3.5 — the web client sets no timeout at all.
    public static let defaultTimeout: TimeInterval = 30

    /// Production default.
    public static let `default` = APIConfiguration()

    /// Alias of `default`, kept for call-site readability.
    public static let staging = APIConfiguration()
}
