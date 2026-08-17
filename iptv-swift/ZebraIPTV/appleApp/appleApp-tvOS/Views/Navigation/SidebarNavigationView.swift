import SwiftUI
import ZebraCore
import FeatureHome
import FeatureLiveTV
import FeatureDetails
import FeaturePerson
import FeatureAccount
import FeaturePayment
import FeatureAuth
import ZebraDesignSystem
import FeaturePlayerMPV


struct SidebarNavigationView: View {
    @EnvironmentObject var navigationViewModel: NavigationViewModel
    @EnvironmentObject var navigationState: NavigationStateManager
    /// **Swift, and it starts nothing on its own.** A Kotlin wrapper used to live here as a
    /// `@StateObject` whose `init` started a 10 Hz Kotlin poll — for the whole session, on every screen.
    @State private var liveTVViewModel = FeatureLiveTV.LiveTVViewModel(
        service: FeedGraph.shared.liveTV,
        credentials: {
            // `PlaylistManager` already owns this — it is read from the selected playlist and is the one
            // thing on this screen our own backend never sees.
            return PlaylistManager.shared.selectedAccount()
        }
    )
    @FocusState private var focusedItem: NavigationItem?
    @Namespace private var contentNamespace
    @State private var hasAppeared = false
    @State private var shouldIgnoreSidebarFocusChange = false
    @State private var suppressNextSidebarExpansion = false
    /// The pending rail repair, so a burst of focus changes schedules one check rather than a queue of
    /// them. See the `RailState` `onChange`.
    @State private var railRepair: Task<Void, Never>?

    /// Whether the current screen's own entry rule has landed since the screen was built.
    ///
    /// `RailArrival`'s only real input. Until this is true the content cannot be where the user was, so
    /// focus arriving on the rail is the engine filling a vacuum rather than the user pressing Left. Reset
    /// on every screen build — `selectionCounter` is what rebuilds the page.
    @State private var hasContentTakenFocus = false

    /// Set immediately before the shell writes `focusedItem` itself, and consumed by the arrival check.
    /// A write the app made is legitimate whatever the content is doing.
    @State private var expectsRailFocus = false
    @FocusState private var contentFocus: Bool

    @State private var isDetailPageActive = false
    @State private var searchLiveChannelForPlayer: LiveChannel?
    @State private var isSearchLivePlayerPresented = false

    

    private var collapsedWidth: CGFloat { 70 }
    private var expandedWidth: CGFloat { 350 }

    /// The rail's own horizontal padding (`sidebar`, `:404`). Named because **the rail is wider than its
    /// width**, and one thing has to sit clear of it.
    private var railHorizontalPadding: CGFloat { 10 }

    /// How much of the screen's leading edge the rail actually covers: its width plus that padding on both
    /// sides. `contentFocusAnchor` is placed past this, and the reason is worth keeping.
    ///
    /// The anchor used to be inset by the *width* alone — 70 collapsed, 350 expanded — so its 20 × 20 box
    /// landed at exactly 70…90, which is underneath the rail, every time, in both states. tvOS will not
    /// leave focus on a view another view covers, so the anchor took focus and lost it again one frame
    /// later; the device log says it in two lines, `🟡 contentFocus changed → true` followed immediately by
    /// `→ false`. The engine then put focus back on the rail, the rail re-expanded, and the content it
    /// disables was disabled again by the time the screen's own claim arrived — which is why that claim
    /// read as dropped (`[HOME FOCUS] assigned=nil settled=nil`) although the screen had resolved the right
    /// card all along.
    ///
    /// Every workaround in this file for "focus will not come back from the sidebar" was built on top of
    /// that one geometry mistake.
    /// Where the search page starts: the collapsed rail's footprint (90: `collapsedWidth` + the rail's
    /// padding on both sides) **plus a margin for the keyboard's first key**.
    ///
    /// The two failed values bracket this one. 124 — `DetailsScreen.leadingInset`, so the two pages
    /// would line up — clipped the keyboard's far end: the Persian layout is 32 letters against the
    /// Latin 26, the system does not compress the strip to fit, and every point taken off the
    /// container's width comes off the end of the row. Exactly 90 was then "the smallest number that
    /// stops the first keys hiding under the rail" — and the owner's device showed it was one key too
    /// small: the language-switch key sat *partially* under the collapsed rail, because the keyboard
    /// draws its leading key closer to its container's edge than that reasoning assumed. 110 clears the
    /// language key while giving back only 20 pt of the Persian strip.
    static let contentLeadingInset: CGFloat = 110

    private var railFootprint: CGFloat {
        (navigationViewModel.isSidebarExpanded ? expandedWidth : collapsedWidth) + railHorizontalPadding * 2
    }

    

    var body: some View {
        ZStack {
            sidebarContent
            AddPlaylistOverlay()
        }
        // **Back — and until now nothing in this shell listened for it.**
        //
        // The owner: *"I pressed the button everywhere and got no reaction at all."* That was exact.
        // `onExitCommand` existed on modals and on the auth screens and nowhere else, so on every feed
        // screen the press reached the root and stopped.
        //
        // The rule is React's, extracted into `BackAction` with its own tests. It only reaches here
        // when nothing nearer took the press first, which is the ordering React gets from the capture
        // phase: an open modal, the player, and a pushed screen's own handler all sit closer.
        // **Back is installed at the window, not attached here.** `.onExitCommand` on this view never
        // fired once — see `MenuPressInterceptor` for the two legacy first responders that eat the
        // press. The modifier stays as the belt to the window's braces: on the day those views are
        // deleted, this is the idiomatic path and it costs nothing to leave wired.
        .onExitCommand { _ = handleBack() }
        .onAppear { MenuPressInterceptor.shared.handler = { handleBack() } }
        .onDisappear { MenuPressInterceptor.shared.handler = nil }
        // **The suppression ends with the screen that caused it.** Nothing cleared the old latch: it
        // was written into `isModalPresented`, and the app only ever recovered because some unrelated
        // modal closed and wrote `false`. Popping back to a root screen must restore the rail.
        .onChange(of: navigationState.canPop) { _, canPop in
            if !canPop { navigationViewModel.isRailSuppressedForPushedScreen = false }
        }
        // **The rail is open only while it holds focus.** One invariant, enforced from the outside.
        //
        // This has now been reported three times from three different routes: Back out of Details, into
        // the plan grid, and picking a card from More Like This. Each time the rail was left expanded
        // with focus somewhere in the page, and each time the specific imperative path that got there
        // was different — there are a dozen writers of `expandSidebar()` / `isSidebarFocused` in this
        // file, guarded by six boolean latches, and closing them one at a time has not converged.
        //
        // So this does not try to. It states the invariant and repairs it: a beat after anything moves,
        // if the rail is open and the focus engine says nothing in it is focused, close it. `focusedItem`
        // is the engine's own answer — `isSidebarFocused` is only our bookkeeping, which is exactly what
        // keeps going stale. The delay is there because during a legitimate hand-off both are briefly
        // out of step, and a repair that fires inside that window would fight the hand-off instead of
        // healing after it.
        .onChange(of: RailState(expanded: navigationViewModel.isSidebarExpanded, focused: focusedItem)) { _, _ in
            railRepair?.cancel()
            railRepair = Task { @MainActor in
                try? await Task.sleep(for: Self.railRepairDelay)
                guard !Task.isCancelled else { return }
                guard navigationViewModel.isSidebarExpanded, focusedItem == nil else { return }
                print("[NAV FOCUS CHECK] 🧹 rail open with no focus in it → collapse")
                navigationViewModel.isSidebarFocused = false
                navigationViewModel.collapseSidebar()
            }
        }
        .onChange(of: navigationViewModel.isModalPresented) { _, isPresented in
            
            
            if isPresented {
                
                navigationViewModel.isSidebarFocused = false
                focusedItem = nil
            } else {
                
            }
        }
    }

    

    private var sidebarContent: some View {
        ZStack(alignment: .topLeading) {
            contentView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .edgesIgnoringSafeArea(.all)
                // **The container that catches Right and hands it on** — the owner's reading of it, and
                // the piece that was missing all along: *"the engine is working out that the button is
                // underneath the expanded sidebar and can't reach it. You can have a container, like React
                // does, that takes the focus on Right and gives it to the button."*
                //
                // That container is `focusSection`, and the rail has had one from the start while the
                // content never did. Without it the engine has to find an individual focusable view by
                // geometry, and with the rail open at 370 pt every candidate near the leading edge is
                // *underneath* it — tvOS will not move focus to a covered view, so Right had nowhere to go
                // and stayed in the rail (`focusedItem: home → search` in the log). A focus section is a
                // destination in its own right: focus enters the section and the section delegates to a
                // child, covered or not.
                //
                // `focusScope` below is **not** this. It only scopes `prefersDefaultFocus` for the anchor;
                // it makes nothing a focus destination. The two being confused is why this took so long.
                .focusSection()
                // The `.disabled(isSidebarExpanded && isSidebarFocused)` that used to be here is gone with
                // it. A disabled subtree has no focus candidates at all, so the section would have had
                // nothing to delegate to — removing the disable on its own was not enough either, and that
                // attempt was reverted. It is the two together that make the move possible.
                .focusScope(contentNamespace)
                .onExitCommand {
                    // Don't handle menu button if we're on a detail page - let the detail page handle it
                    if navigationState.canPop {
                        // We're on a detail page, let it handle the menu button
                        return
                    }
                    
                    if navigationViewModel.isSidebarExpanded && focusedItem != nil {
                        
                        contentFocus = true
                        navigationViewModel.collapseSidebar()
                        focusedItem = nil
                    }
                }
                .zIndex(0)
                .overlay(alignment: .topLeading) {
                    // **On search too, now.** The anchor used to be gated off for search on the theory
                    // that the engine would walk into the keyboard by itself — it never did, and the
                    // device log finally said why: with focus held by a *sidebar* button, the focused
                    // item is SwiftUI's own (`UIKitFocusableViewResponderItem`) and SwiftUI re-asserts it
                    // against every UIKit-side `requestFocusUpdate`, fifteen retries a round, every
                    // round. The only proven way to move focus in this app is this anchor's
                    // `@FocusState` write — the same mechanism every other page uses. So search gets the
                    // anchor as well: `contentFocus = true` parks focus *inside the content section*,
                    // and `SearchableList` hands it on to the keyboard from there.
                    if !navigationViewModel.blocksRailFocus {
                        contentFocusAnchor
                            // Clear of the rail, which is `railFootprint` wide and painted over the
                            // content — not merely clear of its *width*. See `railFootprint`.
                            .padding(.leading, railFootprint + railHorizontalPadding)
                            .prefersDefaultFocus(contentFocus, in: contentNamespace)
                    }
                }

            sidebar
                .focusSection()
                .opacity(
                    navigationViewModel.blocksRailFocus && navigationViewModel.shouldHideSidebarForModal ? 0 : 1
                )
                .allowsHitTesting(!navigationViewModel.blocksRailFocus && navigationViewModel.isSidebarFocused)
                .zIndex(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .edgesIgnoringSafeArea(.all)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                hasAppeared = true
            }
        }
        .onChange(of: focusedItem) { oldValue, newValue in
            guard hasAppeared else { return }
            print("[NAV FOCUS CHECK] 🔵 Sidebar focusedItem: \(String(describing: oldValue)) → \(String(describing: newValue)) | suppressNext=\(suppressNextSidebarExpansion) | shouldIgnore=\(shouldIgnoreSidebarFocusChange) | suppressTransition=\(navigationViewModel.suppressSidebarExpansionForContentTransition) | contentFocus=\(contentFocus)")

            if navigationState.canPop {
                // **The suppression outranks this branch.** It sits above the `canPop` handling because
                // this branch is about a *deliberate* move to the rail while a pushed screen is showing —
                // and the arrival right after a push is not that. Device log, 2026-08-06: the suppression
                // fired once, handed focus back to the content, and the engine immediately settled on the
                // rail again; this branch then took the event and did "expand only", which leaves focus
                // exactly where the owner kept finding it.
                if suppressNextSidebarExpansion, newValue != nil {
                    print("[NAV FOCUS CHECK]    🚫 suppressNext (canPop) → collapse, contentFocus=true")
                    suppressNextSidebarExpansion = false
                    navigationViewModel.isSidebarFocused = false
                    navigationViewModel.collapseSidebar()
                    contentFocus = true
                    focusedItem = nil
                    return
                }

                // Genre (or other pushed) screen is showing. Still allow sidebar to expand when user moves focus
                // to the sidebar, so they can see labels and select Favorites etc. Do not change selectedItem from
                // focus (that would pop/switch content); only expand and set isSidebarFocused.
                if let newValue {
                    print("[NAV FOCUS CHECK]    ⏭ canPop=true → expand only (no selectedItem change)")
                    navigationViewModel.isSidebarFocused = true
                    let shouldExpand = (newValue == .favorites) ? navigationViewModel.favoritesHasItems : true
                    if shouldExpand {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            // See the twin of this block below: `focusedItem` is the engine's answer,
                            // `isSidebarFocused` is only ours, and expanding on ours alone is what
                            // leaves the rail open over a page that already holds focus.
                            if navigationViewModel.isSidebarFocused, focusedItem != nil {
                                navigationViewModel.expandSidebar()
                            }
                        }
                    }
                }
                return
            }

            guard !navigationViewModel.blocksRailFocus else {
                print("[NAV FOCUS CHECK]    ⏭ blocksRailFocus → clearing focusedItem")
                focusedItem = nil
                navigationViewModel.isSidebarFocused = false
                return
            }

            if suppressNextSidebarExpansion {
                print("[NAV FOCUS CHECK]    🚫 suppressNextSidebarExpansion → collapse, contentFocus=true")
                suppressNextSidebarExpansion = false
                navigationViewModel.isSidebarFocused = false
                navigationViewModel.collapseSidebar()
                contentFocus = true
                focusedItem = nil
                return
            }

            if shouldIgnoreSidebarFocusChange {
                print("[NAV FOCUS CHECK]    🔇 shouldIgnoreSidebarFocusChange → early return (no contentFocus change)")
                shouldIgnoreSidebarFocusChange = false
                if newValue != nil {
                    navigationViewModel.isSidebarFocused = true
                    navigationViewModel.expandSidebar()
                }
                return
            }

            if navigationViewModel.suppressSidebarExpansionForContentTransition {
                print("[NAV FOCUS CHECK]    🚫 suppressSidebarExpansionForContentTransition → collapse, NOT setting contentFocus")
                navigationViewModel.isSidebarFocused = false
                navigationViewModel.collapseSidebar()
                focusedItem = nil
                // Don't set contentFocus = true — the content (e.g. Live TV) is moving focus itself
                // via its transition anchor; setting contentFocus would steal focus to the invisible
                // contentFocusAnchor and focus would "go away" from the category list.
                return
            }

            if let newValue {
                let isEnteringSidebar = oldValue == nil

                // **Is this arrival the user, or the focus engine filling a vacuum?**
                //
                // `RailArrival` is the rule and its tests are the spec. Everything below this point —
                // expanding the rail, redirecting to the selected tab, `contentFocus = false` — is what
                // "the user is in the rail" means, and running it on a guess is the bug the owner reported
                // on every screen: focus stuck on the sidebar the first time he entered one.
                let wasExpected = expectsRailFocus
                expectsRailFocus = false
                let arrival = RailArrival.resolve(
                    isExpected: wasExpected,
                    hasContentTakenFocus: hasContentTakenFocus,
                    isEnteringRail: isEnteringSidebar
                )
                if arrival == .bounceToContent {
                    print("[NAV FOCUS CHECK]    ↩️ unasked rail arrival before the content settled → back to content")
                    navigationViewModel.isSidebarFocused = false
                    focusedItem = nil
                    // The anchor, which is the one mechanism SwiftUI honours for putting focus inside the
                    // content section. See `contentFocusAnchor`.
                    contentFocus = true
                    return
                }

                navigationViewModel.isSidebarFocused = true

                // Drop contentFocusAnchor preference so it doesn't pull focus back
                // from the sidebar while it is expanding (spatial-nav path).
                if isEnteringSidebar {
                    print("[NAV FOCUS CHECK]    ✅ isEnteringSidebar → contentFocus = false")
                    contentFocus = false
                }

                // Only attempt to expand when first entering the sidebar.
                // If focus is already inside (isEnteringSidebar=false, e.g. the async
                // redirect from wrong-button → selected-button), the sidebar is already
                // open — scheduling another expandSidebar() here would trigger a second
                // isSidebarExpanded onChange which races with shouldIgnoreSidebarFocusChange
                // and collapses the sidebar by falling into the `else if oldValue != nil` path.
                if isEnteringSidebar {
                    // **The rail expands whenever it takes focus.** It used to expand *unless* the
                    // focused button was Favorites with nothing in it — a rule written when our own code
                    // put focus on the rail, and always on the selected item. The focus engine puts it
                    // wherever the geometry says, which from the Details Play button is the Favorites star
                    // right beside it: `shouldExpand=false … newFocusedItem=favorites` in the log, and the
                    // owner's *"Left goes into the sidebar and the sidebar doesn't open."*
                    //
                    // The exception survives only for what it was written for — a stray focus landing on
                    // Favorites while Favorites is the page being shown and its feed has not arrived, where
                    // the answer is to give focus back rather than to open the rail on an empty screen.
                    let isStrayFocusOnEmptyFavorites = newValue == .favorites
                        && !navigationViewModel.favoritesHasItems
                        && navigationViewModel.selectedItem == .favorites

                    print("[NAV FOCUS CHECK]    expand=\(!isStrayFocusOnEmptyFavorites) isEnteringSidebar=true selectedItem=\(navigationViewModel.selectedItem) newFocusedItem=\(newValue)")

                    if isStrayFocusOnEmptyFavorites {
                        print("[NAV FOCUS CHECK]    ↩️ favorites not loaded → contentFocus=true, collapse")
                        navigationViewModel.isSidebarFocused = false
                        focusedItem = nil
                        contentFocus = true
                    } else {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            // `isSidebarFocused` is our own bookkeeping; `focusedItem` is what the
                            // engine actually reports. Expanding on the first alone is what leaves the
                            // rail open over a page that holds focus.
                            if navigationViewModel.isSidebarFocused, focusedItem != nil {
                                print("[NAV FOCUS CHECK]    ⏱ 0.05s → expandSidebar()")
                                navigationViewModel.expandSidebar()
                            }
                        }
                    }
                } else {
                    print("[NAV FOCUS CHECK]    already in sidebar (isEnteringSidebar=false) → skip expandSidebar, selectedItem=\(navigationViewModel.selectedItem) newFocusedItem=\(newValue)")
                }

                if isEnteringSidebar && navigationViewModel.selectedItem != newValue {
                    // **Synchronously first.** This is React's `preferredChildFocusKey`
                    // (`Sidebar.tsx:42-46, 51`): when the rail takes focus it lands on the tab for the
                    // current screen *by construction*, so there is nothing to correct. Here the engine
                    // picks by geometry — from the first card of a feed that is the topmost rail button,
                    // `search` — and the owner saw exactly that: *"it goes to the search item for a moment
                    // but it isn't stable."* Writing it now makes the wrong landing one frame instead of a
                    // runloop hop; the async pass below stays as the belt, because a `@FocusState` write in
                    // the same turn as the engine's own is not always honoured.
                    expectsRailFocus = true
                    focusedItem = navigationViewModel.selectedItem

                    print("[NAV FOCUS CHECK]    🔀 wrong button focused → \(navigationViewModel.selectedItem)")
                    DispatchQueue.main.async {
                        // **Only if focus is still on the rail.** Pressed quickly, Right leaves the
                        // sidebar inside this one runloop hop — and this write then put `focusedItem`
                        // back, which re-entered the branch above, set `isSidebarFocused` and expanded
                        // the rail while the engine's real focus was already on a button in the page.
                        // The rail stayed open with nothing focused in it, and only a trip back to the
                        // rail and out again resynced the two. That is the owner's stress-test report.
                        guard focusedItem != nil else {
                            print("[NAV FOCUS CHECK]    ↪️ redirect dropped — focus already left the rail")
                            return
                        }
                        expectsRailFocus = true
                        focusedItem = navigationViewModel.selectedItem
                    }
                }
            } else if oldValue != nil {
                print("[NAV FOCUS CHECK]    📤 focusedItem → nil: isSidebarFocused=false, collapseSidebar")
                navigationViewModel.isSidebarFocused = false
                navigationViewModel.collapseSidebar()

                if navigationState.canPop {
                    navigationViewModel.isRailSuppressedForPushedScreen = true
                }
            }
        }
        .onChange(of: navigationViewModel.isSidebarExpanded) { _, isExpanded in
            guard hasAppeared else { return }
            print("[NAV FOCUS CHECK] 🟣 isSidebarExpanded → \(isExpanded) | suppressNext=\(suppressNextSidebarExpansion) | contentFocus=\(contentFocus)")

            if suppressNextSidebarExpansion && isExpanded {
                print("[NAV FOCUS CHECK]    🚫 suppressNextSidebarExpansion active → ignoring expansion")
                return
            }

            if isExpanded {
                // Drop contentFocusAnchor preference — covers both LiveTV programmatic
                // expandSidebar() path AND the spatial-nav path.
                print("[NAV FOCUS CHECK]    ✅ expanded → contentFocus=false, async focusedItem=\(navigationViewModel.selectedItem)")
                contentFocus = false
                shouldIgnoreSidebarFocusChange = true
                navigationViewModel.isSidebarFocused = true
                let targetItem = navigationViewModel.selectedItem
                DispatchQueue.main.async {
                    focusedItem = targetItem
                }
            }
        }
        // **The screen took over.** `contentFocus` going false while the rail holds nothing means SwiftUI
        // moved focus off the bridging anchor and onto something real inside the page — which is exactly
        // "the screen's own entry rule has landed". That is the bit `RailArrival` needs, and it is the only
        // place in this file that can observe it: the screens own their focus and report none of it.
        .onChange(of: contentFocus) { old, newValue in
            if old, !newValue, focusedItem == nil {
                hasContentTakenFocus = true
                print("[NAV FOCUS CHECK] 🟢 content took focus — rail arrivals are the user from here")
            }
            print("[NAV FOCUS CHECK] 🟡 contentFocus changed → \(newValue)")
        }
        .onChange(of: navigationState.canPop) { oldValue, newValue in
            // **Entering** a pushed screen — a genre filter. The same hazard as leaving one, and it needs
            // the same suppression, which is why this branch exists at all.
            //
            // The pushed screen replaces the page beneath it, so for an instant the content has nothing
            // the focus engine recognises: the card that had focus went away with the screen it belonged
            // to, and the new one has not loaded. The engine settles on the sidebar, the sidebar expands,
            // and expanding disables the content view (`:134`) — after which nothing inside the content
            // can take focus back, however hard it tries. That is what the owner kept seeing: the rail
            // open and holding focus while the filtered feed loaded behind it.
            //
            // `suppressNextSidebarExpansion` is the shell's own answer to precisely this, already used
            // when popping back (below) and by the search and back paths. Armed here it collapses the
            // rail the moment it grabs focus and hands it to the content, where the loading placeholder
            // is waiting with the tag the first card will carry (`HomeScreen.rowsContent`).
            //
            // The window is longer than the pop's 0.15 s because a filtered feed is a network round trip,
            // and the engine can settle more than once while rows arrive. It is still short enough that a
            // deliberate press to the sidebar a moment later is not swallowed.
            if oldValue == false && newValue == true {
                suppressNextSidebarExpansion = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    suppressNextSidebarExpansion = false
                }
                return
            }

            // Returning from a pushed screen (e.g. Menu out of a genre) back to the selected page.
            guard oldValue == true && newValue == false else { return }
            // Suppress any accidental sidebar expansion that the tvOS focus engine
            // might trigger while it re-settles focus after the genre screen is removed.
            //
            // Nothing is asked of the content beyond that: the page beneath is built fresh by the branch
            // swap in `contentView`, so its own `.task` claims entry focus — and asking it to *resume*
            // instead would name the card the user left, which a freshly built feed has not mounted
            // (`HomeScreen.entryForFreshlyBuiltScreen`).
            suppressNextSidebarExpansion = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                suppressNextSidebarExpansion = false
            }
        }
    }

    

    private var sidebar: some View {
        VStack(spacing: 0) {
            logoView
                .padding(.horizontal, navigationViewModel.isSidebarExpanded ? 15 : 0)
            navigationItems
            Spacer()
            lastNavigationItem
        }
        .frame(width: navigationViewModel.isSidebarExpanded ? expandedWidth : collapsedWidth)
        .frame(maxHeight: .infinity)
        .padding(.vertical, 30)
        .padding(.horizontal, railHorizontalPadding)
        .onExitCommand {
            
            if navigationViewModel.isSidebarExpanded {
                shouldIgnoreSidebarFocusChange = true
                navigationViewModel.collapseSidebar()
                navigationViewModel.isSidebarFocused = false
                expectsRailFocus = true
                focusedItem = navigationViewModel.selectedItem
            }
        }
        .onMoveCommand { direction in
            
            if direction == .right {
                print("[MOVE FOCUS] 🧭 SidebarNavigationView: ➡️ Right arrow pressed from sidebar; selectedItem=\(navigationViewModel.selectedItem)")
                shouldIgnoreSidebarFocusChange = true
                // Enable the content **and ask for focus in the same turn.** The screens answer this
                // synchronously (`HomeScreen.resumeFocusNow`), so focus moves to a real card while the rail
                // still holds it, and the rail's own binding then goes to nil on its own. Any gap between
                // the two — and there was a 150 ms one here, plus a 100 ms sleep in the screen — is a gap
                // the focus engine fills with the nearest candidate, which is the rail it just left.
                navigationViewModel.isSidebarFocused = false
                navigationViewModel.contentResumeFocusRequest += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    // **The user may already be back.** This block runs 150 ms after the press, and Left
                    // is one press away: go Right and immediately Left and the rail has focus again by
                    // the time this fires, at which point collapsing it and handing focus to the content
                    // pulls the ground out from under the user. The owner found it exactly that way —
                    // *"it works until I do it very fast, then focus is lost."*
                    guard !navigationViewModel.isSidebarFocused else {
                        print("[MOVE FOCUS] 🧭 SidebarNavigationView: rail took focus back — Right cancelled")
                        return
                    }

                    navigationViewModel.collapseSidebar()

                    // **Only if the content did not take focus.** By now the screen has had its turn, and
                    // when it took focus this binding is already nil and there is nothing to clear. The
                    // anchor is the fallback for a screen that answers nothing — it is not the way home.
                    if focusedItem != nil {
                        focusedItem = nil
                        // Search has the anchor now too (see `contentFocusAnchor`'s overlay) — the
                        // anchor is the one mechanism SwiftUI honors for leaving the rail; the
                        // scheduled hand-off then moves it on to the keyboard.
                        contentFocus = true
                        if navigationViewModel.selectedItem == .search {
                            scheduleSearchKeyboardHandOff()
                        }
                        print("[MOVE FOCUS] 🧭 SidebarNavigationView: content did not take focus — anchor")
                    }
                }
            }
        }
        // One surface, at full strength in both states. The collapsed rail used to be faded to 0.7 of it,
        // which made the state the user spends most of their time in the *lighter* of the two; React applies
        // `backdrop-blur-md bg-black/20` to both alike (`Sidebar.tsx:85-92`) and changes only the width.
        .background(backgroundView)
        .shadow(
            color: navigationViewModel.isSidebarExpanded ? Color.black.opacity(0.5) : Color.clear,
            radius: navigationViewModel.isSidebarExpanded ? 30 : 0,
            x: 10,
            y: 0
        )
        .animation(.spring(response: 0.55, dampingFraction: 0.75, blendDuration: 0), value: navigationViewModel.isSidebarExpanded)
    }

    

    private var logoView: some View {
        HStack(spacing: 18) {
            Image("brand-logo")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 30, height: 30)
            if navigationViewModel.isSidebarExpanded {
                Text("IPTV zebra")
                    .font(.sfPro(size: 20, weight: .heavy))
                    .foregroundColor(.white)
                Spacer()
            }
        }
        .padding(.bottom, 20)
    }

    

    private var navigationItems: some View {
        VStack(spacing: Spacing.small) {
            ForEach(NavigationItem.allCases.dropLast(), id: \.self) { item in
                navigationButton(for: item)
                    .padding(.bottom, 15)
                    .padding(.horizontal, navigationViewModel.isSidebarExpanded ? 15 : 0)
            }
        }
    }

    private var lastNavigationItem: some View {
        VStack(spacing: 0) {
            if let lastItem = NavigationItem.allCases.last {
                navigationButton(for: lastItem)
            }
        }
    }

    

    @ViewBuilder
    private var contentView: some View {
        // **Only the top of the stack is on screen**, which is React's shell exactly: its `Router`
        // renders `current` and nothing beneath it (`Router.tsx:145`).
        //
        // The KMP-era arrangement was the opposite — the selected page stayed mounted under a
        // `GenreContentView` overlay — because `ContentFeedView` kept its rows, its scroll position and
        // its focus in `@State` that a destroyed view would lose. `HomeScreen` keeps none of that in the
        // view: `HomeEnvironment` owns the model, so the page can be unmounted and rebuilt for free, and
        // on the way back `.task` finds `hasAppeared` already true, re-reads the session-list rows from
        // cache, and `focusToRestore()` puts focus on the card the user left. Two live feed screens in one
        // ZStack, both answering `contentResumeFocusRequest`, is a focus fight with no upside.
        ZStack {
            if let genre = pushedGenreNode {
                genreScreen(genre)
            } else {
                selectedPageContent
            }
        }
        .id(navigationViewModel.selectionCounter)
        // A new page has nothing focused in it yet, whatever the last one managed. Without this reset the
        // very first screen would immunise every screen after it.
        .onChange(of: navigationViewModel.selectionCounter) { _, _ in
            hasContentTakenFocus = false
        }
        // **The screens' own answer.** `contentFocus` — the bridging anchor — was the only signal this
        // file had, and it is not enough: `HomeScreen` claims its first card directly, so on a fresh Home
        // the anchor never holds focus and the shell concluded the content had none. It then bounced the
        // user's very first Left back into the page, which he saw as focus flicking to `search` and not
        // settling. See `EnvironmentValues.contentFocusReporter`.
        .environment(\.contentFocusReporter) { hasFocus in
            guard hasFocus, !hasContentTakenFocus else { return }
            hasContentTakenFocus = true
            print("[NAV FOCUS CHECK] 🟢 content reported focus — rail arrivals are the user from here")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 1.05)))
        .animation(.easeInOut(duration: 0.4), value: navigationViewModel.selectedItem)
    }

    /// The pair the rail invariant watches. A struct so one `onChange` sees both.
    private struct RailState: Equatable {
        let expanded: Bool
        let focused: NavigationItem?
    }

    /// Long enough for a legitimate focus hand-off to finish, short enough that a stale open rail is
    /// gone before the user reaches for the remote again.
    static var railRepairDelay: Duration { .milliseconds(400) }

    /// Back, resolved by `BackAction` and then carried out.
    ///
    /// The tab is `nil` whenever something is pushed on top of the feed — a genre screen here, and by
    /// the same rule Details, Person and the account sub-pages, which handle their own Back nearer the
    /// press and so never reach this.
    @discardableResult
    private func handleBack() -> Bool {
        // **The frontmost overlay always wins, and it is asked first.**
        //
        // React's rule, and `BackAction.dismissModal`'s: a modal registers in the capture phase and
        // stops propagation. Because this app catches Menu at the window — above every
        // `onExitCommand` in the tree, including the modal's own — the shell has to close it here
        // rather than let the press fall through. `ZebraDismissStack` is what the overlays register
        // with, so a card's dropdown and a modal are the same case.
        if ZebraDismissStack.shared.dismissTop() {
            print("[BACK] dismissed the frontmost overlay (\(ZebraDismissStack.shared.count) registered)")
            return true
        }

        let tab = pushedGenreNode == nil ? navigationViewModel.selectedItem.backTab : nil
        let action = BackAction.resolve(
            tab: tab,
            isSidebarFocused: focusedItem != nil,
            isModalPresented: navigationViewModel.isModalPresented,
            // Legacy screens still drive the latch above; package overlays register with the stack. If
            // either says something is open, nothing here should navigate.
            isPlayerPresented: false
        )
        print("[BACK] tab=\(tab?.rawValue ?? "nil") sidebarFocused=\(focusedItem != nil) "
              + "modal=\(navigationViewModel.isModalPresented) pushed=\(pushedGenreNode != nil) → \(action)")

        switch action {
        case .focusSidebar(let tab):
            navigationViewModel.isSidebarFocused = true
            expectsRailFocus = true
            focusedItem = NavigationItem(tab)
            return true
        case .pop:
            navigationState.pop()
            return true
        case .exitApp:
            // **Deliberately nothing, and deliberately consumed.** React exits the app here; on tvOS an
            // app that quits itself is rejected — the system Home button is the only way out, and Back
            // on a root screen is expected to do nothing. Consuming it keeps the press from reaching
            // the system's own exit-to-Home behaviour. See `BackAction.exitApp`.
            return true
        case .dismissModal, .ignore:
            // **Not consumed.** A modal, a card's dropdown and the player each carry their own
            // `onExitCommand` and each is nearer the press than this shell is; returning false lets the
            // window pass it down so those handlers run. This is what makes Back close a dropdown.
            return false
        }
    }

    /// The genre node on top of the navigation stack, or `nil` when nothing is pushed.
    private var pushedGenreNode: NavigationNode? {
        guard navigationState.canPop,
              let current = navigationState.current,
              current.feature == Self.genreFeature else { return nil }
        return current
    }

    /// One feed screen, filtered to a genre.
    ///
    /// **Same screen, one extra parameter** — React pushes `current.name` with a `genreId`
    /// (`FeedGenreItem.tsx:113-116`), so the pushed screen is not a different screen at all; it is Movies
    /// or Series again with `genre_id` on every request. `HomeEnvironment.genre(_:on:)` is that
    /// difference, and the shared `FeedGraph` behind it means the filtered feed is cached alongside the
    /// unfiltered one rather than instead of it.
    ///
    /// Menu pops it, here rather than inside the package: the pushed screen is the topmost content, so it
    /// receives the exit command before `sidebarContent`'s handler, which defers to it while `canPop`
    /// (`:139-142`). Popping is also all Menu does — the *other* way out is the sidebar, whose
    /// `handleNavigation` already calls `replaceRoot` on any tab press (`:654-664`), which is React's
    /// `reset([{ name: item.id }])` (`Sidebar.tsx:175`).
    private func genreScreen(_ node: NavigationNode) -> some View {
        feedScreen(
            .genre(
                GenreFilter(id: node.screenId, name: node.genreName),
                on: Self.feedScreen(forContentType: node.contentType)
            )
        )
        .onExitCommand { _ = navigationState.pop() }
    }

    /// Which feed screen a pushed genre node belongs to, from the wire `type` it recorded.
    ///
    /// Home is the fallback and is currently unreachable: `FeedScreenType.showsGenreRows` is false there
    /// by the owner's decision, so Home has no genre card to press. It is the right fallback anyway —
    /// Home is the screen whose wire type is absent.
    private static func feedScreen(forContentType contentType: String?) -> FeedScreenType {
        switch contentType {
        case FeedScreenType.movies.wireValue: return .movies
        case FeedScreenType.series.wireValue: return .series
        default: return .home
        }
    }

    private static let genreFeature = "genre"

    @ViewBuilder
    private var selectedPageContent: some View {
        switch navigationViewModel.selectedItem {
        case .home:
            feedScreen(.shared)
        case .search:
            searchPage
        case .movies:
            feedScreen(.movies)
        case .seriesTvShows:
            feedScreen(.series)
        case .liveTvChannel:
            LiveTVPageView(viewModel: liveTVViewModel)
        case .favorites:
            favoritesScreen
        case .playLists:
            PlaylistsContentView(focusTrigger: navigationViewModel.playlistsFocusRequest)
        case .account:
            AccountSectionHost(
                resumeFocusRequest: navigationViewModel.contentResumeFocusRequest,
                onModalPresented: { navigationViewModel.isModalPresented = $0 }
            )
        }
    }

    /// Search — **a page, not a modal**, which is the whole of why the rail is visible on it.
    ///
    /// It was a `fullScreenCover`, and a cover is painted over everything including the sidebar; the shell
    /// then set `shouldHideSidebarForModal` on top of that, so the rail was hidden twice over. The Figma
    /// for this screen shows the rail, and every other destination in the app is a page — search was the
    /// only tab whose `selectedPageContent` case rendered `Color.clear`.
    ///
    /// Being a page is also what lets a result **push** its Details instead of dismissing itself and
    /// broadcasting `.searchNavigateToDetail` at whatever was underneath, which is **KI-56**: every
    /// receiver of that notification was a Kotlin screen, so once those screens were ported, choosing a
    /// result from Home, Movies, Series or Favorites did nothing at all. The notification is gone.
    ///
    /// The live overlay stays a cover, because a playing channel genuinely is one.
    private var searchPage: some View {
        SearchableList(
            focusTrigger: navigationViewModel.searchFocusRequest,
            onSelectItem: { item in playLiveSearchResult(item) },
            detailDestination: { item in
                AnyView(DetailsScreenHost(item: item, onRoute: { route in
                    switch route {
                    case .playlists: navigationViewModel.selectItem(.playLists)
                    case .subscription: navigationViewModel.selectItem(.account)
                    case .play, .none: break
                    }
                }))
            }
        )
        // **Clear of the rail.** `contentView` is full-bleed — it starts at x = 0, behind the sidebar —
        // and every page insets its own leading edge (`DetailsScreen.leadingInset` is this same 124).
        // Search had none, so its first keyboard keys sat *underneath* the rail: focus was arriving
        // correctly and landing somewhere invisible. The owner found it by pressing Down and watching the
        // highlight appear on a key hidden behind the sidebar.
        //
        // The **collapsed** footprint is the one that matters. The rail only widens while it holds focus,
        // and by the time the user is on the keyboard it has collapsed again.
        .padding(.leading, Self.contentLeadingInset)
        .fullScreenCover(isPresented: $isSearchLivePlayerPresented, onDismiss: {
            searchLiveChannelForPlayer = nil
        }) {
            if let channel = searchLiveChannelForPlayer,
               let urlString = channel.playbackUrl ?? channel.streamLink,
               let url = URL(string: urlString) {
                SearchLivePlayerOverlayView(
                    streamURL: url,
                    channelName: channel.name ?? "Live TV",
                    onDismiss: {
                        searchLiveChannelForPlayer = nil
                        isSearchLivePlayerPresented = false
                    }
                )
            }
        }
    }

    /// A live result opens the channel in place. Unchanged from the cover era except for where it lives:
    /// the pool first, because pool channels carry the server's own stream URL, then the URL the search
    /// payload smuggles through `summary`, which is what makes a live result playable before Live TV has
    /// ever been visited.
    private func playLiveSearchResult(_ item: ZebraCore.FeedItem) {
        guard item.type == .live, let streamId = item.streamId else { return }

        // `channel(streamId:)` searches the current page and then the pool — one lookup where the
        // wrapper needed two, and the pool is what makes a live search result playable before Live TV has
        // ever been opened.
        if let poolChannel = liveTVViewModel.channel(streamId: streamId),
           let urlString = poolChannel.playbackUrl ?? poolChannel.streamLink,
           !urlString.isEmpty {
            searchLiveChannelForPlayer = poolChannel
            isSearchLivePlayerPresented = true
        } else if let urlString = item.streamLink, !urlString.isEmpty {
            // Everything a live search result actually carries. The Kotlin type wanted fifteen fields
            // and eleven arrived `nil`; this one holds what the player and the row read.
            searchLiveChannelForPlayer = LiveChannel(
                streamId: streamId,
                name: item.name ?? "",
                isPlayable: true,
                categoryId: nil,
                // The search builder puts the category in `description` — `FeedItem` has no field of its own.
                categoryName: item.description,
                poster: item.poster,
                image: nil,
                posterPath: item.poster,
                isFavorite: false,
                playbackUrl: urlString,
                streamLink: urlString
            )
            isSearchLivePlayerPresented = true
        }
    }


    /// Home, Movies and Series — **one screen, one flag**.
    ///
    /// S2 replaced `ContentFeedView`'s home mode with the pure-Swift `HomeScreen`; this slice does the
    /// same for Movies and TV Shows, which in React are literally `<HomeScreen params={{ type: 'movie' }} />`
    /// and `…'series'` (`app/movies/Movies.screen.tsx:12-19`, `app/series/Series.screen.tsx:12-13`).
    /// The three differ only in the `HomeEnvironment` handed in: it carries the screen's wire `type`, its
    /// own view model, and a share of the one feed graph (see `FeedGraph`).
    ///
    /// `HomeContentView` / `ContentFeedView` / `MoviesContentView` / `TVShowsContentView` stay compiled —
    /// Favorites, Genre and Person still use that machinery until their own slices.
    ///
    /// Five seams the package cannot reach on its own, identical for all three screens:
    ///  * `rankBadge` — the Top-10 numerals `g1`…`g10` are in the app's asset catalog.
    ///  * `defaultHeroBackdrop` — likewise; it is the header card's backdrop.
    ///  * `onHeaderCardAction` — the CTA's destination is the app's navigation.
    ///  * `onGenreSelected` — pressing a genre re-enters this screen filtered; the push is the shell's.
    ///  * `detailDestination` — Details is composed in this target, over a `FeedItem` the row hands up.
    private func feedScreen(_ environment: HomeEnvironment) -> some View {
        HomeScreen(
            environment: environment,
            // The sidebar's Right press, which every other content screen already answers.
            resumeFocusRequest: navigationViewModel.contentResumeFocusRequest,
            rankBadge: { rank in Image("g\(rank)") },
            // React's `public-backdrop.png`, brought over as `hero-default-backdrop`.
            defaultHeroBackdrop: { Image("hero-default-backdrop") },
            onHeaderCardAction: { card in
                switch card {
                case .addPlaylist, .managePlaylist:
                    navigationViewModel.selectItem(.playLists)
                case .renewPlan, .getStarted:
                    // S9 owns the plan chooser; Account is where subscription and sign-in live today.
                    navigationViewModel.selectItem(.account)
                case .none:
                    break
                }
            },
            // **A genre card is a filter, not a destination.** React re-pushes the route the user is on
            // with `{ genreId, genreName }` (`FeedGenreItem.tsx:111-117`); the shipped app pushes the same
            // fact as a `NavigationNode` (`ContentFeedView.pushGenreNavigationIfNeeded`), and that is the
            // shell already wired for Menu-to-pop and for tab-press-to-clear, so it is the one used here.
            //
            // A second press on the genre already on top is ignored — the shipped guard, without its
            // `lastPushedGenreId` mirror, because `navigationState.current` already knows.
            onGenreSelected: { filter in
                guard navigationState.current?.screenId != filter.id else { return }
                navigationState.push(
                    NavigationNode(
                        kind: .screen,
                        feature: Self.genreFeature,
                        screenId: filter.id,
                        contentType: environment.screen.wireValue,
                        genreName: filter.name
                    )
                )
            },
            detailDestination: { item in
                detailsScreen(for: item)
            }
        )
    }

    /// Details — the S7 screen, on every `FeatureHome` path.
    ///
    /// The spec scoped the swap to Home alone, written when Movies, Series, Genre and Favorites were
    /// still `ContentFeedView`'s. They are all `HomeScreen` now and all hand this closure a `FeedItem`,
    /// so restricting the swap would have meant *two* Details screens in the app and an owner test that
    /// depended on which tab they came from. Recorded in the deviations log.
    ///
    /// `ContentFeedView` still serves Person and Search, so `DetailContentViewRefactored` and
    /// Nothing KMP remains on this path.
    private func detailsScreen(for item: FeedItem) -> some View {
        DetailsScreenHost(item: item) { route in
            switch route {
            case .playlists: navigationViewModel.selectItem(.playLists)
            // S9 owns the plan chooser; Account is where subscription lives today, which is the same
            // resolution `onHeaderCardAction` already makes above.
            case .subscription: navigationViewModel.selectItem(.account)
            case .play, .none: break
            }
        }
    }

    /// Favorites — **the same screen again**, over the favourites list already in the feed graph's cache
    /// (S7).
    ///
    /// `FavoritesScreen` renders `HomeScreen` whenever there is anything to show, so this case gets the
    /// hero, the rows, the card menu and the focus behaviour of the three above it for free; what it adds
    /// is React's ladder of empty states in front of the feed (`Favorites.screen.tsx:171-207`). It issues
    /// no request: `HomeEnvironment.favorites` shares `FeedGraph` with Home, and Home has already filled
    /// the one `favorites` entry both read.
    ///
    /// It answers **`contentResumeFocusRequest`**, not `favoritesFocusRequest` — the same counter Home,
    /// Movies and Series answer, which is the one the sidebar's Right press bumps
    /// (`sidebar.onMoveCommand`, `:375`). `favoritesFocusRequest` is bumped by `selectItem`, i.e. on tab
    /// selection, and needs no answer here: `.id(selectionCounter)` already rebuilds the page then.
    ///
    /// Three seams beyond the ones `feedScreen` supplies, all of them routes, and all of them S11's to
    /// delete:
    ///  * `onEmptyAction` — where the empty states' button goes.
    ///  * `onExitToSidebar` — Left, from a state whose focus trap fills the window and leaves the focus
    ///    engine no leftward candidate. Copied from the shipped screen (`FavoritesContentView.swift:47-57`),
    ///    delay included.
    ///  * `onContentAvailabilityChange` — `favoritesHasItems`, which the **sidebar** reads at `:185` and
    ///    `:256` to decide whether to expand. One derived value replaces the five places the shipped
    ///    screen set it from.
    private var favoritesScreen: some View {
        FavoritesScreen(
            environment: .favorites,
            resumeFocusRequest: navigationViewModel.contentResumeFocusRequest,
            defaultHeroBackdrop: { Image("hero-default-backdrop") },
            onHeaderCardAction: { card in
                switch card {
                case .addPlaylist, .managePlaylist:
                    navigationViewModel.selectItem(.playLists)
                case .renewPlan, .getStarted:
                    navigationViewModel.selectItem(.account)
                case .none:
                    break
                }
            },
            onEmptyAction: { action in
                switch action {
                case .signIn:
                    // React opens a `LoginModal` here; tvOS has no such modal on this path, and Account
                    // is where the surviving mid-session sign-in lives (S1c, KI-39).
                    navigationViewModel.selectItem(.account)
                case .managePlaylists:
                    navigationViewModel.selectItem(.playLists)
                }
            },
            onExitToSidebar: {
                navigationViewModel.expandSidebar()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    navigationViewModel.isSidebarFocused = true
                }
            },
            onContentAvailabilityChange: { hasItems in
                navigationViewModel.favoritesHasItems = hasItems
            },
            detailDestination: { item in
                detailsScreen(for: item)
            }
        )
    }


    

    private func placeholderView(title: String) -> some View {
        Text(title)
            .zebraiptvTypography(.headlineLarge)
            .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
    }

    private func navigationButton(for item: NavigationItem) -> some View {
        Button {
            handleNavigation(for: item)
        } label: {
            buttonContent(for: item, isFocused: focusedItem == item)
        }
        .buttonStyle(SidebarButtonStyle(isSelected: navigationViewModel.selectedItem == item))
        .disabled(navigationViewModel.blocksRailFocus || navigationViewModel.suppressSidebarExpansionForContentTransition)
        .focused($focusedItem, equals: item)
    }

    private func handleNavigation(for item: NavigationItem) {
        print("[SEARCH FOCUS] ▶️ handleNavigation(\(item)) selected=\(navigationViewModel.selectedItem) reselect=\(navigationViewModel.selectedItem == item) isModalPresented=\(navigationViewModel.isModalPresented) hideForModal=\(navigationViewModel.shouldHideSidebarForModal) suppressTransition=\(navigationViewModel.suppressSidebarExpansionForContentTransition) isSidebarFocused=\(navigationViewModel.isSidebarFocused) expanded=\(navigationViewModel.isSidebarExpanded) focusedItem=\(String(describing: focusedItem)) contentFocus=\(contentFocus)")
        

        
        
        
        if navigationState.canPop {
            
            navigationState.replaceRoot(
                NavigationNode(
                    kind: .root,
                    feature: "root",
                    screenId: "root"
                )
            )
            
        }

        let isReselect = navigationViewModel.selectedItem == item

        if isReselect {
            
            suppressNextSidebarExpansion = true
            shouldIgnoreSidebarFocusChange = true

            navigationViewModel.selectItem(item)
            navigationViewModel.collapseSidebar()
            navigationViewModel.isSidebarFocused = false
            focusedItem = nil
            // **Now, not in 100 ms** — see the note on `contentFocusAnchor`. Search included: the anchor
            // is the one proven way off the rail, and the scheduled hand-off then moves the parked
            // focus to the keyboard from inside SwiftUI.
            contentFocus = true
            if item == .search { scheduleSearchKeyboardHandOff() }


            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                shouldIgnoreSidebarFocusChange = false
                suppressNextSidebarExpansion = false
            }
            return
        }

        
        suppressNextSidebarExpansion = true
        shouldIgnoreSidebarFocusChange = true

        navigationViewModel.selectItem(item)

        navigationViewModel.collapseSidebar()
        navigationViewModel.isSidebarFocused = false
        focusedItem = nil
        // Same hand-off as the reselect branch above — every sidebar press needs it, not just this one.
        //
        // Search included, as of the round that read the log right: focus held by a rail button is a
        // SwiftUI item that SwiftUI defends against every UIKit-side request, so search's keyboard can
        // only be reached from *inside* the content section — anchor first, then the scheduled
        // SwiftUI-native hand-off to the keyboard.
        contentFocus = true
        if item == .search { scheduleSearchKeyboardHandOff() }


        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            shouldIgnoreSidebarFocusChange = false
            suppressNextSidebarExpansion = false
        }
    }

    /// **The search hand-off: bump the counter; the page does the rest.**
    ///
    /// The shell's part ends at parking focus on the anchor (its proven exit from the rail — done by the
    /// callers) and telling the page a hand-off is wanted. The move onto the keyboard lives entirely in
    /// `SearchableList.beginKeyboardHandOff`: it waits for the platform keyboard to be installed, takes
    /// focus with its invisible bridge (a SwiftUI `@FocusState` write, the one mover SwiftUI never
    /// fights), and rides a text-session resign into the keyboard.
    ///
    /// What must **not** come back here is the shell re-resolving focus on a timer. The
    /// `resetFocus(in: contentNamespace)` passes that used to follow this bump resolved to a *rail*
    /// button every time — the device log's `Sidebar focusedItem: nil → search` one line after the
    /// hand-off — because the content's `prefersDefaultFocus` had not re-rendered in the turn the reset
    /// ran, leaving the engine's global fallback: the rail.
    private func scheduleSearchKeyboardHandOff() {
        navigationViewModel.searchFocusRequest += 1
    }

    /// **A 20×20 invisible square that bridges the frame in which the content has nothing focusable.**
    ///
    /// A sidebar press rebuilds the page (`contentView`'s `.id(selectionCounter)`), and on its first frame
    /// there is no card in it. The focus engine will not wait: with no candidate in the content it settles
    /// on the rail's first button — visible in the device log as `focusedItem: movies → search` a frame
    /// after `focusedItem = nil` — and the rail expanding then disables the whole content view (`:134`), so
    /// nothing inside it can take focus back however hard it tries.
    ///
    /// So `handleNavigation` sets `contentFocus` **synchronously**, in the same turn as `focusedItem = nil`,
    /// and this square holds focus inside the content's scope until the screen has something real. It is a
    /// bridge and nothing more: it answers to no press, so it must not be the *last* word.
    ///
    /// **The screen's own entry rule is the last word**, and it is the screen's alone —
    /// `HomeScreen.appear()`, `LiveTVPageView`'s transition anchor, `AccountContentView`'s. When it lands,
    /// SwiftUI takes focus off this square and `contentFocus` goes false by itself, which drops the
    /// `prefersDefaultFocus` preference with it. Nothing has to be sequenced by hand.
    ///
    /// What must **not** happen here is a second authority firing at the same moment. Bumping
    /// `contentResumeFocusRequest` from `handleNavigation` did exactly that: it asked the screen to *resume*
    /// — restore the card the user left — on a screen that had just been rebuilt and could not have that
    /// card mounted (see `HomeScreen.entryForFreshlyBuiltScreen`), while this square was claiming focus in
    /// the same runloop turn.
    ///
    /// The counter means *the screen is still the one you left* — Right from the rail
    /// (`sidebar.onMoveCommand`) and a dismissed search (`focusFirstVisibleItemOnCurrentPage`, a
    /// `fullScreenCover` over a page that stayed built). Those are its only two senders, and on both the card
    /// the user left is still mounted, which is what makes a restore possible at all.
    private var contentFocusAnchor: some View {
        Color.clear
            .frame(width: 20, height: 20)
            .opacity(0.01)
            .focusable(true)
            .focused($contentFocus)
    }

    private func buttonContent(for item: NavigationItem, isFocused: Bool) -> some View {
        let isSelected = navigationViewModel.selectedItem == item
        let isExpanded = navigationViewModel.isSidebarExpanded

        return HStack(spacing: 18) {
            Image(systemName: item.icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 25, height: 25)
                .foregroundColor(isFocused ? .black : (isSelected ? ZebraIPTVTheme.Colors.textPrimary : ZebraIPTVTheme.Colors.textSecondary))

            if isExpanded {
                Text(item.localizedString)
                    .font(.sfPro(size: 20, weight: .heavy))
                    .foregroundColor(isFocused ? .black : (isSelected ? ZebraIPTVTheme.Colors.textPrimary : ZebraIPTVTheme.Colors.textSecondary))
                Spacer()
            }
        }
        .padding(15)
        .background(
            Group {
                if isExpanded {
                    isSelected ? ZebraIPTVTheme.Colors.textPrimary.opacity(0.25) : Color.clear
                } else {
                    if isSelected {
                        LinearGradient(
                            gradient: Gradient(colors: [Color(hex: "272727"), .white]),
                            startPoint: .bottomLeading,
                            endPoint: .topTrailing
                        ).opacity(0.5)
                    } else {
                        Color.clear
                    }
                }
            }
        )
        .overlay(
            Group {
                if !isExpanded && isSelected {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.white.opacity(0.5), lineWidth: 1)
                }
            }
        )
        .cornerRadius(12)
    }

    /// The rail's surface — **a blur, and then black over it**, which is React's two classes in the order
    /// CSS applies them.
    ///
    /// `backdrop-blur-md` + `bg-black/20` (`Sidebar.tsx:85-92`) is not one layer, it is two: the filter blurs
    /// what is behind the element, and `background-color` then composites **on top of** that result. Every
    /// earlier round here had the colour *underneath* the blur instead, and the dial therefore did nothing:
    /// a colour under a backdrop effect is something for it to sample, not something that darkens.
    ///
    /// ## `.glassEffect` cannot be the blur here, and a probe is what settled it
    ///
    /// Ground rule 5 asks for Liquid Glass on every chrome surface, and four rounds were spent trying to
    /// make the rail dark enough under it — 0.3 and 0.55 and 0.15 beneath, then the glass itself tinted to
    /// 0.55 and 0.70. The owner's report never changed, and the last one said what was actually wrong:
    /// *"the sidebar has to give back the colour underneath it. It should be glass — if the backdrop is red,
    /// it passes the red through, with a bit of blur."*
    ///
    /// So a temporary 350 pt gradient strip went in directly behind the rail. The strip showed in full
    /// colour everywhere it was not covered, and **not at all** through the rail: `.glassEffect` on tvOS
    /// renders this surface as an opaque fill and never samples the backdrop. No opacity would have fixed
    /// that, which is why every earlier adjustment was invisible.
    ///
    /// A material does sample it — the very first version of this rail proved so from the other side, when
    /// `.ultraThinMaterial` transmitted so much that the owner's complaint was *"the sidebar's blur is far
    /// too much."* It is forced to a dark colour scheme so it dims rather than milks, and the black above it
    /// takes it the rest of the way.
    ///
    /// One surface for both states, as React has it. The rail's width and its shadow are what change when it
    /// expands, not its material.
    private var backgroundView: some View {
        ZStack {
            // The blur. A material is the only primitive here that actually samples what is behind it —
            // see above for the probe that settled it.
            Rectangle()
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)

            // React's `bg-black/20`. **Over** the blur — see above.
            Color.black.opacity(ZebraLayout.sidebarSurfaceOpacity)
        }
    }

    

    
    private func focusFirstVisibleItemOnCurrentPage() {
        print("[SEARCH] 🔍 Focusing first visible item on page: \(navigationViewModel.selectedItem)")

        
        
        
        switch navigationViewModel.selectedItem {
        case .home, .favorites, .movies, .seriesTvShows, .playLists:
            
            
            navigationViewModel.contentResumeFocusRequest += 1
            print("[SEARCH] 🔍 Incremented contentResumeFocusRequest -> \(navigationViewModel.contentResumeFocusRequest)")
            print("[SEARCH] 🔍 Will restore to nearest visible item on \(navigationViewModel.selectedItem)")
        case .account:
            
            navigationViewModel.accountFocusRequest += 1
            print("[SEARCH] 🔍 Incremented accountFocusRequest -> \(navigationViewModel.accountFocusRequest)")
        default:
            
            print("[SEARCH] 🔍 No specific focus request, setting contentFocus=true")
            contentFocus = true
        }
    }
}


// MARK: - Details (S7)

/// The app-target wiring for `FeatureDetails` (S7 §4.8).
///
/// Four things the package cannot reach, and nothing else:
///
/// * the **player** — `VLCPlayerWrapperView`, presented exactly as `DetailContentViewRefactored` does
///   (`:1136-1151`), with `startPositionMs = initialTimeSeconds × 1000`. Nothing under `Player/**`
///   changes, and the call site is here rather than in the package so `FeatureDetails` keeps no player
///   dependency and still compiles on macOS, which is what keeps `swift test` the fast half of verify;
/// * the **Person screen** — `PersonScreen` from `FeaturePerson`, which replaced a Kotlin
///   `PersonContentView` (KI-57, and see `:1377`);
/// * **navigation** — the sidebar's playlists / account tabs, and the push More Like This makes;
/// * the **services**, taken off the one shared `FeedGraph` so Details reads the very cache Home fills
///   and `SessionListsPrefetch` warms. A second graph would mean Details knowing about progress only for
///   titles it had fetched itself.
///
/// It lives in this file rather than in one of its own because ground rule 8 forbids hand-editing
/// `project.pbxproj`, and this project has no file-system-synchronised groups — a new app-target file
/// would need one. Every line of it is glue; nothing here is logic.
struct DetailsScreenHost: View {
    let item: FeedItem
    /// The sidebar's routes, for the Play button's call-to-action states.
    let onRoute: (PlayRoute) -> Void

    /// For `contentResumeFocusRequest` alone — the sidebar's Right press. Injected at the app's root, so
    /// it is in the environment wherever this screen is pushed from.
    @EnvironmentObject private var navigationViewModel: NavigationViewModel

    /// **The live session, not the persisted blob.** `buildModelIfNeeded` used to open a
    /// `PersistedSessionReader` and take the gate and the credentials off disk — and `SessionStore` holds
    /// state that deliberately never reaches disk, so the two disagreed. `updateSelectedPlaylist` patches
    /// memory only (faithfully: React's `updateSelectedPlaylist` calls `set` with no save, unlike its
    /// `setSelectedPlaylist`), which is the *only* writer of the hourly provider-expiry refresh — so the
    /// refresh landed in the store and this screen read the stale `expireAt` from the blob, and the Play
    /// button's expiry rung never saw it.
    @Environment(SessionStore.self) private var session

    @State private var model: DetailsViewModel?
    @State private var handoff: PlayerHandoff?

    /// **Watch progress, which nothing has written since S7.**
    ///
    /// `onDismiss` here discarded the player's three arguments and only called `model?.reappear()`, and no
    /// `onProgressUpdate` was passed at all — so every play from Home, Movies, Series, Favorites or a genre
    /// screen left the server none the wiser. Only Search- and Person-originated playback still reported,
    /// because those still ran on KMP. The resume position the user saw was whatever the cache happened to
    /// hold from before the refactor.
    /// The query client is not optional in practice: without it the reporter tells the server where the
    /// user got to and tells nothing in the app, so `Resume` and the Continue Watching bar keep showing
    /// the position from the last feed fetch. See `WatchProgressCachePatch`.
    @State private var progress = WatchProgressReporter(
        service: FeedGraph.shared.watchProgress,
        queryClient: FeedGraph.shared.queryClient
    )
    /// The most recent `onProgressUpdate` tick — see the note at that callback. `(0, 0)` until the
    /// player's 30-second timer has fired once, which is also when a report would have been meaningful.
    @State private var lastReportedPosition: (current: Double, duration: Double) = (0, 0)
    @State private var trailer: TrailerPlayback?
    @State private var personTmdbId: Int?
    @State private var isShowingPerson = false
    @State private var similarItem: FeedItem?
    @State private var isShowingSimilar = false

    /// How this screen pops itself. `NavigationStack` used to do it on Menu without being asked, and
    /// that stopped the moment the app began catching Menu at the window — see `MenuPressInterceptor`.
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let model {
                DetailsScreen(
                    model: model,
                    // The sidebar's Right press, which every other content screen already answers.
                    resumeFocusRequest: navigationViewModel.contentResumeFocusRequest,
                    onPlay: { handoff = $0 },
                    onPlayTrailer: { url, title in trailer = TrailerPlayback(url: url, title: title) },
                    onOpenPerson: { tmdbId in
                        personTmdbId = tmdbId
                        isShowingPerson = true
                    },
                    onOpenSimilar: openSimilar,
                    onRoute: onRoute
                )
            } else {
                // One frame at most: the model is built in `.task` because the auth snapshot and the
                // playlist credentials are read from the keychain, which is not `init` work.
                Color.clear.background(ZebraColors.background)
            }
        }
        .task { buildModelIfNeeded() }
        // **The gate is live, not a snapshot taken at construction.**
        //
        // The model is built once, in the `.task` above. Its `gate` used to be whatever
        // `session.authSnapshot()` returned at that instant — so a title opened in the seconds between
        // the token arriving and the selected playlist finishing its load kept `hasPlaylist == false`
        // for as long as it stayed open, and the Play button asked for a playlist the user already had.
        // The owner found it by signing back in from the profile screen.
        //
        // `AuthSnapshot` is `Equatable` and `SessionStore` is `@Observable`, so reading it here is the
        // whole subscription: any change to the token, the plan or the selected playlist re-evaluates
        // this and hands the model the new answer.
        .onChange(of: session.authSnapshot()) { _, snapshot in
            model?.updateGate(snapshot)
        }
        // **This screen owns Back, and says so.**
        //
        // The owner: Back inside Details *"goes to Home but the sidebar opens and takes focus."* Both
        // halves came from the same mistake — Details is pushed inside `HomeScreen`'s own
        // `NavigationStack`, so `navigationState.canPop` is false for it and `BackAction` read the
        // screen as the Home tab, whose Back means "go to the rail". A screen presented over the feed
        // is not the tab underneath it. Registering here is what tells the shell that, and it nests:
        // a Details pushed from More Like This registers over the first one, so Back peels them off in
        // order.
        .dismissRegistration { dismiss() }
        // **The pure-Swift Person screen** (KI-57). What was here was `PersonContentView`, the KMP
        // screen driving the 2 000-line shared `ContentFeedView`: it could show neither an error nor an
        // empty person, and its detail request went to `/api/v1/contents/persons/{id}`
        // (`DetailApi.kt:447`) — the path React documents as a 404 (`useGetPersonDetailsQuery.ts:57-59`).
        // So it 404'd every time and rendered a skeleton that never resolved. That is the endless
        // spinner the owner hit from Cast & Crew.
        .navigationDestination(isPresented: $isShowingPerson) {
            if let personTmdbId {
                // Registered below, for the same reason `DetailsScreenHost` is: Person is pushed, not a
                // tab, and its biography modal registers over it so Back closes the modal first.
                PersonScreen(
                    model: PersonViewModel(
                        tmdbId: personTmdbId,
                        service: FeedGraph.shared.person,
                        queryClient: FeedGraph.shared.queryClient,
                        // Only for the hero's `/minify` while focus is on the credits — the credits
                        // themselves come from `person`.
                        feed: FeedGraph.shared.feed
                    ),
                    // The sidebar's Right press. Without it focus goes to the rail and never comes
                    // back, because the shell disables the content while the rail holds it.
                    resumeFocusRequest: navigationViewModel.contentResumeFocusRequest,
                    // The shell's own latch — it is what keeps the rail from stealing focus
                    // out of an open modal, and the shipped account modals set the same one.
                    onModalPresented: { navigationViewModel.isModalPresented = $0 },
                    // A credit opens Details through the same push `More Like This` uses, so a title
                    // reached from a person behaves exactly like one reached from a recommendation —
                    // and unlike `SimilarContent`, a `FeedItem` already carries its own kind, so this
                    // route does not inherit KI-50.1's wrong-kind guess.
                    onSelect: { item in
                        similarItem = item
                        isShowingSimilar = true
                    }
                )
                .dismissRegistration { isShowingPerson = false }
            }
        }
        .navigationDestination(isPresented: $isShowingSimilar) {
            if let similarItem {
                // `AnyView` because the destination is this same view: without the erasure the return
                // type would be infinitely recursive.
                AnyView(DetailsScreenHost(item: similarItem, onRoute: onRoute))
            }
        }
        .fullScreenCover(item: $handoff) { handoff in
            // **No `.id(handoff.id)` here, deliberately.** Next Episode swaps the item while the cover
            // is up, and giving the content a new identity tore the player down and built another —
            // which the owner saw as the player closing and reopening. It is also unnecessary:
            // `VLCPlayerWrapperView.handleVideoURLChange` already watches its `videoURL` and re-prepares
            // in place (teardown, stop, cleanup, prepare at the new start position). The view stays, the
            // stream changes.
            player(for: handoff)
                // **The system was closing the player before anything of ours saw the press.**
                //
                // A device log settled it: pressing Esc on an open track picker exited the player with
                // no `⏮️ [VLC] Back` line — so `handleBackPress` never ran — and no `[BACK]` line
                // either, so `ZebraWindow`'s Menu hook never fired. Neither the player's four handlers
                // nor the shell's answered it. What closed the player was the presentation itself:
                // tvOS dismisses a `fullScreenCover` on Menu/Esc on its own, above the content.
                //
                // That is why three rounds of fixing the ladder changed nothing. The ladder was right
                // and unreachable, and each fix was tested against a press that never arrived.
                //
                // `interactiveDismissDisabled()` takes the dismissal away from the system, which is the
                // point: this player has a Back ladder — picker, then controls, then exit — and the
                // system's version knows only the last rung.
                .interactiveDismissDisabled()
        }
        .fullScreenCover(item: $trailer) { trailer in
            VLCPlayerWrapperView(
                videoURL: trailer.url,
                sourceURL: nil,
                contentTitle: trailer.title,
                isBuffering: false,
                thumbnailURL: nil,
                startPositionMs: 0
            )
        }
    }

    private func buildModelIfNeeded() {
        guard model == nil, let tmdbId = item.tmdbId, let kind = ContentKind(item.type) else { return }
        model = DetailsViewModel(
            tmdbId: tmdbId,
            kind: kind,
            // The card's own knowledge — used only when the cache has never heard of this title, i.e.
            // when `ContentStatusResolver` answers `isPlayable == nil`.
            isPlayableHint: item.isPlayable,
            // The progress this card was already drawing. Only consulted when the cache has none — which
            // it does for a beat after every login, and is when the owner saw `Play` on a
            // continue-watching title. See `DetailsViewModel.watchProgressHint`.
            watchProgressHint: item.watchProgress,
            gate: session.authSnapshot(),
            credentials: PlaylistCredentials(session.selectedPlaylist),
            contentService: FeedGraph.shared.content,
            providerSeries: FeedGraph.shared.providerSeries,
            favorites: FeedGraph.shared.favorites,
            youtube: FeedGraph.shared.youtube,
            queryClient: FeedGraph.shared.queryClient
        )
    }

    /// The existing player, same type and same parameter list as the shipped screen's — unless the
    /// mpv experiment is switched on.
    @ViewBuilder
    private func player(for handoff: PlayerHandoff) -> some View {
        if MPVPlayerLaunchArgument.isPresent() {
            mpvPlayer(for: handoff)
        } else {
            vlcPlayer(for: handoff)
        }
    }

    /// **The mpv screen, behind `-ZebraMPVPlayer`.**
    ///
    /// Here to answer one question in the real app rather than in a demo: does the subtitle ride up when
    /// the controls appear and drop back when they go, with its own background — which VLCKit cannot do,
    /// because it composites subtitles into the frame and exposes neither the text nor the margin.
    ///
    /// Watch progress is reported the same way and from the same reporter, so a title watched on this
    /// path still lands in Continue Watching. What it does **not** have is the caching proxy, track
    /// selection, the info panel and the seek bar — all of which live in `Player/**` and are not worth
    /// duplicating until the engine question is settled.
    @ViewBuilder
    private func mpvPlayer(for handoff: PlayerHandoff) -> some View {
        // `PlayerHandoff.videoURL` is a `String` because that is what `VLCPlayerWrapperView` takes; mpv
        // wants a `URL`. A stream URL that will not parse is not playable by either engine, so the
        // failure is shown rather than swallowed.
        if let url = URL(string: handoff.videoURL) {
            MPVPlayerScreen(
                url: url,
                title: handoff.title,
                startPositionSeconds: handoff.initialTimeSeconds,
                onDismiss: {
                    Task {
                        await progress.playbackEnded(current: 0, duration: 0)
                        model?.reappear()
                    }
                }
            )
            .task(id: handoff.videoURL) { progress.begin(Self.watchingMeta(from: handoff)) }
        } else {
            Color.black
                .ignoresSafeArea()
                .overlay(Text("This stream has no playable address.").foregroundStyle(.white))
        }
    }

    private func vlcPlayer(for handoff: PlayerHandoff) -> some View {
        VLCPlayerWrapperView(
            videoURL: handoff.videoURL,
            sourceURL: nil,
            contentTitle: handoff.title,
            isBuffering: false,
            thumbnailURL: handoff.backdrop ?? handoff.poster,
            startPositionMs: Int(handoff.initialTimeSeconds * 1_000),
            onDismiss: { current, duration, _ in
                Task {
                    // The report the user actually feels: this is the position `Resume` will offer.
                    await progress.playbackEnded(current: Double(current), duration: Double(duration))
                    // Re-read the cache the player just wrote — that is what turns the button into
                    // `Resume …` on the way back (S7 §3.6). No request.
                    model?.reappear()
                }
            },
            // **The first tick is the initial report, and later ones are the periodic rung.**
            //
            // React reports on `onPlay` and then every two minutes. This player has no play callback —
            // `Player/**` is frozen (ground rule 1) — but its 30-second `progressTimer` only fires once the
            // duration is known (`VLCPlayerWrapperView.reportProgress`'s guard), which is the same
            // precondition the payload has. So the first tick stands in for `onPlay`: the divergence is
            // that a title abandoned inside 30 seconds leaves no row, where React would have written one at
            // position zero. Declared rather than hidden.
            onProgressUpdate: { current, duration in
                // Kept because **Next Episode has no position of its own to report.** The player's
                // `onDismiss` carries one and never fires on that path — the cover is not dismissed, its
                // content is replaced — so the last tick is the only record of where the user got to in
                // the episode they are leaving.
                lastReportedPosition = (Double(current), Double(duration))
                Task {
                    await progress.playbackStarted(current: Double(current), duration: Double(duration))
                    await progress.positionChanged(current: Double(current), duration: Double(duration))
                }
            },
            metadata: PlayerContentMetadata(
                title: handoff.title,
                description: handoff.subtitle,
                thumbnailUrl: handoff.backdrop ?? handoff.poster,
                contentType: handoff.kind == .series ? .episode : .movie,
                seasonNumber: handoff.season,
                episodeNumber: handoff.episode,
                episodeTitle: handoff.episodeName,
                // Identity, so the player can find the subtitle this title was last watched with. One
                // preference per series — inherited by every episode — and one per film, which is why the
                // series id travels rather than just the episode's own.
                tmdbId: handoff.tmdbId,
                seriesId: handoff.seriesId
            ),
            // **The button the player already had and nothing ever switched on.**
            //
            // `VLCPlayerWrapperView.onNextEpisode` and `PlayerInfoPanel`'s Next Episode button have both
            // been there since before the refactor; no caller ever passed the closure, so it was `nil`,
            // so the panel drew `More` instead — for the whole life of the app. Nothing in `Player/**`
            // changes here (ground rule 1): this supplies the argument it always asked for.
            //
            // Resolved here rather than inside the player because the player knows one episode and this
            // screen knows the series. That is the same split webOS has, where Flutter's player only
            // emits `player.nextEpisode` and `useNextEpisodeHandler` finds the episode and relaunches.
            onNextEpisode: nextEpisodeAction(after: handoff),
            isSeason: handoff.kind == .series
        )
        // **Before any tick can arrive.** `begin` resets the session's latches, so a second title played
        // straight after the first cannot inherit its "already reported" state — which would swallow the
        // new one's initial report entirely.
        .task(id: handoff.videoURL) { progress.begin(Self.watchingMeta(from: handoff)) }
    }

    /// The closure the player's **Next Episode** button runs, or `nil` when there is no next episode —
    /// which is what hides the button (`PlayerInfoPanel` draws `More` in its place).
    ///
    /// Reported first. The player's own `onDismiss` will not fire — the cover is not dismissed, its
    /// content is replaced — so without this the position the user reached in the episode they are
    /// leaving would never be written, and Continue Watching would still be offering the *previous*
    /// episode. `progress` already holds the running position from `onProgressUpdate`'s ticks.
    private func nextEpisodeAction(after handoff: PlayerHandoff) -> (() -> Void)? {
        // Only the *existence* of a next episode is decided here. Everything with a side effect happens
        // inside the closure: this runs during a view update, where touching the model would be the
        // "Modifying state during view update" warning at best and a loop at worst.
        guard handoff.kind == .series,
              let season = handoff.season,
              let episode = handoff.episode,
              let model,
              let next = NextEpisode.after(season: season, episode: episode, in: model.seasons)
        else { return nil }

        return {
            guard let following = model.handoff(source: .nextEpisode, episode: next) else { return }
            let position = lastReportedPosition

            // **The screen behind the player has to agree about which episode is current**, exactly as
            // `DetailsScreen.playEpisode` does before it hands off, and as React's own next-episode path
            // does with `setSelectedSeason`/`setSelectedEpisode`. Without it the selection still names
            // the episode that just finished, so `currentEpisode` and the watch progress written by the
            // new one disagree — and the Play button that greets the user on the way back is answering
            // for the wrong episode. `selectSeason` first: it clears the episode when the season really
            // changes, and does nothing when it does not.
            model.selectSeason(next.seasonNumber)
            model.selectEpisode(next)

            Task {
                // The episode being left, first — `playbackEnded` clears the reporter's meta, so this
                // has to happen before the new one claims it.
                await progress.playbackEnded(current: position.current, duration: position.duration)
                self.handoff = following

                // **Explicitly, not via the player's `.task(id:)`.**
                //
                // That is where the first episode's `begin` comes from, and relying on it here made the
                // whole swap hostage to a `fullScreenCover` re-evaluating its content for a changed
                // item — which it does not promise to do. A reporter with no meta drops every report
                // silently (`guard let meta else { return }`), so the symptom was the next episode
                // playing perfectly and writing nothing: watched, backed out of, and no progress.
                //
                // `begin` is idempotent — it resets the latches — so the `.task` running it again a
                // moment later costs nothing.
                progress.begin(Self.watchingMeta(from: following))
                lastReportedPosition = (0, 0)
            }
        }
    }

    /// The player hand-off, as `POST /v1/watching` needs it.
    ///
    /// `tmdbId` and `streamId` both travel: the payload needs one of them as identity and the server
    /// matches on whichever it recognises, so withholding either would narrow what it can resolve.
    private static func watchingMeta(from handoff: PlayerHandoff) -> WatchingMeta {
        WatchingMeta(
            kind: handoff.kind == .series ? .series : .movie,
            tmdbId: handoff.tmdbId,
            streamId: handoff.streamId,
            seriesId: handoff.seriesId,
            season: handoff.season,
            episode: handoff.episode,
            videoURL: handoff.videoURL
        )
    }

    /// **KI-50.1.** The recommended title opens with *this* screen's kind, not its own — reproduced from
    /// `MoreLikeThis.tsx:48-57`, whose own comment admits the guess. A series recommended from a movie
    /// page therefore opens as a movie and its `/static` 404s. `SimilarContent` does not carry a kind at
    /// all, which is the same gap one layer down.
    private func openSimilar(_ similar: ZebraCore.SimilarContent, kind: ContentKind) {
        similarItem = FeedItem(
            tmdbId: similar.tmdbId,
            name: similar.title,
            poster: similar.posterPath,
            backdrop: similar.backdropPath,
            type: kind == .movie ? .movie : .series,
            isPlayable: true
        )
        isShowingSimilar = true
    }

    struct TrailerPlayback: Identifiable {
        let url: String
        let title: String
        var id: String { url }
    }
}

extension PlayerHandoff: @retroactive Identifiable {
    /// **Constant, and that is the whole point.**
    ///
    /// This is the identity `.fullScreenCover(item:)` presents on, and a cover **dismisses and
    /// re-presents** when its item's id changes. It used to be the stream URL, so Next Episode did not
    /// swap a stream inside a live player — it destroyed the player and built another one. The device
    /// log says so in one run:
    ///
    ///     🛑 [VLC] STOPPED … 275002.mkv
    ///     [mvk-info] Destroyed VkDevice …
    ///     progress exit skipped — nothing worth sending      ← the *old* view's onDismiss
    ///     🎬 [DETAILS] … → Resume S01 • E04                  ← and its model.reappear()
    ///     ✅ proxying … :55475/275003.mkv
    ///     ✅ proxying … :55477/275003.mkv                    ← two cache sessions for one episode
    ///
    /// That one re-presentation is every symptom the owner reported: the player visibly closing and
    /// reopening; no cover, because `isSwitchingStream` belongs to a view that was being destroyed; two
    /// proxy sessions racing, the first shut down mid-header (`mkv: Unexpected end of file`); and the
    /// new episode writing no progress at all, because the dying view's `onDismiss` called
    /// `playbackEnded` **after** the swap had already handed the reporter the new episode's meta, and
    /// `playbackEnded` clears it.
    ///
    /// One player, one presentation. The stream inside it changes through `videoURL`, which
    /// `VLCPlayerWrapperView.handleVideoURLChange` already watches and re-prepares in place. Which
    /// title is playing is `watchingMeta`'s business, not the presentation's.
    public var id: String { "player" }
}


#Preview {
    SidebarNavigationView()
        .environmentObject(NavigationViewModel())
        .environmentObject(AddPlaylistPresenter())
}


// MARK: - Account

/// The account section: the menu, and the pages it pushes.
///
/// What was here was `AccountContentView`, a single flat page — the profile, and nothing else. React
/// has a menu of three (`Account.screen.tsx:32-71`) and two pages behind it that this app never had.
///
/// Ground rule 8 keeps this in the shell file rather than a new app-target file, exactly as
/// `DetailsScreenHost` is.
struct AccountSectionHost: View {
    @Environment(SessionStore.self) private var session
    /// **Two values, not the whole view model.** This was `@EnvironmentObject navigationViewModel`, which
    /// subscribes a view to *every* `@Published` field on it — and the shell writes several per focus
    /// event. The device log measured the result: `[ACCOUNT] rebuilds: 241` in one short session, about
    /// fifteen per keypress, each one re-running the `navigationDestination` closure. That churn is also a
    /// way to lose focus, since a view rebuilt under the focus engine has to be re-picked.
    ///
    /// It only ever needed these two.
    let resumeFocusRequest: Int
    let onModalPresented: (Bool) -> Void

    @State private var page: Page?

    private enum Page: Hashable {
        case profile
        case help
        /// The board's status page — what the plan *is*. Pressing Subscription used to land straight
        /// on the plan grid, which is the change flow answering a question nobody asked.
        case subscription
        /// The grid, reached from the status page's `Plan` pill.
        case plans
        case about
        /// A row the board has and the app does not, yet.
        case placeholder(AccountMenuRowKind)
    }

    /// **Built once, in `.task`, and never in `body`.**
    ///
    /// This was a computed property, so every evaluation of `body` read `session.tokenProvider` — and
    /// `SessionStore` is `@Observable`, so *reading* it in `body` subscribes this whole host to every
    /// write it receives. Any session write then rebuilt the host, the `navigationDestination` closure
    /// re-ran, and a **new view model** was constructed for whichever page was showing.
    ///
    /// That is the repeating animation the owner photographed at t0 and t1: a fresh
    /// `SubscriptionStatusViewModel` starts at `isLoading`, which draws four shimmer rows where two
    /// real rows will go, so the block's height jumps, the page re-lays out, and the whole screen
    /// slides — then the load finishes, the rows shrink, and the next rebuild starts it over.
    @State private var authService: AuthService?
    /// Likewise: one per page, for the life of the section. A view model rebuilt underneath a screen
    /// takes that screen's state with it.
    @State private var accountModel: FeatureAccount.AccountViewModel?
    @State private var subscriptionModel: SubscriptionStatusViewModel?
    @State private var paymentModel: PaymentFlowViewModel?
    @State private var helpModel = HelpFeaturesViewModel()

    /// The sign-in overlay for a guest, built on demand.
    ///
    /// Non-`nil` means it is up. A fresh wizard per presentation rather than one kept around: the machine
    /// is single-use — `CentrifugoClient` is, and `LoginWizardViewModel` carries a
    /// `didProcessLoginPush` latch that must not survive into a second attempt.
    @State private var loginWizard: LoginWizardViewModel?
    @State private var aboutModel = AboutZebraViewModel()

    /// Everything that needs the session, built the once. `body` never touches `session` again.
    private func buildModelsIfNeeded() {
        guard authService == nil else { return }
        let auth = AuthService(client: APIClient(tokenProvider: session.tokenProvider))
        authService = auth
        accountModel = FeatureAccount.AccountViewModel(
            session: session,
            auth: auth,
            queryClient: FeedGraph.shared.queryClient
        )
        subscriptionModel = SubscriptionStatusViewModel(
            service: FeedGraph.shared.payment,
            queryClient: FeedGraph.shared.queryClient,
            // What `/v1/me` already told us, for the fields the payment endpoint leaves null.
            sessionSubscription: { [session] in session.subscriptionPlan }
        )
        paymentModel = PaymentFlowViewModel(
            service: FeedGraph.shared.payment,
            queryClient: FeedGraph.shared.queryClient,
            hasUsedFreeTrial: session.hasUsedFreeTrial,
            syncSession: { [session] in await session.loadSession() }
        )
    }

    /// Build the wizard and put the overlay up. See `loginWizard`.
    private func presentLoginModal() {
        guard let authService else { return }
        loginWizard = LoginWizardViewModel(
            authService: authService,
            sessionStore: session,
            makeEventSource: { CentrifugoClient(transport: URLSessionWebSocketTransport()) }
        )
    }

    /// Back, inside the account section. The plan grid is the one that must not pop to the menu: it was
    /// pushed from the status page, so Back belongs there.
    private func popAccountPage(from destination: Page) {
        page = destination == .plans ? .subscription : nil
    }

    var body: some View {
        // **Counting rebuilds, because that is the question.** The owner is watching the title and the
        // branded square animate in, restart, and animate in again on this screen. A transition that
        // replays is a view being removed and re-inserted, and the only thing that does that on its
        // own is the tree above it being rebuilt in a loop.
        //
        // This host reads `SessionStore` — an `@Observable` — in `authService`, so any write to the
        // session re-evaluates it. Whether that is happening once or a hundred times a second is the
        // difference between a red herring and the cause, and it is not something to reason about
        // from the outside.
        let _ = AccountLog.rebuild()

        return ZStack {
            // **A sibling over a disabled page**, which is the only reliable focus trap on this platform —
            // `.overlay` content inherits the environment it decorates, `.disabled` included, so the trap
            // would close on the modal too.
            section
                .disabled(loginWizard != nil)
                .allowsHitTesting(loginWizard == nil)

            if let loginWizard {
                LoginModal(viewModel: loginWizard) { outcome in
                    self.loginWizard = nil
                    onModalPresented(false)
                    switch outcome {
                    case .signedIn:
                        // Nothing to **route** — the screens read `SessionStore`, which the wizard has
                        // already written, and Profile redraws itself as a signed-in account.
                        //
                        // ⚠️ But the session still has to be completed. A login stores only the playlist
                        // its WS push carried, and `hasValidSelectedPlaylist` rejects a payload missing
                        // any of `id` / `providerUrl` / `username`; nothing else ever asks, because
                        // `setSelectedPlaylist` has no production caller. The app-level `completeLogin`
                        // re-reads `/v1/me` for exactly this, and this path — the profile section's own
                        // modal — never reached it. The owner signed in here and Details then read
                        // `hasPlaylist == false` for the rest of the session.
                        NotificationCenter.default.post(name: .userDidSignIn, object: nil)
                    case .needsPlan:
                        // React lets the router bounce this user (W4); the plan grid is right here.
                        page = .plans
                    case .cancelled:
                        break
                    }
                }
            }
        }
        .onChange(of: loginWizard != nil) { _, isPresented in onModalPresented(isPresented) }
    }

    private var section: some View {
        NavigationStack {
            AccountMenuScreen(logo: Image(AuthAssets.appLogoName)) { row in
                switch row {
                case .profile: page = .profile
                case .help: page = .help
                case .subscription: page = .subscription
                // The board drew these two before there was anywhere for them to go. Saying so beats
                // a row that swallows the press and leaves the user wondering whether it registered.
                case .about: page = .about
                // Customization is still the board drawing ahead of the app.
                case .customization: page = .placeholder(row)
                }
            }
            .navigationDestination(item: $page) { destination in
                Group {
                    switch destination {
                case .profile:
                    if let accountModel {
                    AccountProfileScreen(
                        model: accountModel,
                        logo: Image(AuthAssets.appLogoName),
                        // The guest's Sign In and the sign-out route both go through the app's own
                        // notifications, which `tvOSApp` already listens for and turns into a phase
                        // change. Reusing them means this screen does not have to know what a phase is.
                        // **Sign in without leaving the screen.** This used to post `.userDidLogout`,
                        // which tore the session down and reset the app to the login route — the guest lost
                        // his place to reach a form he had not asked to leave for. React shows the same
                        // first three steps as an overlay (`LoginModal.tsx`) and returns him where he was.
                        onSignIn: presentLoginModal,
                        onSignedOut: { NotificationCenter.default.post(name: .userDidLogout, object: nil) },
                        onModalPresented: onModalPresented
                    )
                    }
                case .help:
                    // No hand-off closure any more: the guide plays **inline**, beside its chapter
                    // ladder, because the ladder is derived from playback position and a full-screen
                    // player leaves it nothing to track. See `HelpFeaturesScreen`.
                    HelpFeaturesScreen(model: helpModel, logo: Image(AuthAssets.appLogoName))
                case .about:
                    AboutZebraScreen(
                        model: aboutModel,
                        logo: Image(AuthAssets.appLogoName),
                        onUpdate: openStoreListing
                    )
                case let .placeholder(row):
                    AccountPlaceholderScreen(title: row.title, caption: row.caption)
                case .subscription:
                    if let subscriptionModel {
                    SubscriptionStatusScreen(
                        model: subscriptionModel,
                        logo: Image(AuthAssets.appLogoName),
                        onOpenPlans: { page = .plans },
                        onModalPresented: onModalPresented
                    )
                    }
                case .plans:
                    if let paymentModel {
                    PaymentFlowScreen(
                        model: paymentModel,
                        // Back to the status page, which now shows the plan they just bought — not
                        // out of the section entirely.
                        onComplete: { page = .subscription },
                        // No skip control: the board has none on this screen, and Back already
                        // returns to the status page.
                        onSkip: nil
                    )
                    }
                    }
                }
                // **Back, on the remote.** The owner: go into Help & Features, press Back, nothing.
                //
                // `NavigationStack` pops on Menu by itself — but only when nothing above it has
                // already taken the press, and every screen in this section installs an
                // `.onExitCommand` of its own for its modals. Handling it here, on the destination,
                // makes the pop explicit and independent of what any child does with the key.
                //
                // The plan grid is the one that must not pop to the menu: it was pushed from the
                // status page, so Back belongs there.
                .onExitCommand { popAccountPage(from: destination) }
                // …and again for the window-level catch, which is above every `onExitCommand` in the
                // app and therefore above the one directly overhead. See `ZebraDismissStack`.
                .dismissRegistration { popAccountPage(from: destination) }
            }
        }
        .task { buildModelsIfNeeded() }
        // Every screen in this section answers the sidebar's Right press through `entryFocus`, which
        // reads this. Set once, here, rather than threaded through five signatures.
        .environment(\.contentResumeFocusRequest, resumeFocusRequest)
    }

    /// Open this app's store page.
    ///
    /// ⚠️ **tvOS has no reliable public way to do this.** `UIApplication.open` exists, but tvOS does
    /// not register the App Store's URL schemes the way iOS does, so this may simply do nothing on
    /// device. It is wired because the board draws the button and because the failure is silent and
    /// harmless — not because it is known to work. Flagged for the owner: if it does nothing, the
    /// honest fix is to drop the button and leave the "Update Available" row to say its piece.
    private func openStoreListing() {
        guard let id = Bundle.main.bundleIdentifier,
              let url = URL(string: "itms-apps://apple.com/app/id\(id)") else { return }
        UIApplication.shared.open(url)
    }

}

/// A menu row the board drew before its page existed.
///
/// Deliberately not a blank screen and not a silently-dead row: it names the thing and says it is not
/// here yet, which is the only honest option until Customization and About Zebra are built.
struct AccountPlaceholderScreen: View {
    let title: String
    let caption: String

    var body: some View {
        VStack(spacing: Spacing.medium) {
            Text(title)
                .zebraTextStyle(ZebraTypography.titleLarge)
                .foregroundStyle(ZebraColors.textPrimary)
            Text(caption)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textTertiary)
            Text(AccountStrings.comingSoon)
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textSecondary)
                .padding(.top, Spacing.xLarge)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZebraColors.background)
    }
}

/// How often the account section rebuilds. See `AccountSectionHost.body`.
///
/// Rate-limited on purpose: if the answer is "constantly", an unthrottled print would drown the log
/// the way the search page's per-rebuild line did, and the count is the useful part anyway.
enum AccountLog {
    private static var count = 0
    private static var lastReport = Date.distantPast

    @MainActor
    static func rebuild() {
        count += 1
        let now = Date()
        guard now.timeIntervalSince(lastReport) >= 1 else { return }
        lastReport = now
        print("[ACCOUNT] rebuilds: \(count)")
    }
}
