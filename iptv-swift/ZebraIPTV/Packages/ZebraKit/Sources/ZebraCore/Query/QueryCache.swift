import Foundation
import Observation
import os

/// The store: cache entries keyed by `QueryKey`, with prefix invalidation, prefix removal, typed
/// read/write, read-modify-write, prefix enumeration and garbage collection.
///
/// `@Observable` so SwiftUI re-renders when an entry changes; `@MainActor` because that is where the
/// observation and every UI read happens. It holds no timers and no clock: `now` is injected, so
/// freshness and garbage collection are deterministic in tests (no `Date()` in cache logic).
///
/// Orchestration — fetching, de-duplication, retry, persistence — lives in `QueryClient`. This type
/// only stores.
@MainActor
@Observable
public final class QueryCache {
    private var storage: [QueryKey: QueryEntry] = [:]

    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let encoder = JSONEncoder()
    @ObservationIgnored private let decoder = JSONDecoder()
    @ObservationIgnored private static let logger = Logger(
        subsystem: "com.zebraiptv.tvos",
        category: "query-cache"
    )

    /// - Parameter now: the clock. Defaults to the wall clock at the composition root only; every
    ///   caller inside the package passes its own so tests never depend on real time.
    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    // MARK: - Reading

    public var count: Int { storage.count }

    /// The entry, or `nil` when absent or garbage-collected on this access.
    public func entry(forKey key: QueryKey) -> QueryEntry? {
        guard let entry = storage[key] else { return nil }
        if isExpired(entry, at: now()) {
            storage[key] = nil
            return nil
        }
        return entry
    }

    /// Decodes the cached payload.
    ///
    /// - Returns: `nil` when there is no entry or the entry holds no data (an invalidated-but-kept
    ///   entry still returns its data — that is the point of `invalidate(prefix:)`).
    /// - Throws: `APIError` with `kind == .decoding` when the payload does not decode as `T` —
    ///   a wrong type on read is an error, never a crash.
    public func value<T: Decodable>(forKey key: QueryKey, as type: T.Type) throws -> T? {
        guard let data = entry(forKey: key)?.data else { return nil }
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw APIError(
                kind: .decoding,
                message: "Cached value for \(key) is not a \(type): \(error.localizedDescription)"
            )
        }
    }

    public func entries(matching prefix: QueryKey) -> [QueryEntry] {
        keys(matching: prefix).compactMap { storage[$0] }
    }

    public func keys(matching prefix: QueryKey) -> [QueryKey] {
        storage.keys.filter { $0.hasPrefix(prefix) }
    }

    /// Freshness for a key, using the injected clock.
    public func isFresh(_ key: QueryKey, staleTime: TimeInterval) -> Bool {
        entry(forKey: key)?.isFresh(staleTime: staleTime, now: now()) ?? false
    }

    // MARK: - Writing

    /// Encodes and stores `value`, marking the entry `.success` and fetched at `updatedAt`.
    public func setValue<T: Encodable>(
        _ value: T,
        forKey key: QueryKey,
        updatedAt: Date,
        gcTime: TimeInterval = QueryOptions.default.gcTime,
        persist: Bool = true
    ) throws {
        let data: Data
        do {
            data = try encoder.encode(value)
        } catch {
            throw APIError(
                kind: .decoding,
                message: "Cannot encode value for \(key): \(error.localizedDescription)"
            )
        }
        var entry = storage[key] ?? QueryEntry(key: key)
        entry.status = .success
        entry.data = data
        entry.error = nil
        entry.updatedAt = updatedAt
        entry.isFetching = false
        entry.gcTime = gcTime
        entry.persist = persist
        storage[key] = entry
    }

    /// Read-modify-write of a cached value — the primitive the T1.7b `CacheManager` patcher is built
    /// on (favorite toggled, watch progress updated, live channel watched…).
    ///
    /// Touches **only** `data`: `status`, `updatedAt`, `gcTime` and `persist` are left exactly as they
    /// were, so patching a cached page does not make it look freshly fetched. A missing entry, or one
    /// without data, is a no-op.
    ///
    /// - Returns: `true` when an entry existed and was rewritten. The caller needs this to tell "patched"
    ///   from "there was nothing to patch" — React's `CacheManager` branches on exactly that distinction
    ///   and refetches only in the second case (`cache-manager.ts:458-464`).
    @discardableResult
    public func mutate<T: Codable>(
        forKey key: QueryKey,
        as type: T.Type,
        _ transform: (inout T) -> Void
    ) throws -> Bool {
        guard var entry = entry(forKey: key), let data = entry.data else { return false }
        var value: T
        do {
            value = try decoder.decode(type, from: data)
        } catch {
            throw APIError(
                kind: .decoding,
                message: "Cannot mutate \(key) as \(type): \(error.localizedDescription)"
            )
        }
        transform(&value)
        do {
            entry.data = try encoder.encode(value)
        } catch {
            throw APIError(
                kind: .decoding,
                message: "Cannot re-encode \(key) after mutation: \(error.localizedDescription)"
            )
        }
        storage[key] = entry
        return true
    }

    /// Replaces the whole entry. Used by `QueryClient` and by tests that need an exact state.
    public func setEntry(_ entry: QueryEntry) {
        storage[entry.key] = entry
    }

    public func markFetching(
        _ isFetching: Bool,
        forKey key: QueryKey,
        gcTime: TimeInterval = QueryOptions.default.gcTime,
        persist: Bool = true
    ) {
        var entry = storage[key] ?? QueryEntry(key: key, gcTime: gcTime, persist: persist)
        entry.isFetching = isFetching
        if isFetching, entry.data == nil {
            entry.status = .loading
        }
        entry.gcTime = gcTime
        entry.persist = persist
        storage[key] = entry
    }

    /// Records a failure **without** dropping existing data — stale-while-error, matching React.
    public func setFailure(_ error: APIError, forKey key: QueryKey) {
        var entry = storage[key] ?? QueryEntry(key: key)
        entry.status = .failure
        entry.error = error
        entry.isFetching = false
        storage[key] = entry
    }

    // MARK: - Invalidation / removal

    /// Marks every prefix-matching entry stale (`updatedAt = nil`) and **keeps its data**.
    ///
    /// Load-bearing for the feed: React's `invalidateQueries` keeps showing the stale rows while the
    /// refetch runs. Use `remove(prefix:)` when the data itself must go.
    public func invalidate(prefix: QueryKey) {
        for key in keys(matching: prefix) {
            storage[key]?.updatedAt = nil
        }
    }

    /// Deletes every prefix-matching entry, data included.
    public func remove(prefix: QueryKey) {
        for key in keys(matching: prefix) {
            storage[key] = nil
        }
    }

    public func clear() {
        storage.removeAll()
    }

    /// Drops entries whose `updatedAt` is older than their own `gcTime`.
    ///
    /// An entry with no `updatedAt` is never collected here: it is either in flight or was
    /// invalidated, and invalidation must not destroy data.
    public func collectGarbage(now: Date) {
        for (key, entry) in storage where isExpired(entry, at: now) {
            storage[key] = nil
        }
    }

    private func isExpired(_ entry: QueryEntry, at instant: Date) -> Bool {
        guard let updatedAt = entry.updatedAt else { return false }
        return instant.timeIntervalSince(updatedAt) > entry.gcTime
    }

    // MARK: - Persistence bridge

    /// The disk snapshot: successful entries only, and only those whose options allow persisting.
    ///
    /// React passes no `dehydrateOptions`, so its default `shouldDehydrateQuery`
    /// (`status === 'success'`) writes *everything* successful — user and subscription data included
    /// (**KI-11**). That default is reproduced; `QueryOptions.persist` is the escape hatch a later
    /// slice can use to exclude a key without touching this file.
    ///
    /// - Parameter session: whose data this is (**KI-41**). Required, not defaulted: the cache does not
    ///   know the session, so the answer has to come from `QueryClient`, which does.
    public func snapshot(savedAt: Date, session: SessionCacheIdentity) -> PersistedCache {
        let persisted = storage.values
            .filter { $0.status == .success && $0.persist }
            .compactMap { entry -> PersistedEntry? in
                guard let data = entry.data, let updatedAt = entry.updatedAt else { return nil }
                return PersistedEntry(
                    keyComponents: entry.key.components,
                    data: data,
                    updatedAt: updatedAt,
                    gcTime: entry.gcTime
                )
            }
            // Stable order so a snapshot is diffable and tests are deterministic.
            .sorted { $0.keyComponents.joined(separator: "/") < $1.keyComponents.joined(separator: "/") }
        return PersistedCache(
            version: PersistedCache.currentVersion,
            session: session,
            savedAt: savedAt,
            entries: persisted
        )
    }

    /// Merges a validated snapshot into memory. Existing entries win — a value fetched since launch is
    /// newer than anything on disk.
    public func restore(from snapshot: PersistedCache) {
        for persisted in snapshot.entries {
            let key = QueryKey(persisted.keyComponents)
            guard storage[key] == nil else { continue }
            storage[key] = QueryEntry(
                key: key,
                status: .success,
                data: persisted.data,
                updatedAt: persisted.updatedAt,
                gcTime: persisted.gcTime ?? QueryOptions.default.gcTime
            )
        }
        Self.logger.debug("restored \(snapshot.entries.count, privacy: .public) cached entries")
    }
}
