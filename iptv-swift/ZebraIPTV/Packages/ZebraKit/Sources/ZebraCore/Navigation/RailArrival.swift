import Foundation

/// What to do when a sidebar item receives focus.
///
/// ## The bug this exists to answer
///
/// The owner: *"the first time I go into a screen, focus gets stuck on the sidebar — or the sidebar stays
/// open while focus is in the page."* The device log says why, and it says it three times in the same
/// shape:
///
/// ```
/// [MOVE FOCUS] ➡️ Right pressed          →  focusedItem: account → nil
/// 🔵 focusedItem: nil → favorites        ←  nobody wrote this
///    expand=true isEnteringSidebar=true selectedItem=account newFocusedItem=favorites
///    🔀 wrong button focused → async redirect to account
///    ⏱ 0.05s → expandSidebar()
/// ```
///
/// and identically at boot: `search → nil`, then `nil → playLists` while the feed is still being fetched.
///
/// **Nothing in the app wrote those.** They are the focus engine filling a vacuum: for a moment the
/// content holds no focusable view — the rows have not arrived, or the anchor has just been re-laid-out —
/// and the rail is the nearest candidate on screen. The shell then read that arrival as *the user entered
/// the sidebar*, and did what that means: redirect to the selected tab and expand the rail. So the vacuum
/// became a decision, and the user landed on a drawn screen with the rail open over it.
///
/// ## The distinction, and why it is not "did the user press Left"
///
/// There is no Left handler to consult. Left out of the content is pure focus-engine geometry and the app
/// is never told. The signal that *is* available is whether the content has ever held focus on this
/// screen: a real Left press can only come from a user who is already in the content, and a vacuum-fill
/// can only happen before the content's own entry rule has landed. `hasContentTakenFocus` is that bit.
///
/// Two arrivals are legitimate without it, and both are ones the app asked for: a write the shell made
/// itself (`isExpected`), and Back resolving to `focusSidebar` — which goes through the same flag.
public enum RailArrival: Equatable, Sendable {
    /// The user is in the rail. Expand it and settle focus on the selected tab.
    case accept
    /// The engine parked here because the content had nothing to offer. Put focus back in the content and
    /// leave the rail alone — **do not expand**, because expanding is what the user sees as the bug.
    case bounceToContent

    /// - Parameters:
    ///   - isExpected: the shell wrote `focusedItem` itself — a tab press, Back resolving to
    ///     `focusSidebar`, or the redirect that corrects a geometric landing. Always legitimate.
    ///   - hasContentTakenFocus: whether the current screen's own entry rule has landed since the screen
    ///     was built. Until it has, the content cannot be where the user was, so an arrival here is a
    ///     vacuum-fill.
    ///   - isEnteringRail: whether focus came from outside the rail (`old == nil`). Movement *within* the
    ///     rail is never in question.
    public static func resolve(
        isExpected: Bool,
        hasContentTakenFocus: Bool,
        isEnteringRail: Bool
    ) -> RailArrival {
        guard isEnteringRail else { return .accept }
        if isExpected { return .accept }
        return hasContentTakenFocus ? .accept : .bounceToContent
    }
}
