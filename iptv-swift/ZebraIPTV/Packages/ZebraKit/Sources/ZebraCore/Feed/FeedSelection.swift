import Foundation

// MARK: - The filter

/// The genre a feed screen is narrowed to.
///
/// `id` is what goes on the wire as `genre_id`; `name` is display-only — React carries it alongside the
/// id in the same route params (`FeedGenreItem.tsx:113-116`) and the hero reads it back to mark which of
/// the focused title's genres is the active one (`ActiveHero.tsx:24`, `HeroCommonUi.tsx:112-126`).
public struct GenreFilter: Codable, Equatable, Sendable, Identifiable {
    /// The **collection item's own `id`**, not its `tmdbId`. React is explicit about this:
    /// `params: { genreId: item?.id?.toString() }` (`FeedGenreItem.tsx:115`). `tmdbId` is used by that
    /// same component only to pick a gradient (`:58`), never as the filter value.
    public let id: String
    /// The genre's display name, when the card had one.
    public let name: String?

    public init(id: String, name: String? = nil) {
        self.id = id
        self.name = name
    }
}

// MARK: - What pressing a card means

/// What Enter on a feed card does.
///
/// **A genre card is not a title.** This type exists because that one sentence was missing from the
/// screen: every card went to Details, which is right for a movie or a series and wrong for a genre —
/// the owner's report. In React the two endings are two different components' `onEnterPress`:
/// `FeedGridItem.tsx:253-266` pushes `details`, while `FeedGenreItem.tsx:111-117` re-pushes the
/// **current** route with a `genreId`, which is a filter on the feed, not a destination.
///
/// Live and person cards keep the Details ending they have today. React sends them elsewhere
/// (`FeedLiveItem` plays the channel, `FeedPersonItem` pushes `person`), and both are other slices' —
/// S6 and S5's — to write; nothing here should change while they are unowned.
public enum FeedSelection: Equatable, Sendable {
    /// Push the Details screen for this item.
    case openDetails(FeedItem)
    /// Narrow the feed to this genre. **The whole screen**, not the row the card sat in: React re-pushes
    /// the route, and the pushed screen passes `genreId` to `GET /v2/feed/home` *and* to every row's
    /// `GET /v2/feed/home/{key}` (`Home.screen.tsx:59`, `HomeFeedRow.tsx:66-74`).
    case filterByGenre(GenreFilter)
    /// Nothing to do.
    case ignored

    /// Resolves what a press on `item` means.
    ///
    /// ⚠️ **A genre card with no `id` is `.ignored`, and that is a deliberate divergence** (recorded in
    /// `KNOWN_ISSUES.md`). React pushes anyway: `item?.id?.toString()` is `undefined`, so the route it
    /// pushes is the *unfiltered* screen again — a duplicate of the screen the user is already on, which
    /// they then have to press Back to escape. Doing nothing is the same amount of filtering with none of
    /// the trap. The server is expected to send an `id` on every genre item; if one is ever missing the
    /// card simply does not respond.
    public init(item: FeedItem) {
        guard item.type == .genre else {
            self = .openDetails(item)
            return
        }
        guard let id = item.genreFilterID else {
            self = .ignored
            return
        }
        self = .filterByGenre(GenreFilter(id: id, name: item.name))
    }
}

public extension FeedItem {
    /// The value this card contributes as `genre_id`, or `nil` if it is not a genre card or carries no id.
    ///
    /// `wireID` is the server's `id` field — see `FeedItem.id` for why the *identity* is built from
    /// `tmdbId` instead, and `GenreFilter.id` for why the filter must use this one.
    var genreFilterID: String? {
        guard type == .genre else { return nil }
        return wireID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }
}
