import Foundation
import Observation
import ZebraCore
import ZebraHero
import os

/// Everything the Person screen knows.
///
/// ## Three states, not one (KI-57)
///
/// React branches explicitly — shimmer while loading, "Failed to load person details" on error or a
/// missing payload, content otherwise (`Person.screen.tsx:56-68`). The KMP screen this replaces had
/// only the third: `PersonFeedSectionBuilder.sections(from:)` opened with
/// `guard let details = state.details else { return [] }`, so **every** other outcome became an empty
/// section list, which the feed renders as a skeleton that never resolves. `PersonState` even carried
/// an `error` the builder never read.
///
/// So `phase` here is an enum with three cases rather than a pair of booleans, because the defect was
/// exactly that two of the three outcomes had nowhere to land.
///
/// ## The request plan
///
/// * **On appear:** the detail call, which is the one the screen blocks on. It also *is* the row list —
///   `collectionKeys` names only the credit lists this person actually has
///   (`PersonCollections.tsx:27`), so an actor with no directing credits gets no Director row rather
///   than an empty one.
/// * **Then, one per row, in parallel:** page 1 of each named collection.
/// * **On scroll:** `loadNextPage(for:)` when a row nears its end, `hasNext` deciding.
@MainActor
@Observable
public final class PersonViewModel {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "person")

    public let tmdbId: Int

    public enum Phase: Equatable {
        case loading
        case loaded(PersonDetails)
        /// React shows one line and no retry (`Person.screen.tsx:62-68`); so does this.
        case failed
    }

    public private(set) var phase: Phase = .loading

    /// One credit list's accumulated pages.
    public struct Collection: Equatable {
        public let kind: PersonCollectionKind
        public var items: [FeedItem]
        public var page: Int
        public var hasNext: Bool
        public var isLoading: Bool

        public var title: String { kind.title }
    }

    /// **In `collectionKeys` order**, which is the server's, which is React's render order.
    public private(set) var collections: [Collection] = []

    /// The hero, while focus is on the credits.
    ///
    /// React reuses the *same* `ActiveHero` component here that Home uses, driven by the same store
    /// (`PersonHero.tsx:20-30`), so arrowing across a person's films must look exactly like arrowing
    /// across Home's — same debounce, same `/minify`, same "never blank a hero that has content" rule.
    /// `HeroSubjectLoader` is that behaviour; `nil` subject means the person hero is showing.
    public let hero: HeroSubjectLoader

    private let service: PersonServiceProtocol
    private let queryClient: QueryClient

    /// - Parameter feed: only ever used for `/minify`, to fill the hero — the credits themselves come
    ///   from `service`. Optional so a test that does not care about the hero can leave it out.
    public init(
        tmdbId: Int,
        service: PersonServiceProtocol,
        queryClient: QueryClient,
        feed: (any FeedServiceProtocol)? = nil,
        heroDebounce: TimeInterval = 0.5
    ) {
        self.tmdbId = tmdbId
        self.service = service
        self.queryClient = queryClient
        self.hero = HeroSubjectLoader(
            feed: feed ?? NoFeedService(),
            queryClient: queryClient,
            debounce: heroDebounce
        )
    }

    // MARK: - Load

    public func load() async {
        guard case .loading = phase else {
            PersonLog.event("load skipped — phase already \(phaseLabel)")
            return
        }
        PersonLog.event("load start tmdbId=\(tmdbId)")

        let details: PersonDetails
        do {
            details = try await queryClient.fetch(PersonQueryKeys.details(tmdbId: tmdbId)) {
                [service, tmdbId] in try await service.details(tmdbId: tmdbId)
            }
        } catch {
            Self.logger.error("person \(self.tmdbId) details failed: \(String(describing: error))")
            PersonLog.event("load FAILED tmdbId=\(tmdbId) error=\(error)")
            phase = .failed
            return
        }

        phase = .loaded(details)
        PersonLog.event(
            "load ok name=\(details.name) overview=\(details.overview?.count ?? 0)ch "
            + "rows=\(details.collectionKeys.map(\.rawValue))"
        )
        collections = details.collectionKeys.map {
            Collection(kind: $0, items: [], page: 0, hasNext: true, isLoading: true)
        }

        // Every row's first page, each in its own child task so one slow credit list does not hold up
        // the others. They are detached from this call deliberately: `load()` returns as soon as the
        // hero can draw, and each row fills in when it can.
        for kind in details.collectionKeys {
            Task { await self.loadPage(1, for: kind) }
        }
    }

    /// Called as a row nears its end. Silently does nothing when the row is exhausted or already busy —
    /// the caller is a scroll position, so it fires far more often than it needs to.
    public func loadNextPageIfNeeded(for kind: PersonCollectionKind) async {
        guard let current = collections.first(where: { $0.kind == kind }),
              current.hasNext, !current.isLoading else { return }
        await loadPage(current.page + 1, for: kind)
    }

    private func loadPage(_ page: Int, for kind: PersonCollectionKind) async {
        update(kind) { $0.isLoading = true }

        do {
            let result = try await queryClient.fetch(
                PersonQueryKeys.collection(tmdbId: tmdbId, kind: kind, page: page)
            ) { [service, tmdbId] in
                try await service.collection(
                    tmdbId: tmdbId, kind: kind, page: page, perPage: PersonPageSize.items
                )
            }
            PersonLog.event("collection \(kind.rawValue) p\(page) → \(result.items.count) items")
            update(kind) {
                $0.items.append(contentsOf: result.items)
                $0.page = page
                $0.hasNext = result.pagination?.hasNext ?? false
                $0.isLoading = false
            }
        } catch {
            Self.logger.error(
                "person \(self.tmdbId) collection \(kind.rawValue) page \(page) failed: \(String(describing: error))"
            )
            // **The row stops, the screen does not.** One dead credit list leaves the others and the
            // hero intact — the opposite of the all-or-nothing gate this screen replaces.
            update(kind) {
                $0.hasNext = false
                $0.isLoading = false
            }
        }
    }

    /// Rows whose first page came back empty are dropped, so vertical focus cannot land on a row with
    /// nothing in it. A row still loading is kept — its shimmer is a real target's placeholder.
    public var visibleCollections: [Collection] {
        collections.filter { !$0.items.isEmpty || $0.isLoading }
    }

    private var phaseLabel: String {
        switch phase {
        case .loading: return "loading"
        case .loaded: return "loaded"
        case .failed: return "failed"
        }
    }

    private func update(_ kind: PersonCollectionKind, _ mutate: (inout Collection) -> Void) {
        guard let index = collections.firstIndex(where: { $0.kind == kind }) else { return }
        mutate(&collections[index])
    }
}

/// One tag, one place to silence it. Events only — never anything that fires per rebuild, which is
/// what drowned the search log.
public enum PersonLog {
    public static func event(_ message: @autoclosure () -> String) {
        print("[PERSON] \(message())")
    }
}

/// React's own keys, component for component, so a shared `QueryClient` cannot end up with two
/// entries for one request.
public enum PersonQueryKeys {
    /// `[QUERY_KEYS.CONTENT_DETAILS, 'person', id]` (`useGetPersonDetailsQuery.ts:77`).
    public static func details(tmdbId: Int) -> QueryKey {
        QueryKeys.contentDetails.appending("person", String(tmdbId))
    }

    /// `[QUERY_KEYS.PERSON_COLLECTION_ITEMS, id, collectionType, 'infinite', perPage]`
    /// (`useGetPersonCollectionItemsQuery.ts:74-80`), plus the page — React holds every page under the
    /// one infinite-query key; this client caches them page by page, which is what `fetch` per page
    /// means here.
    public static func collection(tmdbId: Int, kind: PersonCollectionKind, page: Int) -> QueryKey {
        QueryKeys.personCollectionItems.appending(
            String(tmdbId), kind.rawValue, "infinite", String(PersonPageSize.items), String(page)
        )
    }
}

/// A `FeedServiceProtocol` that answers nothing.
///
/// The hero degrades rather than disappears when no feed service was supplied: `HeroSubjectLoader`
/// treats a failed `/minify` on an empty hero as "draw the card's own title and artwork", which is
/// exactly what a person screen built without one should show.
private struct NoFeedService: FeedServiceProtocol {
    struct Unavailable: Error {}

    func collections(page: Int, type: String?, genreId: String?) async throws -> Page<FeedCollection> {
        throw Unavailable()
    }

    func items(
        collectionKey: String,
        page: Int,
        perPage: Int,
        type: String?,
        genreId: String?
    ) async throws -> Page<FeedItem> {
        throw Unavailable()
    }

    func minify(tmdbId: Int, kind: FeedItemKind) async throws -> MinifyContentDetails {
        throw Unavailable()
    }
}
