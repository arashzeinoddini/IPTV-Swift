import Foundation

/// Is this title favourited, is it playable, and where did the user get to in it — **read from the
/// cache, never fetched**.
///
/// ## Why there is no endpoint here
///
/// The Details screen issues no watch-progress request, and that is not an oversight in the web app:
/// the hero it renders is the *same component* the feed screens render, and that component resolves
/// progress from the shared query cache (`HeroCommonUi.tsx:83-90`). The cache is warmed by
/// `SessionListsPrefetch` once per session — specifically so "screens that never load the home rows"
/// still know — and persisted to disk between launches. Per-title requests would be a second,
/// slower answer to a question already answered.
///
/// This is the Swift half of React's `CacheManager.checkIsPlayableOrIsFavorite`
/// (`cache-manager.ts:704-732`) and `getWatchProgressFromCache` (`:745-759`). Its feed-screen sibling
/// `CardMenuStatusResolver` reads the *loaded rows* instead, because on a feed screen the rows are
/// one hop closer than the cache; here there are no rows, so the cache it is. Both delegate the
/// identity rule to `FeedRowPatch.matches`, so "same title" has one definition in the package.
public struct ContentStatus: Equatable, Sendable {
    public let isFavorite: Bool
    /// `nil` means **the cache has never heard of this title** — which is a different statement from
    /// "not playable", and the difference is what lets the caller fall through to the tap's hints and
    /// then to its own default instead of showing "Manage your playlists" to everyone.
    public let isPlayable: Bool?
    public let watchProgress: WatchProgress?

    public init(isFavorite: Bool = false, isPlayable: Bool? = nil, watchProgress: WatchProgress? = nil) {
        self.isFavorite = isFavorite
        self.isPlayable = isPlayable
        self.watchProgress = watchProgress
    }

    /// The value for a title the cache knows nothing about.
    public static let unknown = ContentStatus()
}

@MainActor
public enum ContentStatusResolver {

    public static func status(tmdbId: Int, kind: ContentKind, in cache: QueryCache) -> ContentStatus {
        let feedKind: FeedItemKind = kind == .movie ? .movie : .series

        var isFavorite = false
        var isPlayable: Bool?

        // 1a. The favourites rows. A hit means favourited *and* tells us whether it plays.
        if let item = firstItem(tmdbId: tmdbId, kind: feedKind, inRowsMatching: "favorites", cache: cache) {
            isFavorite = true
            isPlayable = item.isPlayable
        }

        // 1b. The continue-watching rows. Playability only — being mid-watch says nothing about
        //     favourites, and React is careful about that too (`cache-manager.ts:722-729`).
        let continueWatchingItem = firstItem(
            tmdbId: tmdbId, kind: feedKind, inRowsMatching: "continue_watching", cache: cache
        )
        if isPlayable == nil, let continueWatchingItem {
            isPlayable = continueWatchingItem.isPlayable
        }

        // 2. Watch progress: the per-title entry the player writes wins over the row's copy, because
        //    it is the newer of the two and it carries `streamId`/`seriesId` — which is what
        //    `VersionSelection`'s rung 3 needs to resume on the right version.
        let watchProgress = perTitleWatchProgress(tmdbId: tmdbId, kind: kind, cache: cache)
            ?? continueWatchingItem?.watchProgress

        return ContentStatus(isFavorite: isFavorite, isPlayable: isPlayable, watchProgress: watchProgress)
    }

    /// The key the player writes on every progress report: `["watch-progress", kind, tmdbId]`.
    /// `WatchProgressCachePatch` is the writer; this resolver and `DetailsViewModel` are the readers.
    public nonisolated static func watchProgressKey(tmdbId: Int, kind: ContentKind) -> QueryKey {
        QueryKeys.watchProgress.appending(kind.rawValue, String(tmdbId))
    }

    /// The minify entry: `["content-details", "minify", kind, tmdbId]`.
    ///
    /// Here rather than in `HomeQueryKeys` — which is where it used to be alone — because
    /// `WatchProgressCachePatch` writes it and lives in this module. Two copies of a cache key is the kind
    /// of duplication that fails silently: the writer patches one entry, the reader looks in another, and
    /// nothing anywhere reports a mismatch. `HomeQueryKeys.minify` now delegates here.
    public nonisolated static func minifyKey(tmdbId: Int, kind: FeedItemKind) -> QueryKey {
        QueryKeys.contentDetails.appending("minify", kind.rawValue, String(tmdbId))
    }

    // MARK: -

    private static func perTitleWatchProgress(
        tmdbId: Int,
        kind: ContentKind,
        cache: QueryCache
    ) -> WatchProgress? {
        let key = watchProgressKey(tmdbId: tmdbId, kind: kind)
        guard let progress = (try? cache.value(forKey: key, as: WatchProgress.self)) ?? nil else {
            return nil
        }
        // An entry wiped by "remove from continue watching" is present but empty; treat it as absent
        // rather than as "0 seconds in", which would draw an empty progress bar.
        return progress.isMeaningful ? progress : nil
    }

    /// Walks every `feed-collection-items` entry whose collection key contains `fragment`.
    ///
    /// The fragment match is React's convention, not ours (`findFeedRowCaches`,
    /// `cache-manager.ts:97-108`), and it is the same substring rule `FeedCollection.isSinglePage`
    /// already encodes — see **KI-40** for why a name-based convention is the wrong contract and what
    /// the server should send instead.
    private static func firstItem(
        tmdbId: Int,
        kind: FeedItemKind,
        inRowsMatching fragment: String,
        cache: QueryCache
    ) -> FeedItem? {
        let needle = FeedItem(tmdbId: tmdbId, type: kind)
        for key in cache.keys(matching: QueryKeys.feedCollectionItems) {
            guard key.components.count > 1, key.components[1].contains(fragment) else { continue }
            // Row entries are infinite queries, so the cached value is a `PagedQuery`, not a `Page`.
            // React only ever looks at `pages[0]` (`cache-manager.ts:713`), but the single-page rows
            // this reads have exactly one page anyway, and scanning all of them costs nothing and is
            // right if a row ever paginates.
            guard let paged = (try? cache.value(forKey: key, as: PagedQuery<FeedItem>.self)) ?? nil
            else { continue }
            for page in paged.pages {
                if let match = page.items.first(where: { FeedRowPatch.matches(needle, $0) }) {
                    return match
                }
            }
        }
        return nil
    }
}
