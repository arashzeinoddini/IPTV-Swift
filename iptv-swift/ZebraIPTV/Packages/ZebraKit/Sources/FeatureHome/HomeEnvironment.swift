import Foundation
import ZebraCore

// MARK: - The shared half

/// Everything Home, Movies and Series share: one HTTP client, one feed service, one query cache, one
/// session reader, one header-card latch.
///
/// ## Why this is shared, and why that is a declared deviation
///
/// `SWIFT_ARCHITECTURE`'s rule is "initializer injection; app-level deps arrive via `AppEnvironment` in
/// the SwiftUI environment. No DI frameworks, **no new singletons**." This type breaks the last clause,
/// on purpose, for a reason that dies with S11:
///
/// * The app target has **no `QueryClient` and no `APIClient` instance** to inject (verified: zero
///   references outside `tvOSApp.swift:69`, where one is built inline and handed only to `AuthService`).
/// * S2's brief permitted exactly one change under `appleApp/` — the sidebar's `.home` case; this slice
///   adds `.movies` and `.seriesTvShows` — so there is nowhere to put an `.environment(…)` call.
/// * `SidebarNavigationView`'s content is wrapped in `.id(navigationViewModel.selectionCounter)`, so
///   **every tab switch destroys and recreates the selected page.** A per-view `QueryClient` would start
///   cold on every return, defeating "cache hit → instant hero" (S2 §4.3.2), and a per-view view model
///   would show the header card again after every tab switch.
///
/// ## Why one cache serves three screens
///
/// The brief's worry — "they must not share a query cache namespace or one screen's rows will answer
/// another's" — is answered by the **keys**, not by three caches, and the keys were checked against
/// React rather than assumed:
///
/// * `HomeQueryKeys.collections(type:genreId:)` carries the screen's wire type, so the three collection
///   lists are three entries.
/// * `HomeQueryKeys.items(collectionKey:perPage:type:)` carries it too, so an ordinary row is per screen.
/// * The **single-page rows deliberately collide**: continue-watching and favorites send no `type` on any
///   screen (`FeedCollection.itemsType(screen:)`, React `HomeFeedRow.tsx:72`), so the request is
///   byte-identical and one cached list is the correct answer for all three. React relies on exactly this
///   — `useSessionListsPrefetch.ts:84-95` warms that one entry on purpose. The per-screen narrowing
///   happens after the fetch, in `HomeRow.accepts`.
/// * `minify` is keyed by tmdbId, and a title's details do not change with the tab you found it in.
///
/// Three caches would instead mean three copies of the same continue-watching list, three cold starts,
/// and — because `FileQueryPersister` writes one `query-cache.json` — three writers racing over one file.
///
/// **What S11 should do:** build one of these in `tvOSApp`, publish it in the environment, drop `shared`,
/// and pass the three `HomeEnvironment`s in. Everything here is already initializer-injectable for exactly
/// that; the split into graph + per-screen facade is the shape S11 wants, not extra work for it.
///
/// The half of that which could not wait has happened: the session is the store's, handed over by `boot()`
/// through `adopt(session:)`, because reading the Keychain blob after boot meant missing every in-memory
/// patch — see `adopt` and `FeedGraphSessionSourceTests`. `PersistedSessionReader` survives only to seed
/// the cache identity in `init`, where there is no store yet and the blob is the right answer.
@MainActor
public final class FeedGraph {

    /// The process-wide instance the sidebar's three feed tabs use. See the type doc.
    public static let shared = FeedGraph()

    public let feed: FeedServiceProtocol
    /// The card menu's two writes (S3). On the same `APIClient` as `feed`, so they share its bearer
    /// token and its error normalization; stateless, so one instance serves all three screens.
    public let favorites: FavoritesServiceProtocol
    public let watchProgress: WatchProgressServiceProtocol
    /// **Details' services live here too, and that is the point** (S7 §3.6/§3.7).
    ///
    /// Details reads playability, favourites and watch progress out of *this* graph's `QueryClient` —
    /// the same entries Home fills and `SessionListsPrefetch` warms — and its favourite toggle patches
    /// the same rows. A second graph would mean a second cache, and Details would then be correct only
    /// about titles it had fetched itself. `FeatureDetails` cannot reach `FeatureHome`, so the *screen*
    /// takes both by initializer; this is where the app-target wiring gets them from.
    public let content: ContentServiceProtocol
    /// The Person screen's two endpoints, on the same `APIClient` for the same reason `content` is —
    /// a credit list is reached *from* Details, and both read the one `QueryClient`.
    public let person: PersonServiceProtocol
    /// Payment. On the same `APIClient` — its endpoints are `/v1`, but the host and the bearer token
    /// are the same, and the client bakes only the host into its base URL.
    public let payment: PaymentServiceProtocol
    public let playlists: PlaylistsServiceProtocol
    public let liveTV: LiveTVServiceProtocol
    public let search: SearchServiceProtocol
    /// The user's own Xtream provider — stateless, and deliberately **not** on the same `APIClient`:
    /// it builds a token-free one per call, because our bearer token must never reach a host the user
    /// typed in.
    public let providerSeries: ProviderSeriesServiceProtocol = ProviderSeriesService()
    public let youtube: YouTubeMetadataServiceProtocol = YouTubeMetadataService()
    public let queryClient: QueryClient
    /// Shared by the three view models, so the header card is shown once per session and not once per tab.
    public let headerCardLatch = HeaderCardLatch()

    private let tokenRelay: AuthTokenRelay
    private let sessionReader: PersistedSessionReader

    /// **The live session, once there is one.**
    ///
    /// `init` runs before `boot()`, so at that moment the persisted blob is the only truth there is — and
    /// seeding the cache identity from it is the whole of **KI-41**. From `adopt(session:)` onwards the
    /// store is the truth, and it is not the same truth: `updateSelectedPlaylist` patches memory and never
    /// writes (faithfully — React's `updateSelectedPlaylist` calls `set` with no save, unlike its
    /// `setSelectedPlaylist`), and it is the only writer of the hourly provider-expiry refresh. Reading
    /// disk after boot meant `resolveHomeHeaderCard` judged `playlistExpired` from the `expireAt` the
    /// backend recorded at sync time and never saw the provider's live answer.
    private var session: SessionStore?
    private var didRestoreCache = false
    /// Rebuilt on a session change, because its once-per-session guard belongs to the session.
    private var sessionListsPrefetch: SessionListsPrefetch?

    public init(
        configuration: APIConfiguration = .default,
        sessionReader: PersistedSessionReader = PersistedSessionReader(),
        persister: any QueryPersister = FileQueryPersister()
    ) {
        self.sessionReader = sessionReader

        let relay = AuthTokenRelay()
        tokenRelay = relay

        let client = APIClient(configuration: configuration, tokenProvider: relay.provider)
        feed = FeedService(client: client)
        favorites = FavoritesService(client: client)
        watchProgress = WatchProgressService(client: client)
        content = ContentService(client: client)
        person = PersonService(client: client)
        payment = PaymentService(client: client)
        playlists = PlaylistsService(client: client)
        liveTV = LiveTVService(client: client)
        search = SearchService(client: client)

        // The identity is seeded here, not discovered on the first `refreshToken()`: starting at
        // `.noSession` and flipping to the real one would make the first appearance look like a session
        // change and throw away the snapshot the previous launch wrote (**KI-41**).
        queryClient = QueryClient(
            cache: QueryCache(),
            persister: persister,
            session: SessionCacheIdentity(token: sessionReader.token())
        )
    }

    /// Pushes the current bearer token into the relay `APIClient` reads, and re-scopes the query cache
    /// when that token belongs to a different session than the one that filled it.
    ///
    /// Called from `HomeScreen`'s `.task`, i.e. on every appearance of any of the three screens: a
    /// mid-session login (Account, Live TV — the two copies S1c left alive, KI-39) can change the token
    /// while they are all off screen. Until **KI-41** this swapped the token and left the cache alone, so
    /// the previous session's rows — a guest's six public collections, in the reported case — stayed on
    /// screen behind an authenticated client. `adoptSession` is a no-op when nothing changed, which is
    /// every appearance but the one that matters.
    /// Hands the graph the session `tvOSApp` composed. Called once, from `boot()`, after
    /// `loadSession()` — so the store already holds whatever the previous launch left.
    public func adopt(session: SessionStore) {
        self.session = session
        refreshToken()
    }

    public func refreshToken() {
        let token = session?.token ?? sessionReader.token()
        tokenRelay.set(token)
        if queryClient.adoptSession(SessionCacheIdentity(token: token)) {
            // The new session has its own snapshot to restore (or none at all); the once-per-process
            // guard belongs to the session, not to the process.
            didRestoreCache = false
            sessionListsPrefetch = nil
        }
    }

    /// The six booleans `resolveHomeHeaderCard` needs.
    ///
    /// **Once `adopt(session:)` has run this is the store's own answer**, which means `isGuest` is the real
    /// flag rather than an inference. Before then — `FeedGraph.init`, pre-`boot()` — it falls back to the
    /// blob, where the guest flag has to be inferred from the absence of a persisted session
    /// (`PersistedSessionReader.inferredIsGuest`), because a guest login deliberately skips persistence and
    /// `EnvironmentValues.authGate` lives in `FeatureAuth`, which a feature target may not depend on.
    public func authSnapshot() -> AuthSnapshot {
        session?.authSnapshot() ?? sessionReader.authSnapshot()
    }

    /// Loads the disk snapshot once per process, so a cold launch still gets a warm hero.
    ///
    /// Idempotent: a second call is a no-op, because restoring twice would overwrite whatever this
    /// session has fetched since with the older on-disk copy. Shared across the three screens, so
    /// whichever one the user opens first pays for it and the other two are warm.
    public func restoreCacheIfNeeded() async {
        guard !didRestoreCache else { return }
        didRestoreCache = true
        await queryClient.restoreFromPersistence()
        warmSessionLists()
    }

    /// React's `useSessionListsPrefetch`, mounted once per session (S7 §3.8).
    ///
    /// **This is what makes Details correct off the Home path.** The hero's progress bar and the Play
    /// button's `Resume …` are read from the continue-watching row in this cache; without warming it,
    /// a title opened from Search or from More Like This would show neither until the user had visited
    /// Home. Detached, because nothing on screen waits for it, and after the disk restore, because the
    /// restore usually makes it a no-op.
    ///
    /// It lives here rather than in `FeatureDetails` for the reason its doc comment gives: Details only
    /// *reads* what this warms, and the graph is what owns the cache.
    /// Warm the two session lists **now**, without waiting for a feed screen to appear.
    ///
    /// ⚠️ **The prefetch used to be reachable only from `restoreCacheIfNeeded`**, which only `HomeScreen`
    /// and `FavoritesScreen` call. So the component whose whole purpose is *"screens that never load the
    /// home rows still know"* was itself gated behind the home rows. It worked on a cold launch because
    /// the first screen is Home; it did nothing after a mid-session login, which is when the cache has
    /// just been dropped and the user is somewhere else entirely.
    ///
    /// The app calls this after a login. Cheap by construction: `SessionListsPrefetch` runs once per
    /// instance, the instance is replaced only when the session identity changes, and every request it
    /// makes goes through `prefetch`, which returns a fresh cached entry without asking.
    public func warmSessionListsNow() {
        warmSessionLists()
    }

    private func warmSessionLists() {
        guard sessionListsPrefetch == nil else { return }
        // Read here rather than inside `rowKey`: that closure is `@Sendable`, and reaching a main-actor
        // static from it is a warning today and an error under the Swift 6 language mode.
        let perPage = SessionListsPrefetch.perPage
        let prefetch = SessionListsPrefetch(
            queryClient: queryClient,
            feed: feed,
            collectionsKey: HomeQueryKeys.collections(type: nil, genreId: nil),
            rowKey: { key in
                HomeQueryKeys.items(collectionKey: key, perPage: perPage, type: nil)
            }
        )
        sessionListsPrefetch = prefetch
        Task { [snapshot = authSnapshot()] in await prefetch.run(snapshot: snapshot) }
    }
}

// MARK: - The per-screen half

/// One feed screen's dependencies: the shared `FeedGraph`, plus the one view model that belongs to this
/// screen alone.
///
/// Home, Movies and Series are the same `HomeScreen` over three of these. What is *not* shared is exactly
/// what must not be: `rows`, `heroMode`, `lastFocus`, pagination state and `hasAppeared` are per screen,
/// or switching tabs would hand Movies the rows Home just fetched.
@MainActor
public final class HomeEnvironment {

    /// Home. Named `shared` because that is what `HomeScreen`'s default argument reaches for and what the
    /// sidebar's `.home` case has always used.
    public static let shared = HomeEnvironment(screen: .home)
    /// Movies — the same screen with `type=movie`.
    public static let movies = HomeEnvironment(screen: .movies)
    /// Series / TV Shows — the same screen with `type=series`.
    public static let series = HomeEnvironment(screen: .series)
    /// Favorites — the same screen again, over the favourites list **already in this graph's cache**
    /// (S7). It shares the graph precisely so that it does: the entry Home fills is the entry this reads,
    /// and the `favorites` service it toggles through is the one whose patches land there.
    ///
    /// It is the clearest vindication of the shared-graph decision above. Three caches would have meant
    /// this screen either refetching a list it already had or showing a different one from Home's.
    public static let favorites = HomeEnvironment(screen: .favorites)

    /// The genre-filtered screen the user is currently inside, if any.
    ///
    /// **One at a time, replaced rather than accumulated.** The shipped navigation shell shows exactly one
    /// pushed screen — `SidebarNavigationView` renders `navigationState.current` — so a second entry would
    /// only ever be a leak. Backing out of a nested genre and into the previous one rebuilds it, which
    /// costs nothing: the rebuilt model's first `load()` finds every page still fresh in the shared
    /// `QueryClient` and issues no request.
    ///
    /// Held at all only so that SwiftUI re-evaluating the overlay mid-visit does not reset the screen
    /// underneath the user — the same reason the four screens above are stored.
    private static var currentGenreScreen: (key: GenreScreenKey, environment: HomeEnvironment)?

    private struct GenreScreenKey: Hashable {
        let screen: FeedScreenType
        let genreID: String
    }

    /// Home, Movies or Series **narrowed to one genre** — React's `push({ name: current.name, params: {
    /// genreId, genreName } })` (`FeedGenreItem.tsx:111-117`), which re-enters the same screen with the
    /// filter applied to `GET /v2/feed/home` and to every row beneath it.
    ///
    /// The screen keeps the tab's own wire `type`: React pushes `current.name`, so a genre chosen on
    /// Movies stays a Movies screen (`Movies.screen.tsx:14-17` passes both `type` and `genreId` on).
    ///
    /// Shares the one `FeedGraph`, so the filtered feed is fetched with the same client and cached in the
    /// same store as the unfiltered one — kept apart by the key, not by a second cache
    /// (`HomeQueryKeys.items`).
    public static func genre(_ filter: GenreFilter, on screen: FeedScreenType) -> HomeEnvironment {
        let key = GenreScreenKey(screen: screen, genreID: filter.id)
        if let current = currentGenreScreen, current.key == key { return current.environment }
        let environment = HomeEnvironment(screen: screen, genre: filter)
        currentGenreScreen = (key, environment)
        return environment
    }

    public let screen: FeedScreenType
    /// One view model for the life of the process, so this screen's state survives a tab switch.
    public let viewModel: HomeViewModel

    private let graph: FeedGraph

    public var feed: FeedServiceProtocol { graph.feed }
    public var queryClient: QueryClient { graph.queryClient }

    /// - Parameters:
    ///   - screen: which feed screen this is.
    ///   - graph: `nil` uses the process-wide graph — see `FeedGraph`'s note on why it is shared. It is an
    ///     optional rather than a defaulted value because a default argument is evaluated outside this
    ///     type's actor, where `FeedGraph.shared` is unreachable.
    ///   - genre: set when the screen is filtered to one genre. Supplied by `genre(_:on:)`, which is
    ///     what a press on a genre card reaches (`FeedSelection`); every request this screen makes then
    ///     carries `genre_id`, its cache entries are keyed apart from the unfiltered screen's, and its
    ///     hero badges the genre's name on the focused title.
    public init(screen: FeedScreenType, graph: FeedGraph? = nil, genre: GenreFilter? = nil) {
        let graph = graph ?? .shared
        self.graph = graph
        self.screen = screen
        viewModel = HomeViewModel(
            feed: graph.feed,
            queryClient: graph.queryClient,
            screen: screen,
            genre: genre,
            headerCardLatch: graph.headerCardLatch,
            favorites: graph.favorites,
            watchProgress: graph.watchProgress
        )
    }

    public func refreshToken() { graph.refreshToken() }

    /// The last snapshot `authSnapshot()` answered, or `nil` before the first call.
    ///
    /// It exists because the sidebar wraps its content in `.id(selectionCounter)`, so **every tab switch
    /// destroys and recreates the page** — and with it any `@State` that was holding the session. The
    /// Favorites screen decides between its feed and its four empty states from that value, so without a
    /// seed it would spend the first frame of every return in `.loading` and paint a black rectangle over
    /// a screen it already knows the contents of. The view model survives the recreation and so does this.
    ///
    /// Only ever a *seed*: the screen still reads the live value in its `.task`, so a mid-session login
    /// changes what it shows on the same appearance.
    public private(set) var lastAuthSnapshot: AuthSnapshot?

    public func authSnapshot() -> AuthSnapshot {
        let snapshot = graph.authSnapshot()
        lastAuthSnapshot = snapshot
        return snapshot
    }

    public func restoreCacheIfNeeded() async { await graph.restoreCacheIfNeeded() }

    public func warmSessionListsNow() { graph.warmSessionListsNow() }
}
