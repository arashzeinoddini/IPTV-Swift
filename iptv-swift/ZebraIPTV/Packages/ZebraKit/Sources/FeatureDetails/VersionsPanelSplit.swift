import Foundation
import ZebraCore

/// How the versions panel divides its list: **one card that only displays, and a scroller of cards that
/// take focus.**
///
/// A value rather than two `filter`s inside the view, because "the current version is not focusable" is
/// a *decision* and the previous round got it wrong by making every card a `Button`. React expresses the
/// same split structurally — the active card is rendered above the scroll container
/// (`Versions.tsx:167-181` vs `:194`) and created with `focusable: !isActive`
/// (`VersionCardItem.tsx:69`).
public struct VersionsPanelSplit: Equatable, Sendable {
    /// The selected version. Displayed above the scroller; **never a focus candidate**.
    public let current: ContentVersion?
    /// Everything else, in server order. These are the focusable rows, and moving between them is what
    /// scrolls the panel.
    public let others: [ContentVersion]

    public init(versions: [ContentVersion], selected: ContentVersion.Handle?) {
        let resolved = selected.flatMap { handle in versions.first { $0.handle == handle } }
        current = resolved
        others = versions.filter { $0.handle != resolved?.handle }
    }

    /// The number the `Other Versions (n)` heading prints.
    public var otherCount: Int { others.count }

    /// The panel draws nothing at all when there is nothing to draw — React returns `null`
    /// (`Versions.tsx:154-158`), not an empty state.
    public var isEmpty: Bool { current == nil && others.isEmpty }
}
