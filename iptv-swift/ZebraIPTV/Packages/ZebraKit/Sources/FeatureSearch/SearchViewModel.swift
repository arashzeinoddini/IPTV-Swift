import Foundation
import Observation
import OSLog
import ZebraCore

/// The search screen, in Swift.
///
/// Replaces `SearchViewModelWrapper`, which polled a Kotlin `StateFlow` every 500 ms and — the research's
/// finding — **deliberately did not forward what the user typed**: `updateQuery` stopped at the Swift
/// side, so search-as-you-type was off and the screen only searched on submit.
///
/// Two rules come straight from React and both were different here:
///
/// - **The debounce is 500 ms** (`Search.screen.tsx:103`), which is what makes typing cheap. The Kotlin
///   path had a 500 ms *poll* and no debounce at all.
/// - **One character is enough** (`:114`). This app required three, so a user looking for `24` or `ER`
///   could not find it.
@MainActor
@Observable
public final class SearchViewModel {
    /// `useDebounce(searchQuery, 500)`.
    public static let debounce: Duration = .milliseconds(500)
    /// React searches on anything non-empty (`:114`); this app used to want three characters.
    public static let minimumQueryLength = 1

    private static let logger = Logger(subsystem: "com.zebraiptv.tvOS", category: "search")

    // MARK: State

    /// What the user has typed. Set it; the search follows on its own.
    public private(set) var query = ""
    public private(set) var results: SearchResults = .empty
    public private(set) var isSearching = false
    public private(set) var error: String?

    /// The user's recent searches, which the endpoint returns when asked with no query.
    public var recents: [String] { results.recents ?? [] }

    /// Whether anything at all came back. Distinguishes "no results" from "nothing asked yet".
    public var hasSearched = false

    /// Pages fetched **after** the first response, per band. The first response is page 1 of every band.
    @ObservationIgnored private var extraPages: [SearchCollectionKind: [SearchCollectionPage]] = [:]
    @ObservationIgnored private var exhausted: Set<SearchCollectionKind> = []
    @ObservationIgnored private var inFlight: Set<SearchCollectionKind> = []
    /// The last page number asked for, per band.
    ///
    /// React keeps this in a ref for a reason it writes down: a page that dedupes to zero new items, or a
    /// request that fails, must not permanently block the band (`SearchFeedRow.tsx:156-158`). Without it a
    /// single bad page ends pagination for that row until the next search.
    @ObservationIgnored private var lastRequestedPage: [SearchCollectionKind: Int] = [:]

    @ObservationIgnored private let service: any SearchServiceProtocol
    @ObservationIgnored private var searchTask: Task<Void, Never>?

    public init(service: any SearchServiceProtocol) {
        self.service = service
    }

    deinit { searchTask?.cancel() }

    // MARK: - Typing

    /// The text field changed.
    ///
    /// Every keystroke restarts the timer, so a user typing at speed makes **one** request. Cancelling the
    /// previous task is what does that — not a throttle, which would fire mid-word.
    public func updateQuery(_ text: String) {
        query = text
        searchTask?.cancel()

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= Self.minimumQueryLength else {
            // Back to the recents, which is what an empty query returns.
            searchTask = Task { [weak self] in await self?.run(query: nil) }
            return
        }

        searchTask = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            await self?.run(query: trimmed)
        }
    }

    /// The screen appeared. Asks with no query, which is how the recents arrive.
    public func loadRecents() async {
        guard !hasSearched else { return }
        await run(query: nil)
    }

    // MARK: - Paging one band

    /// Whether the band might hold more than is on screen.
    ///
    /// The totals arrive with the first response and are the cheapest possible answer — no request, no
    /// server round trip. `nil` is "the server did not say", which React treats as *maybe*, not *no*.
    public func hasMore(_ kind: SearchCollectionKind) -> Bool {
        let loaded = count(of: kind)
        guard loaded > 0 else { return false }
        guard let total = total(of: kind) else { return true }
        return total > loaded
    }

    private func total(of kind: SearchCollectionKind) -> Int? {
        switch kind {
        case .movie: return results.movieTotal
        case .series: return results.seriesTotal
        case .person: return results.personsTotal
        case .live: return results.liveTotal
        }
    }

    private func count(of kind: SearchCollectionKind) -> Int {
        switch kind {
        case .movie, .series: return titles(for: kind).count
        case .person: return persons().count
        case .live: return liveChannels().count
        }
    }

    /// Everything in a band: the first response's items, then whatever paging has added.
    public func titles(for kind: SearchCollectionKind) -> [SearchTitle] {
        let first = kind == .movie ? (results.movie ?? []) : (results.series ?? [])
        return first + (extraPages[kind]?.flatMap(\.titles) ?? [])
    }

    public func persons() -> [SearchPerson] {
        (results.persons ?? []) + (extraPages[.person]?.flatMap(\.persons) ?? [])
    }

    public func liveChannels() -> [SearchLiveResult] {
        (results.live ?? []) + (extraPages[.live]?.flatMap(\.live) ?? [])
    }

    /// Focus reached near the end of a band — fetch its next page.
    ///
    /// React fires this three items from the end (`FETCH_THRESHOLD = 3`, `SearchFeedRow.tsx:169`); the
    /// caller decides that, because it is the one that knows where focus is.
    public func loadMore(_ kind: SearchCollectionKind) async {
        guard let searchId = results.searchId, !searchId.isEmpty else { return }
        guard !exhausted.contains(kind), !inFlight.contains(kind) else { return }
        // **The band's own total ends it before any request is made.** React's `hasMoreData` guard
        // (`SearchFeedRow.tsx:124`): `total === undefined || total > items.length`. Without it a band the
        // first response already returned in full still costs one round trip to discover that, on every
        // row, on every search. An absent total means "unknown", not "none".
        guard hasMore(kind) else {
            exhausted.insert(kind)
            return
        }

        // **Page 1 was the first search.** React skips the pages already loaded by computing
        // `floor(items.length / perPage) + 1` (`:127`); with a fixed page size that is just "one past
        // what we hold".
        let alreadyLoaded = 1 + (extraPages[kind]?.count ?? 0)
        let next = alreadyLoaded + 1
        guard lastRequestedPage[kind] != next else { return }
        lastRequestedPage[kind] = next

        inFlight.insert(kind)
        defer { inFlight.remove(kind) }

        do {
            let page = try await service.collection(
                kind: kind, searchId: searchId, page: next, perPage: SearchService.defaultLimit
            )
            extraPages[kind, default: []].append(page)
            if !page.hasNext { exhausted.insert(kind) }
        } catch {
            // Cleared so the next focus event may retry — React's stated reason for the ref.
            lastRequestedPage[kind] = nil
            Self.logger.error("search page \(next) for \(kind.rawValue, privacy: .public) failed")
        }
    }

    private func run(query: String?) async {
        isSearching = true
        error = nil
        do {
            results = try await service.search(query: query, limit: SearchService.defaultLimit)
            hasSearched = query != nil
            // A new `searchId` is a new session: every band starts again.
            extraPages.removeAll()
            exhausted.removeAll()
            lastRequestedPage.removeAll()
        } catch {
            // **Rendered.** The wrapper mapped an error to a string that no view read, so a failed search
            // looked exactly like no results — the shape of KI-46 on Details, and B-11 on Live TV.
            self.error = Self.message(for: error)
            Self.logger.error("search failed: \(self.error ?? "", privacy: .public)")
        }
        isSearching = false
    }

    private static func message(for error: Error) -> String {
        if let apiError = error as? APIError { return apiError.message }
        return APIError.fallbackMessage
    }
}
