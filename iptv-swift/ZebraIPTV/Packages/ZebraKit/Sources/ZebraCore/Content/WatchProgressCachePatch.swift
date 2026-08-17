import Foundation

/// Writes a just-reported watch position into the query cache, so the app agrees with the server it just
/// told without waiting to be told back.
///
/// ## The gap this closes
///
/// `WatchProgressReporter` POSTed the position and stopped there. Everything that shows *where you got
/// to* reads the cache: `ContentStatusResolver` — whose own comment called
/// `watchProgressKey` *"the key the player writes on exit"* — had no writer in the app at all, only tests
/// and two invalidations. So leaving a film and coming back to its Details screen re-read a cache nobody
/// had updated, and `Resume` offered the position from whenever the feed was last fetched. First watch of
/// a title was worse: no entry anywhere, so no `Resume` at all and no card in Continue Watching until a
/// refetch happened to bring one.
///
/// That is the *sometimes* in the report. It looked like it worked whenever a fetch had recently landed
/// and like it did nothing otherwise, which is the shape of a missing write rather than a broken one.
///
/// ## What it does
///
/// React's `CacheManager.updateContinueWatching` (`cache-manager.ts:548-640`), called from
/// `watchProgress.store.ts:87` after **every** successful sync — not only on exit. The three steps are
/// its three steps, and they exist because three different screens read three different entries:
///
/// 1. the per-title `watch-progress` entry — Details' `Resume`, and `VersionSelection` rung 3, which needs
///    the `streamId`/`seriesId` to resume on the right *version*;
/// 2. the minify entry — the hero's progress bar on the feed screens;
/// 3. every `continue_watching` row — the card and its bar, on all three feed screens at once.
///
/// Merging, not replacing, throughout: the reported payload knows the position and the version, and the
/// cached entry knows things the player was never told (`watchId` from an earlier sync, a `duration` the
/// feed shape carries that this one does not). Overwriting would lose them.
@MainActor
public enum WatchProgressCachePatch {

    /// Applies one reported position everywhere it is read from.
    ///
    /// `watchId` is separate from `meta` because it is the server's answer to *this* request — the first
    /// sync of a title learns it, and every later screen needs it to offer *remove from continue
    /// watching*.
    public static func apply(
        meta: WatchingMeta,
        current: Double,
        duration: Double,
        watchId: Int?,
        queryClient: QueryClient
    ) {
        // Live carries no position — its POST exists to mark the channel recently watched, and React
        // takes a different branch for it entirely (`updateCacheAfterSync`, `:76-83`).
        guard meta.kind != .live, let tmdbId = meta.tmdbId else { return }
        guard current >= 0, duration > 0 else { return }

        let kind: ContentKind = meta.kind == .series ? .series : .movie
        let reported = WatchProgress(
            current: current.rounded(),
            duration: duration.rounded(),
            season: meta.kind == .series ? meta.season : nil,
            episode: meta.kind == .series ? meta.episode : nil,
            watchId: watchId.map(String.init),
            streamId: meta.streamId,
            seriesId: meta.kind == .series ? meta.seriesId : nil
        )

        patchPerTitleEntry(tmdbId: tmdbId, kind: kind, reported: reported, queryClient: queryClient)
        patchMinifyEntry(tmdbId: tmdbId, kind: meta.kind, reported: reported, queryClient: queryClient)
        upsertContinueWatchingRows(
            tmdbId: tmdbId,
            kind: meta.kind,
            reported: reported,
            queryClient: queryClient
        )
    }

    // MARK: - 1. The per-title entry

    /// `["watch-progress", kind, tmdbId]` — created when missing, which is what makes a first-time watch
    /// resumable. React is explicit about the same thing (`:562`, *"Create an entry when missing so
    /// first-time watches aren't dropped"*).
    private static func patchPerTitleEntry(
        tmdbId: Int,
        kind: ContentKind,
        reported: WatchProgress,
        queryClient: QueryClient
    ) {
        let key = ContentStatusResolver.watchProgressKey(tmdbId: tmdbId, kind: kind)
        let existing = (try? queryClient.cache.value(forKey: key, as: WatchProgress.self)) ?? nil
        try? queryClient.cache.setValue(reported.layered(over: existing), forKey: key, updatedAt: Date())
    }

    // MARK: - 2. The minify entry

    /// The hero's progress bar. Patched rather than invalidated: invalidating would blank the bar until a
    /// request came back, and the value is already known.
    private static func patchMinifyEntry(
        tmdbId: Int,
        kind: FeedItemKind,
        reported: WatchProgress,
        queryClient: QueryClient
    ) {
        guard kind.minifyPathSegment != nil else { return }
        let key = ContentStatusResolver.minifyKey(tmdbId: tmdbId, kind: kind)
        _ = queryClient.mutateAll(matching: key, as: MinifyContentDetails.self) { details in
            details = details.replacingWatchProgress(reported.layered(over: details.watchProgress))
        }
    }

    // MARK: - 3. The rows

    /// Upserts the card into every cached `continue_watching` row.
    ///
    /// React's `upsertItemInFeedPage` (`:333-376`) and its ordering: a title already in the row is merged
    /// **in place**, and only a new one goes to the head. Re-sorting the row by most-recently-watched on
    /// every tick would make the cards move under the user while they are looking at them, and the server
    /// gets to decide that order on the next fetch anyway.
    ///
    /// When nothing is cached to patch there is no row to write into, so the collections list is marked
    /// stale instead — React's own fallback (`:637`).
    private static func upsertContinueWatchingRows(
        tmdbId: Int,
        kind: FeedItemKind,
        reported: WatchProgress,
        queryClient: QueryClient
    ) {
        // The player was handed a URL and some ids, not artwork. React scans the other feed rows for it
        // (`findItemMetaInCaches`, `:551-558`) and so does this — a card with no poster is a grey
        // rectangle in the most visible row on the screen.
        let known = itemMetadata(tmdbId: tmdbId, kind: kind, cache: queryClient.cache)
        let card = FeedItem(
            wireID: known?.wireID,
            tmdbId: tmdbId,
            name: known?.name,
            poster: known?.poster,
            backdrop: known?.backdrop,
            type: kind,
            isPlayable: true,
            watchProgress: reported,
            streamId: reported.streamId ?? known?.streamId,
            streamLink: known?.streamLink,
            originalName: known?.originalName,
            description: known?.description
        )

        let matched = queryClient.mutateAll(
            matching: QueryKeys.feedCollectionItems,
            as: PagedQuery<FeedItem>.self,
            where: FeedRowPatch.isContinueWatchingRow
        ) { paged in
            paged = FeedRowPatch.upserting(card, into: paged)
        }

        if matched.isEmpty {
            queryClient.invalidate(prefix: QueryKeys.feedCollections)
        }
    }

    /// The first cached copy of this title anywhere in the feed — any row, not just the session lists,
    /// because the title was very likely opened from a catalogue row.
    private static func itemMetadata(tmdbId: Int, kind: FeedItemKind, cache: QueryCache) -> FeedItem? {
        let needle = FeedItem(tmdbId: tmdbId, type: kind)
        for key in cache.keys(matching: QueryKeys.feedCollectionItems) {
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

extension WatchProgress {
    /// This progress laid over `existing`: our fields win, anything we do not carry keeps the old value.
    ///
    /// **`watchId` is why this is a merge and not an assignment.** The server hands the id back on the
    /// first sync of a session and the reporter passes it on, but a periodic tick that ran before that
    /// answer arrived carries `nil` — and dropping the id would take *Remove from Continue Watching* off
    /// the card menu for a title the user is in the middle of. `duration` is the same story from the other
    /// direction: the feed-item shape has no duration field at all, so a cached row's copy must not
    /// overwrite a real one the player measured.
    ///
    /// Nonisolated on the model rather than on `WatchProgressCachePatch`, so `FeedRowPatch` — which is not
    /// main-actor bound — can use it too.
    public func layered(over existing: WatchProgress?) -> WatchProgress {
        guard let existing else { return self }
        return WatchProgress(
            current: current ?? existing.current,
            duration: duration ?? existing.duration,
            season: season ?? existing.season,
            episode: episode ?? existing.episode,
            watchId: watchId ?? existing.watchId,
            streamId: streamId ?? existing.streamId,
            seriesId: seriesId ?? existing.seriesId
        )
    }
}
