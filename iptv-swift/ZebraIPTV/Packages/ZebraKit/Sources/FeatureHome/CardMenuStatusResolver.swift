import Foundation
import ZebraCore

/// Where `CardMenuStatus` comes from on the feed screens.
///
/// ## Why the rows and not the cache
///
/// React reads the **query cache** (`CacheManager.getCardStatus`, `cache-manager.ts:767-833`), walking
/// four different entry shapes — the Favorites *screen* list, the `playable-favorite` per-title flag,
/// the `watch-progress` per-title entry, and finally the `continue_watching` feed rows. It has to: the
/// same function serves the Details screen's "More like this" rail, where no favorites row exists to
/// consult.
///
/// On a feed screen the fourth of those is the only one that can be populated, because the other three
/// are written by screens this slice does not build yet (S3 Details, S7 Favorites). Reading them would
/// be reading entries nothing writes. So this resolves against the **loaded rows**, which is the same
/// information one hop earlier and needs no decode:
///
/// * a title on the favorites row *is* favourited;
/// * a title on the continue-watching row *is* resumable, and carries the `watchId` in its own
///   `watchProgress` — the field the removal call needs.
///
/// When S3 and S7 land and start writing `favorites` / `watch-progress` entries, this gains a second
/// source rather than being replaced; the signature already takes everything a cache read would add.
///
/// ## The identity rule
///
/// Matching is by **id, not by `FeedItem.ID`**: `FeedItem.id` is `"<type>-<tmdbId ?? streamId ?? name>"`
/// (S2 §3.1), so two rows *do* agree on it for the same title — but only when both carry the same
/// discriminator. A favorites-row entry that arrived without a `tmdbId` would fall back to its name and
/// silently stop matching. Comparing the ids explicitly, with the kind, keeps that failure visible here
/// instead of in the menu's labels.
public enum CardMenuStatusResolver {
    /// - Parameters:
    ///   - item: the focused card.
    ///   - rows: the screen's rows, in whatever state they are currently in.
    public static func status(for item: FeedItem, in rows: [HomeRow]) -> CardMenuStatus {
        let isFavorite = rows.contains { row in
            row.collection.isFavorites && row.items.contains { matches(item, $0) }
        }

        var isInContinueWatching = false
        var watchID: String?
        for row in rows where row.collection.isContinueWatching {
            guard let match = row.items.first(where: { matches(item, $0) }) else { continue }
            isInContinueWatching = true
            // First non-nil wins; a later row cannot un-know an id.
            watchID = watchID ?? match.watchProgress?.watchId
            if watchID != nil { break }
        }

        return CardMenuStatus(
            isFavorite: isFavorite,
            watchID: watchID,
            isInContinueWatching: isInContinueWatching
        )
    }

    /// Same title, as far as the two lists can tell.
    ///
    /// The rule itself is `FeedRowPatch.matches`, which the cache patcher needs too — one definition of
    /// "same title" in the package, so a card the menu calls favourited is the same card the patch
    /// removes. Live channels are keyed by `streamId` and everything else by `tmdbId`, and the kind has
    /// to agree; React splits on exactly this (`cache-manager.ts:772-779` for live, `:780` onwards for
    /// the rest), because the two id spaces overlap numerically and a live channel `42` is not movie `42`.
    static func matches(_ item: FeedItem, _ candidate: FeedItem) -> Bool {
        FeedRowPatch.matches(item, candidate)
    }
}
