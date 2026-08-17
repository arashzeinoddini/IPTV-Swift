import Foundation
import os

/// The orchestrator: freshness, single-flight de-duplication, retry, foreground refetch, paged
/// queries and debounced persistence over a `QueryCache`.
///
/// It knows nothing about `APIClient` — every query supplies its own `fetcher` closure, exactly like a
/// React Query `queryFn`. The clock and the retry sleep are injected, so no test ever waits and no
/// `Date()` appears in cache logic.
@MainActor
public final class QueryClient {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "query-client")

    public let cache: QueryCache

    /// Whose data this client's cache holds (**KI-41**). Stamped into every snapshot it writes and
    /// required to match on every snapshot it reads. Changed only through `adoptSession(_:)`.
    public private(set) var sessionIdentity: SessionCacheIdentity

    private let persister: any QueryPersister
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (TimeInterval) async -> Void
    private let persistDebounce: TimeInterval
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    /// One in-flight fetch per key — the whole of the de-duplication contract.
    private var inFlight: [QueryKey: Task<Data, Error>] = [:]
    /// What `handleForeground()` needs to replay a query: its options and an erased refetch.
    private var refetchers: [QueryKey: Refetcher] = [:]
    private var persistTask: Task<Void, Never>?

    private struct Refetcher {
        let options: QueryOptions
        let run: @MainActor () async -> Void
    }

    /// The real sleep. Replaced in tests by a gate so retries and the persist debounce are instant.
    public nonisolated static let systemSleep: @Sendable (TimeInterval) async -> Void = { seconds in
        guard seconds > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// - Parameter session: whose data the cache will hold. Defaults to `.noSession`, which is the
    ///   honest answer before anyone has signed in; the composition root should seed the real identity
    ///   here rather than letting `adoptSession(_:)` discover it later, or the first
    ///   `adoptSession` of every launch would throw away the snapshot the previous launch just wrote.
    public init(
        cache: QueryCache,
        persister: any QueryPersister,
        session: SessionCacheIdentity = .noSession,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (TimeInterval) async -> Void = QueryClient.systemSleep,
        /// React's persister `throttleTime: 1000`.
        persistDebounce: TimeInterval = 1.0
    ) {
        self.cache = cache
        self.sessionIdentity = session
        self.persister = persister
        self.now = now
        self.sleep = sleep
        self.persistDebounce = persistDebounce
    }

    // MARK: - Fetching

    /// Returns cached data while it is fresh, otherwise fetches.
    ///
    /// Concurrent calls for the same key share **one** fetcher invocation — `useSessionListsPrefetch`
    /// depends on it (its comment: keys and fetchers mirror the owning hooks exactly so in-flight
    /// requests dedupe and no second cache entry is created).
    public func fetch<T: Codable & Sendable>(
        _ key: QueryKey,
        options: QueryOptions = .default,
        fetcher: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        register(key, options: options, fetcher: fetcher)

        if let entry = cache.entry(forKey: key),
           entry.isFresh(staleTime: options.staleTime, now: now()),
           let data = entry.data,
           let value = try? decoder.decode(T.self, from: data) {
            return value
        }

        return try await performFetch(key, options: options, fetcher: fetcher)
    }

    /// Fire-and-forget warm-up. Swallows errors — a prefetch failing must never surface to the caller.
    public func prefetch<T: Codable & Sendable>(
        _ key: QueryKey,
        options: QueryOptions = .default,
        fetcher: @escaping @Sendable () async throws -> T
    ) async {
        _ = try? await fetch(key, options: options, fetcher: fetcher)
    }

    private func performFetch<T: Codable & Sendable>(
        _ key: QueryKey,
        options: QueryOptions,
        fetcher: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        // Join an existing flight instead of starting a second one.
        if let existing = inFlight[key] {
            return try decode(T.self, from: try await existing.value, key: key)
        }

        cache.markFetching(true, forKey: key, gcTime: options.gcTime, persist: options.persist)

        let task = Task<Data, Error> { @MainActor in
            let value = try await self.withRetry(key: key, options: options) { try await fetcher() }
            let data = try self.encode(value, key: key)
            self.cache.setEntry(
                QueryEntry(
                    key: key,
                    status: .success,
                    data: data,
                    updatedAt: self.now(),
                    isFetching: false,
                    gcTime: options.gcTime,
                    persist: options.persist
                )
            )
            self.schedulePersist()
            return data
        }
        inFlight[key] = task

        defer { inFlight[key] = nil }
        return try decode(T.self, from: try await task.value, key: key)
    }

    /// Retries `options.retryCount` times with `options.retryDelay(attempt)`.
    ///
    /// ⚠️ **No status-code branching.** React leaves `retry` at its default, so every failure is
    /// retried three times — HTTP 401 included (**KI-12**). Special-casing a status here would silently
    /// diverge from the web client.
    private func withRetry<V: Sendable>(
        key: QueryKey,
        options: QueryOptions,
        _ operation: @Sendable () async throws -> V
    ) async throws -> V {
        var attempt = 0
        while true {
            do {
                return try await operation()
            } catch {
                let apiError = Self.apiError(from: error)
                guard attempt < options.retryCount else {
                    // Stale-while-error: the failure is recorded, existing data stays readable.
                    cache.setFailure(apiError, forKey: key)
                    Self.logger.error("query \(key.description, privacy: .public) failed: \(apiError.message, privacy: .public)")
                    throw apiError
                }
                await sleep(options.retryDelay(attempt))
                attempt += 1
            }
        }
    }

    // MARK: - Paged queries

    /// Fetches the next page and appends it to the cached `PagedQuery`.
    ///
    /// `nextPageParam` is **always** supplied by the caller: React applies two contradictory rules over
    /// the same `pagination` object (**KI-18**), so each feature slice passes `NextPageRule.totalPages`
    /// or `NextPageRule.hasNext` to match its own hook. When the rule says there is no next page the
    /// cached value is returned untouched. The first call asks for page `PageDefaults.initialPageParam`.
    public func fetchNextPage<Item: Codable & Sendable>(
        _ key: QueryKey,
        options: QueryOptions = .default,
        nextPageParam: @Sendable (Page<Item>) -> Int?,
        fetcher: @escaping @Sendable (Int) async throws -> Page<Item>
    ) async throws -> PagedQuery<Item> {
        var paged = (try? cache.value(forKey: key, as: PagedQuery<Item>.self)) ?? PagedQuery<Item>()

        let pageParam: Int
        if let last = paged.pages.last {
            guard let next = nextPageParam(last) else { return paged }
            pageParam = next
        } else {
            pageParam = PageDefaults.initialPageParam
        }

        cache.markFetching(true, forKey: key, gcTime: options.gcTime, persist: options.persist)
        let page = try await withRetry(key: key, options: options) { try await fetcher(pageParam) }
        paged.append(page)
        try cache.setValue(
            paged,
            forKey: key,
            updatedAt: now(),
            gcTime: options.gcTime,
            persist: options.persist
        )
        schedulePersist()
        return paged
    }

    // MARK: - Invalidation / removal

    /// Marks matching entries stale, keeping their data (React's `invalidateQueries`).
    ///
    /// No persist is scheduled: an invalidated entry has no `updatedAt`, so writing the snapshot now
    /// would drop from disk data we deliberately kept in memory.
    public func invalidate(prefix: QueryKey) {
        cache.invalidate(prefix: prefix)
    }

    public func remove(prefix: QueryKey) {
        cache.remove(prefix: prefix)
        for key in Array(refetchers.keys) where key.hasPrefix(prefix) {
            refetchers[key] = nil
        }
        schedulePersist()
    }

    /// Read-modify-write of a cached value, then a debounced persist. The primitive the `CacheManager`
    /// patcher builds on.
    ///
    /// - Returns: whether an entry was actually rewritten.
    @discardableResult
    public func mutate<T: Codable>(
        forKey key: QueryKey,
        as type: T.Type,
        _ transform: (inout T) -> Void
    ) throws -> Bool {
        let didMutate = try cache.mutate(forKey: key, as: type, transform)
        schedulePersist()
        return didMutate
    }

    /// Read-modify-write of **every** entry under `prefix` that `predicate` accepts — React Query's
    /// `setQueriesData({ queryKey, predicate }, updater)`, which is how the whole of `CacheManager`
    /// patches the feed (`cache-manager.ts:97-108` finds the entries, `:459-461` rewrites them).
    ///
    /// The prefix alone is not enough and that is why the predicate exists: a favourites row lives at
    /// `["feed-collection-items", "<key containing favorites>", …]`, so the *interesting* component is not
    /// the first one. React expresses the same thing as a `predicate` on `queryKey[1]`.
    ///
    /// One debounced persist for the whole sweep, not one per entry.
    ///
    /// - Returns: the keys that **matched** — the same set React's `getQueriesData` hands back, including
    ///   an entry that held no decodable payload. Callers branch on it the way React does: patch when
    ///   there was something to patch, refetch only when there was not.
    @discardableResult
    public func mutateAll<T: Codable>(
        matching prefix: QueryKey,
        as type: T.Type,
        where predicate: (QueryKey) -> Bool = { _ in true },
        _ transform: (inout T) -> Void
    ) -> [QueryKey] {
        let matched = cache.keys(matching: prefix).filter(predicate)
        guard !matched.isEmpty else { return [] }

        var didMutateAny = false
        for key in matched {
            do {
                didMutateAny = try cache.mutate(forKey: key, as: type, transform) || didMutateAny
            } catch {
                // A cached payload of another shape under the same prefix is not this caller's problem:
                // skip it, keep the sweep going. Never throw — the mutation it is patching for has
                // already happened on the server.
                Self.logger.debug(
                    "cache patch skipped \(key.description, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        if didMutateAny { schedulePersist() }
        return matched
    }

    /// Empties memory **and** deletes the persisted snapshot.
    ///
    /// React's `clearReactQueryCache` forgets the second half (**KI-8**): it clears memory and some
    /// localStorage keys but leaves the real IndexedDB copy behind, relying on the persister to
    /// overwrite it within its 1000 ms throttle — a race that can resurrect the old playlist's cache.
    /// Fixed here.
    public func clear() async {
        discardEverythingInMemory()
        try? await persister.removeAll()
    }

    /// Everything `clear()` does except touching the disk. Synchronous, so a caller that cannot await
    /// still gets the memory cache emptied before the next render.
    private func discardEverythingInMemory() {
        persistTask?.cancel()
        persistTask = nil
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
        refetchers.removeAll()
        cache.clear()
    }

    // MARK: - Session scoping

    /// Repoints the client at `identity`, discarding everything the previous session filled it with.
    ///
    /// A no-op — and specifically **not** a cache wipe — when the identity is unchanged, which is the
    /// common case: `HomeEnvironment.refreshToken()` runs on every appearance of Home.
    ///
    /// Synchronous on purpose. Its caller is that same `refreshToken()`, which `HomeScreen`'s `.task`
    /// calls before its first `await`; the in-memory half of KI-41 is a mid-session login leaving the
    /// previous session's rows in the cache, and leaving them there for even one render is the bug.
    /// The disk copy is deleted without being awaited: it now belongs to nobody, and
    /// `PersistedCache.validated(now:session:)` would reject it in any case, so the delete is
    /// belt-and-braces rather than load-bearing.
    ///
    /// - Returns: `true` when the session actually changed and the cache was dropped.
    @discardableResult
    public func adoptSession(_ identity: SessionCacheIdentity) -> Bool {
        guard identity != sessionIdentity else { return false }
        Self.logger.debug("session changed — dropping the query cache")
        discardEverythingInMemory()
        sessionIdentity = identity
        let persister = self.persister
        Task.detached { try? await persister.removeAll() }
        return true
    }

    // MARK: - Foreground

    /// Refetches every stale entry whose options allow it — React's `refetchOnWindowFocus`.
    ///
    /// Fresh entries are left alone, and so are queries registered with
    /// `refetchOnForeground == false`. The scene-phase trigger is wired in a later slice.
    public func handleForeground() async {
        for (key, refetcher) in refetchers where refetcher.options.refetchOnForeground {
            let entry = cache.entry(forKey: key)
            let isFresh = entry?.isFresh(staleTime: refetcher.options.staleTime, now: now()) ?? false
            guard !isFresh else { continue }
            await refetcher.run()
        }
    }

    // MARK: - Persistence

    /// Loads, validates and merges the disk snapshot. Never throws: a corrupt, wrong-version or
    /// expired snapshot simply means "start empty".
    public func restoreFromPersistence() async {
        guard let stored = try? await persister.load() else { return }
        guard let snapshot = stored.validated(now: now(), session: sessionIdentity) else {
            Self.logger.debug("discarding persisted query cache (version, session or maxAge)")
            // A rejected snapshot is dead weight, and when it was rejected for its session it is
            // another session's feed sitting in a plain file. Delete rather than wait for the next
            // debounced write to overwrite it.
            try? await persister.removeAll()
            return
        }
        // Paged queries come back trimmed — see `PersistedCache.pageBounded(to:)`.
        cache.restore(from: snapshot.pageBounded())
        cache.collectGarbage(now: now())
    }

    /// Coalesces rapid changes into a single write, `persistDebounce` (1.0 s) after the last one —
    /// React's persister `throttleTime: 1000`.
    private func schedulePersist() {
        persistTask?.cancel()
        persistTask = Task { @MainActor in
            await self.sleep(self.persistDebounce)
            guard !Task.isCancelled else { return }
            let snapshot = self.cache.snapshot(savedAt: self.now(), session: self.sessionIdentity)
            do {
                try await self.persister.save(snapshot)
            } catch {
                Self.logger.error("persisting query cache failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Awaits a pending debounced write. Used when the app backgrounds, and by tests.
    public func flushPendingPersist() async {
        await persistTask?.value
    }

    // MARK: - Helpers

    private func register<T: Codable & Sendable>(
        _ key: QueryKey,
        options: QueryOptions,
        fetcher: @escaping @Sendable () async throws -> T
    ) {
        refetchers[key] = Refetcher(options: options) { [weak self] in
            guard let self else { return }
            _ = try? await self.performFetch(key, options: options, fetcher: fetcher)
        }
    }

    private func encode<T: Encodable>(_ value: T, key: QueryKey) throws -> Data {
        do {
            return try encoder.encode(value)
        } catch {
            throw APIError(
                kind: .decoding,
                message: "Cannot cache value for \(key): \(error.localizedDescription)"
            )
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data, key: QueryKey) throws -> T {
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw APIError(
                kind: .decoding,
                message: "Cached value for \(key) is not a \(type): \(error.localizedDescription)"
            )
        }
    }

    /// Everything a fetcher throws becomes an `APIError`, so callers have one error type. An error that
    /// is already an `APIError` (everything `APIClient` throws) passes through untouched.
    private static func apiError(from error: Error) -> APIError {
        if let apiError = error as? APIError { return apiError }
        if error is CancellationError {
            return APIError(kind: .transport, message: "Request cancelled")
        }
        return APIError(kind: .transport, message: error.localizedDescription)
    }
}
