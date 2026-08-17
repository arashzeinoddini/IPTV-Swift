import XCTest
@testable import ZebraCore

/// `QueryClient` (T1.7a §5.10–§5.19): freshness, single-flight de-duplication, retry (401 included),
/// stale-while-error, foreground refetch, the presets, and the KI-8 `clear()` fix.
@MainActor
final class QueryClientTests: XCTestCase {
    private var clock: MutableClock!
    private var sleeper: SleepRecorder!
    private var cache: QueryCache!
    private var persister: InMemoryQueryPersister!
    private var client: QueryClient!

    private let key = QueryKeys.contentDetails.appending("movie", "7")

    override func setUp() {
        super.setUp()
        clock = MutableClock()
        sleeper = SleepRecorder()
        cache = QueryCache(now: clock.provider)
        persister = InMemoryQueryPersister()
        client = QueryClient(
            cache: cache,
            persister: persister,
            now: clock.provider,
            sleep: sleeper.sleep
        )
    }

    override func tearDown() {
        client = nil
        persister = nil
        cache = nil
        sleeper = nil
        clock = nil
        super.tearDown()
    }

    // MARK: - 10. Fresh hit

    func testFreshValueIsServedFromCacheWithoutFetching() async throws {
        let payload = QueryTestPayload(id: "7", title: "Dune")
        try cache.setValue(payload, forKey: key, updatedAt: clock.now)
        clock.advance(10)

        let counter = QueryCallCounter()
        let value = try await client.fetch(key, options: .default) {
            counter.increment()
            return QueryTestPayload(id: "other")
        }

        XCTAssertEqual(value, payload)
        XCTAssertEqual(counter.count, 0, "10 s old with staleTime 300 must not fetch")
    }

    // MARK: - 11. Stale miss

    func testStaleValueIsRefetchedOnceAndUpdatesTheTimestamp() async throws {
        try cache.setValue(QueryTestPayload(id: "old"), forKey: key, updatedAt: clock.now)
        clock.advance(301)

        let counter = QueryCallCounter()
        let fresh = QueryTestPayload(id: "new", title: "Arrival")
        let value = try await client.fetch(key, options: .default) {
            counter.increment()
            return fresh
        }

        XCTAssertEqual(value, fresh)
        XCTAssertEqual(counter.count, 1)
        XCTAssertEqual(cache.entry(forKey: key)?.updatedAt, clock.now)
        XCTAssertEqual(cache.entry(forKey: key)?.status, .success)
        XCTAssertEqual(cache.entry(forKey: key)?.isFetching, false)
        XCTAssertEqual(try cache.value(forKey: key, as: QueryTestPayload.self), fresh)
    }

    // MARK: - 12. staleTime 0

    func testZeroStaleTimeAlwaysRefetches() async throws {
        let counter = QueryCallCounter()
        let fetcher: @Sendable () async throws -> QueryTestPayload = {
            counter.increment()
            return QueryTestPayload()
        }

        _ = try await client.fetch(key, options: .always, fetcher: fetcher)
        _ = try await client.fetch(key, options: .always, fetcher: fetcher)
        _ = try await client.fetch(key, options: .always, fetcher: fetcher)

        XCTAssertEqual(counter.count, 3, "staleTime 0 can never be fresh")
    }

    // MARK: - 13. Single-flight de-duplication

    func testConcurrentFetchesShareOneFetcherInvocation() async throws {
        let counter = QueryCallCounter()
        let gate = SleepGate()
        let payload = QueryTestPayload(id: "shared", title: "One request")

        let tasks = (0..<5).map { _ in
            Task { @MainActor in
                try await self.client.fetch(self.key, options: .default) {
                    counter.increment()
                    await gate.wait()
                    return payload
                }
            }
        }
        // Let all five callers reach `fetch` while the single flight is parked on the gate.
        for _ in 0..<50 { await Task.yield() }
        await gate.open()

        for task in tasks {
            let value = try await task.value
            XCTAssertEqual(value, payload)
        }
        XCTAssertEqual(counter.count, 1, "concurrent callers must share one flight (useSessionListsPrefetch relies on it)")
        XCTAssertEqual(cache.keys(matching: QueryKeys.contentDetails).count, 1, "…and produce one cache entry")
    }

    // MARK: - 14. Retry

    func testTransientFailureIsRetriedUntilItSucceeds() async throws {
        let counter = QueryCallCounter()
        let payload = QueryTestPayload(id: "eventually")

        let value = try await client.fetch(key, options: .default) {
            if counter.increment() <= 2 {
                throw APIError(kind: .transport, message: "flaky")
            }
            return payload
        }

        XCTAssertEqual(value, payload)
        XCTAssertEqual(counter.count, 3, "two failures then a success")
        // The two retry waits come first; the trailing 1.0 is the persist debounce this success
        // scheduled, which shares the same injected sleep.
        XCTAssertEqual(Array(sleeper.recorded.prefix(2)), [1, 2], "React's backoff: 1 s then 2 s")
        XCTAssertEqual(cache.entry(forKey: key)?.status, .success)
    }

    func testPermanentFailureIsRetriedRetryCountTimesThenRecordedAndRethrown() async throws {
        let counter = QueryCallCounter()
        var thrown: APIError?

        do {
            _ = try await client.fetch(key, options: .default) { () -> QueryTestPayload in
                counter.increment()
                throw APIError(kind: .transport, message: "offline")
            }
            XCTFail("a permanently failing fetch must rethrow")
        } catch let error as APIError {
            thrown = error
        }

        XCTAssertEqual(counter.count, 4, "1 attempt + retryCount 3")
        XCTAssertEqual(sleeper.recorded, [1, 2, 4], "exponential backoff, capped at 30 s")
        XCTAssertEqual(thrown?.message, "offline")
        XCTAssertEqual(cache.entry(forKey: key)?.status, .failure)
        XCTAssertEqual(cache.entry(forKey: key)?.error, thrown)
        XCTAssertEqual(cache.entry(forKey: key)?.isFetching, false)
    }

    // MARK: - 15. 401 is retried like anything else (KI-12)

    func testUnauthorizedIsRetriedLikeAnyOtherFailure() async throws {
        let counter = QueryCallCounter()

        do {
            _ = try await client.fetch(key, options: .default) { () -> QueryTestPayload in
                counter.increment()
                throw APIError(kind: .http, status: 401, message: "Unauthenticated")
            }
            XCTFail("expected the 401 to surface after the retries")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 401)
        }

        // The whole point: no status-code branching anywhere in the retry path.
        XCTAssertEqual(counter.count, 4, "401 gets the full retryCount, exactly like React (KI-12)")
    }

    // MARK: - 16. Stale-while-error

    func testAFailingRefetchLeavesThePreviousDataReadable() async throws {
        let cached = QueryTestPayload(id: "7", title: "Cached")
        _ = try await client.fetch(key, options: .default) { cached }
        clock.advance(301)

        do {
            _ = try await client.fetch(key, options: .default) { () -> QueryTestPayload in
                throw APIError(kind: .http, status: 500, message: "boom")
            }
            XCTFail("the refetch must rethrow")
        } catch {
            // expected
        }

        XCTAssertEqual(try cache.value(forKey: key, as: QueryTestPayload.self), cached, "data survives the failure")
        XCTAssertEqual(cache.entry(forKey: key)?.status, .failure)
        XCTAssertEqual(cache.entry(forKey: key)?.error?.status, 500)
    }

    // MARK: - 17. Foreground refetch

    func testHandleForegroundRefetchesOnlyStaleQueriesThatAllowIt() async throws {
        let allowed = QueryKeys.favorites.appending("page=1")
        let optedOut = QueryKeys.feedCollections.appending("page=1")
        let fresh = QueryKeys.liveCategories.appending("page=1")
        // Stale by the time foreground fires, but opted out — the same shape `.longLived` has, with a
        // short staleTime so the skip can only come from `refetchOnForeground`.
        let optedOutOptions = QueryOptions(staleTime: 300, refetchOnForeground: false, refetchOnMount: false)

        let allowedCalls = QueryCallCounter()
        let optedOutCalls = QueryCallCounter()
        let freshCalls = QueryCallCounter()

        _ = try await client.fetch(allowed, options: .hourly) {
            allowedCalls.increment()
            return QueryTestPayload(id: "fav")
        }
        _ = try await client.fetch(optedOut, options: optedOutOptions) {
            optedOutCalls.increment()
            return QueryTestPayload(id: "feed")
        }
        _ = try await client.fetch(fresh, options: .hourly) {
            freshCalls.increment()
            return QueryTestPayload(id: "live")
        }

        // Past `.hourly`'s staleTime for the first two, but we keep `fresh` fresh by re-stamping it.
        clock.advance(3_601)
        try cache.setValue(QueryTestPayload(id: "live"), forKey: fresh, updatedAt: clock.now)

        await client.handleForeground()

        XCTAssertEqual(allowedCalls.count, 2, "stale + refetchOnForeground → refetched")
        XCTAssertEqual(optedOutCalls.count, 1, "stale but refetchOnForeground false → skipped")
        XCTAssertFalse(
            cache.entry(forKey: optedOut)?.isFresh(staleTime: optedOutOptions.staleTime, now: clock.now) ?? true,
            "the skipped entry really was stale — the skip came from the flag, not from freshness"
        )
        XCTAssertEqual(freshCalls.count, 1, "fresh → not refetched either way")
    }

    // MARK: - 18. Presets

    func testLongLivedPresetDisablesBothRefetchTriggers() {
        XCTAssertFalse(QueryOptions.longLived.refetchOnMount)
        XCTAssertFalse(QueryOptions.longLived.refetchOnForeground)
        XCTAssertEqual(QueryOptions.longLived.staleTime, 86_400)
        XCTAssertEqual(QueryOptions.longLived.gcTime, 86_400)

        // The other presets keep React's defaults on.
        XCTAssertTrue(QueryOptions.default.refetchOnMount)
        XCTAssertTrue(QueryOptions.hourly.refetchOnForeground)
        XCTAssertEqual(QueryOptions.default.staleTime, 300)
        XCTAssertEqual(QueryOptions.default.gcTime, 86_400)
        XCTAssertEqual(QueryOptions.default.retryCount, 3)
        XCTAssertEqual(QueryOptions.hourly.staleTime, 3_600)
        XCTAssertEqual(QueryOptions.tenMinutes.staleTime, 600)
        XCTAssertEqual(QueryOptions.tenMinutes.gcTime, 86_400)
        XCTAssertEqual(QueryOptions.epg.staleTime, 300)
        XCTAssertEqual(QueryOptions.epg.gcTime, 600)
        XCTAssertEqual(QueryOptions.playlistStatus.staleTime, 60)
        XCTAssertEqual(QueryOptions.playlistStatus.gcTime, 300)
        XCTAssertEqual(QueryOptions.always.staleTime, 0)
        // Backoff is capped at 30 s.
        XCTAssertEqual(QueryOptions.default.retryDelay(0), 1)
        XCTAssertEqual(QueryOptions.default.retryDelay(4), 16)
        XCTAssertEqual(QueryOptions.default.retryDelay(10), 30)
    }

    // MARK: - 19. clear() also deletes the persisted snapshot (KI-8)

    func testClearEmptiesMemoryAndDeletesThePersistedSnapshot() async throws {
        _ = try await client.fetch(key, options: .default) { QueryTestPayload(id: "7") }
        await client.flushPendingPersist()
        let savedSnapshot = await persister.stored
        let saved = try XCTUnwrap(savedSnapshot)
        XCTAssertEqual(saved.entries.count, 1, "a successful fetch is persisted")

        await client.clear()

        XCTAssertEqual(cache.count, 0)
        let stored = await persister.stored
        XCTAssertNil(stored, "React's clearReactQueryCache leaves the disk copy behind (KI-8) — we do not")
        let removals = await persister.removeAllCount
        XCTAssertEqual(removals, 1)
    }

    // MARK: - 20. Rewriting cached entries in place (React Query's `setQueriesData`)

    private func rowKey(_ collectionKey: String) -> QueryKey {
        QueryKeys.feedCollectionItems.appending(collectionKey, "infinite", "50", "none")
    }

    /// The capability the favourites patch needed and the client did not have: rewrite **every** entry
    /// under a prefix that a predicate accepts, in one sweep. `mutate(forKey:)` could only ever reach one
    /// key, and the interesting component of a feed-row key is not the first one.
    func testMutateAllRewritesEveryMatchingEntryAndLeavesTheRestAlone() throws {
        try cache.setValue(QueryTestPayload(id: "a"), forKey: rowKey("favorites"), updatedAt: clock.now)
        try cache.setValue(QueryTestPayload(id: "b"), forKey: rowKey("user_favorites"), updatedAt: clock.now)
        try cache.setValue(QueryTestPayload(id: "c"), forKey: rowKey("trending"), updatedAt: clock.now)

        let matched = client.mutateAll(
            matching: QueryKeys.feedCollectionItems,
            as: QueryTestPayload.self,
            where: { $0.components.contains { $0.contains("favorites") } }
        ) { payload in
            payload.title = "patched"
        }

        XCTAssertEqual(matched.count, 2)
        XCTAssertEqual(try cache.value(forKey: rowKey("favorites"), as: QueryTestPayload.self)?.title, "patched")
        XCTAssertEqual(try cache.value(forKey: rowKey("user_favorites"), as: QueryTestPayload.self)?.title, "patched")
        XCTAssertEqual(try cache.value(forKey: rowKey("trending"), as: QueryTestPayload.self)?.title, "Alpha")
    }

    /// React branches on `caches.length > 0` and refetches only when nothing matched
    /// (`cache-manager.ts:458-464`), so "nothing matched" has to be reportable.
    func testMutateAllReportsAnEmptyMatchSoTheCallerCanFallBackToARefetch() {
        let matched = client.mutateAll(
            matching: QueryKeys.feedCollectionItems,
            as: QueryTestPayload.self
        ) { $0.title = "patched" }

        XCTAssertTrue(matched.isEmpty)
    }

    /// A payload of another shape under the same prefix must not abort the sweep — the server mutation has
    /// already happened, so a decode failure is skipped and the remaining entries are still patched.
    func testMutateAllSkipsAnEntryOfTheWrongShapeAndKeepsGoing() throws {
        try cache.setValue([1, 2, 3], forKey: rowKey("favorites_odd"), updatedAt: clock.now)
        try cache.setValue(QueryTestPayload(id: "a"), forKey: rowKey("favorites"), updatedAt: clock.now)

        let matched = client.mutateAll(
            matching: QueryKeys.feedCollectionItems,
            as: QueryTestPayload.self,
            where: { $0.components.contains { $0.contains("favorites") } }
        ) { $0.title = "patched" }

        XCTAssertEqual(matched.count, 2, "both keys matched, even though one could not be decoded")
        XCTAssertEqual(try cache.value(forKey: rowKey("favorites"), as: QueryTestPayload.self)?.title, "patched")
    }

    /// A patch must not make a stale entry look freshly fetched: `QueryCache.mutate` touches `data` alone.
    func testMutateAllDoesNotRefreshTheEntrysTimestamp() throws {
        try cache.setValue(QueryTestPayload(id: "a"), forKey: rowKey("favorites"), updatedAt: clock.now)
        let fetchedAt = clock.now
        clock.advance(120)

        client.mutateAll(
            matching: QueryKeys.feedCollectionItems,
            as: QueryTestPayload.self
        ) { $0.title = "patched" }

        XCTAssertEqual(cache.entry(forKey: rowKey("favorites"))?.updatedAt, fetchedAt)
    }

    /// One debounced write for the whole sweep, so a patched row survives a relaunch.
    func testAPatchIsPersisted() async throws {
        try cache.setValue(QueryTestPayload(id: "a"), forKey: rowKey("favorites"), updatedAt: clock.now)

        client.mutateAll(
            matching: QueryKeys.feedCollectionItems,
            as: QueryTestPayload.self
        ) { $0.title = "patched" }
        await client.flushPendingPersist()

        let storedSnapshot = await persister.stored
        let stored = try XCTUnwrap(storedSnapshot)
        let entry = try XCTUnwrap(stored.entries.first)
        let payload = try JSONDecoder().decode(QueryTestPayload.self, from: entry.data)
        XCTAssertEqual(payload.title, "patched")
    }
}
