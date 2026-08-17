import Foundation
import ZebraCore
@testable import FeatureHome

// Deterministic doubles for the S2 view-model tests. Nothing here ever waits on real time or touches
// the network — the `FeedService` itself is already covered against `URLProtocolStub` in
// `ZebraCoreTests`, so these tests stub the *service*, one level up.

/// A scriptable `FeedServiceProtocol` that records every call.
///
/// Main-actor isolated because every assertion about it runs from a main-actor test, and because that
/// removes the need for a lock — the `HomeViewModel` under test calls it from the main actor too.
@MainActor
final class FeedServiceStub: FeedServiceProtocol, @unchecked Sendable {
    struct CollectionsCall: Equatable {
        let page: Int
        let type: String?
        let genreId: String?
    }

    struct ItemsCall: Equatable {
        let key: String
        let page: Int
        let perPage: Int
        let type: String?
        /// `nil` on an unfiltered screen. Recorded because it is the *only* difference between a genre
        /// screen's request and its parent's — see `HomeGenreFilterTests`.
        var genreId: String?
    }

    // MARK: Script

    /// Answers for `collections`, keyed by requested page. A missing page throws `.exhausted`.
    var collectionPages: [Int: Page<FeedCollection>] = [:]
    /// Answers for `items`, keyed by `"<key>#<page>"`.
    var itemPages: [String: Page<FeedItem>] = [:]
    /// Answers for `minify`, keyed by tmdbId.
    var minifyResults: [Int: MinifyContentDetails] = [:]
    /// Collection keys whose items call always fails.
    var failingItemKeys: Set<String> = []
    var collectionsError: Error?
    /// Holds every `items` call open, so a test can look at the rows *while* a request is in flight.
    /// `SessionListsRefreshTests` needs exactly that: the whole point of the background refresh is what
    /// the screen shows during it.
    var itemsGate: AsyncGate?

    // MARK: Recording

    private(set) var collectionsCalls: [CollectionsCall] = []
    private(set) var itemsCalls: [ItemsCall] = []
    private(set) var minifyCalls: [Int] = []

    enum StubError: Error, Equatable { case exhausted, scripted }

    // MARK: FeedServiceProtocol

    func collections(page: Int, type: String?, genreId: String?) async throws -> Page<FeedCollection> {
        collectionsCalls.append(CollectionsCall(page: page, type: type, genreId: genreId))
        if let collectionsError { throw collectionsError }
        guard let answer = collectionPages[page] else { throw StubError.exhausted }
        return answer
    }

    func items(
        collectionKey: String,
        page: Int,
        perPage: Int,
        type: String?,
        genreId: String?
    ) async throws -> Page<FeedItem> {
        itemsCalls.append(
            ItemsCall(key: collectionKey, page: page, perPage: perPage, type: type, genreId: genreId)
        )
        await itemsGate?.enter()
        if failingItemKeys.contains(collectionKey) { throw StubError.scripted }
        guard let answer = itemPages["\(collectionKey)#\(page)"] else { throw StubError.exhausted }
        return answer
    }

    func minify(tmdbId: Int, kind: FeedItemKind) async throws -> MinifyContentDetails {
        minifyCalls.append(tmdbId)
        guard let answer = minifyResults[tmdbId] else { throw StubError.exhausted }
        return answer
    }
}

// MARK: - Library mutation doubles (S3)

/// Holds a stubbed request open so a test can observe the window while it is in flight.
///
/// Without this the pending state is unobservable: `perform` sets it and clears it inside one `await`,
/// so a test could only assert the endpoints and would prove nothing about the middle. `waitUntilEntered`
/// resolves once the service has been called; `open` lets it return.
@MainActor
final class AsyncGate {
    private var enteredContinuations: [CheckedContinuation<Void, Never>] = []
    private var openContinuations: [CheckedContinuation<Void, Never>] = []
    private var hasEntered = false
    private var isOpen = false

    /// Called by the stub, from inside the request.
    func enter() async {
        hasEntered = true
        for continuation in enteredContinuations { continuation.resume() }
        enteredContinuations = []

        guard !isOpen else { return }
        await withCheckedContinuation { continuation in
            openContinuations.append(continuation)
        }
    }

    /// Called by the test: resumes once the stub is inside the request.
    func waitUntilEntered() async {
        guard !hasEntered else { return }
        await withCheckedContinuation { continuation in
            enteredContinuations.append(continuation)
        }
    }

    /// Called by the test: lets the request finish.
    func open() async {
        isOpen = true
        for continuation in openContinuations { continuation.resume() }
        openContinuations = []
    }
}

/// A `FavoritesServiceProtocol` that answers a canned `isFavorite` — or throws — and records what it
/// was asked to toggle. An optional `gate` holds the call open so the pending state can be observed.
@MainActor
final class FavoritesServiceStub: FavoritesServiceProtocol, @unchecked Sendable {
    private let nextResult: Bool
    private let error: Error?
    private let gate: AsyncGate?

    private(set) var calls: [FavoriteToggleTarget] = []

    init(nextResult: Bool = true, error: Error? = nil, gate: AsyncGate? = nil) {
        self.nextResult = nextResult
        self.error = error
        self.gate = gate
    }

    func toggle(_ target: FavoriteToggleTarget) async throws -> Bool {
        calls.append(target)
        await gate?.enter()
        if let error { throw error }
        return nextResult
    }
}

@MainActor
final class WatchProgressServiceStub: WatchProgressServiceProtocol, @unchecked Sendable {
    private let error: Error?

    private(set) var deleted: [String] = []
    private(set) var reported: [WatchingPayload] = []

    init(error: Error? = nil) {
        self.error = error
    }

    func deleteProgress(watchID: String) async throws {
        deleted.append(watchID)
        if let error { throw error }
    }

    /// The card menu never posts progress — that is the player's path (`WatchProgressReporter`) — so this
    /// records the call and hands back nothing, which is what the real service returns when the server
    /// accepts a write without giving an id.
    func report(_ payload: WatchingPayload) async -> Int? {
        reported.append(payload)
        return nil
    }
}

// MARK: - Fixtures

enum HomeFixture {
    static func collection(
        _ key: String,
        name: String? = nil,
        id: String? = nil
    ) -> FeedCollection {
        FeedCollection(id: id ?? key, key: key, name: name ?? key.capitalized)
    }

    static func item(
        _ tmdbId: Int,
        kind: FeedItemKind = .movie,
        name: String? = nil,
        watchProgress: WatchProgress? = nil,
        isPlayable: Bool = true
    ) -> FeedItem {
        FeedItem(
            tmdbId: tmdbId,
            name: name ?? "Title \(tmdbId)",
            poster: "/p\(tmdbId).jpg",
            backdrop: "/b\(tmdbId).jpg",
            type: kind,
            isPlayable: isPlayable,
            watchProgress: watchProgress
        )
    }

    static func page<Item: Codable & Sendable>(
        _ items: [Item],
        page: Int = 1,
        total: Int = 1,
        hasNext: Bool = false,
        perPage: Int = 10
    ) -> Page<Item> {
        Page(
            items: items,
            pagination: Pagination(
                page: page,
                perPage: perPage,
                totalItems: items.count,
                total: total,
                hasNext: hasNext
            )
        )
    }

    static func details(
        _ tmdbId: Int,
        type: String = "movie",
        title: String = "Details",
        runtime: Int? = 100,
        seasons: Int? = nil,
        episodes: Int? = nil,
        voteAverage: Double? = 7.5,
        genres: [String] = ["Drama"],
        year: Int? = 2020,
        language: String? = "en",
        overview: String? = "An overview.",
        watchProgress: WatchProgress? = nil
    ) -> MinifyContentDetails {
        MinifyContentDetails(
            tmdbId: tmdbId,
            type: type,
            title: title,
            overview: overview,
            backdropPath: "/backdrop\(tmdbId).jpg",
            posterPath: "/poster\(tmdbId).jpg",
            originalLanguage: language,
            voteAverage: voteAverage,
            genres: genres.map { FeedGenre(name: $0) },
            year: year,
            runtime: runtime,
            numberOfSeasons: seasons,
            numberOfEpisodes: episodes,
            watchProgress: watchProgress
        )
    }

    static let snapshotFullyProvisioned = AuthSnapshot(
        isAuthenticated: true,
        isGuest: false,
        subscriptionActive: true,
        hasUsedFreeTrial: true,
        hasPlaylist: true,
        playlistExpired: false
    )

    static let snapshotGuest = AuthSnapshot(
        isAuthenticated: false,
        isGuest: true,
        subscriptionActive: false,
        hasUsedFreeTrial: false,
        hasPlaylist: false,
        playlistExpired: false
    )
}

// MARK: - Query client

@MainActor
enum HomeTestQueryClient {
    /// A `QueryClient` with no disk persistence and an instant sleep, so nothing in a test waits.
    static func make() -> QueryClient {
        QueryClient(
            cache: QueryCache(),
            persister: InMemoryQueryPersister(),
            sleep: { _ in }
        )
    }
}
