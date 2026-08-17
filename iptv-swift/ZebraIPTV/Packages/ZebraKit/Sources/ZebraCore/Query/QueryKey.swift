import Foundation

/// The identity of a cache entry: an **ordered list of string components**.
///
/// The web client's keys are heterogeneous JSON arrays and, deliberately, inconsistently shaped —
/// some `QUERY_KEYS` entries are arrays while others are bare strings, so
/// `[QUERY_KEYS.FAVORITES, params]` hashes as `[["favorites"], params]` (**KI-13**). What the app
/// actually depends on is not that shape but *partial (prefix) matching*: invalidation and the
/// `CacheManager` patcher both walk the cache by key prefix. This type keeps the matching semantics
/// and drops the accident.
///
/// ⚠️ **Every component is a `String` — on purpose.** In React Query `1` and `"1"` hash differently,
/// which is the root cause of **KI-7**: `useSelectVersionMutation` writes to
/// `[CONTENT_VERSIONS, type, tmdbId]` (numeric) while the query lives at
/// `[CONTENT_VERSIONS, 'movie', String(tmdbId)]`, so the `isSelected` flip lands in an orphan entry
/// and the UI never updates. Because callers must stringify their own ids here, that mismatch is
/// impossible by construction. This is a deliberate, planner-approved improvement over React and the
/// only one in T1.7a.
public struct QueryKey: Hashable, Sendable, ExpressibleByArrayLiteral, CustomStringConvertible {
    public let components: [String]

    public init(_ components: [String]) {
        self.components = components
    }

    public init(_ components: String...) {
        self.components = components
    }

    public init(arrayLiteral elements: String...) {
        self.components = elements
    }

    /// True when `self` starts with every component of `prefix`, in order.
    ///
    /// Component-wise and order-sensitive: `["favorites"]` matches `["favorites", "page=1"]` but not
    /// `["live-categories", "favorites"]`. A component is never matched partially — `["a", "b"]` does
    /// **not** have prefix `["ab"]`.
    public func hasPrefix(_ prefix: QueryKey) -> Bool {
        guard prefix.components.count <= components.count else { return false }
        for (index, component) in prefix.components.enumerated() where components[index] != component {
            return false
        }
        return true
    }

    public func appending(_ components: String...) -> QueryKey {
        QueryKey(self.components + components)
    }

    public func appending(_ components: [String]) -> QueryKey {
        QueryKey(self.components + components)
    }

    /// Stable, human-readable form for logs — never parsed back.
    public var description: String {
        components.joined(separator: "/")
    }
}

/// The key namespaces the app uses, with the exact first components the web client sends.
///
/// Feature slices build their keys from these so a typo can never silently create a second cache
/// entry (which is what `useSessionListsPrefetch` warns about: its keys and fetchers mirror the
/// owning hooks *exactly* so in-flight requests dedupe).
public enum QueryKeys {
    public static let feedCollections = QueryKey("feed-collections")
    public static let feedCollectionItems = QueryKey("feed-collection-items")
    public static let contentDetails = QueryKey("content-details")
    public static let contentStatic = QueryKey("content-static")
    public static let castCrew = QueryKey("cast-crew")
    public static let seriesSeasonsVersions = QueryKey("series-seasons-versions")
    public static let search = QueryKey("search")
    public static let searchCollection = QueryKey("search-collection")
    public static let youtubeMetadata = QueryKey("youtube-metadata")
    public static let playlists = QueryKey("playlists")
    public static let favorites = QueryKey("favorites")
    public static let favoriteStatus = QueryKey("favorite-status")
    public static let liveCategories = QueryKey("live-categories")
    public static let epg = QueryKey("epg")
    public static let playlistStatus = QueryKey("playlist-status")
    public static let paymentPlans = QueryKey("payment-plans")
    public static let currentSubscription = QueryKey("current-subscription")
    public static let checkoutSession = QueryKey("checkout-session")
    public static let user = QueryKey("user")
    public static let personCollectionItems = QueryKey("person-collection-items")
    public static let watchProgress = QueryKey("watch-progress")
    public static let contentCounts = QueryKey("content-counts")
    public static let playableFavorite = QueryKey("playable-favorite")
    public static let contentVersions = QueryKey("content-versions")
    public static let defaultVersion = QueryKey("default-version")
    public static let seasons = QueryKey("seasons")
}
