import XCTest
@testable import ZebraCore

/// `QueryCache` (T1.7a §5.4–§5.9): typed round-trip, the invalidate-vs-remove distinction, the
/// read-modify-write primitive T1.7b needs, prefix enumeration, and garbage collection.
@MainActor
final class QueryCacheTests: XCTestCase {
    private var clock: MutableClock!
    private var cache: QueryCache!

    override func setUp() {
        super.setUp()
        clock = MutableClock()
        cache = QueryCache(now: clock.provider)
    }

    override func tearDown() {
        cache = nil
        clock = nil
        super.tearDown()
    }

    // MARK: - 4. Typed round-trip

    func testSetValueRoundTripsAndAWrongTypeThrows() throws {
        let payload = QueryTestPayload(id: "7", title: "Dune")
        try cache.setValue(payload, forKey: QueryKeys.contentDetails.appending("7"), updatedAt: clock.now)

        let read = try cache.value(forKey: QueryKeys.contentDetails.appending("7"), as: QueryTestPayload.self)
        XCTAssertEqual(read, payload)
        XCTAssertEqual(cache.entry(forKey: QueryKeys.contentDetails.appending("7"))?.status, .success)
        XCTAssertEqual(cache.entry(forKey: QueryKeys.contentDetails.appending("7"))?.updatedAt, clock.now)

        // A wrong type on read is an error, never a crash.
        XCTAssertThrowsError(
            try cache.value(forKey: QueryKeys.contentDetails.appending("7"), as: [Int].self)
        ) { error in
            XCTAssertEqual((error as? APIError)?.kind, .decoding)
        }

        // An absent key is simply nil.
        XCTAssertNil(try cache.value(forKey: QueryKeys.contentDetails.appending("nope"), as: QueryTestPayload.self))
    }

    // MARK: - 5. invalidate keeps the data

    func testInvalidateMarksStaleWithoutRemovingData() throws {
        let favorites = QueryKeys.favorites.appending("page=1")
        let live = QueryKeys.liveCategories.appending("page=1")
        try cache.setValue(QueryTestPayload(id: "f"), forKey: favorites, updatedAt: clock.now)
        try cache.setValue(QueryTestPayload(id: "l"), forKey: live, updatedAt: clock.now)

        cache.invalidate(prefix: QueryKeys.favorites)

        let invalidated = try XCTUnwrap(cache.entry(forKey: favorites))
        XCTAssertNil(invalidated.updatedAt, "an invalidated entry is stale")
        XCTAssertNotNil(invalidated.data, "…but keeps its data — the feed keeps rendering stale rows")
        XCTAssertEqual(try cache.value(forKey: favorites, as: QueryTestPayload.self)?.id, "f")
        XCTAssertFalse(invalidated.isFresh(staleTime: 300, now: clock.now))

        let untouched = try XCTUnwrap(cache.entry(forKey: live))
        XCTAssertEqual(untouched.updatedAt, clock.now, "a non-matching entry is untouched")
    }

    // MARK: - 6. remove deletes, clear empties

    func testRemoveDeletesMatchingEntriesAndClearEmptiesEverything() throws {
        let favorites = QueryKeys.favorites.appending("page=1")
        let live = QueryKeys.liveCategories.appending("page=1")
        try cache.setValue(QueryTestPayload(id: "f"), forKey: favorites, updatedAt: clock.now)
        try cache.setValue(QueryTestPayload(id: "l"), forKey: live, updatedAt: clock.now)

        cache.remove(prefix: QueryKeys.favorites)

        XCTAssertNil(cache.entry(forKey: favorites))
        XCTAssertNotNil(cache.entry(forKey: live))
        XCTAssertEqual(cache.count, 1)

        cache.clear()
        XCTAssertEqual(cache.count, 0)
        XCTAssertNil(cache.entry(forKey: live))
    }

    // MARK: - 7. mutate (the T1.7b primitive)

    func testMutateAppliesTheTransformAndBumpsNothingElse() throws {
        let key = QueryKeys.favorites.appending("page=1")
        try cache.setValue(
            QueryTestPayload(id: "7", title: "Dune"),
            forKey: key,
            updatedAt: clock.now,
            gcTime: 600,
            persist: false
        )
        let before = try XCTUnwrap(cache.entry(forKey: key))

        clock.advance(30)
        try cache.mutate(forKey: key, as: QueryTestPayload.self) { $0.title = "Dune: Part Two" }

        let after = try XCTUnwrap(cache.entry(forKey: key))
        XCTAssertEqual(try cache.value(forKey: key, as: QueryTestPayload.self)?.title, "Dune: Part Two")
        XCTAssertEqual(after.updatedAt, before.updatedAt, "a patch must not look like a fresh fetch")
        XCTAssertEqual(after.status, before.status)
        XCTAssertEqual(after.gcTime, before.gcTime)
        XCTAssertEqual(after.persist, before.persist)
        XCTAssertEqual(after.isFetching, before.isFetching)

        // A missing entry is a no-op, and a type mismatch throws instead of corrupting the entry.
        XCTAssertNoThrow(try cache.mutate(forKey: QueryKey(["absent"]), as: QueryTestPayload.self) { $0.id = "x" })
        XCTAssertThrowsError(try cache.mutate(forKey: key, as: [Int].self) { $0.append(1) })
        XCTAssertEqual(try cache.value(forKey: key, as: QueryTestPayload.self)?.title, "Dune: Part Two")
    }

    // MARK: - 8. Prefix enumeration

    func testEntriesAndKeysMatchingReturnExactlyThePrefixSet() throws {
        let first = QueryKeys.feedCollectionItems.appending("42", "page=1")
        let second = QueryKeys.feedCollectionItems.appending("42", "page=2")
        let other = QueryKeys.feedCollectionItems.appending("99", "page=1")
        let unrelated = QueryKeys.feedCollections.appending("page=1")
        for key in [first, second, other, unrelated] {
            try cache.setValue(QueryTestPayload(id: key.description), forKey: key, updatedAt: clock.now)
        }

        let matched = Set(cache.keys(matching: QueryKeys.feedCollectionItems.appending("42")))
        XCTAssertEqual(matched, [first, second])
        XCTAssertEqual(Set(cache.entries(matching: QueryKeys.feedCollectionItems.appending("42")).map(\.key)), matched)
        XCTAssertEqual(cache.keys(matching: QueryKeys.feedCollectionItems).count, 3)
        XCTAssertEqual(cache.keys(matching: QueryKey([])).count, 4, "the empty prefix sweeps the cache")
        XCTAssertTrue(cache.keys(matching: QueryKeys.search).isEmpty)
    }

    // MARK: - 9. Garbage collection

    func testCollectGarbageDropsEntriesOlderThanTheirGCTime() throws {
        let shortLived = QueryKeys.epg.appending("channel=1")
        let longLived = QueryKeys.feedCollections.appending("page=1")
        let invalidated = QueryKeys.favorites.appending("page=1")
        try cache.setValue(QueryTestPayload(id: "epg"), forKey: shortLived, updatedAt: clock.now, gcTime: 600)
        try cache.setValue(QueryTestPayload(id: "feed"), forKey: longLived, updatedAt: clock.now, gcTime: 86_400)
        try cache.setValue(QueryTestPayload(id: "fav"), forKey: invalidated, updatedAt: clock.now, gcTime: 600)
        cache.invalidate(prefix: QueryKeys.favorites)

        clock.advance(601)
        cache.collectGarbage(now: clock.now)

        XCTAssertNil(cache.entry(forKey: shortLived), "past its own gcTime")
        XCTAssertNotNil(cache.entry(forKey: longLived), "still well within 24 h")
        XCTAssertNotNil(cache.entry(forKey: invalidated), "an invalidated entry has no age and is never collected")

        // …and the same rule applies on access, without an explicit sweep.
        try cache.setValue(QueryTestPayload(id: "epg2"), forKey: shortLived, updatedAt: clock.now, gcTime: 600)
        clock.advance(601)
        XCTAssertNil(cache.entry(forKey: shortLived), "expired entries are dropped on access too")
    }
}
