import Foundation

/// What the remote's Back button does — React's rule, in one place.
///
/// ## The rule, from `useInputHandler.ts:56-104`
///
/// Back is **not** always "go back". React branches on one question: *is this screen one of the
/// sidebar's own tabs?*
///
/// ```
/// player / player-live        → the player handles it; the global handler does not touch it (:56-65)
/// a screen with a sidebar tab → focus moves to that tab's sidebar item (:84-96)
///     …and if focus is already in the sidebar → the app exits (:99)
/// anything else               → pop the stack (:103)
/// ```
///
/// `shouldHideSidebar` is `['player','login','wizard-login','splash']` (`:79-81`) and
/// `isinRootScreen` is a lookup in `SIDEBAR_DEFAULT_ITEMS` — search, home, movies, series, lives,
/// favorites, playlists, account (`constants/index.ts:61-70`).
///
/// The two conditions overlap: `player`, `login`, `wizard-login` and `splash` are not sidebar tabs
/// either, so the `shouldHideSidebar` half never decides anything on its own. Both are kept below
/// because removing one would be a silent behaviour change if a tab is ever added that also hides
/// the rail.
///
/// ## What this means in practice, and it is the part worth stating plainly
///
/// **Account is a sidebar tab; its sub-pages are not.** So Back on the account *menu* goes to the
/// sidebar, and Back on Profile, Help & Features, Subscription or About Zebra pops back to the menu.
/// Same for Details, Person, and a genre screen: they have no tab, so Back pops.
///
/// **A modal always wins.** React registers modal handlers in the capture phase and calls
/// `stopImmediatePropagation` (`useModalBackButton.ts:26-33`), so an open modal closes and nothing
/// below it sees the press. That is why this type takes `isModalPresented` first rather than leaving
/// each screen to remember.
public enum BackAction: Equatable, Sendable {
    /// Close the frontmost modal. Nothing else happens.
    case dismissModal
    /// Leave the press alone — the player owns it.
    case ignore
    /// Move focus to the sidebar item for the current screen.
    case focusSidebar(NavigationTab)
    /// Focus is already in the sidebar and this is a root screen: React exits the app here.
    ///
    /// ⚠️ **tvOS has no equivalent and must not invent one.** An app that quits itself on Back is
    /// rejected on this platform — the system Home button is the only way out, and pressing Back on
    /// the root screen is expected to do nothing. Reproduced as a distinct case rather than folded
    /// into `ignore` so the divergence is visible where the rule is written down.
    case exitApp
    /// Pop the navigation stack.
    case pop

    /// - Parameters:
    ///   - tab: the sidebar tab this screen belongs to, or `nil` for a pushed screen that has none.
    ///   - isSidebarFocused: whether focus is currently on the rail.
    public static func resolve(
        tab: NavigationTab?,
        isSidebarFocused: Bool,
        isModalPresented: Bool,
        isPlayerPresented: Bool
    ) -> BackAction {
        if isModalPresented { return .dismissModal }
        if isPlayerPresented { return .ignore }
        guard let tab else { return .pop }
        return isSidebarFocused ? .exitApp : .focusSidebar(tab)
    }
}

/// The sidebar's tabs, which is also the set of screens Back treats as roots.
///
/// `SIDEBAR_DEFAULT_ITEMS` (`constants/index.ts:61-70`), in its order.
public enum NavigationTab: String, CaseIterable, Sendable {
    case search
    case home
    case movies
    case series
    case lives
    case favorites
    case playlists
    case account
}
