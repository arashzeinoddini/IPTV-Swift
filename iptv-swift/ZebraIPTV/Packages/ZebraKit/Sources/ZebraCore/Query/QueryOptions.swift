import Foundation

/// Per-query freshness, retry and persistence knobs.
///
/// Defaults are the web client's global `QueryClient` defaults (`staleTime: 5 * 60 * 1000`,
/// `gcTime: 24 * 60 * 60 * 1000`, `retry` unset → React Query's default 3 attempts with exponential
/// backoff capped at 30 s, `refetchOnWindowFocus` / `refetchOnMount` unset → `true`).
public struct QueryOptions: Sendable {
    /// Data is fresh while `now - updatedAt < staleTime`. `0` always refetches.
    public var staleTime: TimeInterval
    /// An entry whose `updatedAt` is older than this is garbage-collected.
    public var gcTime: TimeInterval
    /// Retries *after* the first attempt, so a failing fetcher runs `1 + retryCount` times.
    public var retryCount: Int
    /// Delay before retry `attempt` (0-based). React: `min(1000 * 2 ** attempt, 30000)` ms.
    public var retryDelay: @Sendable (Int) -> TimeInterval
    public var refetchOnForeground: Bool
    public var refetchOnMount: Bool
    /// `false` excludes the entry from the persisted snapshot (see `QueryPersister`).
    public var persist: Bool

    public init(
        staleTime: TimeInterval = 300,
        gcTime: TimeInterval = 86_400,
        retryCount: Int = 3,
        retryDelay: @escaping @Sendable (Int) -> TimeInterval = QueryOptions.exponentialBackoff,
        refetchOnForeground: Bool = true,
        refetchOnMount: Bool = true,
        persist: Bool = true
    ) {
        self.staleTime = staleTime
        self.gcTime = gcTime
        self.retryCount = retryCount
        self.retryDelay = retryDelay
        self.refetchOnForeground = refetchOnForeground
        self.refetchOnMount = refetchOnMount
        self.persist = persist
    }

    /// React Query's default backoff: 1 s, 2 s, 4 s … capped at 30 s.
    public static let exponentialBackoff: @Sendable (Int) -> TimeInterval = { attempt in
        min(pow(2, Double(attempt)), 30)
    }

    // MARK: - Presets (the only value sets the app actually uses)

    /// The web client's global default.
    public static let `default` = QueryOptions()

    /// Feed collections, feed items, search, seasons/versions, content details, YouTube metadata.
    ///
    /// Every long-lived hook in React also passes `refetchOnMount` / `refetchOnWindowFocus` /
    /// `refetchOnReconnect: false`, so both flags are off here.
    public static let longLived = QueryOptions(
        staleTime: 86_400,
        gcTime: 86_400,
        refetchOnForeground: false,
        refetchOnMount: false
    )

    /// Favorites, live categories, live channels, watch-progress, playable-favorite.
    public static let hourly = QueryOptions(staleTime: 3_600, gcTime: 86_400)

    /// Payment plans (default `gcTime`).
    public static let tenMinutes = QueryOptions(staleTime: 600)

    /// EPG — `gcTime` is 10 minutes here, not 24 hours.
    public static let epg = QueryOptions(staleTime: 300, gcTime: 600)

    /// Provider playlist status.
    public static let playlistStatus = QueryOptions(staleTime: 60, gcTime: 300)

    /// Current user under `useAuthRefresh`, checkout session, current-plan screen.
    public static let always = QueryOptions(staleTime: 0, gcTime: 86_400)
}
