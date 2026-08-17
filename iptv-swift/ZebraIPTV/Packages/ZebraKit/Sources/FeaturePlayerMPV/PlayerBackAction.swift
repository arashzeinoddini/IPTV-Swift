import Foundation

/// What the Back button does in the player.
///
/// The rule is Flutter's, and it is short on purpose (`player_page_platform.dart:1592-1610`): whatever is
/// layered on top closes first, then the controls, and only a player with nothing open exits. The owner
/// stated the same two lines for tvOS — *"if the controls are open they should close; if the controls are
/// closed, only then leave the player."*
///
/// **Focus is not an input here, and that is the fix.** The tvOS version had grown a branch that returned
/// without doing anything when a meta button held focus — which is most of the time the controls are
/// open, since opening them puts focus on the bar and one Down moves it to the buttons. Back was silently
/// dead there: it neither closed the controls nor left. Flutter has no such branch, and the rule above
/// leaves no room for one.
public enum PlayerBackAction: Equatable, Sendable {
    /// Close the info panel; leave everything else as it is.
    case closeInfoPanel
    /// Close the subtitle/audio popup.
    case closeMetaPopup
    /// Hide the transport controls.
    case hideControls
    /// Leave the player.
    case exit

    /// The whole decision, in order. First match wins.
    ///
    /// Ordering is layering: the info panel and the popup are drawn over the controls, so a Back aimed at
    /// what the user is looking at has to reach them first. They are separate cases rather than one
    /// "something is open" because each is dismissed differently — the popup restores focus to the button
    /// it came from, the panel does not.
    public static func resolve(
        isInfoPanelVisible: Bool,
        isMetaPopupVisible: Bool,
        areControlsVisible: Bool
    ) -> PlayerBackAction {
        if isInfoPanelVisible { return .closeInfoPanel }
        if isMetaPopupVisible { return .closeMetaPopup }
        if areControlsVisible { return .hideControls }
        return .exit
    }
}
