import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

/// Home.
///
/// ## Layout (S2 §4.1)
///
/// A fixed hero band at the top with the rows scrolling beneath it — the shipped structure, where a
/// literal `Color.clear.frame(height: 400)` sits *outside* the vertical `ScrollView`
/// (`ContentFeedView.swift:1571`). The hero is drawn in a `ZStack` behind and above that band rather than
/// inside the scroll view, which is what makes it look pinned without any scroll-offset arithmetic.
///
/// "Beneath" means **clipped to their own region**, which the spec left implicit and S2 got wrong: the
/// rows' scroll view keeps its default clip, so no card ever paints inside the hero's 400 pt band at any
/// scroll offset. `PosterRow` reserves the room a focused card grows into, so that clip costs nothing.
///
/// Horizontal movement inside a row and vertical movement between rows both come from the focus engine.
/// There is **no `ScrollViewReader.scrollTo` on focus change** anywhere in this file: the shipped row
/// deliberately avoids combining a programmatic scroll with the focus engine (the T1.5f finding that
/// closed Focus-lab Q5), and tvOS already brings focused content into view.
///
/// ## What the host supplies
///
/// The package cannot reach the app's types, so three seams are parameters:
///
/// * `detailDestination` — Details is an app-target view over a KMP model; the host builds it.
/// * `onHeaderCardAction` — the CTA's route (playlists, plan chooser) belongs to the app's navigation.
/// * `onGenreSelected` — a genre card re-enters this screen filtered; the push is the shell's.
/// * `rankBadge` — the Top-10 numerals `g1`…`g10` live in the app's asset catalog.
/// * `defaultHeroBackdrop` — the header card's backdrop, likewise in the app's asset catalog.
@MainActor
public struct HomeScreen<Detail: View>: View {
    @FocusState private var focus: HomeFocus?
    @Environment(\.contentFocusReporter) private var contentFocusReporter

    /// **Whether this view instance has already placed focus once** — which is the difference between an
    /// arrival and a return, and the only reliable way to tell them apart here.
    ///
    /// `@State`'s initial value belongs to the view's *identity*, so this is `false` exactly when SwiftUI has
    /// built a new screen. The shell builds one on every sidebar press — its content is wrapped in
    /// `.id(navigationViewModel.selectionCounter)` and `selectItem` bumps that counter unconditionally
    /// (`NavigationViewModel.swift:81`) — and pushing or popping a genre swaps the branch as well. Details
    /// is the case this must *not* mistake for one: a `navigationDestination` leaves this screen built, so
    /// `.task` runs again on the way back with the flag already true.
    @State private var hasTakenEntryFocus = false

    private let environment: HomeEnvironment
    /// Bumped by the host when Right is pressed in the sidebar
    /// (`NavigationViewModel.contentResumeFocusRequest`). **Every other content screen in the app already
    /// answers this counter** — `ContentFeedView.swift:590`, `AccountContentView.swift:137`,
    /// `LiveTVPageView.swift:426` — so Home joining it is the shipped contract rather than a new one, and
    /// its absence was the whole of the owner's report that Right came back to the wrong card.
    private let resumeFocusRequest: Int
    private let detailDestination: (FeedItem) -> Detail
    private let onHeaderCardAction: (HomeHeaderCard) -> Void
    /// A genre card was pressed: re-enter this screen filtered to that genre.
    ///
    /// A seam rather than something the screen does itself, for the same reason `detailDestination` is
    /// one: the filtered screen is *pushed*, and the push belongs to the app's navigation shell
    /// (`NavigationStateManager`), which the package cannot reach. React makes the same split visible —
    /// the card calls `push(…)` from the app's router, not from the feed
    /// (`FeedGenreItem.tsx:113-116`).
    private let onGenreSelected: (GenreFilter) -> Void
    private let rankBadge: (Int) -> Image?
    /// The picture behind a header card. It is the *same* asset React paints there
    /// (`public-backdrop.png`), and the header-card states are the only ones that use it — see
    /// `resolveHeroBackdropSource`.
    private let defaultHeroBackdrop: () -> Image?

    @State private var selectedItem: FeedItem?
    @State private var isShowingDetail = false
    /// Tells a genuine short press from the release of a hold that already opened the menu.
    @State private var press = CardMenuPressArbiter()

    /// - Parameters:
    ///   - environment: `nil` uses the shared graph — see `HomeEnvironment`'s note on why it is shared.
    ///     It is an optional rather than a defaulted value because a default argument is evaluated
    ///     outside this type's actor, where `HomeEnvironment.shared` is unreachable.
    ///   - rankBadge: the rank numeral for a Top-10 card. Return `nil` to get the text stand-in.
    ///   - defaultHeroBackdrop: the header card's backdrop. Return `nil` to leave the card on the plain
    ///     background — which is what the bug report was about, so the host should supply it.
    public init(
        environment: HomeEnvironment? = nil,
        resumeFocusRequest: Int = 0,
        rankBadge: @escaping (Int) -> Image? = { _ in nil },
        defaultHeroBackdrop: @escaping () -> Image? = { nil },
        onHeaderCardAction: @escaping (HomeHeaderCard) -> Void = { _ in },
        onGenreSelected: @escaping (GenreFilter) -> Void = { _ in },
        @ViewBuilder detailDestination: @escaping (FeedItem) -> Detail
    ) {
        self.environment = environment ?? .shared
        self.resumeFocusRequest = resumeFocusRequest
        self.rankBadge = rankBadge
        self.defaultHeroBackdrop = defaultHeroBackdrop
        self.onHeaderCardAction = onHeaderCardAction
        self.onGenreSelected = onGenreSelected
        self.detailDestination = detailDestination
    }

    /// `@Observable`, so reading its properties in `body` registers the dependency without `@State` —
    /// and it lives in `HomeEnvironment`, so a tab switch does not reset Home.
    private var model: HomeViewModel { environment.viewModel }

    // MARK: - Body

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                HomeHeroView(
                    mode: model.heroMode,
                    onHeaderCardAction: onHeaderCardAction,
                    defaultBackdrop: defaultHeroBackdrop(),
                    activeGenreName: model.activeGenre?.name,
                    focus: $focus
                )

                bodyContent
            }
            // **The focus trap.** A scrim is not one: on tvOS a `Color` is not focusable, so without
            // this the engine would happily walk from a menu row onto the card behind it. A disabled
            // view is not a focus candidate, which is the whole mechanism — and it is why the anchored
            // card has to be told to *look* focused (`forcesFocusedAppearance`), since the system has
            // just taken its focus away.
            .disabled(model.cardMenu != nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(ZebraColors.background)
            .navigationDestination(isPresented: $isShowingDetail) {
                if let selectedItem {
                    detailDestination(selectedItem)
                }
            }
            // Applied **after** `.disabled`, so the panel is not disabled along with the feed. The
            // preference still propagates up through the disabled subtree, which is what lets the
            // anchored card's frame reach the placement.
            .overlayPreferenceValue(FocusedCardAnchorKey.self) { anchor in
                cardMenuOverlay(anchor: anchor)
            }
        }
        .task { await appear() }
        // Focus → view model. The view reports position; the model decides what to fetch
        // (focus-playbook rule 5). One place, so no card has a side effect of its own.
        // **Tell the shell whether this screen holds focus.** See `contentFocusReporter`: without it the
        // shell cannot tell a user pressing Left from the focus engine parking on the rail because the
        // content had nothing, and it guessed wrong in both directions.
        .onChange(of: focus != nil) { _, hasFocus in contentFocusReporter(hasFocus) }
        .onDisappear { contentFocusReporter(false) }
        .onChange(of: focus) { _, newValue in
            guard let position = newValue?.cardPosition,
                  position.row < model.rows.count else { return }
            let items = model.rows[position.row].displayedItems
            guard position.item < items.count else { return }
            model.focusChanged(
                rowIndex: position.row,
                itemIndex: position.item,
                item: items[position.item]
            )
        }
        // Right from the sidebar: hand focus back to the card it left from, not to whatever the engine
        // would pick. The card comes from `FeedFocusRestore` — the shipped feed's own resolution ladder,
        // so a row re-paginated underneath the anchor still resolves to something sensible.
        //
        // **Synchronously, with no delay of any kind.** `takeEntryFocus` sleeps 100 ms before it writes,
        // which is right when a screen is being built and fatal here. The rail lets go of focus in this
        // same runloop turn, and for those 100 ms the content has nothing focus can be on — so the engine
        // fills the gap with the nearest candidate, which is the rail it just left. The device log is that
        // gap, three times over: `contentFocus → true`, `→ false`, `focusedItem: nil → search`, and only
        // then Home's claim, arriving after the rail had re-expanded and re-disabled the content
        // (`assigned=nil settled=nil`). Home had resolved the right card every time.
        //
        // Nothing has to be waited for on this path: the screen was never rebuilt, so the row and its card
        // are mounted already — which is exactly the distinction `hasTakenEntryFocus` draws.
        .onChange(of: resumeFocusRequest) { _, _ in resumeFocusNow() }
    }

    @ViewBuilder
    private var bodyContent: some View {
        if model.error != nil, model.rows.isEmpty {
            HomeErrorView(message: model.error ?? "", focus: $focus) {
                Task { await model.retry() }
            }
        } else {
            rowsColumn
        }
    }

    // MARK: - Rows

    private var rowsColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The hero's reservation, **short by the gradient's height**, with the column claiming those
            // points back below. The hero band does not change size: the runway at the head of the
            // scrolling content puts the first row back at exactly `homeHeroHeight`. All that moves is
            // where the scroll view begins, and that is what gives the gradient a strip of empty space to
            // sit over at rest.
            Color.clear
                .frame(height: ZebraLayout.homeHeroHeight - ZebraLayout.homeRowsTopFadeHeight)
                .allowsHitTesting(false)

            // **tvOS scrolls this, not us.**
            //
            // For a few rounds the column owned its vertical offset the way the lane owns its horizontal
            // one, so that a focused row would always come to rest at the top of the region — the Figma
            // board's layout. It produced that layout and nothing else worth having: the slide had to be
            // hand-timed against the card's own focus animation, row changes felt abrupt, and none of it
            // moved like the rest of the system. The owner, over a screen recording: *"can't you just do
            // this properly, like tvOS's own native behaviour?"*
            //
            // So the scrolling is the system's again. What that costs is the pinned resting place: tvOS
            // scrolls the minimum needed to bring a focused row into view, so the previous row's last
            // points stay on screen above it. That remnant is exactly what the gradient is for.
            ScrollView(.vertical, showsIndicators: false) {
                rowsContent
            }
            // **How the focused row comes to rest at the top of the region.**
            //
            // tvOS's default is to scroll the minimum that makes a focused row visible, which parks it
            // wherever that happens to be and leaves dead space above its title — the owner: *"Trending
            // has plenty of room to come up… the focused row itself should scroll up a little more, but
            // this must not spoil the animations."*
            //
            // A bottom `safeAreaInset` does not move it: the engine does not measure against the safe
            // area here. What does is telling the scroll view what its **targets** are. This is the
            // shipped app's own construction for a vertical focus list — `VerticalFadingList.swift:60,71,72`
            // — so the scrolling, and the animation, remain entirely the system's: `scrollTargetLayout`
            // marks each row as a target, `viewAligned` snaps to one, and `.top` says which edge it snaps
            // to. Nothing here is programmatic, so none of KI-40's hazard comes back.
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .defaultScrollAnchor(.top)
            .verticalScrollFade()
        }
        .padding(.leading, ZebraLayout.homeRowsLeadingInset)
        // **The rows run to the screen's trailing and bottom edges.** tvOS insets content for title
        // safety — 80 pt horizontally, 60 pt vertically — and on those two sides the inset reads as a
        // dead strip the rows stop short of. The owner marked both on screenshots: the trailing one as
        // *"this space shouldn't be here and empty; the fade left over the card is fine, just not this
        // space"*, the bottom one as *"that gap is still there"*.
        //
        // Reclaiming the bottom is also the answer to the request in the same breath — *"make the
        // container the rows are in a bit taller, so the user can see part of another row, like the
        // Figma"*. The rows' viewport is `1080 − 60 (top) − 400 (hero)`; those 60 pt take it from 560 to
        // 620, which is one whole 500 pt row plus 120 pt of the next — its title and the top of its
        // posters. That partly-seen row is the affordance, and it is why `VerticalScrollFade` leaves the
        // bottom edge unmasked: reclaiming the strip and then fading it would cancel out.
        //
        // The leading and top edges keep their insets: leading is what the rows sit against instead of
        // the old 160 (see `ZebraLayout.homeRowsLeadingInset`) and what keeps them clear of the 70 pt
        // sidebar column; the top belongs to the hero.
        .ignoresSafeArea(edges: [.trailing, .bottom])
    }

    /// The scrolling content: a runway, the rows, and clearance at the end.
    private var rowsContent: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            // The runway the top gradient sits over. Empty while the column is at its start, which is
            // exactly when there is nothing leaving to dissolve.
            Color.clear
                .frame(height: ZebraLayout.homeRowsTopFadeHeight)
                .allowsHitTesting(false)

            // **`error == nil`, not `isLoadingCollections`** — and the difference is the whole fix.
            //
            // A pushed genre screen is a fresh view model: for the first frames after the push, `rows` is
            // empty *and* `isLoadingCollections` is still false, because nothing has run yet. Gating the
            // placeholder on the loading flag meant it arrived a frame late, and a frame is all it takes:
            // with nothing focusable in the content, focus escapes to the sidebar, the shell disables this
            // view (`SidebarNavigationView.swift:134`), and the placeholder that turns up next frame is
            // inside a disabled subtree and can never be reached. The owner saw exactly that — the rail
            // expanded and kept focus while the feed loaded behind it.
            //
            // So the skeleton is what an empty screen shows *unless the feed has failed*, which is the
            // state that genuinely has nothing coming. `HomeErrorView` owns that case and is focusable in
            // its own right.
            if model.rows.isEmpty, model.error == nil {
                // React shows two while the collections call is in flight; we have no titles yet, so
                // these are `RowShimmer`s (title placeholder included).
                ForEach(0..<Self.loadingRowCount, id: \.self) { index in
                    // **The first one is focusable, and only the first one.**
                    //
                    // It carries the tag the first real card will carry, so focus crosses from skeleton
                    // to content by identity rather than by any code of ours. Without it focus has
                    // nowhere to be while a filtered feed loads, escapes to the sidebar, and cannot come
                    // back — the shell disables this whole view once the rail has focus. See
                    // `FeedEntryFocus.loadingPlaceholder`.
                    //
                    // No focus treatment is drawn on it deliberately: this exists to keep focus, not to
                    // show it. There is nothing here for the user to act on, and `onChange(of: focus)`
                    // already ignores a card position no row answers to.
                    RowShimmer()
                        .focusable(index == 0)
                        .focused($focus, equals: .card(rowIndex: 0, itemIndex: 0))
                }
            } else {
                ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                    HomeFeedRowView(
                        row: row,
                        rowIndex: index,
                        rankBadge: rankBadge,
                        onSelect: select,
                        onLongPress: { itemIndex in openCardMenu(rowIndex: index, itemIndex: itemIndex) },
                        anchoredCard: anchoredCard,
                        focus: $focus
                    )
                    // ⚠️ **Never `.opacity(0)` on a row that is merely off screen.** It was tried, to
                    // dissolve the row above the focused one, and it cost the way back: *"focus doesn't go
                    // back to the row above."* On tvOS an invisible view is not a focus candidate at all.
                }
            }

            // Clearance below the last row, so it can still come to the top of the region like every
            // other row instead of stopping short for want of content beneath it.
            Color.clear
                .frame(height: ZebraLayout.homeRowsBottomInset)
                .allowsHitTesting(false)
        }
        // Each child of this stack is a scroll target — see `rowsColumn`'s note. Applied to the stack,
        // not to the scroll view.
        .scrollTargetLayout()
    }

    // MARK: - The card menu (S3)

    /// The card that publishes its frame and wears the focused treatment.
    ///
    /// **Not simply "the focused card."** Opening the panel disables the feed behind it, so `focus`
    /// drops to `nil` a frame later — and if the anchor followed focus, the panel would place itself
    /// against a stale or absent frame at the exact moment it appeared. Naming the menu's own target
    /// while one is open is the fix, and it is the same problem `StickyScrollList.lastFocusedItemId`
    /// exists for (`:180`), without the 1-second timer that can expire under a menu left open.
    private var anchoredCard: HomeFeedRowView.AnchoredCard? {
        if let target = model.cardMenu {
            return HomeFeedRowView.AnchoredCard(rowIndex: target.rowIndex, itemID: target.item.id)
        }
        guard let position = focus?.cardPosition, position.row < model.rows.count else { return nil }
        let items = model.rows[position.row].displayedItems
        guard position.item < items.count else { return nil }
        return HomeFeedRowView.AnchoredCard(rowIndex: position.row, itemID: items[position.item].id)
    }

    @ViewBuilder
    private func cardMenuOverlay(anchor: Anchor<CGRect>?) -> some View {
        if let target = model.cardMenu {
            GeometryReader { proxy in
                AnchoredMenu(
                    rows: target.menu.entries.map { entry in
                        // The model decides which row is working and which may still be pressed —
                        // `CardMenu.rowState(for:pending:)`. The panel only renders it.
                        let state = CardMenu.rowState(
                            for: entry.action,
                            pending: target.pendingAction
                        )
                        return AnchoredMenuRow(
                            id: entry.action,
                            title: entry.title,
                            systemImage: entry.systemImage,
                            isLoading: state.isPending,
                            canActivate: state.canActivate
                        )
                    },
                    // `.zero` only when the anchored card is not mounted — a row that scrolled out of
                    // its window. The placement clamps it to the leading margin rather than failing.
                    target: anchor.map { proxy[$0] } ?? .zero,
                    initialFocus: target.menu.initialFocus,
                    onSelect: { action in Task { await perform(action) } },
                    onDismiss: { Task { await perform(.cancel) } }
                )
            }
            .ignoresSafeArea()
            .transition(.opacity)
        }
    }

    private func openCardMenu(rowIndex: Int, itemIndex: Int) {
        guard model.cardMenu == nil else { return }
        model.openCardMenu(rowIndex: rowIndex, itemIndex: itemIndex)
        // Only suppress the coming button activation if a panel actually opened. A hold on a card with
        // no menu — a person card, a guest session — must still behave like a press, which is what
        // React gets by not arming the hook at all (`enabled: dropdownEnabled`).
        if let target = model.cardMenu {
            press.longPressFired(on: target.item.id)
        }
    }

    private func perform(_ action: CardMenuAction) async {
        guard let result = await model.perform(action) else { return }
        // Whatever happened, the hold is over: a suppression that outlived its panel would eat the
        // next selection.
        press.reset()

        switch result.outcome {
        case .openDetails:
            selectedItem = result.item
            isShowingDetail = true
        case .dismiss, .removeCardFromRow:
            await restoreFocus(result.focus)
        }
    }

    /// Hands focus back after the panel closes.
    ///
    /// The delay is React's (`FeedGridItem.tsx:262-265`) and it is load-bearing here for a different
    /// reason: the feed is only re-enabled once `cardMenu` becomes `nil`, and a `@FocusState` write to
    /// a still-disabled view is dropped silently — the same failure mode `HomeScreen.entryFocusDelay`
    /// guards against.
    private func restoreFocus(_ outcome: HomeViewModel.CardMenuFocusOutcome) async {
        switch outcome {
        case .leaveAlone:
            // The user already moved on — a request that landed after they dismissed the panel. Moving
            // focus now would be a surprise, so this branch deliberately does nothing at all.
            return
        case .move(let target):
            try? await Task.sleep(for: Self.menuFocusRestoreDelay)
            focus = target
        case .fallBackToEntryRule:
            try? await Task.sleep(for: Self.menuFocusRestoreDelay)
            focus = nil
            await takeEntryFocus()
        }
    }

    // MARK: - Actions

    /// Enter on a card. **Not every card is a title** — see `FeedSelection`, which owns the fork.
    ///
    /// A genre card filters the feed instead of opening anything, which is the whole of the owner's
    /// report; the routing of that filter is the host's, because the screen it re-enters is the host's
    /// (`onGenreSelected`).
    private func select(_ item: FeedItem) {
        // The release of a hold that already opened the menu is not a selection.
        guard press.shouldActivate(item.id) else { return }

        switch FeedSelection(item: item) {
        case .openDetails(let item):
            selectedItem = item
            isShowingDetail = true
        case .filterByGenre(let filter):
            onGenreSelected(filter)
        case .ignored:
            break
        }
    }

    private func appear() async {
        // Arrival or return — see `hasTakenEntryFocus` and `Self.entryForFreshlyBuiltScreen`. Latched
        // before the first suspension, so a reappearance cannot read it as an arrival.
        let entry: FeedScreenEntry = hasTakenEntryFocus ? .returning : Self.entryForFreshlyBuiltScreen
        hasTakenEntryFocus = true

        // **Before anything that can suspend.** A freshly built screen has no rows on its first frame, so
        // the only focus candidate in it is the placeholder in `rowsContent` — and if focus is still
        // unclaimed when this task first suspends, the engine gives it to the sidebar instead, which
        // disables this whole view and makes the placeholder unreachable for good. The tag is the one the
        // first real card will carry, so nothing has to hand focus over later.
        //
        // Not gated on a genre any more: the shell rebuilds the page on **every** sidebar press, so every
        // press has the same first frame and the same hazard. It stays gated on the arrival, though — a
        // return has a card to go back to and must not be dragged to the top of the feed.
        if entry == .fresh, focus == nil, model.heroMode.headerCard == nil {
            focus = .card(rowIndex: 0, itemIndex: 0)
        }

        // **Entry focus races the load; it does not queue behind it.**
        //
        // The write below used to be the last line of this function, so it ran only once
        // `model.appear()` had returned — and `appear()` returns when *every* collection has resolved.
        // The rows themselves render as they arrive, which is what progressive loading is for, so the
        // user watched a full feed sit there unfocused for as long as the slowest row took. The owner,
        // on Home, Movies and Series alike: *"focus on the first item happens about two seconds after
        // the row items load."* Two seconds is the tail of the feed, not a focus delay.
        //
        // The early claim above covers the case where this screen has no header card — the tag is
        // already on the placeholder. This covers the rest: it waits for the **first** row to have
        // items rather than for all of them, and the post-load call at the end still runs as the
        // backstop, writing the same value when this one has already succeeded.
        let earlyFocus = Task { @MainActor in await claimFocusOnFirstRow(entry) }
        defer { earlyFocus.cancel() }

        environment.refreshToken()
        await environment.restoreCacheIfNeeded()

        if model.hasAppeared {
            // Returning to Home. The rows and the hero are still there; reload only if the last attempt
            // failed, so a tab switch does not re-request a feed we already have.
            //
            // The continue-watching and favorites rows are the exception: the three feed screens share one
            // cache entry for each of them, so a favourite toggled on Movies is already in the cache this
            // screen reads. Re-reading it costs no request and is what keeps the tabs agreeing.
            model.resyncSessionListRows()
            // And then ask the provider, because the cache only knows what this app did. Progress saved on
            // another device is invisible until someone asks. Fire-and-forget and shimmer-free, so it
            // neither delays the focus claim below nor makes a return to Home look like a reload.
            model.refreshSessionListRows()
            if model.error != nil { await model.retry() }
        } else {
            await model.appear(snapshot: environment.authSnapshot())
        }

        await takeEntryFocus(entry)
    }

    /// Entry focus the moment the first row can hold it, without waiting for the rest of the feed.
    ///
    /// Polled rather than observed: `model.rows` is `@Observable` state on a view model, and the only
    /// way to await a *specific* value of it from inside a task is to look. The interval is one frame's
    /// worth and the cap is generous, so on a healthy feed this costs a handful of reads and on a
    /// broken one it gives up instead of spinning for the life of the screen.
    private func claimFocusOnFirstRow(_ entry: FeedScreenEntry) async {
        for _ in 0..<Self.firstRowPollLimit {
            if Task.isCancelled { return }
            if entry == .returning, focus != nil { return }
            if model.rows.first?.displayedItems.isEmpty == false {
                apply(entryFocus(for: entry))
                return
            }
            try? await Task.sleep(for: Self.firstRowPollInterval)
        }
    }

    /// One frame at 60 Hz, and about five seconds of them.
    static var firstRowPollInterval: Duration { .milliseconds(16) }
    static var firstRowPollLimit: Int { 300 }

    /// Focus, back from the sidebar — the same ladder as `takeEntryFocus`, without its wait.
    ///
    /// See the note on `resumeFocusRequest`'s `onChange` for why the wait cannot be here.
    private func resumeFocusNow() {
        guard focus == nil else { return }
        apply(entryFocus(for: .returning))
    }

    /// Entry focus. The ladder itself is `FeedEntryFocus`; this is only the wait and the `@FocusState`
    /// write.
    ///
    /// The delay is what the playbook's `setFocus` translation calls for — a `@FocusState` assignment
    /// before the target exists in the layout is dropped silently.
    ///
    /// ## Why a `.fresh` entry ignores focus that is already set
    ///
    /// On a *return* the guards below are the whole point: if focus is already inside the screen, the
    /// user is there and nothing should move.
    ///
    /// On a **push** they were the bug. tvOS picks a focus candidate as soon as the new screen has one,
    /// so by the time a genre screen has finished loading its feed, focus is already parked on whatever
    /// card the engine liked — and the guard then declined to correct it. The owner: *"focus must land on
    /// the first item again after the filter is applied."* React does not have the problem because it
    /// clears the memory and re-runs the enter policy whenever the screen identity changes
    /// (`Home.screen.tsx:299-313`), and its enter policy is not conditional on where focus happens to be.
    private func takeEntryFocus(_ entry: FeedScreenEntry = .returning) async {
        if entry == .returning, focus != nil { return }
        try? await Task.sleep(for: Self.entryFocusDelay)
        if entry == .returning, focus != nil { return }

        apply(entryFocus(for: entry))
    }

    /// The ladder, with this screen's current inputs.
    private func entryFocus(for entry: FeedScreenEntry) -> FeedEntryFocus {
        FeedEntryFocus.resolve(
            entry: entry,
            hasHeaderCard: model.heroMode.headerCard != nil,
            anchor: model.lastFocusAnchor,
            rows: model.focusRowSnapshot,
            isLoading: model.isLoadingCollections || model.rows.contains(where: \.isLoading)
        )
    }

    /// The `@FocusState` write, and nothing else.
    private func apply(_ resolution: FeedEntryFocus) {
        switch resolution {
        case .headerCardCTA:
            focus = .headerCardCTA
        case let .card(position):
            focus = .card(rowIndex: position.rowIndex, itemIndex: position.itemIndex)
        case .loadingPlaceholder:
            // The slot the first card will occupy — see `FeedEntryFocus.loadingPlaceholder`. The
            // placeholder wearing this tag is in `rowsContent`'s loading branch, and the real card
            // inherits both the tag and the focus when it arrives.
            focus = .card(rowIndex: 0, itemIndex: 0)
        case .none:
            // Nothing focusable and nothing coming — an empty or failed feed. Focus stays where it is.
            break
        }
    }

    // MARK: - Constants

    /// **A screen that was just built has nothing to return to.**
    ///
    /// Which appearances those are is `hasTakenEntryFocus`'s job to know. The paths that are genuinely a
    /// *return* all act on a view that stayed built: Right from the rail arrives as `resumeFocusRequest`, a
    /// closing card menu calls `takeEntryFocus()` directly, and Details comes back through `.task` on a
    /// screen whose `@State` survived.
    ///
    /// ## Why `.returning` here was the dead remote
    ///
    /// A restore resolves `model.lastFocusAnchor`, which outlives the view because it lives in the view
    /// model — so on a rebuild it names a card that may sit at row 4, column 12 of the feed. Nothing in a
    /// freshly built screen has mounted that card: `rowsContent` is a `LazyVStack`, which mounts about two
    /// rows at `defaultScrollAnchor(.top)`, and each `PosterRow` mounts only `PosterRowWindow`'s span
    /// around an `advance` that starts at 0. A `@FocusState` assignment to a view that is not in the
    /// layout is **dropped silently**, and it cannot fix itself: `PosterRow` is *told* where focus is
    /// (`focusedItemID`) and only then slides, so the item would have to be mounted for the assignment to
    /// land, and the assignment would have to land for it to be mounted.
    ///
    /// Focus therefore stayed on the shell's invisible `contentFocusAnchor`, which is 20×20 and answers to
    /// nothing — every press then went nowhere. That is the owner's report, verbatim: *"when I press the
    /// Movies link again focus is lost, I can't do anything… note this was one example, it happens for
    /// nearly every item in the sidebar."* Nearly every item, because every screen left with focus deep in
    /// its feed had a deep anchor to restore.
    ///
    /// ## Why first-item is also the right answer, not just the safe one
    ///
    /// React resets on exactly this transition. `Home.screen.tsx:299-313` is keyed on the route identity
    /// (`navCurrent.name`, `homeScreenId`) and clears the column memory, sets the focused row back to 0 and
    /// calls `enterPolicy.reset()`, whose enter policy is `firstReady`. A sidebar press is
    /// `reset([{ name: item.id }])` (`Sidebar.tsx:175`), so it changes that identity and the memory does not
    /// survive it. React also force-mounts what focus is aimed at rather than hoping — its `rangeExtractor`
    /// adds `focusedIndexRef.current` to the virtualizer's range and keeps rows 0…6 mounted "until enter
    /// focus resolves" (`Home.screen.tsx:100-116`) — which is the same rule stated from the other side:
    /// **entry focus may only name something the layout has.** Row 0, item 0 always qualifies.
    static var entryForFreshlyBuiltScreen: FeedScreenEntry { .fresh }

    /// React shows two row shimmers while the collections call is in flight (S2 §4.5).
    static var loadingRowCount: Int { 2 }
    /// `PublicHero`'s CTA autofocus delay.
    static var entryFocusDelay: Duration { .milliseconds(100) }
    /// React's post-dropdown focus restore (`FeedGridItem.tsx:263`).
    static var menuFocusRestoreDelay: Duration { .milliseconds(100) }
}

// MARK: - Error state

/// The collections-call failure state.
///
/// This is one of the things the shipped app does better than React, which renders nothing at all
/// (S2 §4.5), so it is lifted from `ContentFeedView.errorView` (`:1516-1563`) — same glyph, same copy,
/// same focusable Refresh, and the same autofocus so the remote is never dead.
struct HomeErrorView: View {
    let message: String
    @FocusState.Binding var focus: HomeFocus?
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: Spacing.large) {
            Image(systemName: Self.symbol)
                .font(.system(size: Self.symbolSize))
                .foregroundStyle(ZebraColors.destructiveFill.opacity(Self.symbolOpacity))
                .padding(.bottom, Spacing.small)

            Text(Self.title)
                .zebraTextStyle(ZebraTypography.titleLarge)
                .foregroundStyle(ZebraColors.textPrimary)

            Text(message)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.xxxLarge)

            FocusableButton(
                Self.retryTitle,
                systemImage: Self.retrySymbol,
                variant: .primary,
                action: onRetry
            )
            .focused($focus, equals: .refresh)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Spacing.xxxLarge)
        .task {
            // The shipped view waits 0.2 s; the button has to exist before it can be focused.
            try? await Task.sleep(for: Self.focusDelay)
            focus = .refresh
        }
    }

    /// All four verbatim from `ContentFeedView.swift:1518-1540`.
    static let symbol = "exclamationmark.triangle.fill"
    static let symbolSize: CGFloat = 60
    /// `Colors.error90` is `destructiveFill` at 0.9.
    static let symbolOpacity: Double = 0.9
    static let title = "Oops!"
    static let retryTitle = "Refresh"
    static let retrySymbol = "arrow.clockwise"
    static var focusDelay: Duration { .milliseconds(200) }
}
