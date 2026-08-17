import Foundation

/// Lifecycle of a single cache entry.
public enum QueryStatus: String, Sendable, Equatable {
    case idle
    case loading
    case success
    case failure
}

/// One cache entry.
///
/// **`data` is JSON-encoded (`Data`), not `Any`.** A heterogeneous typed cache would otherwise need
/// type erasure that breaks `Sendable` and makes persistence impossible; encoding on write and
/// decoding on read keeps the entry a plain value type that can be snapshotted to disk as-is.
public struct QueryEntry: Sendable, Equatable {
    public let key: QueryKey
    public var status: QueryStatus
    /// JSON-encoded payload. Survives `invalidate(prefix:)` and a failed refetch.
    public var data: Data?
    public var error: APIError?
    /// When the data last succeeded. `nil` means "stale" — either never fetched or invalidated.
    public var updatedAt: Date?
    public var isFetching: Bool
    /// Copied from the owning `QueryOptions` so `collectGarbage(now:)` needs no side table.
    public var gcTime: TimeInterval
    /// Copied from the owning `QueryOptions`; `false` keeps the entry out of the disk snapshot.
    public var persist: Bool

    public init(
        key: QueryKey,
        status: QueryStatus = .idle,
        data: Data? = nil,
        error: APIError? = nil,
        updatedAt: Date? = nil,
        isFetching: Bool = false,
        gcTime: TimeInterval = 86_400,
        persist: Bool = true
    ) {
        self.key = key
        self.status = status
        self.data = data
        self.error = error
        self.updatedAt = updatedAt
        self.isFetching = isFetching
        self.gcTime = gcTime
        self.persist = persist
    }

    /// Fresh while `now - updatedAt < staleTime`. Missing `updatedAt` (never fetched, or invalidated)
    /// and `staleTime == 0` are both always stale.
    public func isFresh(staleTime: TimeInterval, now: Date) -> Bool {
        guard staleTime > 0, let updatedAt else { return false }
        return now.timeIntervalSince(updatedAt) < staleTime
    }
}
