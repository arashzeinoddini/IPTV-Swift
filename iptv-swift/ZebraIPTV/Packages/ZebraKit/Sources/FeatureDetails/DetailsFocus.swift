import Foundation

/// Every focusable position on the Details screen, as **one** value.
///
/// Focus-playbook rule 1: one `@FocusState` per screen, the screen owns it, components are *told* about
/// focus rather than owning it. The shipped Details screen is the counter-example — eight overlapping
/// `asyncAfter` timers at 0.05 / 0.1 / 0.2 / 0.25 / 0.3 / 0.5 s pushing focus around (research §8.3) —
/// and none of that is ported.
public enum DetailsFocus: Hashable, Sendable {
    /// While the whole-screen skeleton is up. It exists so the remote is never dead: a screen with no
    /// focus candidate swallows every press including Back.
    case skeleton
    case play
    case playFromBeginning
    case favorite
    /// A tab, by `DetailsTab.id` — not by index, because the list changes shape underneath it (three
    /// shimmer pills become N season tabs) and an index would silently point at a different tab.
    case tab(String)
    case version(Int)
    case episode(Int)
    case person(Int)
    case similar(Int)
    case trailer(Int)
    /// The two-step trailer modal's own button.
    case trailerModalPlay

    /// The tab this position belongs to, when it is a tab.
    public var tabID: String? {
        if case let .tab(id) = self { return id }
        return nil
    }

    /// The row index inside a right-hand panel, when it is one. Used for the per-panel focus memory.
    public var rowIndex: Int? {
        switch self {
        case let .version(index), let .episode(index), let .person(index),
             let .similar(index), let .trailer(index):
            return index
        default:
            return nil
        }
    }

    /// Whether this position is inside the right panel — i.e. whether Left should return to a tab.
    public var isInRightPanel: Bool { rowIndex != nil }
}
