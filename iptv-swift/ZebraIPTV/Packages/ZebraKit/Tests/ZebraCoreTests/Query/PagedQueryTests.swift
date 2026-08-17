import XCTest
@testable import ZebraCore

/// Paged queries (T1.7a §5.20–§5.22): the two contradictory next-page rules (KI-18) and page
/// accumulation through `QueryClient.fetchNextPage`.
@MainActor
final class PagedQueryTests: XCTestCase {
    private var clock: MutableClock!
    private var cache: QueryCache!
    private var client: QueryClient!

    private let key = QueryKeys.feedCollectionItems.appending("42")

    override func setUp() {
        super.setUp()
        clock = MutableClock()
        cache = QueryCache(now: clock.provider)
        client = QueryClient(
            cache: cache,
            persister: InMemoryQueryPersister(),
            now: clock.provider,
            sleep: SleepRecorder().sleep
        )
    }

    override func tearDown() {
        client = nil
        cache = nil
        clock = nil
        super.tearDown()
    }


    // MARK: - 20. total-as-page-count (feed-collections, live-categories, live-channels)

    func testTotalPagesRule() {
        XCTAssertEqual(NextPageRule.totalPages(makeTestPage(1, total: 3)), 2)
        XCTAssertNil(NextPageRule.totalPages(makeTestPage(3, total: 3)), "page >= total → no more")
        XCTAssertNil(NextPageRule.totalPages(makeTestPage(1, total: 1)), "total <= 1 → no more")
        XCTAssertNil(
            NextPageRule.totalPages(Page<QueryTestPayload>(items: [], pagination: nil)),
            "missing pagination → no more"
        )
        // `hasNext` is irrelevant to this rule — that asymmetry is KI-18.
        XCTAssertNil(NextPageRule.totalPages(makeTestPage(3, total: 3, hasNext: true)))
    }

    // MARK: - 21. hasNext-authoritative (feed-items, search-collection, person-collection)

    func testHasNextRule() {
        XCTAssertEqual(NextPageRule.hasNext(makeTestPage(2, total: 99, hasNext: true)), 3)
        XCTAssertNil(NextPageRule.hasNext(makeTestPage(2, total: 99, hasNext: false)))
        XCTAssertNil(
            NextPageRule.hasNext(Page<QueryTestPayload>(items: [], pagination: nil)),
            "missing pagination → no more"
        )
        // …and `total` is irrelevant here: page 2 of 1 still pages on when the backend says so.
        XCTAssertEqual(NextPageRule.hasNext(makeTestPage(2, total: 1, hasNext: true)), 3)
    }

    // MARK: - 22. fetchNextPage accumulates, flattens, and never duplicates a page number

    func testFetchNextPageAppendsInOrderFlattensAndDeduplicates() async throws {
        let requested = QueryCallCounter()
        let requestedPages = IntRecorder()
        let fetcher: @Sendable (Int) async throws -> Page<QueryTestPayload> = { number in
            requested.increment()
            requestedPages.record(number)
            return makeTestPage(number)
        }

        // First call asks for the initial page param (1).
        var paged = try await client.fetchNextPage(key, nextPageParam: NextPageRule.totalPages, fetcher: fetcher)
        XCTAssertEqual(paged.pages.count, 1)
        XCTAssertEqual(requestedPages.recorded, [PageDefaults.initialPageParam])

        paged = try await client.fetchNextPage(key, nextPageParam: NextPageRule.totalPages, fetcher: fetcher)
        paged = try await client.fetchNextPage(key, nextPageParam: NextPageRule.totalPages, fetcher: fetcher)

        XCTAssertEqual(requestedPages.recorded, [1, 2, 3])
        XCTAssertEqual(paged.pages.compactMap(\.number), [1, 2, 3], "pages are appended in order")
        XCTAssertEqual(paged.items.map(\.id), ["p1", "p2", "p3"], "items flattens the pages")

        // total == 3 and we are on page 3 → the rule stops, no further request.
        let exhausted = try await client.fetchNextPage(key, nextPageParam: NextPageRule.totalPages, fetcher: fetcher)
        XCTAssertEqual(requested.count, 3, "no fetch when the rule says there is no next page")
        XCTAssertEqual(exhausted.pages.count, 3)

        // A rule that hands back an already-loaded page number replaces it instead of duplicating.
        let replayed = try await client.fetchNextPage(
            key,
            nextPageParam: { _ in 2 },
            fetcher: fetcher
        )
        XCTAssertEqual(requested.count, 4)
        XCTAssertEqual(replayed.pages.compactMap(\.number), [1, 2, 3], "page 2 was replaced, not appended")
        XCTAssertEqual(replayed.items.count, 3)

        // The accumulated value is what sits in the cache.
        let cached = try cache.value(forKey: key, as: PagedQuery<QueryTestPayload>.self)
        XCTAssertEqual(cached?.pages.compactMap(\.number), [1, 2, 3])
        XCTAssertEqual(cache.entry(forKey: key)?.updatedAt, clock.now)
    }
}

/// A one-item page carrying the pagination block the rule under test needs. Free function so the
/// `@Sendable` fetcher closures never capture the (non-`Sendable`) test case.
private func makeTestPage(_ number: Int, total: Int = 3, hasNext: Bool = true) -> Page<QueryTestPayload> {
    Page(
        items: [QueryTestPayload(id: "p\(number)", title: "Page \(number)")],
        pagination: .stub(page: number, total: total, hasNext: hasNext)
    )
}
