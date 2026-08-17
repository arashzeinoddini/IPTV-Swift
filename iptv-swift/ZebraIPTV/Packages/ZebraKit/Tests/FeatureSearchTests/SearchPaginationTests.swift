import XCTest
@testable import FeatureSearch
import ZebraCore

/// Search's per-row pagination, which is keyed on `searchId`.
///
/// Pinned because I got this wrong once: the first port removed `loadMoreIfNeeded` on the reading that
/// `/v2/search` has no cursor. It does not — but `/v2/search/collection/{type}/{searchId}` does, and the
/// id that joins them comes back on the *first* response. The owner caught it.
final class SearchPaginationTests: XCTestCase {

    @MainActor
    func testTheFirstResponseIsPageOneOfEveryBand() async {
        let service = SpySearchService()
        let model = SearchViewModel(service: service)

        model.updateQuery("batman")
        await settle()

        XCTAssertEqual(model.titles(for: .movie).count, 2)
        XCTAssertTrue(service.pagedCalls.isEmpty, "nothing is paged until focus asks")
    }

    @MainActor
    func testAskingForMoreFetchesPageTwoOfThatBandOnly() async {
        let service = SpySearchService()
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        await settle()

        await model.loadMore(.movie)

        XCTAssertEqual(service.pagedCalls.map(\.kind), [.movie])
        XCTAssertEqual(service.pagedCalls.map(\.page), [2], "page 1 was the search itself")
        XCTAssertEqual(model.titles(for: .movie).count, 4, "appended, not replaced")
        XCTAssertEqual(model.titles(for: .series).count, 1, "the other bands are untouched")
    }

    @MainActor
    func testPagingStopsWhenTheServerSaysThereIsNoNext() async {
        let service = SpySearchService()
        service.hasNext = false
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        await settle()

        await model.loadMore(.movie)
        await model.loadMore(.movie)

        XCTAssertEqual(service.pagedCalls.count, 1, "the band is exhausted after one page")
    }

    /// React keeps the last requested page in a ref precisely for this: focus events fire faster than a
    /// request completes, and two requests for the same page is a duplicated row.
    @MainActor
    func testTwoRapidRequestsForTheSamePageMakeOneCall() async {
        let service = SpySearchService()
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        await settle()

        async let first: Void = model.loadMore(.movie)
        async let second: Void = model.loadMore(.movie)
        _ = await (first, second)

        XCTAssertEqual(service.pagedCalls.count, 1)
    }

    /// The other half of that ref, and the reason it is cleared on failure: one bad page must not end
    /// pagination for the band until the next search.
    @MainActor
    func testAFailedPageCanBeRetried() async {
        let service = SpySearchService()
        service.failNextPage = true
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        await settle()

        await model.loadMore(.movie)
        XCTAssertEqual(service.pagedCalls.count, 1)

        service.failNextPage = false
        await model.loadMore(.movie)
        XCTAssertEqual(service.pagedCalls.count, 2, "the same page is asked for again, not skipped")
        XCTAssertEqual(model.titles(for: .movie).count, 4)
    }

    @MainActor
    func testANewSearchStartsEveryBandOver() async {
        let service = SpySearchService()
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        await settle()
        await model.loadMore(.movie)
        XCTAssertEqual(model.titles(for: .movie).count, 4)

        model.updateQuery("superman")
        await settle()

        XCTAssertEqual(model.titles(for: .movie).count, 2, "the previous session's pages are gone")
        await model.loadMore(.movie)
        XCTAssertEqual(service.pagedCalls.last?.page, 2, "and paging restarts at 2")
    }

    @MainActor
    func testNothingIsPagedWithoutASearchId() async {
        let service = SpySearchService()
        service.searchId = nil
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        await settle()

        await model.loadMore(.movie)

        XCTAssertTrue(service.pagedCalls.isEmpty, "the id is what the collection endpoint is keyed on")
    }

    // MARK: - Typing

    /// React debounces 500 ms; this app used to search only on submit.
    @MainActor
    func testTypingQuicklyMakesOneRequest() async {
        let service = SpySearchService()
        let model = SearchViewModel(service: service)

        model.updateQuery("b")
        model.updateQuery("ba")
        model.updateQuery("bat")
        await settle()

        XCTAssertEqual(service.searchCalls, ["bat"], "each keystroke restarts the timer")
    }

    /// One character is enough (`Search.screen.tsx:114`) — three were required here, so `24` and `ER`
    /// could not be found.
    @MainActor
    func testOneCharacterSearches() async {
        let service = SpySearchService()
        let model = SearchViewModel(service: service)

        model.updateQuery("2")
        await settle()

        XCTAssertEqual(service.searchCalls, ["2"])
    }

    @MainActor
    func testClearingTheFieldAsksForTheRecents() async {
        let service = SpySearchService()
        let model = SearchViewModel(service: service)

        model.updateQuery("batman")
        await settle()
        model.updateQuery("")
        await settle()

        // `last` is an `Optional<Optional<String>>`: the outer says a call happened, the inner says it
        // carried no query — which is exactly the assertion.
        XCTAssertEqual(service.searchCalls.count, 2)
        XCTAssertNil(service.searchCalls.last ?? "not-nil", "an absent query is what returns the recents")
    }

    private func settle() async {
        try? await Task.sleep(for: .milliseconds(700))
    }
}

// MARK: - Double

private enum SpyError: Error { case refused }

private final class SpySearchService: SearchServiceProtocol, @unchecked Sendable {
    var searchId: String? = "sid-1"
    var hasNext = true
    var failNextPage = false

    private(set) var searchCalls: [String?] = []
    private(set) var pagedCalls: [(kind: SearchCollectionKind, page: Int)] = []

    func search(query: String?, limit: Int) async throws -> SearchResults {
        searchCalls.append(query)
        var json: [String: Any] = [
            "movie": [Self.titleJSON(1), Self.titleJSON(2)],
            "series": [Self.titleJSON(3)],
            "movieTotal": 40,
            "recents": ["batman"]
        ]
        if let searchId { json["searchId"] = searchId }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(SearchResults.self, from: data)
    }

    func collection(
        kind: SearchCollectionKind, searchId: String, page: Int, perPage: Int
    ) async throws -> SearchCollectionPage {
        pagedCalls.append((kind, page))
        if failNextPage { throw SpyError.refused }
        return SearchCollectionPage(
            titles: [Self.title(10 * page), Self.title(10 * page + 1)],
            persons: [], live: [], hasNext: hasNext, page: page
        )
    }

    static func titleJSON(_ id: Int) -> [String: Any] {
        ["tmdbId": id, "name": "Title \(id)", "type": "movie"]
    }

    static func title(_ id: Int) -> SearchTitle {
        let data = try! JSONSerialization.data(withJSONObject: titleJSON(id))
        return try! JSONDecoder().decode(SearchTitle.self, from: data)
    }
}

// MARK: - The totals

/// The band's own total, which the first response carries and which ends pagination **before** any
/// request is made (`SearchFeedRow.tsx:124`).
///
/// Its own suite because it is the second thing this port missed by reading one endpoint and stopping:
/// the four `*Total` fields were decoded and never read, which is the same signal as `searchId` was.
final class SearchTotalsTests: XCTestCase {

    @MainActor
    func testABandTheFirstResponseReturnedInFullIsNeverPaged() async {
        let service = SpyTotalsService(movieTotal: 2)
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        try? await Task.sleep(for: .milliseconds(700))

        XCTAssertFalse(model.hasMore(.movie), "two of two are on screen")
        await model.loadMore(.movie)

        XCTAssertTrue(service.pagedCalls.isEmpty, "and it costs no round trip to know that")
    }

    @MainActor
    func testABandWithMoreBehindItPages() async {
        let service = SpyTotalsService(movieTotal: 40)
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        try? await Task.sleep(for: .milliseconds(700))

        XCTAssertTrue(model.hasMore(.movie))
        await model.loadMore(.movie)
        XCTAssertEqual(service.pagedCalls.count, 1)
    }

    /// An absent total is "the server did not say", which React reads as *maybe* — not as *none*.
    @MainActor
    func testAnAbsentTotalMeansUnknownRatherThanNone() async {
        let service = SpyTotalsService(movieTotal: nil)
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        try? await Task.sleep(for: .milliseconds(700))

        XCTAssertTrue(model.hasMore(.movie))
        await model.loadMore(.movie)
        XCTAssertEqual(service.pagedCalls.count, 1)
    }

    @MainActor
    func testAnEmptyBandIsNotPaged() async {
        let service = SpyTotalsService(movieTotal: 40, itemCount: 0)
        let model = SearchViewModel(service: service)
        model.updateQuery("batman")
        try? await Task.sleep(for: .milliseconds(700))

        XCTAssertFalse(model.hasMore(.movie), "React requires items.length > 0")
        await model.loadMore(.movie)
        XCTAssertTrue(service.pagedCalls.isEmpty)
    }
}

private final class SpyTotalsService: SearchServiceProtocol, @unchecked Sendable {
    let movieTotal: Int?
    let itemCount: Int
    private(set) var pagedCalls: [Int] = []

    init(movieTotal: Int?, itemCount: Int = 2) {
        self.movieTotal = movieTotal
        self.itemCount = itemCount
    }

    func search(query: String?, limit: Int) async throws -> SearchResults {
        var json: [String: Any] = [
            "searchId": "sid",
            "movie": (0..<itemCount).map { ["tmdbId": $0, "name": "T\($0)", "type": "movie"] }
        ]
        if let movieTotal { json["movieTotal"] = movieTotal }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(SearchResults.self, from: data)
    }

    func collection(
        kind: SearchCollectionKind, searchId: String, page: Int, perPage: Int
    ) async throws -> SearchCollectionPage {
        pagedCalls.append(page)
        return SearchCollectionPage(titles: [], persons: [], live: [], hasNext: false, page: page)
    }
}
