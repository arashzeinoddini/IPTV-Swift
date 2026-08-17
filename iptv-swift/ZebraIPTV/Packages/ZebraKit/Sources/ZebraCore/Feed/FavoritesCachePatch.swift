import Foundation

/// The one place a favourite is written into the query cache.
///
/// ## Why this exists as its own type
///
/// The Favorites **screen** issues no request at all — its rows are built by scanning the cached
/// `feed-collection-items/favorites/…` entry (`HomeViewModel.cachedFavoriteItems`). That is the right
/// design for the screens that own that cache, and it has one consequence worth stating plainly: a
/// favourite added anywhere that does **not** write this cache is invisible on the Favorites screen,
/// forever, because nothing will ever go and ask the server.
///
/// That is what the owner hit: favouriting a channel on Live TV *"seems to go into the favourites list
/// on that same screen, but I go to the Favorites screen itself and it isn't there."* Live TV is still a
/// KMP screen and its toggle goes through Kotlin, which has no idea this Swift cache exists. The row it
/// updated was its own.
///
/// `HomeViewModel` already had this routine as a private method. It is here now so the KMP screens can
/// call the same code rather than a second copy of it that drifts — the drift being exactly how the two
/// halves got out of step in the first place.
///
/// ## What it does, and what React does
///
/// React's own favourite mutation patches the favourites row and then marks the three dependent caches
/// stale. Both halves matter: patching is what makes the change visible now, and the invalidations are
/// what stop a *later* screen from reading a flag this write has just contradicted.
@MainActor
public enum FavoritesCachePatch {

    /// Write `isFavorite` for `item` into every cached favourites row, and mark the dependants stale.
    ///
    /// - Parameter item: the title or channel. Identity is `FeedItem.id`, so a live channel only needs
    ///   its `streamId`, `name` and artwork to round-trip — see `liveChannel(streamId:name:poster:)`.
    public static func apply(
        item: FeedItem,
        isFavorite: Bool,
        queryClient: QueryClient
    ) {
        let matched = queryClient.mutateAll(
            matching: QueryKeys.feedCollectionItems,
            as: PagedQuery<FeedItem>.self,
            where: FeedRowPatch.isFavoritesRow
        ) { paged in
            paged = FeedRowPatch.applyingFavorite(isFavorite, of: item, to: paged)
        }

        if matched.isEmpty {
            // React's one fallback: no favourites row is cached, so there is nothing to patch and the
            // collections list is marked for a refetch instead (`invalidateFeedCollections`, `:110-112`).
            queryClient.invalidate(prefix: QueryKeys.feedCollections)
        }

        queryClient.invalidate(prefix: QueryKeys.favorites)
        queryClient.invalidate(prefix: QueryKeys.favoriteStatus)
        queryClient.invalidate(prefix: QueryKeys.playableFavorite)
    }

    /// A live channel in the shape the favourites cache stores.
    ///
    /// Live TV's own model is a channel, not a `FeedItem`, and the cache is a list of `FeedItem`. Only
    /// four fields survive the round trip and they are the four the Favorites screen draws: the kind,
    /// which buckets it into *Favorite Channels*; the `streamId`, which is its identity (a channel has
    /// no `tmdbId`); the name; and the artwork.
    public static func liveChannel(streamId: Int, name: String?, poster: String?) -> FeedItem {
        FeedItem(
            tmdbId: nil,
            name: name,
            poster: poster,
            type: .live,
            isPlayable: true,
            streamId: streamId
        )
    }
}
