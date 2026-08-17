import Foundation
import os

/// Warms the **continue-watching** and **favorites** feed rows once per session.
///
/// ## Why this exists at all — the thing that makes Details work off the Home path
///
/// Nothing on the Details screen fetches watch progress. It does not need to: the hero it draws is the
/// same hero Home, Movies and Series draw, and that hero reads the shared query cache
/// (`ContentStatusResolver`). React's equivalent, `useSessionListsPrefetch`, is mounted in `App.tsx:49`
/// and says so in its own doc comment — it *"makes status lookups reliable on screens that never load
/// the home rows (e.g. deep link into Search)"* (`useSessionListsPrefetch.ts:29-33`).
///
/// Without it, "Resume …" and the hero's progress bar would appear on Details **only after the user had
/// visited Home** in that session. With it, they appear on every entry path — Search, More Like This, a
/// cold launch straight into a title.
///
/// ## Why the key is a closure
///
/// The row query's key shape belongs to the feed feature (`HomeQueryKeys.items`), and `ZebraCore` may not
/// depend on a feature. Handing the builder in keeps the *one* property that matters — that the prefetch
/// writes **exactly** the entry the row query reads, so an in-flight screen query de-duplicates with it
/// instead of creating a second copy — testable against the real `HomeQueryKeys.items`, which is what
/// `SessionListsPrefetchTests` does.
@MainActor
public final class SessionListsPrefetch {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "session-prefetch")

    /// React retries once, 5 s later, when the collections entry is not in the cache yet
    /// (`useSessionListsPrefetch.ts:117`).
    public static let retryDelay: Duration = .seconds(5)

    /// The single-page rows are always requested with `perPage: 50` and **no** `type`, on every screen —
    /// which is exactly why all three feed screens share one cache entry for them.
    public static let perPage = FeedPageSize.singlePageItems

    private let queryClient: QueryClient
    private let feed: FeedServiceProtocol
    /// `HomeQueryKeys.items(collectionKey:perPage:type:genreId:)`, curried to the single-page shape.
    private let rowKey: @Sendable (String) -> QueryKey
    /// The cached collections entry's key — `HomeQueryKeys.collections(type: nil, genreId: nil)`.
    private let collectionsKey: QueryKey
    private let sleep: @Sendable (Duration) async -> Void

    private var hasRun = false

    public init(
        queryClient: QueryClient,
        feed: FeedServiceProtocol,
        collectionsKey: QueryKey,
        rowKey: @escaping @Sendable (String) -> QueryKey,
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.queryClient = queryClient
        self.feed = feed
        self.collectionsKey = collectionsKey
        self.rowKey = rowKey
        self.sleep = sleep
    }

    /// Runs at most once per instance. Never throws — a prefetch that fails must be invisible.
    ///
    /// - Parameter snapshot: guests are skipped entirely; they have no continue-watching and no
    ///   favourites, and the endpoints would 401.
    public func run(snapshot: AuthSnapshot) async {
        guard !hasRun else { return }
        guard snapshot.isAuthenticated, !snapshot.isGuest else { return }
        hasRun = true

        if await warmRows() { return }

        // **Fetch the collections list rather than waiting for someone else to.**
        //
        // This used to be a retry: sleep 5 s, look in the cache again, give up — "a second miss means the
        // user is on a screen that will fetch the rows itself". True on Home, and false everywhere this
        // type exists for. Every login drops the cache, so after signing in from the profile screen there
        // is no collections entry and nobody to write one unless the user happens to walk to Home; the
        // Favorites screen would then show an empty list for a real account with favourites.
        //
        // One request, once per session, and the cheapest possible fix: `prefetch` writes the entry Home
        // reads, so a Home that opens later finds it fresh and asks for nothing. The alternative under
        // discussion was sending the user to Home after login, which costs the collections list **plus**
        // every visible row — and takes them away from the screen that asked them to sign in.
        await fetchCollections()
        if await warmRows() { return }

        // The list genuinely came back empty or the request failed. One retry on the original timing,
        // then quiet — a prefetch that fails must be invisible.
        await sleep(Self.retryDelay)
        _ = await warmRows()
    }

    /// Writes the collections entry Home reads, so the two de-duplicate rather than race.
    private func fetchCollections() async {
        await queryClient.prefetch(collectionsKey, options: .longLived) { [feed] in
            PagedQuery(pages: [
                try await feed.collections(
                    page: PageDefaults.initialPageParam,
                    type: nil,
                    genreId: nil
                )
            ])
        }
    }

    /// - Returns: `true` when the collections entry was there and at least one row was warmed.
    private func warmRows() async -> Bool {
        guard let paged = (try? queryClient.cache.value(
            forKey: collectionsKey,
            as: PagedQuery<FeedCollection>.self
        )) ?? nil else {
            Self.logger.debug("session prefetch: no collections entry yet")
            return false
        }

        let rows = paged.items.filter(\.isSinglePage)
        guard !rows.isEmpty else { return false }

        for collection in rows {
            let key = rowKey(collection.key)
            let collectionKey = collection.key
            await queryClient.prefetch(key, options: .longLived) { [feed] in
                // One page, the shape the row query caches — `PagedQuery`, not `Page`, or the entry the
                // screen reads back would not decode.
                PagedQuery(pages: [
                    try await feed.items(
                        collectionKey: collectionKey,
                        page: PageDefaults.initialPageParam,
                        perPage: Self.perPage,
                        type: nil,
                        genreId: nil
                    )
                ])
            }
        }
        return true
    }
}
