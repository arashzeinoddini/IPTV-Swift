import Foundation

/// The in-place rewrite of a **cached feed row** that a favourite toggle performs.
///
/// ## Why a patch and not an invalidation
///
/// React never refetches after toggling a favourite. `useToggleFavoriteMutation.onSuccess`
/// (`services/favorites/useToggleFavoriteMutation.ts:66-80`) hands the server's new `isFavorite` to
/// `CacheManager.toggleFavorite` (`lib/cache/cache-manager.ts:536-542`), which rewrites every affected
/// cache entry by hand. For the *feed rows* that is step 3 of `addFavorite` / `removeFavorite`
/// (`:447-464` and `:518-528`):
///
/// ```ts
/// const caches = findFeedRowCaches(qc, 'favorites')          // :457
/// if (caches.length > 0) {
///   for (const [queryKey] of caches)
///     qc.setQueryData(queryKey, old => prependItemToFeedPage(old, feedItem))
/// } else {
///   invalidateFeedCollections(qc)                            // the only refetch, and only as a fallback
/// }
/// ```
///
/// `findFeedRowCaches` (`:97-108`) walks **every** `feed-collection-items` entry whose collection key
/// *contains* the substring `favorites`, so a row is matched by the same convention
/// `FeedCollection.isFavorites` already encodes. `prependItemToFeedPage` (`:184-209`) and
/// `removeItemFromFeedPage` (`:211-240`) both touch **page 0 only** and leave `pageParams` alone.
///
/// Everything here is a pure function of a payload and an item, which is the whole point: the patch can
/// be asserted without a view, a network or a cache.
public enum FeedRowPatch {

    // MARK: - Identity

    /// Same title, as far as two feed lists can tell.
    ///
    /// React's `matchesFeedItem` (`cache-manager.ts:177-182`) splits on live — matched by `streamId`,
    /// everything else by `tmdbId` — because the two id spaces overlap numerically and live channel `42`
    /// is not movie `42`.
    ///
    /// ⚠️ One deliberate tightening: the **kind must agree** for movie/series too. React compares
    /// `existing.tmdbId === item.tmdbId` with no kind check, so a series whose TMDB id collides with a
    /// favourited movie's would be treated as the same card. `CardMenuStatusResolver.matches` already
    /// applied the stricter rule in S3 and delegates here now, so there is one definition of "same title"
    /// in the package rather than two.
    ///
    /// Genre and person cards answer `false`: neither can be favourited (`CardMenu.isEnabled`), so a
    /// general-purpose equality for them would be answering a question nobody asks.
    public static func matches(_ item: FeedItem, _ candidate: FeedItem) -> Bool {
        guard item.type == candidate.type else { return false }
        switch item.type {
        case .live:
            guard let streamId = item.streamId else { return false }
            return candidate.streamId == streamId
        case .movie, .series:
            guard let tmdbId = item.tmdbId else { return false }
            return candidate.tmdbId == tmdbId
        case .genre, .person:
            return false
        }
    }

    /// Whether a cached key names a favourites feed row.
    ///
    /// React's `findFeedRowCaches(qc, 'favorites')` predicate (`cache-manager.ts:103-106`) reads
    /// `query.queryKey[1]` — the collection key — and asks whether it *contains* the fragment. Ours is
    /// `["feed-collection-items", collectionKey, "infinite", perPage, type]`
    /// (`HomeQueryKeys.items(collectionKey:perPage:type:)`), so the same component is index 1; the whole
    /// key is scanned rather than just that slot, because a caller may hand us a longer key shape and a
    /// row key never contains the fragment by accident.
    public static func isFavoritesRow(_ key: QueryKey) -> Bool {
        key.components.contains { $0.lowercased().contains(FeedRowConventions.favoritesKeyFragment) }
    }

    /// Whether a cached key names a continue-watching feed row.
    ///
    /// The other half of `isFavoritesRow`, and React's other `findFeedRowCaches` call:
    /// `findFeedRowCaches(qc, 'continue_watching')` in `CacheManager.removeContinueWatching`
    /// (`cache-manager.ts:660-668`). Verified against the device's own persisted cache, where the entry
    /// is `feed-collection-items/continue_watching/infinite/50/none`.
    public static func isContinueWatchingRow(_ key: QueryKey) -> Bool {
        key.components.contains {
            $0.lowercased().contains(FeedRowConventions.continueWatchingKeyFragment)
        }
    }

    // MARK: - The projection

    /// What actually gets inserted into a favourites row.
    ///
    /// React builds a **projection**, not the whole card (`cache-manager.ts:448-456`):
    /// `{ tmdbId, type, poster, backdrop, isPlayable, streamId, streamLink }`. Ours starts from the real
    /// `FeedItem` — the card came off a row that was rendering it, so the name and artwork are already in
    /// hand and there is no `findItemMetaInCaches` scan (`:153-175`) to do.
    ///
    /// The one field deliberately dropped is `watchProgress`, which React's projection also lacks. It is
    /// observable rather than cosmetic: `CardMenu.resolve` reads `item.watchProgress?.watchId` first
    /// (`FeedGridItem.tsx:381`), so keeping it would make the copy that lands in the favourites row offer
    /// *Remove from Continue Watching* — a row that, by construction, is not the continue-watching row.
    public static func favoritesEntry(for item: FeedItem) -> FeedItem {
        FeedItem(
            wireID: item.wireID,
            tmdbId: item.tmdbId,
            name: item.name,
            poster: item.poster,
            backdrop: item.backdrop,
            type: item.type,
            isPlayable: item.isPlayable,
            watchProgress: nil,
            streamId: item.streamId,
            streamLink: item.streamLink,
            originalName: item.originalName,
            profilePath: item.profilePath,
            description: item.description
        )
    }

    // MARK: - The two page edits

    /// React's `prependItemToFeedPage` (`cache-manager.ts:184-209`): **head of page 0**, and a no-op when
    /// the item is already there or when there is no page 0 to write into.
    ///
    /// Head, not tail — the thing you just favourited is the first thing you should see when you scroll up
    /// to the row, which is exactly the report this fixes.
    public static func prepending(
        _ item: FeedItem,
        to paged: PagedQuery<FeedItem>
    ) -> PagedQuery<FeedItem> {
        guard let first = paged.pages.first else { return paged }
        guard !first.items.contains(where: { matches(item, $0) }) else { return paged }

        var patched = paged
        patched.pages[0] = Page(items: [item] + first.items, pagination: first.pagination)
        return patched
    }

    /// React's `removeItemFromFeedPage` (`cache-manager.ts:211-240`): also **page 0 only**, and also a
    /// no-op when nothing matched.
    ///
    /// Page 0 alone is enough for the rows this runs against: continue-watching and favorites are
    /// single-page rows (50 items, never paginated — `FeedCollection.isSinglePage`), so page 0 *is* the row.
    public static func removing(
        _ item: FeedItem,
        from paged: PagedQuery<FeedItem>
    ) -> PagedQuery<FeedItem> {
        guard let first = paged.pages.first else { return paged }
        let kept = first.items.filter { !matches(item, $0) }
        guard kept.count != first.items.count else { return paged }

        var patched = paged
        patched.pages[0] = Page(items: kept, pagination: first.pagination)
        return patched
    }

    /// React's `upsertItemInFeedPage` (`cache-manager.ts:333-376`): merge a card that is already in the row,
    /// prepend one that is not.
    ///
    /// **In place, not to the head, when it is already there.** The continue-watching row is patched on
    /// every progress sync — every two minutes while a film plays — and moving the card to the front each
    /// time would shuffle the row under a user who is looking at it. Where it belongs in the order is the
    /// server's call on the next fetch. A card that is genuinely new does go to the head, because a title
    /// just started should be the first thing in Continue Watching.
    ///
    /// The merge keeps what the incoming card does not know. The player has ids and a position; the cached
    /// copy has the artwork and the name, and `watchProgress` is merged field-wise for the same reason —
    /// see `WatchProgress.layered(over:)`.
    public static func upserting(
        _ item: FeedItem,
        into paged: PagedQuery<FeedItem>
    ) -> PagedQuery<FeedItem> {
        guard let first = paged.pages.first else { return paged }

        guard let index = first.items.firstIndex(where: { matches(item, $0) }) else {
            return prepending(item, to: paged)
        }

        var items = first.items
        items[index] = merging(item, onto: items[index])

        var patched = paged
        patched.pages[0] = Page(items: items, pagination: first.pagination)
        return patched
    }

    /// `incoming`'s fields win where it has them; `existing` fills the rest.
    private static func merging(_ incoming: FeedItem, onto existing: FeedItem) -> FeedItem {
        FeedItem(
            wireID: incoming.wireID ?? existing.wireID,
            tmdbId: incoming.tmdbId ?? existing.tmdbId,
            name: incoming.name ?? existing.name,
            poster: incoming.poster ?? existing.poster,
            backdrop: incoming.backdrop ?? existing.backdrop,
            type: incoming.type,
            isPlayable: incoming.isPlayable,
            watchProgress: incoming.watchProgress?.layered(over: existing.watchProgress)
                ?? existing.watchProgress,
            streamId: incoming.streamId ?? existing.streamId,
            streamLink: incoming.streamLink ?? existing.streamLink,
            originalName: incoming.originalName ?? existing.originalName,
            profilePath: incoming.profilePath ?? existing.profilePath,
            description: incoming.description ?? existing.description
        )
    }

    /// `CacheManager.toggleFavorite` (`cache-manager.ts:536-542`) applied to one cached favourites row:
    /// the server's new state decides which of the two edits runs.
    public static func applyingFavorite(
        _ isFavorite: Bool,
        of item: FeedItem,
        to paged: PagedQuery<FeedItem>
    ) -> PagedQuery<FeedItem> {
        isFavorite
            ? prepending(favoritesEntry(for: item), to: paged)
            : removing(item, from: paged)
    }
}
