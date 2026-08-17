import Foundation
import os

/// The user's own Xtream Codes provider — the **only** third-party request the app makes.
///
/// ```
/// GET {providerUrl}/player_api.php
///     ?username=…&password=…&action=get_series_info&series_id=…
/// ```
///
/// ## Why this does not use the app's `APIClient` instance
///
/// The host is whatever the user typed into Add Playlist. **Our bearer token must never be sent
/// there.** So this builds its own `APIClient` against the provider's base URL with the default
/// `tokenProvider` — which returns `nil`, i.e. no `Authorization` header at all. `ProviderSeriesServiceTests`
/// asserts the absence of that header explicitly, because it is a security property and not a detail.
/// React gets the same result by reaching for a bare `axios` instead of its configured client
/// (`useGetSeriesSeasonsVersionsQuery.ts:2,88`).
public protocol ProviderSeriesServiceProtocol: Sendable {
    func seriesInfo(seriesId: Int, credentials: PlaylistCredentials) async throws -> ProviderSeriesInfo
}

public enum ProviderSeriesError: Error, Equatable, Sendable {
    /// Every attempt failed, or every attempt came back with nothing.
    ///
    /// The caller collapses this into "no seasons", which is the same value a provider that genuinely
    /// does not carry the series returns — the two are indistinguishable to the user (**KI-47**,
    /// reproduced from React on the owner's ruling). The error is still *typed* distinctly so a future
    /// slice can tell them apart without changing the merge.
    case unavailable
    case invalidProviderURL(String)
}

public struct ProviderSeriesService: ProviderSeriesServiceProtocol {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "provider-series")

    /// React's numbers: 3 attempts, backoff 1 s → 2 s → 4 s (`:111-180`).
    public static let maxAttempts = 3

    private let makeClient: @Sendable (APIConfiguration) -> APIClientProtocol
    private let sleep: @Sendable (Duration) async throws -> Void

    /// - Parameters:
    ///   - makeClient: injected so tests can supply a stub without a network. The default builds a
    ///     token-free `APIClient` — see the type's doc comment for why that matters.
    ///   - sleep: injected so the backoff is instantaneous under test.
    public init(
        makeClient: @escaping @Sendable (APIConfiguration) -> APIClientProtocol = { APIClient(configuration: $0) },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.makeClient = makeClient
        self.sleep = sleep
    }

    public func seriesInfo(seriesId: Int, credentials: PlaylistCredentials) async throws -> ProviderSeriesInfo {
        let baseURL = credentials.normalizedProviderUrl
        guard !baseURL.isEmpty, URL(string: baseURL) != nil else {
            throw ProviderSeriesError.invalidProviderURL(baseURL)
        }

        let client = makeClient(APIConfiguration(baseURL: baseURL))
        let request = APIRequest(
            path: "/player_api.php",
            queryItems: [
                URLQueryItem(name: "username", value: credentials.username),
                URLQueryItem(name: "password", value: credentials.password),
                URLQueryItem(name: "action", value: "get_series_info"),
                URLQueryItem(name: "series_id", value: String(seriesId))
            ]
        )

        for attempt in 0..<Self.maxAttempts {
            let isLastAttempt = attempt == Self.maxAttempts - 1
            do {
                let info: ProviderSeriesInfo = try await client.send(request)

                // A 200 carrying no seasons counts as a **failure worth retrying**, not as an answer:
                // providers routinely return an empty body while they warm a cache. React does the
                // same (`:127-145`) and, like React, we return whatever the final attempt produced
                // rather than throwing — an empty answer on the third try is an answer.
                if info.isEmpty && !isLastAttempt {
                    try await backOff(afterAttempt: attempt)
                    continue
                }
                return info
            } catch {
                Self.logger.debug(
                    "get_series_info attempt \(attempt + 1)/\(Self.maxAttempts) failed for series \(seriesId)"
                )
                guard !isLastAttempt else { throw ProviderSeriesError.unavailable }
                try await backOff(afterAttempt: attempt)
            }
        }

        throw ProviderSeriesError.unavailable
    }

    /// 1 s, then 2 s, then 4 s.
    private func backOff(afterAttempt attempt: Int) async throws {
        try await sleep(.seconds(1 << attempt))
    }
}
