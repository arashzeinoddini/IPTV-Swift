import XCTest
@testable import ZebraCore

/// Persistence (T1.7a §5.23–§5.29): the file round-trip, the two whole-snapshot discard rules
/// (buster + maxAge), fault tolerance, what is and is not dehydrated, and the 1 s debounce.
@MainActor
final class QueryPersistenceTests: XCTestCase {
    private var directory: URL!
    private var fileURL: URL!
    private var clock: MutableClock!

    override func setUpWithError() throws {
        try super.setUpWithError()
        clock = MutableClock()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("zebra-query-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("query-cache.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        directory = nil
        fileURL = nil
        clock = nil
        try super.tearDownWithError()
    }

    private func entry(_ components: [String], id: String) throws -> PersistedEntry {
        PersistedEntry(
            keyComponents: components,
            data: try JSONEncoder().encode(QueryTestPayload(id: id)),
            updatedAt: clock.now,
            gcTime: 86_400
        )
    }

    // MARK: - 23. Save → load round-trip

    func testFilePersisterRoundTripsEntriesWithTheirTimestamps() async throws {
        let persister = FileQueryPersister(fileURL: fileURL)
        // Dates are stored ISO-8601, i.e. at second granularity — the injected clock is whole-second.
        let snapshot = PersistedCache(
            session: .guest,
            savedAt: clock.now,
            entries: [try entry(["favorites", "page=1"], id: "f"), try entry(["user", "current"], id: "u")]
        )

        try await persister.save(snapshot)
        let loaded = try await persister.load()

        XCTAssertEqual(loaded?.version, PersistedCache.currentVersion)
        XCTAssertEqual(loaded?.session, .guest, "the session identity round-trips with the snapshot")
        XCTAssertEqual(loaded?.savedAt, clock.now)
        XCTAssertEqual(loaded?.entries.count, 2)
        XCTAssertEqual(loaded?.entries.map(\.keyComponents), snapshot.entries.map(\.keyComponents))
        XCTAssertEqual(loaded?.entries.map(\.updatedAt), snapshot.entries.map(\.updatedAt))
        XCTAssertEqual(loaded?.entries.map(\.data), snapshot.entries.map(\.data))

        // …and the restored payload is decodable, which is the only thing callers care about.
        let cache = QueryCache(now: clock.provider)
        cache.restore(from: try XCTUnwrap(loaded))
        XCTAssertEqual(
            try cache.value(forKey: QueryKey(["favorites", "page=1"]), as: QueryTestPayload.self)?.id,
            "f"
        )
        XCTAssertEqual(cache.entry(forKey: QueryKey(["favorites", "page=1"]))?.updatedAt, clock.now)
        XCTAssertEqual(cache.entry(forKey: QueryKey(["favorites", "page=1"]))?.status, .success)

        try await persister.removeAll()
        let afterRemoval = try await persister.load()
        XCTAssertNil(afterRemoval)
    }

    // MARK: - 24. Wrong buster discards everything

    func testVersionMismatchDiscardsTheWholeSnapshot() async throws {
        let stale = PersistedCache(
            version: "0.9",
            session: .guest,
            savedAt: clock.now,
            entries: [try entry(["favorites"], id: "f")]
        )
        XCTAssertNil(stale.validated(now: clock.now, session: .guest), "a buster mismatch discards everything")
        XCTAssertNotNil(
            PersistedCache(session: .guest, savedAt: clock.now, entries: stale.entries)
                .validated(now: clock.now, session: .guest)
        )

        let cache = QueryCache(now: clock.provider)
        let client = QueryClient(
            cache: cache,
            persister: InMemoryQueryPersister(snapshot: stale),
            session: .guest,
            now: clock.provider,
            sleep: SleepRecorder().sleep
        )
        await client.restoreFromPersistence()
        XCTAssertEqual(cache.count, 0)
    }

    // MARK: - 25. Older than maxAge discards everything

    func testSnapshotOlderThanMaxAgeDiscardsTheWholeSnapshot() async throws {
        let snapshot = PersistedCache(session: .guest, savedAt: clock.now, entries: [try entry(["favorites"], id: "f")])

        clock.advance(PersistedCache.maxAge)
        XCTAssertNotNil(snapshot.validated(now: clock.now, session: .guest), "exactly 24 h old is still usable")
        clock.advance(1)
        XCTAssertNil(snapshot.validated(now: clock.now, session: .guest), "past 24 h → discarded")

        let cache = QueryCache(now: clock.provider)
        let client = QueryClient(
            cache: cache,
            persister: InMemoryQueryPersister(snapshot: snapshot),
            session: .guest,
            now: clock.provider,
            sleep: SleepRecorder().sleep
        )
        await client.restoreFromPersistence()
        XCTAssertEqual(cache.count, 0)
    }

    // MARK: - 26. Fault tolerance

    func testCorruptFileAndUndecodableEntryLoadWithoutThrowing() async throws {
        let persister = FileQueryPersister(fileURL: fileURL)

        try Data("this is not json".utf8).write(to: fileURL)
        let corrupt = try await persister.load()
        XCTAssertNil(corrupt, "a corrupt file means 'start empty', never a throw")

        // One good entry, one that is missing its `data` — the bad one is skipped, not fatal.
        let json = """
        {
          "version": "1.0",
          "savedAt": "2026-02-01T10:00:00Z",
          "entries": [
            {"keyComponents":["favorites","page=1"],"data":"e30=","updatedAt":"2026-02-01T10:00:00Z"},
            {"keyComponents":["broken"],"updatedAt":"2026-02-01T10:00:00Z"}
          ]
        }
        """
        try Data(json.utf8).write(to: fileURL)

        let partial = try await persister.load()
        XCTAssertEqual(partial?.entries.count, 1, "the undecodable entry is skipped")
        XCTAssertEqual(partial?.entries.first?.keyComponents, ["favorites", "page=1"])

        // A missing file is also just "nothing stored".
        try FileManager.default.removeItem(at: fileURL)
        let missing = try await persister.load()
        XCTAssertNil(missing)
    }

    // MARK: - 27. Only successful entries are dehydrated

    func testOnlySuccessfulEntriesArePersisted() throws {
        let cache = QueryCache(now: clock.provider)
        let succeeded = QueryKeys.favorites.appending("page=1")
        try cache.setValue(QueryTestPayload(id: "f"), forKey: succeeded, updatedAt: clock.now)

        // A failed entry that still holds data (stale-while-error) and a loading one.
        cache.setEntry(
            QueryEntry(
                key: QueryKeys.search.appending("dune"),
                status: .failure,
                data: try JSONEncoder().encode(QueryTestPayload(id: "s")),
                error: APIError(kind: .http, status: 500, message: "boom"),
                updatedAt: clock.now
            )
        )
        cache.markFetching(true, forKey: QueryKeys.epg.appending("channel=1"))

        let snapshot = cache.snapshot(savedAt: clock.now, session: .guest)

        XCTAssertEqual(snapshot.entries.map(\.keyComponents), [succeeded.components])
        XCTAssertEqual(snapshot.version, PersistedCache.currentVersion)
        XCTAssertEqual(snapshot.session, .guest)
        XCTAssertEqual(snapshot.savedAt, clock.now)
    }

    // MARK: - 28. persist == false excludes the entry

    func testPersistFalseKeepsAnEntryOutOfTheSnapshot() async throws {
        let cache = QueryCache(now: clock.provider)
        let persister = InMemoryQueryPersister()
        let client = QueryClient(
            cache: cache,
            persister: persister,
            now: clock.provider,
            sleep: SleepRecorder().sleep
        )
        let secret = QueryKeys.user.appending("current")
        let public_ = QueryKeys.favorites.appending("page=1")

        _ = try await client.fetch(secret, options: QueryOptions(persist: false)) { QueryTestPayload(id: "u") }
        _ = try await client.fetch(public_, options: .hourly) { QueryTestPayload(id: "f") }
        await client.flushPendingPersist()

        XCTAssertEqual(cache.entry(forKey: secret)?.persist, false, "the option is carried on the entry")
        let storedSnapshot = await persister.stored
        let stored = try XCTUnwrap(storedSnapshot)
        XCTAssertEqual(stored.entries.map(\.keyComponents), [public_.components])
        // The excluded entry is still perfectly usable in memory.
        XCTAssertEqual(try cache.value(forKey: secret, as: QueryTestPayload.self)?.id, "u")
    }

    // MARK: - 29. The persist is debounced (React's throttleTime: 1000)

    func testRapidMutationsProduceASingleSave() async throws {
        let cache = QueryCache(now: clock.provider)
        let persister = InMemoryQueryPersister()
        let gate = SleepGate()
        let client = QueryClient(
            cache: cache,
            persister: persister,
            now: clock.provider,
            // The debounce window stays open until the test opens the gate — no real waiting.
            sleep: gate.sleep,
            persistDebounce: 1.0
        )

        for index in 0..<4 {
            _ = try await client.fetch(
                QueryKeys.feedCollections.appending("page=\(index)"),
                options: .always
            ) { QueryTestPayload(id: "\(index)") }
        }
        let beforeWindowCloses = await persister.saveCount
        XCTAssertEqual(beforeWindowCloses, 0, "nothing is written while the window is open")

        await gate.open()
        await client.flushPendingPersist()

        let saves = await persister.saveCount
        XCTAssertEqual(saves, 1, "four mutations inside the window coalesce into one write")
        let storedSnapshot = await persister.stored
        let stored = try XCTUnwrap(storedSnapshot)
        XCTAssertEqual(stored.entries.count, 4, "…and that one write carries every entry")
    }

    // MARK: - KI-41 · The snapshot is scoped to the session that filled it

    /// The reported bug, in miniature: a guest fills the cache, the user signs in, and the account's
    /// Home must not be served the guest's rows.
    func testAGuestSnapshotIsNotRestoredIntoAnAccountSession() async throws {
        let guestSnapshot = PersistedCache(
            session: .guest,
            savedAt: clock.now,
            entries: [try entry(["feed", "collections"], id: "guest-feed")]
        )
        let account = SessionCacheIdentity(token: String(repeating: "a", count: 165))

        XCTAssertNil(
            guestSnapshot.validated(now: clock.now, session: account),
            "a guest's snapshot is not the account's to read"
        )
        XCTAssertNotNil(
            guestSnapshot.validated(now: clock.now, session: .guest),
            "…and the guest still gets it back"
        )

        let cache = QueryCache(now: clock.provider)
        let persister = InMemoryQueryPersister(snapshot: guestSnapshot)
        let client = QueryClient(
            cache: cache,
            persister: persister,
            session: account,
            now: clock.provider,
            sleep: SleepRecorder().sleep
        )
        await client.restoreFromPersistence()

        XCTAssertEqual(cache.count, 0, "the account starts with an empty cache, not the guest's feed")
        let removals = await persister.removeAllCount
        XCTAssertEqual(removals, 1, "and the other session's file does not linger in the clear")
    }

    func testOneAccountSnapshotIsNotRestoredIntoAnother() async throws {
        let first = SessionCacheIdentity(token: String(repeating: "a", count: 165))
        let second = SessionCacheIdentity(token: String(repeating: "b", count: 165))
        let snapshot = PersistedCache(
            session: first,
            savedAt: clock.now,
            entries: [try entry(["feed", "collections"], id: "first-account")]
        )

        XCTAssertNotNil(snapshot.validated(now: clock.now, session: first))
        XCTAssertNil(snapshot.validated(now: clock.now, session: second))
        XCTAssertNil(snapshot.validated(now: clock.now, session: .noSession))
    }

    /// A snapshot written before scoping existed has no `session` at all. It matches nobody, which is
    /// the only safe migration: we cannot know whose feed it holds.
    func testALegacySnapshotWithoutASessionIsDiscarded() async throws {
        let persister = FileQueryPersister(fileURL: fileURL)
        let json = """
        {
          "version": "1.0",
          "savedAt": "2026-02-01T10:00:00Z",
          "entries": [
            {"keyComponents":["feed","collections"],"data":"e30=","updatedAt":"2026-02-01T10:00:00Z"}
          ]
        }
        """
        try Data(json.utf8).write(to: fileURL)

        let raw = try await persister.load()
        let loaded = try XCTUnwrap(raw)
        XCTAssertNil(loaded.session, "the field simply is not there")
        XCTAssertEqual(loaded.entries.count, 1, "…and the rest of the file still decodes")

        let at = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-02-01T10:00:01Z"))
        XCTAssertNil(loaded.validated(now: at, session: .noSession))
        XCTAssertNil(loaded.validated(now: at, session: .guest))
        XCTAssertNil(loaded.validated(now: at, session: SessionCacheIdentity(token: "t")))
    }

    /// The in-memory half of KI-41: `refreshToken()` runs on every appearance of Home, so a mid-session
    /// login has to drop the previous session's cache — and an unchanged token has to not.
    func testAdoptingANewSessionDropsTheCacheAndAnUnchangedOneDoesNot() async throws {
        let cache = QueryCache(now: clock.provider)
        let guestClient = QueryClient(
            cache: cache,
            persister: InMemoryQueryPersister(),
            session: .guest,
            now: clock.provider,
            sleep: SleepRecorder().sleep
        )
        _ = try await guestClient.fetch(QueryKeys.feedCollections, options: .longLived) {
            QueryTestPayload(id: "guest-feed")
        }
        XCTAssertEqual(cache.count, 1)

        XCTAssertFalse(guestClient.adoptSession(.guest), "the same session is not a session change")
        XCTAssertEqual(cache.count, 1, "…so an unchanged token must not cost the warm cache")

        let account = SessionCacheIdentity(token: String(repeating: "a", count: 165))
        XCTAssertTrue(guestClient.adoptSession(account))
        XCTAssertEqual(cache.count, 0, "signing in drops what the guest session cached")
        XCTAssertEqual(guestClient.sessionIdentity, account)
    }

    /// What the client writes carries the identity it is currently scoped to, so the next launch can
    /// check it.
    func testTheWrittenSnapshotIsStampedWithTheCurrentSession() async throws {
        let account = SessionCacheIdentity(token: String(repeating: "a", count: 165))
        let persister = InMemoryQueryPersister()
        let client = QueryClient(
            cache: QueryCache(now: clock.provider),
            persister: persister,
            session: account,
            now: clock.provider,
            sleep: SleepRecorder().sleep
        )

        _ = try await client.fetch(QueryKeys.feedCollections, options: .longLived) { QueryTestPayload(id: "f") }
        await client.flushPendingPersist()

        let storedSnapshot = await persister.stored
        let stored = try XCTUnwrap(storedSnapshot)
        XCTAssertEqual(stored.session, account)
    }

    // MARK: - KI-41 · A restored paged query is bounded

    func testRestoringAPagedQueryKeepsOnlyTheFirstPage() async throws {
        var paged = PagedQuery<QueryTestPayload>()
        for number in 1...10 {
            paged.append(
                Page(
                    items: (0..<10).map { QueryTestPayload(id: "p\(number)-i\($0)") },
                    pagination: .stub(page: number, total: 12, hasNext: true)
                )
            )
        }
        XCTAssertEqual(paged.items.count, 100, "the shape the device reported: 100 items from 10 pages")

        let snapshot = PersistedCache(
            session: .guest,
            savedAt: clock.now,
            entries: [
                PersistedEntry(
                    keyComponents: QueryKeys.feedCollections.components,
                    data: try JSONEncoder().encode(paged),
                    updatedAt: clock.now,
                    gcTime: 86_400
                )
            ]
        )

        let cache = QueryCache(now: clock.provider)
        let client = QueryClient(
            cache: cache,
            persister: InMemoryQueryPersister(snapshot: snapshot),
            session: .guest,
            now: clock.provider,
            sleep: SleepRecorder().sleep
        )
        await client.restoreFromPersistence()

        let restored = try XCTUnwrap(
            try cache.value(forKey: QueryKeys.feedCollections, as: PagedQuery<QueryTestPayload>.self)
        )
        XCTAssertEqual(restored.pages.count, PageDefaults.maxRestoredPages)
        XCTAssertEqual(restored.items.count, 10, "one page's worth of focus targets, not ten")
        XCTAssertEqual(restored.pages.first?.number, 1, "the *first* pages survive — items render in order")
        XCTAssertEqual(restored.items.first?.id, "p1-i0")
        XCTAssertEqual(
            restored.pages.last.flatMap(NextPageRule.hasNext),
            2,
            "…and paging resumes from page 2, exactly as after a cold load"
        )
    }

    func testBoundingLeavesShortAndNonPagedPayloadsByteForByte() throws {
        let single = try JSONEncoder().encode(
            PagedQuery(pages: [Page(items: [QueryTestPayload(id: "only")], pagination: .stub(page: 1, total: 1, hasNext: false))])
        )
        XCTAssertEqual(
            PersistedCache.boundingPages(in: single, to: PageDefaults.maxRestoredPages),
            single,
            "a one-page query is already within the bound and must not be re-serialised"
        )

        let plain = try JSONEncoder().encode(QueryTestPayload(id: "u"))
        XCTAssertEqual(PersistedCache.boundingPages(in: plain, to: 1), plain, "a non-paged payload is untouched")

        let notJSON = Data("this is not json".utf8)
        XCTAssertEqual(PersistedCache.boundingPages(in: notJSON, to: 1), notJSON)
    }
}
