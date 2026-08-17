import Foundation

/// Where focus can be on the Person screen.
///
/// Two regions, in React's own vertical order: the biography card, then the credit rows
/// (`Person.screen.tsx:83-84`). React gives the biography the entry focus explicitly —
/// `useFocusOnMount(FOCUS_KEYS.PERSON_SCREEN.OVERVIEW.BIOGRAPHY, 100)` (`PersonOverview.swift:43`) —
/// and that is reproduced, because the alternative on tvOS is the engine picking whatever is
/// topmost-leading and the hero having no focusable child at all.
public enum PersonFocus: Hashable, Sendable {
    /// **The skeleton holds focus while the person is being fetched.**
    ///
    /// Not decoration. Entry focus cannot be written until the biography card exists, and the card
    /// does not exist until the request lands — so without this there is a window, as long as the
    /// network, in which the content has nothing focusable at all. The engine then gives focus to the
    /// only thing that will take it, the sidebar rail, which expands; the later write moves focus to
    /// the card but nothing tells the rail to collapse again.
    ///
    /// That is the intermittency the owner saw — *"on one person the card had focus but the sidebar
    /// stayed open, on another it worked"* — and the difference between the two is whether the person
    /// was already in the query cache. `DetailsScreen` avoids it the same way and says so: while the
    /// screen is a skeleton, the skeleton holds focus, so the remote is never dead.
    case skeleton
    case biography
    case card(row: Int, item: Int)

    /// The row index this focus sits in, or `nil` for the biography.
    public var rowIndex: Int? {
        if case let .card(row, _) = self { return row }
        return nil
    }

    public var itemIndex: Int? {
        if case let .card(_, item) = self { return item }
        return nil
    }
}
