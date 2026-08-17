import Foundation

// MARK: - Actions

/// What a card-menu row does when it is chosen.
///
/// The four cases are React's `FeedCardDropdownAction`
/// (`components/shared/feed-grid/FeedGridItemDropdown.tsx:13-17`) unchanged — the set is closed on both
/// sides, which is what lets `CardMenu.outcome(after:…)` be exhaustive.
public enum CardMenuAction: String, Equatable, Sendable, CaseIterable {
    case details
    case removeFromContinueWatching
    case toggleFavorite
    case cancel
}

/// One rendered row of the menu: what it says, what it draws, and what it does.
///
/// A value, not a view — the whole point of S3's model is that no view decides what is in the menu.
public struct CardMenuEntry: Equatable, Sendable, Identifiable {
    public let action: CardMenuAction
    public let title: String
    /// SF Symbol, trailing-aligned. `nil` for Cancel, which has no glyph in either app.
    public let systemImage: String?

    public var id: CardMenuAction { action }

    public init(action: CardMenuAction, title: String, systemImage: String?) {
        self.action = action
        self.title = title
        self.systemImage = systemImage
    }
}

// MARK: - Copy and glyphs

/// The menu's user-facing strings.
///
/// Constants rather than literals at the call site, for the reason `HomeErrorView` uses the same shape
/// (S2): there is no localization layer in `ZebraCore` yet — S10 owns it — and a named constant is what
/// makes the copy testable and greppable in the meantime.
///
/// Every string is React's, verbatim: `FeedGridItemDropdown.tsx:223` (Details), `:236` +
/// `FeedGridItem.tsx:72` (Remove from Continue Watching), `FeedLiveItem.tsx:322` (Remove from Recently
/// Watched), `:249` (the favourite pair), `:261` (Cancel).
public enum CardMenuCopy {
    public static let details = "Details"
    public static let removeFromContinueWatching = "Remove from Continue Watching"
    /// Live channels say "Recently Watched" — the same row is called that on the Lives screen.
    public static let removeFromRecentlyWatched = "Remove from Recently Watched"
    public static let addToFavorites = "Add to Favorites"
    public static let removeFromFavorites = "Remove from Favorites"
    public static let cancel = "Cancel"
}

/// The glyphs.
///
/// Three of the four come from the **shipped tvOS menu**, per ground rule 4 — `info.circle`,
/// `star.slash` and `minus.circle` at `FeedSectionRowView.swift:590, 597, 608`. React draws lucide
/// `Info` / `CircleMinus` / `Star` / `X`; only the *remove-favourite* glyph actually differs (`X` on the
/// web, `star.slash` on tvOS) and the shipped one wins.
public enum CardMenuSymbol {
    public static let details = "info.circle"
    public static let removeFromContinueWatching = "minus.circle"
    public static let addToFavorites = "star"
    public static let removeFromFavorites = "star.slash"
    /// Cancel is deliberately glyphless in both apps.
    public static let cancel: String? = nil
}

// MARK: - Row role

/// Which row the card was focused in.
///
/// The menu reads this twice: **favorites** rows force the favourite state to "on" even when no cache
/// says so, and both of them decide whether removing the item makes the card disappear on the spot.
///
/// React derives it from a **substring of the row key** — `rowKey.includes('continue_watching')` /
/// `rowKey.includes('favorites')` (`FeedGridRowV2.tsx:216-217`, `FeedLiveItem.tsx:68-69`) — the same
/// convention `FeedCollection.isSinglePage` already encodes, so `init(collection:)` reuses it rather
/// than spelling the fragments a third time.
public enum CardMenuRowRole: Equatable, Sendable {
    case ordinary
    case continueWatching
    case favorites

    public init(collection: FeedCollection) {
        if collection.isContinueWatching {
            self = .continueWatching
        } else if collection.isFavorites {
            self = .favorites
        } else {
            self = .ordinary
        }
    }
}

// MARK: - Status

/// What the app already knows about an item when the menu opens: is it favourited, is it resumable,
/// and which `watchId` a removal would have to send.
///
/// React answers this from the query cache (`CacheManager.getCardStatus`, `cache-manager.ts:767-833`)
/// and does it **only while the dropdown is open** — a pure cache read, never a request
/// (`FeedGridItem.tsx:374-380`). The Swift side keeps that rule; see
/// `CardMenuStatusResolver` for where the answer comes from on Home.
public struct CardMenuStatus: Equatable, Sendable {
    public let isFavorite: Bool
    /// The id `DELETE /v1/watching/{watchId}` needs. `nil` when nothing in the cache knows one.
    public let watchID: String?
    /// Live rows can know an item is recently-watched without knowing its `watchId`
    /// (`cache-manager.ts:776`, `FeedLiveItem.tsx:307`), which is why this is not just `watchID != nil`.
    public let isInContinueWatching: Bool

    public init(isFavorite: Bool = false, watchID: String? = nil, isInContinueWatching: Bool = false) {
        self.isFavorite = isFavorite
        self.watchID = watchID
        self.isInContinueWatching = isInContinueWatching
    }

    /// "Nothing cached." The honest default — React's `getCardStatus` returns all-false for an item no
    /// cache has seen, and so the menu offers *Add* to Favorites and no removal row.
    public static let unknown = CardMenuStatus()
}

// MARK: - The menu

/// **The whole decision**: whether a card has a menu at all, what is in it, in what order, and what the
/// first focused row is.
///
/// Nothing here is a view and nothing here reaches for state — `resolve` is a function of the item, the
/// row it sits in, the cached status and the session. That is deliberate: S2's `PosterRowFade`,
/// `HomeHeaderCard` and `FeedFocusRestore` established the pattern, and the alternative (a view that
/// works out its own menu from four `if`s) is exactly what makes "does a live card show Details?"
/// unanswerable without a device.
public struct CardMenu: Equatable, Sendable {
    /// In render order. **Empty means the card has no menu**, which is a real answer, not a failure.
    public let entries: [CardMenuEntry]
    /// The favourite state the labels were built from — carried so the caller does not re-derive it.
    public let isFavorite: Bool
    /// The id a `.removeFromContinueWatching` would send, when one is known.
    public let watchID: String?

    public init(entries: [CardMenuEntry], isFavorite: Bool = false, watchID: String? = nil) {
        self.entries = entries
        self.isFavorite = isFavorite
        self.watchID = watchID
    }

    public static let unavailable = CardMenu(entries: [])

    public var isAvailable: Bool { !entries.isEmpty }

    public func contains(_ action: CardMenuAction) -> Bool {
        entries.contains { $0.action == action }
    }

    /// The row focus lands on when the menu opens.
    ///
    /// React: *Details if shown, else Remove-from-continue-watching if shown, else the favourite row*
    /// (`FeedGridItemDropdown.tsx:82-86`). Cancel is **never** the entry point, which is why this is not
    /// simply `entries.first` — on a live card with no watch history the first two are absent and the
    /// favourite row is the answer.
    ///
    /// ⚠️ The shipped `AnchoredContextMenu` does the opposite: `defaultFocusId = items.last?.id`
    /// (`AnchoredContextMenu.swift:36`), i.e. **Cancel**. Behaviour comes from React (ground rule 4
    /// gives the *visual* to tvOS, not the state machine), so the first actionable row wins.
    public var initialFocus: CardMenuAction? {
        entries.first { $0.action != .cancel }?.action
    }

    // MARK: Resolution

    /// - Parameters:
    ///   - item: the focused card.
    ///   - row: which row it was focused in.
    ///   - status: what the caches know. `.unknown` is safe — it only ever removes rows.
    ///   - isGuest: a guest session has no menu at all.
    public static func resolve(
        item: FeedItem,
        row: CardMenuRowRole,
        status: CardMenuStatus = .unknown,
        isGuest: Bool
    ) -> CardMenu {
        guard isEnabled(for: item, isGuest: isGuest) else { return .unavailable }

        // React prefers the item's own `watchProgress.watchId` over the cache's
        // (`FeedGridItem.tsx:381`, `FeedLiveItem.tsx:279`): the card was rendered from the list that
        // owns the progress, so it is the fresher of the two.
        let watchID = item.watchProgress?.watchId ?? status.watchID
        let isFavorite = row == .favorites || status.isFavorite

        var entries: [CardMenuEntry] = []

        if showsDetails(for: item) {
            entries.append(
                CardMenuEntry(
                    action: .details,
                    title: CardMenuCopy.details,
                    systemImage: CardMenuSymbol.details
                )
            )
        }

        if showsRemoveFromContinueWatching(for: item, watchID: watchID, status: status) {
            entries.append(
                CardMenuEntry(
                    action: .removeFromContinueWatching,
                    title: item.type == .live
                        ? CardMenuCopy.removeFromRecentlyWatched
                        : CardMenuCopy.removeFromContinueWatching,
                    systemImage: CardMenuSymbol.removeFromContinueWatching
                )
            )
        }

        // Always present, on every kind that has a menu at all. Only the label flips.
        entries.append(
            CardMenuEntry(
                action: .toggleFavorite,
                title: isFavorite ? CardMenuCopy.removeFromFavorites : CardMenuCopy.addToFavorites,
                systemImage: isFavorite
                    ? CardMenuSymbol.removeFromFavorites
                    : CardMenuSymbol.addToFavorites
            )
        )

        entries.append(
            CardMenuEntry(
                action: .cancel,
                title: CardMenuCopy.cancel,
                systemImage: CardMenuSymbol.cancel
            )
        )

        return CardMenu(entries: entries, isFavorite: isFavorite, watchID: watchID)
    }

    // MARK: The three gates, each named

    /// Whether the card has a menu at all.
    ///
    /// * movie / series — `!isGuest && tmdbId != nil` (`FeedGridItem.tsx:76-77`)
    /// * live — `!isGuest && streamId != nil` (`FeedLiveItem.tsx:111`)
    /// * genre / person — **never**: `FeedGenreItem` and `FeedPersonItem` do not import the dropdown
    ///   at all, so there is no branch to port.
    ///
    /// ⚠️ **`isPlayable == false` does not suppress the menu**, in either app. An unavailable title
    /// still gets Details and Favorites — which is coherent (favouriting something your playlist
    /// cannot currently play is exactly how you find it again later), so it is ported rather than
    /// "fixed". A test pins it.
    ///
    /// ⚠️ Nor does an expired playlist or a lapsed subscription. React gates *playback* on the
    /// subscription (`FeedLiveItem.tsx:118-121`) and the menu on nothing but guest-ness.
    public static func isEnabled(for item: FeedItem, isGuest: Bool) -> Bool {
        guard !isGuest else { return false }
        switch item.type {
        case .movie, .series: return item.tmdbId != nil
        case .live: return item.streamId != nil
        case .genre, .person: return false
        }
    }

    /// Live cards have **no Details row**: `FeedLiveItem.tsx:320` passes `showDetails={false}`, because a
    /// channel has no details screen to open. Everything else defaults to showing it
    /// (`FeedGridItemDropdown.tsx:70`).
    static func showsDetails(for item: FeedItem) -> Bool {
        item.type != .live
    }

    /// Whether the removal row appears.
    ///
    /// The two apps' rules genuinely differ by kind, and both are ported:
    ///
    /// * movie / series — a resolved `watchId` is required (`FeedGridItem.tsx:381,395`). No id, no row:
    ///   there would be nothing to `DELETE`.
    /// * live — *any* of a watch id or the cache's `isContinueWatching` flag
    ///   (`FeedLiveItem.tsx:306-307`). The looser rule exists because the live removal patches the local
    ///   "Recently Watched" list first and only calls the API when an id happens to be known
    ///   (`FeedLiveItem.tsx:279-283`), so it is still useful without one.
    static func showsRemoveFromContinueWatching(
        for item: FeedItem,
        watchID: String?,
        status: CardMenuStatus
    ) -> Bool {
        if item.type == .live {
            return watchID != nil || status.isInContinueWatching
        }
        return watchID != nil
    }
}

// MARK: - While a request is in flight

/// How one row renders and behaves while some row's mutation is running.
///
/// ## The rule, and where each half comes from
///
/// **Behaviour is React's** (`components/ui/button.tsx`): the dropdown hands each mutating row its own
/// mutation's `isPending` — `favoriteLoading={toggleFavoriteMutation.isPending}` and
/// `continueWatchingLoading={deleteWatchProgressMutation.isPending}`
/// (`FeedGridItem.tsx:396-397`) — so **only the row that was pressed shows anything**, and Details and
/// Cancel are never given the flag at all. `isDisabled = disabled || isLoading` (`button.tsx:155`) then
/// stops that one row firing twice (`:73`, `:164`). The rest of the menu stays live, and the panel
/// stays open: React closes it from the mutation's own `onSuccess`/`onError`, not before
/// (`FeedGridItem.tsx:310-318, 337-346`).
///
/// **The visual is not React's, deliberately.** `button.tsx:183-185` replaces the label *and* the glyph
/// with a centred spinner, so a pressed row becomes an anonymous spinning dot. That is fine in a
/// pointer UI where the cursor is already on the button; at three metres it throws away the only clue
/// to which of *Add to Favorites* / *Remove from Continue Watching* is running. So the spinner takes
/// the **trailing glyph's slot** and the label stays — the owner's instruction, and the same invariant
/// the capsule has: **state may not change geometry.**
///
/// **`.disabled` is not how the press is blocked**, and that is the one genuinely load-bearing
/// departure. On tvOS a disabled view is not a focus candidate — it is the mechanism the panel's own
/// focus trap runs on (`HomeScreen` disables the feed behind it) — so disabling the row the user is
/// standing on would push focus somewhere else mid-request. `canActivate` says no instead, and the
/// row stays focusable throughout. React reaches the same *intent* through `data-focusable="false"`
/// (`button.tsx:159`) only because on the web the blur is harmless.
public struct CardMenuRowState: Equatable, Sendable {
    /// This row's own mutation is running: it shows the spinner.
    public let isPending: Bool
    /// Whether pressing it does anything.
    public let canActivate: Bool

    public init(isPending: Bool, canActivate: Bool) {
        self.isPending = isPending
        self.canActivate = canActivate
    }

    /// **Always `true`.** Every row keeps its place in the focus engine, pending or not — see the type
    /// doc. Expressed as a property rather than left implicit so the invariant has somewhere to be
    /// asserted, and so a future `.disabled(!isFocusable)` has to argue with a test first.
    public var isFocusable: Bool { true }

    /// The resting state: no request anywhere.
    public static let idle = CardMenuRowState(isPending: false, canActivate: true)
}

public extension CardMenu {
    /// - Parameters:
    ///   - action: the row being rendered.
    ///   - pending: the action whose request is in flight, or `nil`.
    static func rowState(for action: CardMenuAction, pending: CardMenuAction?) -> CardMenuRowState {
        guard let pending else { return .idle }

        if pending == action {
            // The pressed row: spinning, and refusing a second press.
            return CardMenuRowState(isPending: true, canActivate: false)
        }

        // Every other row is untouched — no spinner, still pressable. React's two loading flags are
        // per-mutation, so pressing *Add to Favorites* leaves Cancel working, and a user who changes
        // their mind is not trapped behind someone else's request.
        return .idle
    }

    /// Whether `action` may run while `pending` is in flight.
    ///
    /// Only a repeat of the running mutation is refused. `.cancel` and `.details` are deliberately
    /// still allowed — React never disables them, and on a TV "I pressed Favorite by mistake and now
    /// nothing responds" is worse than a dismissed panel whose request quietly finishes.
    static func allowsActivation(of action: CardMenuAction, whilePending pending: CardMenuAction?) -> Bool {
        rowState(for: action, pending: pending).canActivate
    }
}

// MARK: - What happens after

/// What the row does once an action has run.
///
/// Separated from the action itself because the same action has two endings: unfavouriting a title on
/// the Trending row leaves the card exactly where it is, while unfavouriting it **on the favorites row**
/// makes it disappear. React spells this out twice, once per card type
/// (`FeedGridItem.tsx:337-347`, `FeedLiveItem.tsx:262-269`).
public enum CardMenuOutcome: Equatable, Sendable {
    /// Close the menu and hand focus back to the card it belongs to.
    case dismiss
    /// Close the menu and navigate. Focus is **not** restored — the screen is leaving
    /// (`FeedGridItem.tsx:261-265`: the restore is skipped for `'details'` alone).
    case openDetails
    /// The card's owning row no longer contains it: drop it and move focus to a sibling.
    case removeCardFromRow
}

public extension CardMenu {
    /// - Parameters:
    ///   - action: what was chosen.
    ///   - row: the row the card sits in.
    ///   - succeeded: whether the mutation came back OK. A failure always just closes
    ///     (`FeedGridItem.tsx:317,345` — both `onError` handlers call the plain close).
    ///   - nowFavorite: the server's new favourite state, for `.toggleFavorite` only.
    static func outcome(
        after action: CardMenuAction,
        row: CardMenuRowRole,
        succeeded: Bool = true,
        nowFavorite: Bool? = nil
    ) -> CardMenuOutcome {
        switch action {
        case .details:
            return .openDetails
        case .cancel:
            return .dismiss
        case .toggleFavorite:
            // Only *un*favouriting removes, and only on the favorites row. Favouriting something while
            // standing on the favorites row is not reachable (the label would say Remove), and if it
            // were it must not delete the card.
            guard succeeded, row == .favorites, nowFavorite == false else { return .dismiss }
            return .removeCardFromRow
        case .removeFromContinueWatching:
            guard succeeded, row == .continueWatching else { return .dismiss }
            return .removeCardFromRow
        }
    }
}
