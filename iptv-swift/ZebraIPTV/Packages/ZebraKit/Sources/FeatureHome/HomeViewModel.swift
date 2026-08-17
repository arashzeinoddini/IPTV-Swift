import Foundation
import ZebraCore
import os
import ZebraHero

// MARK: - Hero mode

/// The hero has exactly two modes and the transition between them runs **one way** (S2 §4.2).
public enum HeroMode: Equatable, Sendable {
    /// A call-to-action card, resolved once per appearance from `resolveHomeHeaderCard`.
    case headerCard(HomeHeaderCard)
    /// Movie/series content. `nil` means "nothing focused yet" — the only state that may show a
    /// placeholder.
    case content(HeroSubject?)
    /// A focused **genre** tile. Its own case rather than a `HeroSubject`, because a genre has no
    /// `/minify` endpoint and nothing the content hero draws: no year, no runtime, no rating, no
    /// genres line, no progress. React draws it with a different component for the same reason —
    /// `MainHero` branches on `type === 'genre'` to `GenereHero` (`hero/index.tsx:35-39`), which is
    /// a name, a description and a backdrop.
    case genre(FeedItem)

    public var subject: HeroSubject? {
        guard case let .content(subject) = self else { return nil }
        return subject
    }

    /// The focused genre tile, or `nil`.
    public var genreItem: FeedItem? {
        guard case let .genre(item) = self else { return nil }
        return item
    }

    public var headerCard: HomeHeaderCard? {
        guard case let .headerCard(card) = self else { return nil }
        return card
    }
}

// MARK: - View model

/// Home's state machine: collections, rows, row/collection pagination, and the focus→hero pipeline.
///
/// Everything here is main-actor, because every input is a focus change and every output is a view
/// update. Network work goes through `QueryClient`, which owns freshness, de-duplication and retry —
/// this type never calls `FeedService` except inside a query fetcher.
@MainActor
@Observable
public final class HomeViewModel {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "home")

    // MARK: State

    /// Rows that have something to show, in server order. A row that fails or comes back empty is
    /// **absent** — there is no error row and no empty-state copy, in either app (S2 §3.3).
    public private(set) var rows: [HomeRow] = []
    public private(set) var isLoadingCollections = false
    /// Set only by a failure of the *collections* call. A failing row never surfaces here.
    public private(set) var error: String?
    public private(set) var heroMode: HeroMode = .content(nil)

    /// Resolved once per appearance (S2 §4.2). Kept separately from `heroMode` so the one-way switch to
    /// `.content` cannot lose the fact that a card was due.
    public private(set) var headerCard: HomeHeaderCard = .none
    public private(set) var hasMoreCollections = true
    public private(set) var isLoadingMoreCollections = false

    /// `true` once `appear(snapshot:)` has run. A second appearance is a no-op, which is what makes
    /// "the header card is shown once" hold across a tab switch that does not rebuild the model.
    public private(set) var hasAppeared = false

    /// The open card menu, or `nil`. **The only state the panel needs** — see `CardMenuTarget`.
    public private(set) var cardMenu: CardMenuTarget?

    /// Whether the session is a guest one. Written on every appearance (before the `hasAppeared`
    /// guard, so a mid-session login updates it) and read only by `openCardMenu` — a guest has no
    /// menu at all (`FeedGridItem.tsx:76`).
    public private(set) var isGuest = false

    /// Where focus was when the screen went away.
    ///
    /// Focus-playbook rule 1's restore clause: *"keep the last focused value of the screen's
    /// `@FocusState` in its ViewModel; restore in `.onAppear`."* The screen's `@FocusState` cannot do
    /// this itself — the sidebar wraps its content in `.id(selectionCounter)`
    /// (`SidebarNavigationView.swift:459`), so switching tabs destroys the view and its focus state with
    /// it. Kept here, it survives.
    public private(set) var lastFocus: HomeFocus?

    /// The same fact as `lastFocus`, plus the identities that position stood for.
    ///
    /// `lastFocus` is what the view puts back into its `@FocusState`; this is what decides *whether* it
    /// still may. See `FeedFocusAnchor` for why a position on its own cannot answer that, and
    /// `FeedFocusRestore` for the ladder.
    ///
    /// `nil` when the reported row index was out of range — an anchor with no row identity was never an
    /// anchor. The view guards that case before it ever calls `focusChanged`; a test drives it directly.
    public private(set) var lastFocusAnchor: FeedFocusAnchor?

    /// The rows reduced to the ids `FeedFocusRestore` reads. `displayedItems`, not `items`, because a
    /// Top-10 row only ever shows ten and focus can never be on the eleventh.
    var focusRowSnapshot: [FeedFocusRowSnapshot] {
        rows.map { FeedFocusRowSnapshot(id: $0.id, itemIDs: $0.displayedItems.map(\.id)) }
    }

    // MARK: Dependencies

    private let feed: FeedServiceProtocol
    private let queryClient: QueryClient
    /// Which of the three screens this model drives. Everything that differs between Home, Movies and
    /// Series is derived from it — the wire `type`, whether genre rows exist, and which item kinds a row
    /// may show.
    public let screen: FeedScreenType
    /// The wire `type` parameter for this screen: `nil`, `"movie"` or `"series"`. Stored rather than
    /// computed so the `@Sendable` fetch closures below can capture it by value.
    private let screenType: String?
    /// The genre this screen is filtered to, or `nil`. Public because two things outside the model need
    /// it: the hero, which badges the genre's **name** on the focused title
    /// (`HeroPresentation.genreLine`), and the screen, whose entry-focus rule treats a filtered screen as
    /// an arrival rather than a return (`FeedScreenEntry`).
    public let activeGenre: GenreFilter?
    /// `activeGenre?.id`, stored rather than computed so the `@Sendable` fetch closures below can capture
    /// it by value.
    private let genreId: String?
    /// Shared with the other two screens' models — see `HeaderCardLatch`.
    private let headerCardLatch: HeaderCardLatch
    private let heroDebounce: TimeInterval
    private let sleep: @Sendable (TimeInterval) async -> Void
    /// The card menu's two writes. Optional so a test — or a screen that has no menu — can leave them
    /// out; `openCardMenu` still opens the panel without them, and an action with no service behind it
    /// simply closes, which is the same ending a failed call has.
    private let favorites: FavoritesServiceProtocol?
    private let watchProgress: WatchProgressServiceProtocol?

    /// The debounce + fetch for the hero. Cancelled by every new focus event.
    private var heroTask: Task<Void, Never>?
    /// Guards against a superseded hero fetch committing after a newer one.
    private var heroToken = 0
    /// Outstanding pagination work, awaited by `settle()`.
    private var backgroundTasks: [Task<Void, Never>] = []

    // MARK: Tunables

    /// **200 ms — the shipped tvOS value** (`HomeViewModel.kt:794-796`), not React's 120 ms store write
    /// plus a further 500 ms before fetching. React's two-stage debounce is noticeably laggier and the
    /// owner is used to the shipped feel; declared in S2 §7.
    public nonisolated static let heroFocusDebounce: TimeInterval = 0.2

    /// Collections paginate when the focused **row** index reaches `floor(count * 0.7)`.
    ///
    /// React additionally triggers on scroll with a 2 s throttle. That is deliberately **not** ported:
    /// focus is the only input on a TV, and the double trigger is precisely what makes React need the
    /// throttle (S2 §3.3).
    public nonisolated static let collectionPaginationRatio = 0.7

    public init(
        feed: FeedServiceProtocol,
        queryClient: QueryClient,
        screen: FeedScreenType = .home,
        genre: GenreFilter? = nil,
        headerCardLatch: HeaderCardLatch? = nil,
        favorites: FavoritesServiceProtocol? = nil,
        watchProgress: WatchProgressServiceProtocol? = nil,
        heroDebounce: TimeInterval = HomeViewModel.heroFocusDebounce,
        sleep: @escaping @Sendable (TimeInterval) async -> Void = QueryClient.systemSleep
    ) {
        self.favorites = favorites
        self.watchProgress = watchProgress
        self.feed = feed
        self.queryClient = queryClient
        self.screen = screen
        screenType = screen.wireValue
        activeGenre = genre
        genreId = genre?.id
        // A model with no latch supplied gets its own, so a test — or a fourth screen one day — is
        // isolated by default. The three real screens are handed the one from `FeedGraph`.
        self.headerCardLatch = headerCardLatch ?? HeaderCardLatch()
        self.heroDebounce = heroDebounce
        self.sleep = sleep
    }

    // MARK: - Appearance

    /// Resolves the header card and loads the feed. Idempotent.
    public func appear(snapshot: AuthSnapshot) async {
        // Before the guard, deliberately: a mid-session login (Account, Live TV — the two copies S1c
        // left alive) changes this while the screen is away, and a stale `true` would leave a
        // signed-in user with no card menu until the app relaunched.
        isGuest = snapshot.isGuest

        guard !hasAppeared else { return }
        hasAppeared = true

        headerCard = resolveHomeHeaderCard(snapshot)
        // A `.none` card — or a card already spent on one of the sibling screens — means the hero starts
        // in content mode with nothing focused yet. `headerCard` itself keeps the resolved value either
        // way, so a caller can still ask what *would* have been shown.
        heroMode = headerCard == .none || headerCardLatch.isConsumed
            ? .content(nil)
            : .headerCard(headerCard)

        await load()
    }

    /// The Refresh button's action (S2 §4.5) and the pull-to-refresh equivalent.
    ///
    /// Deliberately does **not** touch `headerCard` or `heroMode`: retrying the feed is not a new
    /// appearance, and bringing the header card back after focus has moved is the one thing §4.2
    /// forbids.
    public func retry() async {
        await load()
    }

    // MARK: - Loading

    private func load() async {
        // **The Favorites screen fetches nothing.** Its rows are the cached favourites list, bucketed by
        // kind — see `loadFavoritesFromCache`. It returns before the invalidation below on purpose: that
        // call marks the very entry this screen reads as stale, which would be a fetch this screen has no
        // intention of making.
        guard !screen.readsFavoritesFromCache else {
            loadFavoritesFromCache()
            return
        }

        // React invalidates these two rows' item caches on mount so a title finished elsewhere
        // disappears from continue-watching immediately. Scoped to those rows: everything else keeps
        // its pages, which is what makes a tab switch back to Home instant.
        invalidateSessionListRows()

        isLoadingCollections = true
        error = nil

        do {
            let paged: PagedQuery<FeedCollection> = try await firstPage(
                key: collectionsKey,
                options: .longLived
            ) { [feed, screenType, genreId] in
                try await feed.collections(
                    page: PageDefaults.initialPageParam,
                    type: screenType,
                    genreId: genreId
                )
            }
            applyCollections(paged)
            isLoadingCollections = false
        } catch {
            isLoadingCollections = false
            self.error = Self.message(for: error)
            Self.logger.error("home collections failed: \(self.error ?? "", privacy: .public)")
            return
        }

        await loadRowsSerially()
    }

    /// Rows load **one at a time**. The shipped app queues them serially
    /// (`startSerialCollectionQueue`) and that is the calmer behavior on a TV: five simultaneous
    /// requests make the first row arrive later than it needs to, and on a slow provider they all
    /// stutter together.
    private func loadRowsSerially() async {
        // Snapshot the ids: a failing row is removed from `rows` as we go.
        for id in rows.map(\.id) {
            guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].items.isEmpty else {
                continue
            }
            await loadFirstItems(rowID: id)
        }
    }

    private func loadFirstItems(rowID: HomeRow.ID) async {
        guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
        let row = rows[index]
        rows[index].isLoading = true

        do {
            let paged: PagedQuery<FeedItem> = try await firstPage(
                key: itemsKey(for: row),
                options: .longLived
            ) { [feed, screenType, genreId] in
                try await feed.items(
                    collectionKey: row.collection.key,
                    page: PageDefaults.initialPageParam,
                    perPage: row.collection.itemsPerPage,
                    type: row.collection.itemsType(screenType: screenType),
                    genreId: genreId
                )
            }
            apply(paged, toRowWithID: rowID)
        } catch {
            // Silently absent — both apps do this. A row that cannot load is not an error the user
            // can act on, and an error row in the middle of a feed breaks vertical navigation.
            Self.logger.debug(
                "home row \(row.collection.key, privacy: .public) dropped: \(Self.message(for: error), privacy: .public)"
            )
            rows.removeAll { $0.id == rowID }
        }
    }

    private func loadMoreItems(rowID: HomeRow.ID) async {
        guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
        let row = rows[index]
        guard !row.isSinglePage, row.hasMore, !row.isLoading else { return }
        rows[index].isLoading = true

        do {
            let paged: PagedQuery<FeedItem> = try await queryClient.fetchNextPage(
                itemsKey(for: row),
                options: .longLived,
                nextPageParam: FeedNextPageRule.items
            ) { [feed, screenType, genreId] requestedPage in
                try await feed.items(
                    collectionKey: row.collection.key,
                    page: requestedPage,
                    perPage: row.collection.itemsPerPage,
                    type: row.collection.itemsType(screenType: screenType),
                    genreId: genreId
                )
            }
            apply(paged, toRowWithID: rowID)
        } catch {
            // Keep what we have; the row simply stops growing.
            if let index = rows.firstIndex(where: { $0.id == rowID }) {
                rows[index].isLoading = false
                rows[index].hasMore = false
            }
        }
    }

    private func loadMoreCollections() async {
        guard hasMoreCollections, !isLoadingMoreCollections, !isLoadingCollections else { return }
        isLoadingMoreCollections = true
        defer { isLoadingMoreCollections = false }

        do {
            let paged: PagedQuery<FeedCollection> = try await queryClient.fetchNextPage(
                collectionsKey,
                options: .longLived,
                nextPageParam: FeedNextPageRule.collections
            ) { [feed, screenType, genreId] requestedPage in
                try await feed.collections(page: requestedPage, type: screenType, genreId: genreId)
            }
            applyCollections(paged)
            await loadRowsSerially()
        } catch {
            hasMoreCollections = false
        }
    }

    // MARK: - Applying results

    /// Every collection the feed returned, in server order — **including** the ones whose row was dropped
    /// for being empty.
    ///
    /// `rows` cannot answer "where does the favorites row go?" once that row has been removed, and a user
    /// with no favourites yet is exactly the user who is about to favour their first title. Kept here so
    /// `FavoritesRowPatch` and `resyncSessionListRows` can put a row back in its own place.
    private var collections: [FeedCollection] = []

    private func applyCollections(_ paged: PagedQuery<FeedCollection>) {
        // **No genre row on Home; genre rows belong to Movies and Series** — owner decision 2026-08-05
        // (S2 §3.2), not an optimization, and *not* what React does: React disables the genre row's item
        // query on all three screens, leaving a permanently empty 0-height row everywhere. The divergence
        // is spelled out on `FeedScreenType.showsGenreRows`.
        let visible = screen.showsGenreRows
            ? paged.items
            : paged.items.filter { !$0.isGenreRow }

        // **Two collections may arrive with the same id, and `ForEach` cannot survive that.**
        //
        // Device log on a genre-filtered feed, 2026-08-06:
        // `ForEach<…HomeRow>: the ID 36 occurs multiple times within the collection, this will give
        // undefined results!` — SwiftUI's own words, and "undefined" here includes focus landing on a row
        // that is not the one on screen, which is the family of bug this screen has been chasing.
        //
        // The server is what sends the duplicate (KI-53); this keeps the first, which is the order the
        // feed intends. Deduplicating here rather than at the decoder is deliberate: a duplicate is
        // legitimate *data* — the same collection can be listed twice — and it is only the identity of a
        // **row** that has to be unique.
        var seenIDs = Set<String>()
        let collections = visible.filter { seenIDs.insert($0.id).inserted }
        self.collections = collections

        var existing = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        rows = collections.map { collection in
            // Keep a row's already-loaded items when a later collections page re-lists it.
            existing.removeValue(forKey: collection.id)
                ?? HomeRow(collection: collection, screen: screen)
        }

        hasMoreCollections = paged.pages.last.flatMap(FeedNextPageRule.collections) != nil
    }

    private func apply(_ paged: PagedQuery<FeedItem>, toRowWithID id: HomeRow.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }

        var row = rows[index]
        row.items = []
        row.append(paged.items)
        row.page = paged.pages.compactMap(\.number).max() ?? paged.pages.count
        row.isLoading = false
        row.hasMore = row.isSinglePage
            ? false
            : paged.pages.last.flatMap(FeedNextPageRule.items) != nil

        guard !row.items.isEmpty else {
            // An empty row renders nothing and is skipped by vertical navigation — so it must not be
            // in `rows` at all, or focus can land on a 0-height row.
            rows.remove(at: index)
            return
        }
        rows[index] = row
    }

    // MARK: - Focus

    /// The single focus entry point. Drives the hero and both paginations.
    ///
    /// Focus-playbook rule 5 keeps network calls out of the *view*: the view reports focus, this model
    /// turns it into intents. Row pagination is focus-driven in both apps, and deliberately not
    /// scroll-driven here (§3.3).
    public func focusChanged(rowIndex: Int, itemIndex: Int, item: FeedItem) {
        lastFocus = .card(rowIndex: rowIndex, itemIndex: itemIndex)
        // Written on **every** focus change, which is what keeps the memory at most one event stale —
        // React does the same, in `FeedGridItem.handleFocus` (`:94`), and for the same reason: by the
        // time Left is pressed on the first card there is no separate "save" step left to forget.
        lastFocusAnchor = rowIndex >= 0 && rowIndex < rows.count
            ? FeedFocusAnchor(
                rowID: rows[rowIndex].id,
                rowIndex: rowIndex,
                itemID: item.id,
                itemIndex: itemIndex
            )
            : nil
        switchHeroToContentIfNeeded()
        scheduleHeroUpdate(for: item)

        if rowIndex < rows.count, rows[rowIndex].shouldPaginate(focusedItemIndex: itemIndex) {
            let id = rows[rowIndex].id
            spawn { [weak self] in await self?.loadMoreItems(rowID: id) }
        }

        if shouldPaginateCollections(focusedRowIndex: rowIndex) {
            spawn { [weak self] in await self?.loadMoreCollections() }
        }
    }

    /// The card focus should return to — on re-entering Home, and on Right from the sidebar.
    ///
    /// Returns `nil` — meaning "fall back to the first ready row" — when the anchor no longer names
    /// anything. The whole rule, and where each rung of it comes from, is in `FeedFocusRestore`; this is
    /// only the translation back into the screen's focus tag.
    ///
    /// Note that the answer is **not** necessarily `lastFocus`: if the remembered item moved inside its
    /// row (a refresh that prepended, a deletion above it) the returned position follows the item, which
    /// is what "come back to the item that was focused before" means.
    public func focusToRestore() -> HomeFocus? {
        guard let position = FeedFocusRestore.resolve(lastFocusAnchor, in: focusRowSnapshot) else {
            return nil
        }
        return .card(rowIndex: position.rowIndex, itemIndex: position.itemIndex)
    }

    /// `floor(count * 0.7)`. Exposed so a test can pin the boundary without driving focus.
    public func shouldPaginateCollections(focusedRowIndex index: Int) -> Bool {
        guard hasMoreCollections, !isLoadingMoreCollections, !isLoadingCollections, !rows.isEmpty else {
            return false
        }
        let threshold = Int((Double(rows.count) * Self.collectionPaginationRatio).rounded(.down))
        return index >= threshold
    }

    /// **The one-way switch.** The moment focus lands on a feed card, movie content takes the hero and
    /// there is no path back to the header card for the lifetime of this model.
    ///
    /// This is the owner's UX decision (S2 §4.2), not an oversight: the card is a one-time prompt, and a
    /// hero that flickered back to "Add a playlist" every time focus left the rows would be noise.
    /// **Do not turn this into a toggle.**
    /// It is latched **across the three screens**, not per screen. React gets that for free: the hero
    /// reads a *global* store, so once `movieDetails` is set anywhere, `MainHero` takes the `ActiveHero`
    /// branch on Home, Movies and Series alike (`components/shared/hero/index.tsx:28-46`). Without the
    /// latch a guest would be prompted three times — once per tab — which is not "shown once".
    private func switchHeroToContentIfNeeded() {
        guard case .headerCard = heroMode else { return }
        heroMode = .content(nil)
        headerCardLatch.consume()
    }

    // MARK: - The card menu (S3)

    /// What `perform(_:)` answers with: the ending, and where focus goes.
    /// What the screen should do with focus once an action finishes.
    ///
    /// Three cases, not an `Optional`. This used to be `HomeFocus?`, and `nil` had grown two
    /// incompatible meanings — *"the feed changed, work it out yourself"* and *"do not touch focus"* —
    /// which the screen could not tell apart. The second appeared as soon as Cancel was allowed to run
    /// while a mutation was in flight: a request that lands after the user has dismissed the panel must
    /// still edit the row, and must **not** move focus a second later.
    public enum CardMenuFocusOutcome: Equatable, Sendable {
        /// Put focus here.
        case move(HomeFocus)
        /// Leave focus exactly where it is. The screen is navigating away, or the user has already
        /// moved on and the request is only now catching up.
        case leaveAlone
        /// There is nothing sensible left to focus — the row, or the feed, is gone. The screen's own
        /// entry rule decides.
        case fallBackToEntryRule
    }

    public struct CardMenuResult: Equatable, Sendable {
        public let outcome: CardMenuOutcome
        /// The card the action was about — the screen needs it to navigate on `.openDetails`.
        public let item: FeedItem
        public let focus: CardMenuFocusOutcome
    }

    /// Opens the menu for a card, if that card has one.
    ///
    /// Silently does nothing when the card has no menu — a guest, a person card, a live channel with no
    /// `streamId`. React reaches the same place by never arming the hold at all
    /// (`enabled: dropdownEnabled`, `FeedGridItem.tsx:230`); here the gesture always fires and the model
    /// declines, which keeps the "when" in one testable place instead of in a view's `if`.
    public func openCardMenu(rowIndex: Int, itemIndex: Int) {
        guard cardMenu == nil, rowIndex >= 0, rowIndex < rows.count else { return }
        let row = rows[rowIndex]
        let items = row.displayedItems
        guard itemIndex >= 0, itemIndex < items.count else { return }

        let item = items[itemIndex]
        let role = CardMenuRowRole(collection: row.collection)
        let menu = CardMenu.resolve(
            item: item,
            row: role,
            status: CardMenuStatusResolver.status(for: item, in: rows),
            isGuest: isGuest
        )
        guard menu.isAvailable else { return }

        cardMenu = CardMenuTarget(
            item: item,
            rowIndex: rowIndex,
            itemIndex: itemIndex,
            role: role,
            menu: menu
        )
    }

    /// Back, or focus leaving. Never runs a mutation.
    public func dismissCardMenu() {
        cardMenu = nil
    }

    /// Runs one menu action and reports what the row should do next.
    ///
    /// Returns `nil` when there is nothing to do — no menu open, or one already mid-flight. React
    /// blocks the second press the same way, by disabling the row while `isPending`
    /// (`FeedGridItemDropdown.tsx:231,243`).
    @discardableResult
    public func perform(_ action: CardMenuAction) async -> CardMenuResult? {
        guard let target = cardMenu else { return nil }
        // Only a **repeat of the running mutation** is refused. Cancel and Details still work while a
        // request is in flight, which is React's behaviour (its two loading flags are per-mutation, so
        // those two rows are never disabled) and the kinder one on a TV: a menu that stops answering
        // entirely because one request is slow leaves the user with nothing to press.
        guard CardMenu.allowsActivation(of: action, whilePending: target.pendingAction) else {
            return nil
        }

        switch action {
        case .details:
            // Focus is deliberately *not* restored: the screen is pushing Details
            // (`FeedGridItem.tsx:261-265` skips the restore for this one action alone).
            cardMenu = nil
            return CardMenuResult(outcome: .openDetails, item: target.item, focus: .leaveAlone)

        case .cancel:
            return close(target, outcome: .dismiss)

        case .toggleFavorite:
            return await toggleFavorite(target)

        case .removeFromContinueWatching:
            return await removeProgress(target)
        }
    }

    private func toggleFavorite(_ target: CardMenuTarget) async -> CardMenuResult {
        guard let favorites, let payload = FavoriteToggleTarget(item: target.item) else {
            return close(target, outcome: .dismiss)
        }

        markBusy(.toggleFavorite)
        do {
            let nowFavorite = try await favorites.toggle(payload)

            // **Patch, do not refetch** — React's `CacheManager.toggleFavorite`. The cache first, so a
            // tab switch or a relaunch agrees with what is about to be on screen…
            patchFavoriteCaches(item: target.item, isFavorite: nowFavorite)
            // …then the acting row (a removal on the favorites row makes the card disappear)…
            let result = close(
                target,
                outcome: CardMenu.outcome(
                    after: .toggleFavorite,
                    row: target.role,
                    succeeded: true,
                    nowFavorite: nowFavorite
                )
            )
            // …and finally the favorites row itself, wherever the toggle came from. Last, because
            // `close` reasons about `target.rowIndex` and this is the step that can move it.
            let change = applyFavoriteToRows(item: target.item, isFavorite: nowFavorite)
            return CardMenuResult(
                outcome: result.outcome,
                item: result.item,
                focus: result.focus.shifted(by: change)
            )
        } catch {
            Self.logger.debug(
                "favorite toggle failed: \(Self.message(for: error), privacy: .public)"
            )
            return close(target, outcome: .dismiss)
        }
    }

    private func removeProgress(_ target: CardMenuTarget) async -> CardMenuResult {
        let watchID = target.menu.watchID

        // **Live is not the same call.** React patches the local "Recently Watched" list first and only
        // notifies the server when an id happens to be known, treating the removal as done either way
        // (`FeedLiveItem.tsx:276-288`). A movie or series instead requires the id and waits for the
        // server (`FeedGridItem.tsx:299-320`). Both are ported as written.
        let isLive = target.item.type == .live

        guard isLive || watchID != nil else {
            // No id and not live: `FeedGridItem.tsx:303-306` closes without calling anything.
            return close(target, outcome: .dismiss)
        }

        markBusy(.removeFromContinueWatching)

        var succeeded = isLive
        if let watchID, let watchProgress {
            do {
                try await watchProgress.deleteProgress(watchID: watchID)
                succeeded = true
            } catch {
                Self.logger.debug(
                    "watch-progress delete failed: \(Self.message(for: error), privacy: .public)"
                )
                // A live removal is still "done": the local list was the point, and React's
                // fire-and-forget mutation has no error branch at all.
            }
        }

        if succeeded {
            // **Patch, do not just invalidate.** This is the half that was missing, and it is why the
            // card came back: the three feed screens share one cached `continue_watching` entry, and
            // `resyncSessionListRows` re-reads it on every return to a screen. An invalidated entry
            // still holds the old items, so the next tab switch put the card straight back.
            patchContinueWatchingCaches(for: target.item)
        }
        return close(
            target,
            outcome: CardMenu.outcome(
                after: .removeFromContinueWatching,
                row: target.role,
                succeeded: succeeded
            )
        )
    }

    /// Rewrites every cached continue-watching row in place — React's
    /// `CacheManager.removeContinueWatching`, step 2 (`cache-manager.ts:660-668`).
    ///
    /// The mirror image of `patchFavoriteCaches`, and it exists for the same reason: the visible row is
    /// corrected in memory by `removeItem`, but the *cache* is what every other feed screen reads and
    /// what `resyncSessionListRows` reads back on the next appearance.
    private func patchContinueWatchingCaches(for item: FeedItem) {
        let matched = queryClient.mutateAll(
            matching: QueryKeys.feedCollectionItems,
            as: PagedQuery<FeedItem>.self,
            where: FeedRowPatch.isContinueWatchingRow
        ) { paged in
            paged = FeedRowPatch.removing(item, from: paged)
        }

        if matched.isEmpty {
            // React's same fallback: nothing cached to patch, so the collections list is marked for a
            // refetch instead (`invalidateFeedCollections`, `cache-manager.ts:666`).
            queryClient.invalidate(prefix: QueryKeys.feedCollections)
        }

        // Step 1 of React's routine blanks the per-title `watch-progress` entry (`:650-658`). Nothing
        // in Swift writes that key yet — S3-Details owns it — so marking it stale is the honest
        // equivalent: whoever adds the query finds no lie left behind.
        queryClient.invalidate(prefix: QueryKeys.watchProgress)

        // The hero draws this item's progress bar from its own cached entry.
        if let tmdbId = item.tmdbId, item.type.minifyPathSegment != nil {
            queryClient.invalidate(prefix: HomeQueryKeys.minify(tmdbId: tmdbId, kind: item.type))
        }
    }

    private func markBusy(_ action: CardMenuAction) {
        cardMenu?.pendingAction = action
    }

    /// Closes the panel, applies the outcome to the rows, and works out where focus lands.
    ///
    /// ## The panel may already be gone
    ///
    /// Cancel stays live while a mutation is in flight, so a user can dismiss the menu and *then* have
    /// the request come back. The row edit still has to happen — the server did the thing — but the
    /// focus move must not: the user has already moved on, and yanking focus a second later is the
    /// worst kind of surprise. `wasStillOpen` is that distinction, and it is why this reads `cardMenu`
    /// before clearing it.
    private func close(_ target: CardMenuTarget, outcome: CardMenuOutcome) -> CardMenuResult {
        let wasStillOpen = cardMenu != nil
        cardMenu = nil

        guard outcome == .removeCardFromRow else {
            // `.dismiss` — back to the card it came from. React waits 100 ms before restoring focus
            // (`FeedGridItem.tsx:262-265`); here the panel is gone by the time the screen writes the
            // tag, so no delay is needed.
            return CardMenuResult(
                outcome: outcome,
                item: target.item,
                focus: wasStillOpen ? .move(target.focus) : .leaveAlone
            )
        }

        let removal = removeItem(target.item, atRow: target.rowIndex)
        guard wasStillOpen else {
            // The row edit happened — the server did it — but the user dismissed the panel while the
            // request was running, so their focus is theirs.
            return CardMenuResult(outcome: outcome, item: target.item, focus: .leaveAlone)
        }
        let next = CardRemovalFocus.next(
            rowIndex: target.rowIndex,
            removedItemIndex: target.itemIndex,
            remainingItemCount: removal.remaining,
            rowCountAfterRemoval: removal.rowCount
        )
        return CardMenuResult(
            outcome: outcome,
            item: target.item,
            focus: next.map(CardMenuFocusOutcome.move) ?? .fallBackToEntryRule
        )
    }

    /// Drops the card from its owning row, and the row itself if that emptied it.
    ///
    /// This is React's `setIsHidden(true)` (`FeedGridItem.tsx:274`) done one layer up. Doing it in the
    /// model rather than in the card matters here in a way it does not on the web: the screen's focus
    /// tags are **positions** (`HomeFocus.card(rowIndex:itemIndex:)`), so a card that hides itself while
    /// the model still counts it would leave every tag after it pointing one place to the left.
    ///
    /// An emptied row is removed for the same reason `HomeViewModel.apply` removes one: a 0-height row
    /// is somewhere focus can land and nothing can be seen.
    private func removeItem(_ item: FeedItem, atRow rowIndex: Int) -> (remaining: Int, rowCount: Int) {
        guard rowIndex >= 0, rowIndex < rows.count else { return (0, rows.count) }

        rows[rowIndex].items.removeAll { $0.id == item.id }
        let remaining = rows[rowIndex].displayedItems.count
        if remaining == 0 {
            rows.remove(at: rowIndex)
        }
        return (remaining, rows.count)
    }

    /// Rewrites every cached favourites row in place — React's `CacheManager.addFavorite` /
    /// `removeFavorite`, step 3 (`cache-manager.ts:447-464`, `:518-528`).
    ///
    /// This replaces the invalidate-and-hope the card menu shipped with. Invalidation kept the stale rows
    /// and marked them for a refetch that only a fresh `load()` would perform — and `load()` runs once per
    /// process (`hasAppeared`), so the favourited film never arrived. React never had the problem because
    /// it patches: the owner's sentence for it is *"we send the request and then, through cache management,
    /// we add the item locally so we don't have to GET again."*
    ///
    /// **One entry serves three screens.** Continue-watching and favorites send no `type` on any of the
    /// three screens (`FeedCollection.itemsType(screenType:)`), so their request — and therefore their
    /// cache key — is byte-identical on Home, Movies and Series. Patching it here is what makes a
    /// favourite added on Movies correct when the owner lands on Home; `resyncSessionListRows()` is what
    /// gets that patched entry back into the other screen's rows.
    ///
    /// Steps 1, 2 and 4 of React's routine have no counterpart to patch yet: the `playable-favorite` flag
    /// and the Favorites *screen* list belong to screens S3-Details and S7 build, and the live-channel
    /// caches to the Lives screen. They are marked stale instead, so whoever writes those screens finds
    /// truthful data rather than a lie this slice left behind.
    private func patchFavoriteCaches(item: FeedItem, isFavorite: Bool) {
        // Moved to `FavoritesCachePatch` so the KMP Live TV screen can call the same code. It had drifted
        // in the only way that matters: Live TV's toggle went through Kotlin, never touched this cache,
        // and a favourited channel was therefore invisible on the Favorites screen — which reads the
        // cache and issues no request of its own.
        FavoritesCachePatch.apply(item: item, isFavorite: isFavorite, queryClient: queryClient)
    }

    /// The visible half of the same patch. See `FavoritesRowPatch`.
    private func applyFavoriteToRows(item: FeedItem, isFavorite: Bool) -> FavoritesRowChange {
        // **On the Favorites screen the rows *are* the favourites list**, and `patchFavoriteCaches` has
        // just rewritten the one entry they are built from. So the repair is a rebuild, not a splice.
        //
        // Splicing would be wrong here rather than merely redundant: `FavoritesRowPatch` finds "the
        // favorites row" with `rows.firstIndex(where: \.collection.isFavorites)`, and this screen has up to
        // three of them. A series would be inserted into *Favorite Movies* simply because that row comes
        // first. Rebuilding puts every card in its own bucket by construction, and — because the toggle
        // already patched the cache — the rebuilt rows are exactly what a fresh visit would show.
        guard !screen.readsFavoritesFromCache else {
            let before = rows.map(\.id)
            loadFavoritesFromCache()
            return .between(before: before, after: rows.map(\.id))
        }

        let outcome = FavoritesRowPatch.apply(
            isFavorite: isFavorite,
            item: item,
            rows: rows,
            collections: collections,
            screen: screen
        )
        rows = outcome.rows
        return outcome.change
    }

    /// Re-reads the two session lists from the shared query cache, without a request.
    ///
    /// Called by `HomeScreen` on a return to a screen that has already appeared. The three feed screens
    /// have three view models but **one** `QueryClient`, and the continue-watching and favorites rows
    /// share one cache entry across all three (see `patchFavoriteCaches`). A favourite toggled on Movies
    /// therefore lands in the entry Home reads — but Home's `rows` were built once and never looked again,
    /// which is the second half of the reported bug: *switch tabs and the old state comes back*.
    ///
    /// React needs nothing here. Its rows are `useQuery` subscriptions, so a patched entry re-renders the
    /// row wherever it is mounted; ours are a stored array, so the re-read has to be explicit.
    ///
    /// Cheap by construction: it decodes at most two cached payloads and issues no network call.
    public func resyncSessionListRows() {
        guard hasAppeared else { return }

        // The Favorites screen's *whole* row list is a session list, so the re-read is the load. This is
        // the path that makes the screen agree with a favourite added on Home a moment earlier — and, going
        // the other way, the path that makes Home agree with an unfavourite performed here, because both
        // screens are re-reading the same patched entry.
        guard !screen.readsFavoritesFromCache else {
            loadFavoritesFromCache()
            return
        }

        for collection in collections where collection.isSinglePage {
            let key = itemsKey(for: collection)
            guard let paged = try? queryClient.cache.value(
                forKey: key,
                as: PagedQuery<FeedItem>.self
            ) else { continue }
            resync(collection, from: paged)
        }
    }

    /// Refetches the two session-list rows from the server, leaving what is on screen alone while it runs.
    ///
    /// `resyncSessionListRows` above re-reads the cache; this asks the provider. Both are needed and they
    /// answer different questions. The cache read catches what *this app* did on another tab — a favourite
    /// toggled on Movies. Only a request catches what happened somewhere else entirely: a title finished on
    /// the phone, progress saved by the web client, an episode the user watched yesterday. Home is where a
    /// user lands after every one of those, so it is where the two lists have to be true.
    ///
    /// **Silent, and that is the whole requirement.** `row.isLoading` is never set, so no row falls back to
    /// its shimmer while this runs; the current cards stay on screen and are replaced only once better ones
    /// arrive. A row that shimmers on every return to Home reads as a screen reloading, and the data is
    /// almost always identical to what was already there. React gets this free — `invalidateQueries` on a
    /// mounted `useQuery` refetches in the background with `isLoading` false and the old `data` still
    /// rendered (`Home.screen.tsx:38-48`, the same two rows by the same predicate) — and ours is a stored
    /// array, so the restraint has to be written down.
    ///
    /// Failures are swallowed for the same reason: the rows already hold the last good answer, and losing
    /// continue-watching because one request timed out is strictly worse than showing it a minute stale.
    ///
    /// Fire-and-forget by design — the caller is on the path to giving the screen its focus, and must not
    /// wait behind a provider. Registered with `spawn` so `settle()` can await it in tests.
    public func refreshSessionListRows() {
        spawn { [weak self] in await self?.reloadSessionListRows() }
    }

    private func reloadSessionListRows() async {
        guard hasAppeared else { return }
        // The Favorites screen has no request to make — its rows *are* the cached list, and the entry it
        // reads is the one this refresh writes on the other screens. See `loadFavoritesFromCache`.
        guard !screen.readsFavoritesFromCache else { return }

        invalidateSessionListRows()

        for collection in collections where collection.isSinglePage {
            do {
                let paged: PagedQuery<FeedItem> = try await firstPage(
                    key: itemsKey(for: collection),
                    options: .longLived
                ) { [feed, screenType, genreId] in
                    try await feed.items(
                        collectionKey: collection.key,
                        page: PageDefaults.initialPageParam,
                        perPage: collection.itemsPerPage,
                        type: collection.itemsType(screenType: screenType),
                        genreId: genreId
                    )
                }
                // `resync`, not `apply`: continue-watching goes empty when the last title is finished and
                // comes back when a new one is started, so the row has to be able to appear and disappear.
                resync(collection, from: paged)
            } catch {
                Self.logger.debug(
                    "session-list refresh for \(collection.key, privacy: .public) failed: \(Self.message(for: error), privacy: .public)"
                )
            }
        }
    }

    /// One session-list row, rebuilt from a cached payload. Creates the row when it had been dropped for
    /// being empty, and removes it again when the cache says it is empty now.
    private func resync(_ collection: FeedCollection, from paged: PagedQuery<FeedItem>) {
        if rows.contains(where: { $0.id == collection.id }) {
            apply(paged, toRowWithID: collection.id)
            return
        }
        var row = HomeRow(collection: collection, screen: screen)
        row.append(paged.items)
        guard !row.items.isEmpty else { return }
        row.page = paged.pages.compactMap(\.number).max() ?? paged.pages.count
        row.hasMore = false
        let index = FavoritesRowPatch.insertionIndex(
            for: collection,
            in: rows,
            collections: collections
        )
        rows.insert(row, at: index)
    }

    // MARK: - The Favorites screen (S7)

    /// Rebuilds the whole screen from the cached favourites list. No request, ever.
    ///
    /// This is the Favorites screen's `load()`, its `resyncSessionListRows()` and its half of
    /// `applyFavoriteToRows()`, all three — which is the point. The screen has exactly one source of truth
    /// (the cached entry), so there is exactly one way to build it, and no path by which two of those three
    /// could disagree.
    ///
    /// Synchronous, because reading and decoding one cached payload is all it does. `isLoadingCollections`
    /// is set to `false` rather than briefly `true`: there is nothing to wait for, and a shimmer that
    /// appears and disappears inside one frame is worse than none.
    private func loadFavoritesFromCache() {
        let items = cachedFavoriteItems()
        collections = FavoritesScreenRows.collections(for: items)
        rows = FavoritesScreenRows.rows(from: items, screen: screen)
        isLoadingCollections = false
        hasMoreCollections = false
        error = nil
    }

    /// Every favourited item the query cache knows about.
    ///
    /// Found by **scanning** rather than by building a key, because the key needs the collection's `key`
    /// (`favorites`, as it happens) and that only arrives with a `GET /v2/feed/home` response this screen
    /// never makes. `FeedRowPatch.isFavoritesRow` is the same predicate `patchFavoriteCaches` writes
    /// through, so this reads exactly the set of entries a toggle keeps up to date — which is what stops
    /// the two from drifting if the server ever renames the row.
    ///
    /// In practice the scan finds one entry
    /// (`feed-collection-items/favorites/infinite/50/none`, confirmed in the device's own
    /// `query-cache.json`). More than one is still handled: the lists are concatenated and
    /// `HomeRow.append` drops the repeats by id.
    ///
    /// Stale entries are read anyway, on purpose. `QueryCache.invalidate` keeps the data and only marks it
    /// for refetch, and this screen makes no refetch — the owner's premise is that Home has already
    /// filled this entry, so the last thing Home saw is the right answer here.
    private func cachedFavoriteItems() -> [FeedItem] {
        queryClient.cache.keys(matching: QueryKeys.feedCollectionItems)
            .filter(FeedRowPatch.isFavoritesRow)
            .compactMap { key in
                try? queryClient.cache.value(forKey: key, as: PagedQuery<FeedItem>.self)
            }
            .flatMap(\.items)
    }

    /// Marks everything a watch-progress write can have invalidated.
    ///
    /// Unlike the favourite path this one still invalidates rather than patches: removing a title from
    /// continue-watching is not one of the two defects this round fixes, and React's own
    /// `removeContinueWatching` patch is a different routine over different entries. The visible row is
    /// still corrected immediately in memory (`removeItem`); the caches are marked stale so the next fetch
    /// is truthful.
    private func invalidateLibraryCaches(for item: FeedItem) {
        queryClient.invalidate(prefix: QueryKeys.watchProgress)
        invalidateSessionListRows()

        // The hero is showing this item's details, progress bar included, from its own cached entry.
        if let tmdbId = item.tmdbId, item.type.minifyPathSegment != nil {
            queryClient.invalidate(prefix: HomeQueryKeys.minify(tmdbId: tmdbId, kind: item.type))
        }
    }

    // MARK: - The hero pipeline

    private func scheduleHeroUpdate(for item: FeedItem) {
        // Live and person cards never write the hero — React agrees by construction (`FeedLiveItem`
        // and `FeedPersonItem` do not touch the hero store). **Genre does**, and used to be excluded
        // here with them: `FeedGenreItem.handleFocus` writes `setGenreDetails({…, type: 'genre'})`
        // behind the same debounce every other card uses (`FeedGenreItem.tsx:93-96`). The gate was
        // `drivesHero`, which really means "has a `/minify` endpoint" — true of the content hero's
        // needs, and the wrong question for a genre, which needs no request at all.
        if item.type == .genre {
            scheduleGenreHero(item)
            return
        }

        guard item.drivesHero, let tmdbId = item.tmdbId else { return }
        // Re-focusing the subject already on screen is not a change.
        if heroMode.subject?.item.id == item.id, heroMode.subject?.details != nil { return }

        heroTask?.cancel()
        heroToken += 1
        let token = heroToken

        heroTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.sleep(self.heroDebounce)
            guard !Task.isCancelled, token == self.heroToken else { return }
            await self.commitHero(item: item, tmdbId: tmdbId, token: token)
        }
    }

    /// A focused genre tile becomes the hero after the same debounce, and with no request.
    ///
    /// Everything the genre hero draws — the name, the description, the backdrop — is already on the
    /// feed item, so there is nothing to fetch and nothing to shimmer through. The debounce is still
    /// here because it is not about the network: it is what stops the hero thrashing while the user
    /// scrubs along a row, and React applies it to the genre tile too.
    private func scheduleGenreHero(_ item: FeedItem) {
        if heroMode.genreItem?.id == item.id { return }

        heroTask?.cancel()
        heroToken += 1
        let token = heroToken

        heroTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.sleep(self.heroDebounce)
            guard !Task.isCancelled, token == self.heroToken else { return }
            // A header card still outranks the feed: the same rule `display` applies to content.
            guard self.heroMode.headerCard == nil else { return }
            self.heroMode = .genre(item)
        }
    }

    private func commitHero(item: FeedItem, tmdbId: Int, token: Int) async {
        let key = HomeQueryKeys.minify(tmdbId: tmdbId, kind: item.type)
        let options = QueryOptions.longLived

        // **Cache hit → render immediately.** No shimmer, no blank, no request.
        if queryClient.cache.isFresh(key, staleTime: options.staleTime),
           let cached = try? queryClient.cache.value(forKey: key, as: MinifyContentDetails.self) {
            display(HeroSubject(item: item, details: cached), token: token)
            return
        }

        // **Cache miss → shimmer, whatever the hero is showing now.**
        //
        // It used to shimmer only when the hero had *nothing*: a hero that already had a subject kept
        // it until the new details landed, on the rule that moving focus must never replace content
        // with a skeleton. What that produced is what the owner filmed — focus lands on a card and for
        // about 0.7 s the hero is still describing the previous one, title, artwork and all. A hero
        // that confidently describes the wrong title is worse than one that says it is loading, and it
        // reads as lag rather than as care.
        //
        // So the shimmer runs during the *shift* too (owner: *"can you show the shimmer while the hero
        // is shifting"*). `.content(nil)` is the state that draws it, and it is the same skeleton a
        // cold start already used, so nothing new is on screen — it just appears in one more place.
        //
        // A cache **hit** returns above and never reaches this, which is the overwhelmingly common
        // case once a row has been walked: the shimmer is for the first visit to a card, not for every
        // visit.
        showShimmerWhileLoading(token: token)

        do {
            let details: MinifyContentDetails = try await queryClient.fetch(
                key,
                options: options
            ) { [feed] in
                try await feed.minify(tmdbId: tmdbId, kind: item.type)
            }
            display(HeroSubject(item: item, details: details), token: token)
        } catch {
            // **A failure must not leave the shimmer running for ever**, and now it always would: the
            // hero is a skeleton by the time we get here, so there is no "whatever it was showing"
            // left to fall back on. The feed item alone fills the layout — title, artwork, type — which
            // is the placeholder §4.3.2 allows, reached only when the request has actually failed.
            display(HeroSubject(item: item, details: nil), token: token)
            Self.logger.debug(
                "hero minify \(tmdbId, privacy: .public) failed: \(Self.message(for: error), privacy: .public)"
            )
        }
    }

    /// Puts the hero into its skeleton while a fetch is in flight.
    ///
    /// Same two guards as `display`, for the same two reasons: a superseded fetch must not blank the
    /// hero a beat after the winner filled it, and a header card owns the hero outright.
    private func showShimmerWhileLoading(token: Int) {
        guard token == heroToken, heroMode.headerCard == nil else { return }
        heroMode = .content(nil)
    }

    /// The only writer of `.content` with a subject. Refuses a stale token so a superseded fetch cannot
    /// win a race.
    private func display(_ subject: HeroSubject, token: Int) {
        guard token == heroToken else { return }
        // `.genre` is allowed through as well as `.content`: moving focus from a genre tile back onto a
        // film has to be able to take the hero back. Only a header card still refuses — it owns the
        // hero until `switchHeroToContentIfNeeded` gives it up.
        guard heroMode.headerCard == nil else { return }
        heroMode = .content(subject)
    }

    // MARK: - Cache

    private var collectionsKey: QueryKey {
        HomeQueryKeys.collections(type: screenType, genreId: genreId)
    }

    private func itemsKey(for row: HomeRow) -> QueryKey {
        itemsKey(for: row.collection)
    }

    /// This screen's cache key for one row's items.
    ///
    /// `genreId` is part of it, and it has to be: on a genre-filtered screen **every** row is requested
    /// with `genre_id` — the single-page ones too, because React passes `genreId` unconditionally while
    /// discarding `type` for those rows (`HomeFeedRow.tsx:66-74`). So the continue-watching list the three
    /// unfiltered screens share (see `patchFavoriteCaches`) is *not* the list a filtered screen shows, and
    /// the key is where that stops being a collision. See `HomeQueryKeys.items`.
    private func itemsKey(for collection: FeedCollection) -> QueryKey {
        HomeQueryKeys.items(
            collectionKey: collection.key,
            perPage: collection.itemsPerPage,
            type: collection.itemsType(screenType: screenType),
            genreId: genreId
        )
    }

    /// Marks every cached continue-watching / favorites row stale, and nothing else.
    ///
    /// Matched on the key's *components* rather than on a known list of rows, because the row keys are
    /// only known after the collections call — and this has to run before it.
    private func invalidateSessionListRows() {
        for key in queryClient.cache.keys(matching: QueryKeys.feedCollectionItems)
        where Self.isSessionListKey(key) {
            queryClient.invalidate(prefix: key)
        }
    }

    static func isSessionListKey(_ key: QueryKey) -> Bool {
        key.components.contains { component in
            let lowered = component.lowercased()
            return FeedRowConventions.singlePageKeyFragments.contains { lowered.contains($0) }
        }
    }

    /// Page 1 through `QueryClient.fetch` rather than `fetchNextPage`.
    ///
    /// The difference matters: `fetch` returns a **fresh** cached `PagedQuery` untouched (so a warm
    /// Home renders every page it had, with no request), and on a stale or invalidated entry it
    /// *replaces* the value with a single-page query. `fetchNextPage` would instead see the cached
    /// pages and ask the server for page *2* — which is exactly wrong for a first load.
    private func firstPage<Item: Codable & Sendable>(
        key: QueryKey,
        options: QueryOptions,
        fetch: @escaping @Sendable () async throws -> Page<Item>
    ) async throws -> PagedQuery<Item> {
        try await queryClient.fetch(key, options: options) {
            var paged = PagedQuery<Item>()
            paged.append(try await fetch())
            return paged
        }
    }

    // MARK: - Test seams

    /// Awaits the debounced hero update and any outstanding pagination work.
    ///
    /// A test seam, and honest about it: the alternative is sprinkling sleeps through the tests, which
    /// makes them slow and flaky. Production code never calls this.
    public func settle() async {
        await heroTask?.value
        let pending = backgroundTasks
        backgroundTasks = []
        for task in pending { await task.value }
    }

    private func spawn(_ operation: @escaping @Sendable () async -> Void) {
        backgroundTasks.append(Task { @MainActor in await operation() })
    }

    private static func message(for error: Error) -> String {
        if let apiError = error as? APIError { return apiError.message }
        if case FeedServiceError.unsuccessful(let message) = error {
            return message ?? APIError.fallbackMessage
        }
        return error.localizedDescription
    }
}
