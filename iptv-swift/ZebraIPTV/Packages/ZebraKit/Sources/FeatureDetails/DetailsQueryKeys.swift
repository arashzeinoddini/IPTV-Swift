import Foundation
import ZebraCore

/// Details' cache keys, and their freshness policy (S7 §5.3).
///
/// **Every id goes in as an `Int` rendered by one function.** React keys the same title with
/// `String(tmdbId)` in one query and `parseInt(tmdbId)` in another on the same screen, which is what
/// breaks its select-version patch (**KI-43**). `QueryKey` components are all `String` by construction,
/// so the mismatch cannot happen here — but going through these functions is what keeps it that way.
public enum DetailsQueryKeys {
    static let base = QueryKey("details")

    public static func staticData(kind: ContentKind, tmdbId: Int) -> QueryKey {
        base.appending("static", kind.rawValue, String(tmdbId))
    }

    public static func versions(kind: ContentKind, tmdbId: Int) -> QueryKey {
        base.appending("versions", kind.rawValue, String(tmdbId))
    }

    /// **The merged result**, not the TMDB half — the merge runs inside the query function, exactly as
    /// React's does (`useGetSeriesSeasonsVersionsQuery.ts:410`), so what is cached is what the screen
    /// renders. All three components are what makes it re-run: a version switch changes `seriesId`, a
    /// playlist switch changes `providerUrl`.
    public static func seasons(tmdbId: Int, seriesId: Int, providerUrl: String) -> QueryKey {
        base.appending("seasons", String(tmdbId), String(seriesId), providerUrl)
    }

    public static func castCrew(kind: ContentKind, tmdbId: Int) -> QueryKey {
        base.appending("castCrew", kind.rawValue, String(tmdbId))
    }

    public static func similar(kind: ContentKind, tmdbId: Int) -> QueryKey {
        base.appending("similar", kind.rawValue, String(tmdbId))
    }

    public static func trailerMetadata(url: String) -> QueryKey {
        QueryKeys.youtubeMetadata.appending(url)
    }

    /// 24 h / 24 h, and **no refetch of any kind** — React's options on all three Phase-1/2 queries
    /// (`useDetailsContent.ts:61-71`, `useGetSeriesSeasonsVersionsQuery.ts:426-430`).
    ///
    /// ⚠️ One consequence worth stating (S7 §5.4): a provider that gains episodes during the day will not
    /// show them until the entry ages out, *including* after a return from the player. Both apps behave
    /// this way. Kept.
    /// `QueryOptions.longLived` is already exactly this; the alias exists so a reader of this file can
    /// see the policy without opening another one.
    public static let dayLong = QueryOptions.longLived
}
