import Foundation

/// Which of the three feed screens is asking.
///
/// Home, Movies and Series are **one screen with one flag** — in React literally so: `Movies.screen.tsx`
/// and `Series.screen.tsx` are 21- and 14-line files that render `<HomeScreen params={{ type: … }} />`
/// (`app/movies/Movies.screen.tsx:12-19`, `app/series/Series.screen.tsx:12-13`). Everything that differs
/// between the three is derived from that one value, and this type is where those derivations live so a
/// screen never has to spell `"movie"` itself.
///
/// The wire values are **singular** and `series` is *not* `tv`; both were verified against the React call
/// sites rather than guessed.
public enum FeedScreenType: String, Sendable, Equatable, CaseIterable {
    case home
    case movies
    case series
    /// The Favorites screen — **the same screen again, over a list it does not fetch**.
    ///
    /// S7. The owner's framing is the design: *"this page reads all its data from the cache, because
    /// we've cached all the favourites from Home, and it never happens that the user opens the favorites
    /// page before the home page."* So this case is not a fourth feed *request*; it is a fourth reader of
    /// the one `feed-collection-items/favorites/infinite/50/none` entry the three feed screens already
    /// share, split into rows by kind. See `FavoritesScreenRows` and `readsFavoritesFromCache`.
    case favorites

    /// The `type` query parameter for `GET /v2/feed/home` and `GET /v2/feed/home/{key}`.
    ///
    /// Home sends **nothing at all**: its route gets no params, `params?.type` is `undefined`, and axios
    /// drops undefined values (`useGetFeedCollectionsQuery.ts:54-58`, `axiosClient.tsx:29-31`). `nil` here
    /// reaches `FeedService.appendIfPresent`, which omits the key — the same wire result.
    ///
    /// Favorites is `nil` for a different reason: it **makes no feed request at all**
    /// (`readsFavoritesFromCache`), so there is no wire value to be right or wrong. It deliberately does
    /// *not* invent a distinct string to keep its cache keys apart from Home's, because it writes no cache
    /// entries either — inventing a wire type nobody sends would be a lie in the one place a reader looks
    /// to find out what goes on the wire.
    public var wireValue: String? {
        switch self {
        case .home, .favorites: nil
        case .movies: "movie"
        case .series: "series"
        }
    }

    /// Whether this screen's rows come from the query cache instead of from `GET /v2/feed/home`.
    ///
    /// True for Favorites alone. It is the single gate on every "Favorites is different" branch, so the
    /// answer to *"what does the Favorites screen do differently?"* is one `grep`.
    public var readsFavoritesFromCache: Bool { self == .favorites }

    /// Whether a **session-list** row (continue-watching, favorites) on this screen may show a live
    /// channel.
    ///
    /// The three feed screens say no — owner, 2026-08-06: *"live items are never shown on Home, on the
    /// series page, or on the movies page"* — and React agrees by construction, since its `typesToShow`
    /// never contains `live` on any of them (`Home.screen.tsx:318-323`).
    ///
    /// **The Favorites screen says yes, and that is React's behaviour, not an assumption.**
    /// `Favorites.screen.tsx:109-130` builds a third collection, `favorites-live`, named *"Favorite Live
    /// TV"*, from `data.results.data.live`. The favourites list the owner keeps is cross-type — the
    /// device's own persisted cache holds `{movie: 3, series: 1, live: 1}` in that one entry — and a
    /// favourites *screen* is the one place a channel the user saved belongs.
    ///
    /// ⚠️ The **shipped tvOS** Favorites disagrees: `ContentFeedView.favoritesFeedSections`
    /// (`:2534-2596`) builds only `favorites_movies` and `favorites_series` and closes with
    /// *"Favorites page: only movies and series (no live, no person sections)"*, and
    /// `FavoritesContentView.swift:169` decides emptiness from movies+series alone. Ground rule 4 puts
    /// behaviour with React and implementation with tvOS, so the live row is restored and the tvOS
    /// omission is recorded here rather than silently copied.
    public var allowsLiveInSessionLists: Bool { self == .favorites }

    /// Whether a genre **row** is rendered.
    ///
    /// **Owner decision, 2026-08-05 (S2 §3.2): genre rows belong to Movies and Series, not to Home.**
    ///
    /// ⚠️ This is a *deliberate divergence from React*, recorded rather than silently adopted. React
    /// suppresses the genre row on **all three** screens: `HomeFeedRow.tsx:54` computes
    /// `isGenre = collection.name.includes('genre')` and `:58` sets `shouldEnableQuery = !isGenre`, which
    /// disables the item query for every screen, leaving a permanently-empty 0-height row. Nothing in
    /// either wrapper file makes Movies or Series behave differently. The owner's decision is that the
    /// row *should* appear there, so on Movies and Series we create the row and fetch it; if the server
    /// returns nothing for a genre collection, the row is dropped by the normal empty-row path and the
    /// screen looks exactly like React's.
    ///
    /// Favorites has no genre row for a simpler reason than either: its rows are built from a list of
    /// favourited titles, and a genre is not something the user can favourite (`CardMenu.isEnabled`).
    public var showsGenreRows: Bool { self == .movies || self == .series }

    /// The item kinds a row on this screen may display, or `nil` for "no client-side filter".
    ///
    /// This is React's `typesToShow` (`Home.screen.tsx:318-323`):
    ///
    /// ```ts
    /// params?.type === 'movie'  ? ['movie', 'genre']
    ///   : params?.type === 'series' ? ['series', 'genre']
    ///   : ['movie', 'series', 'genre']
    /// ```
    ///
    /// applied to every row's fetched items (`HomeFeedRow.tsx:78-81`). It is the **only** thing that makes
    /// a Movies screen's continue-watching row show movies: the server is never told the type for that row
    /// (see `FeedCollection.itemsType(screen:)`), so the narrowing has to happen here.
    ///
    /// Home returns `nil` rather than React's `[movie, series, genre]`, and that is deliberate: React's
    /// set would also drop `person` cards and any live card on an *ordinary* row, which is behaviour Home
    /// has today. Home's exclusions — live channels in the continue-watching **and favorites** rows —
    /// stay where the owner put them, in `HomeRow.accepts`.
    ///
    /// Favorites is the one screen that names its set **in order to widen it**: `[.movie, .series, .live]`
    /// is React's three collections exactly (`Favorites.screen.tsx:71`, `:90`, `:109`), and the two kinds
    /// it leaves out are the two React leaves out — `person`, excluded in as many words at `:132`
    /// (*"Person favorites are not included as GridRow doesn't support person type"*), and `genre`, which
    /// cannot be favourited at all.
    public var acceptedItemKinds: Set<FeedItemKind>? {
        switch self {
        case .home: nil
        case .movies: [.movie, .genre]
        case .series: [.series, .genre]
        case .favorites: [.movie, .series, .live]
        }
    }
}
