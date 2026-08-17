import Foundation
import ZebraCore

/// Which of the Favorites screen's five faces is showing.
///
/// React's `Favorites.screen.tsx` is a ladder of early returns and the order is load-bearing
/// (`:171-207`):
///
/// ```tsx
/// if (isLoading)                       return <FavoritesShimmer />          // :171
/// if (isGuest)                         return <IsGuestUser … />             // :179
/// if (!selectedPlaylist)               return <IsEmptyPage … />             // :189
/// if (favoritesCollections.length === 0) return <IsEmptyPage … />           // :199
/// …                                                                          // :209 the feed
/// ```
///
/// The two `IsEmptyPage` branches are **not** the same screen, and React says so in a comment at `:188`:
/// *"No active playlist — same gate as Lives (do not confuse with 'no favorites')"*. One of them offers a
/// way out (Manage Playlists); the other is a genuinely empty library and deliberately offers nothing
/// (`showManagePlaylists={false}`, `:204`).
public enum FavoritesScreenState: Equatable, Sendable {
    /// The cache has not been read yet. Distinct from `.empty`, which is a *read* that found nothing.
    case loading
    /// No account. React: `IsGuestUser`.
    case guest
    /// A real account with no usable playlist. React: `IsEmptyPage` **with** the Manage Playlists button.
    case noPlaylist
    /// A usable playlist and nothing favourited. React: `IsEmptyPage` with no button at all.
    case empty
    /// Rows. React: the hero and the feed.
    case content

    /// - Parameters:
    ///   - snapshot: `nil` means the session has not been read yet — `.loading`.
    ///   - rowCount: how many rows `FavoritesScreenRows` produced.
    ///
    /// The ladder is React's, in React's order. `hasPlaylist` stands in for `selectedPlaylist`: it is the
    /// same question (`hasValidSelectedPlaylist`) reduced to a boolean by `buildAuthSnapshot`.
    ///
    /// ⚠️ **A guest is checked before a playlist**, which matters because a guest has neither: reversing
    /// the two would show every guest the *add a playlist* prompt instead of the sign-in one.
    public static func resolve(snapshot: AuthSnapshot?, rowCount: Int) -> FavoritesScreenState {
        guard let snapshot else { return .loading }
        if snapshot.isGuest { return .guest }
        if !snapshot.hasPlaylist { return .noPlaylist }
        return rowCount == 0 ? .empty : .content
    }

    /// The copy for a state that has no rows, or `nil` for the two that do not show a message.
    public var message: FavoritesEmptyMessage? {
        FavoritesEmptyMessage.copy(for: self)
    }
}

/// What an empty Favorites screen says, and what — if anything — it offers to do about it.
///
/// ## Where this copy comes from
///
/// React, verbatim, at the three call sites named on each case. The **shipped tvOS** screen has its own
/// three strings (`FavoritesModels.swift:101-124`) and they are all different:
///
/// | state | React | shipped tvOS |
/// |---|---|---|
/// | guest | "Your Favorites Will Appear Here" / "Sign in to save movies, shows, and channels" | "No Favorites Yet" / "Add your first playlist to start saving favorite movies, shows, and channels." |
/// | no playlist | "No favorites yet" / "Add a playlist to start saving favorites." | *(no equivalent state)* |
/// | empty | "No favorites yet" / "Save movies, shows, and channels to find them here." | "No Favorites Yet" / "Add channels or shows to quickly find them later." |
///
/// React's win, under ground rule 4 — behaviour and copy are React's, implementation and visual treatment
/// are the shipped app's — and the tvOS strings are written down here rather than dropped, so the owner
/// can overrule with one edit. Note also that the tvOS config declares button titles
/// (`buttonTitle: "Add Play List"`) that the tvOS *view* never renders
/// (`FavoritesContentView.swift:274-325` draws title and description only); React does render its buttons,
/// and so do we.
public struct FavoritesEmptyMessage: Equatable, Sendable {
    public let title: String
    public let body: String
    /// `nil` when the screen deliberately offers nothing to press.
    public let action: FavoritesEmptyAction?

    static func copy(for state: FavoritesScreenState) -> FavoritesEmptyMessage? {
        switch state {
        case .loading, .content:
            return nil

        case .guest:
            // `Favorites.screen.tsx:180-185`, button `IsGuestUser.tsx:74`.
            return FavoritesEmptyMessage(
                title: "Your Favorites Will Appear Here",
                body: "Sign in to save movies, shows, and channels",
                action: .signIn
            )

        case .noPlaylist:
            // `Favorites.screen.tsx:190-194`, button `IsEmptyPage.tsx:50`.
            return FavoritesEmptyMessage(
                title: "No favorites yet",
                body: "Add a playlist to start saving favorites.",
                action: .managePlaylists
            )

        case .empty:
            // `Favorites.screen.tsx:200-205`. `showManagePlaylists={false}` — no button, on purpose:
            // the user has everything they need and simply has not saved anything yet.
            return FavoritesEmptyMessage(
                title: "No favorites yet",
                body: "Save movies, shows, and channels to find them here.",
                action: nil
            )
        }
    }
}

/// What the button on an empty Favorites screen does.
///
/// A value rather than a closure so the screen's decision is testable, and so the *destination* stays with
/// the host: `HomeScreen` already draws the same line for the header card's CTA
/// (`onHeaderCardAction`), because routes belong to the app's navigation and not to a package.
public enum FavoritesEmptyAction: Equatable, Sendable {
    /// React opens a `LoginModal` (`IsGuestUser.tsx:29`). tvOS has no such modal on this path — S1c left
    /// exactly two mid-session sign-in surfaces alive — so the host routes it to one of them.
    case signIn
    /// React `replace({ name: 'playlists' })` (`IsEmptyPage.tsx:27`).
    case managePlaylists

    /// The button's label. React's, at the two sites above.
    public var title: String {
        switch self {
        case .signIn: "Login"
        case .managePlaylists: "Manage Playlists"
        }
    }
}
