import Foundation
import ZebraCore

/// Home's cache keys, built from `QueryKeys` so a typo cannot silently create a second entry.
///
/// The shapes mirror the web client's hooks deliberately: `useSessionListsPrefetch` warms the favorites
/// and session lists with the *exact* key shape the row query uses, and its own comment says why —
/// anything else stops the in-flight de-duplication from working and doubles the request.
public enum HomeQueryKeys {
    /// React: `[['feed-collections'], 'infinite', 5, type, genreId]`.
    public static func collections(type: String?, genreId: String?) -> QueryKey {
        QueryKeys.feedCollections.appending(
            "infinite",
            String(FeedPageSize.collections),
            type ?? none,
            genreId ?? none
        )
    }

    /// React: `[FEED_COLLECTION_ITEMS, key, 'infinite', perPage, type, ...(genreId ? [genreId] : [])]`.
    ///
    /// **A filtered row and an unfiltered one are two entries.** Without this the genre filter would be a
    /// lie: `GET /v2/feed/home/{key}?genre_id=28` and the same call without it return different lists, and
    /// a single key would hand whichever arrived first to both screens — Movies showing Comedy's rows, or
    /// Comedy showing Movies'.
    ///
    /// The genre component is **appended only when there is one**, rather than getting a `none`
    /// placeholder like `type`. That is React's own choice and React's own reason
    /// (`useGetFeedCollectionItemsQuery.ts:103-112`): *"genreId is only appended when defined so existing
    /// (non-genre) cache entries keep their prior key shape/hash."* It matters more here than there,
    /// because our cache is persisted to disk across launches — a placeholder would rename every existing
    /// entry and throw away a warm feed on the first launch after this change, for nothing.
    public static func items(
        collectionKey: String,
        perPage: Int,
        type: String?,
        genreId: String? = nil
    ) -> QueryKey {
        let base = QueryKeys.feedCollectionItems.appending(
            collectionKey,
            "infinite",
            String(perPage),
            type ?? none
        )
        guard let genreId, !genreId.isEmpty else { return base }
        return base.appending(genreId)
    }

    /// The hero's subject detail. Prefixed under `content-details` so a details screen invalidating
    /// one title also invalidates the hero's copy of it.
    /// Delegates: `WatchProgressCachePatch` writes this entry and lives in `ZebraCore`, so the key is
    /// defined there and there is only one of it.
    public static func minify(tmdbId: Int, kind: FeedItemKind) -> QueryKey {
        ContentStatusResolver.minifyKey(tmdbId: tmdbId, kind: kind)
    }

    /// The prefix `onAppear` invalidates for continue-watching and favorites rows (S2 §3.3). Scoped to
    /// the one row so the *other* rows keep their pages — React invalidates by the same prefix shape.
    public static func itemsPrefix(collectionKey: String) -> QueryKey {
        QueryKeys.feedCollectionItems.appending(collectionKey)
    }

    /// Placeholder component for an absent parameter. A literal is needed because `QueryKey`
    /// components are all `String` (that is what makes **KI-7** impossible), and an empty component
    /// would make `["a", "", "b"]` and `["a", "b"]` visually confusable in logs.
    private static let none = "none"
}
