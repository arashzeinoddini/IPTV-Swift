import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

// MARK: - Focus

/// The screen's focus enum — **one per screen**, per focus-playbook rule 1.
///
/// The card case carries **positions, not identities**. That is what lets focus survive a row growing a
/// page underneath it: "row 2, card 7" stays valid when items 11…20 arrive, whereas a tag built from the
/// item's id would be invalidated by any content change at that position. Rows only ever append in S2, so
/// a row's index is stable for the life of the screen.
public enum HomeFocus: Hashable, Sendable {
    case headerCardCTA
    case refresh
    case card(rowIndex: Int, itemIndex: Int)

    var cardPosition: (row: Int, item: Int)? {
        guard case let .card(rowIndex, itemIndex) = self else { return nil }
        return (rowIndex, itemIndex)
    }
}

// MARK: - Image URLs

// MARK: - Row

/// One feed row: `PosterRow` filled with focusable cards, or the same row filled with placeholders.
///
/// Both states go through the **same** `PosterRow` with the same `PosterRowMetrics.standard`, so the
/// title band, the row height, the card sizes and the lane spacing are identical by construction
/// (S2 §4.6). The only difference between a loading row and a loaded one is what sits inside each card
/// frame.
struct HomeFeedRowView: View {
    let row: HomeRow
    let rowIndex: Int
    let rankBadge: (Int) -> Image?
    let onSelect: (FeedItem) -> Void
    /// Select held for `CardMenuPressArbiter.holdDuration` on the card at this index.
    let onLongPress: (Int) -> Void
    /// The one card, anywhere on the screen, that publishes its frame and wears the focused
    /// treatment. See `HomeScreen.anchoredCard` for why this is not simply "the focused card".
    let anchoredCard: AnchoredCard?
    @FocusState.Binding var focus: HomeFocus?

    /// A card identified by both its row and its item, because the same title legitimately appears in
    /// two rows (favorites *and* trending) and only one of them is the one the menu is about.
    struct AnchoredCard: Equatable {
        let rowIndex: Int
        let itemID: FeedItem.ID
    }

    var body: some View {
        if row.items.isEmpty {
            // A row that is loading keeps its real title — it came with the collections call, so there
            // is no reason to show a placeholder for something we know.
            if row.isLoading {
                PosterRow(
                    title: row.title,
                    items: placeholderSlots,
                    // Same geometry as the loaded row, so nothing shifts when the cards arrive.
                    focusStop: PosterRowFocusStop(shape: .portrait)
                ) { slot in
                    placeholderCard(slot)
                }
            }
            // An empty, finished row renders nothing at all — but it never gets here: the view model
            // removes it from `rows` so vertical navigation cannot land on a 0-height row.
        } else {
            PosterRow(
                title: row.title,
                items: row.displayedItems,
                focusedItemID: focusedItemID,
                focusStop: focusStop
            ) { item in
                card(item)
            }
        }
    }

    /// The lane's geometry — how far it slides when focus moves, and how much room it keeps at each end so
    /// a grown card is never cut by the edge mask. See `PosterRowFocusStop`.
    ///
    /// A row's cards are one shape in practice (the feed groups by type), so the first item decides it. A
    /// Top-10 row needs both bands: rank 1's for the uniform slot, and rank 10's for the **last** item,
    /// which is 103 pt wider and would otherwise be clipped exactly where the owner is looking.
    private var focusStop: PosterRowFocusStop {
        let items = row.displayedItems
        return PosterRowFocusStop(
            shape: items.first.map(shape(for:)) ?? .portrait,
            badgeWidth: badgeWidth(for: 0),
            lastBadgeWidth: badgeWidth(for: max(0, items.count - 1))
        )
    }

    /// The focused card's item id, or `nil` when focus is elsewhere — what lets the lane keep its edge
    /// gradients off the focused card (`PosterRowFade`). The screen still owns the `@FocusState`; this
    /// only translates its position back into the identity the row indexes by.
    private var focusedItemID: FeedItem.ID? {
        guard let position = focus?.cardPosition,
              position.row == rowIndex else { return nil }
        let items = row.displayedItems
        guard position.item < items.count else { return nil }
        return items[position.item].id
    }

    /// A loading row's card. **Not focusable** — and the attempt to make it so is worth recording.
    ///
    /// The focus runaway looked like the focus engine skipping unfocusable shimmer rows, so these briefly
    /// became focusable buttons. The device log then showed the premise was false: every row is served
    /// from the persisted query cache within a millisecond of the collections call
    /// (`[ROWS] apply Trending → 100 items from 10 page(s)`), so a shimmer row is barely on screen and was
    /// never what focus was jumping over. Reverted — a focusable placeholder that answers to nothing is a
    /// focus target with no content behind it, which is its own bug.
    private func placeholderCard(_ slot: PlaceholderSlot) -> some View {
        ShimmerBox(
            width: ZebraLayout.posterCardWidth,
            height: ZebraLayout.posterCardHeight
        )
    }

    private var placeholderSlots: [PlaceholderSlot] {
        (0..<RowShimmer.placeholderCount).map(PlaceholderSlot.init(id:))
    }

    private struct PlaceholderSlot: Identifiable {
        let id: Int
    }

    // MARK: Card

    @ViewBuilder
    private func card(_ item: FeedItem) -> some View {
        let itemIndex = row.displayedItems.firstIndex(where: { $0.id == item.id }) ?? 0
        let tag = HomeFocus.card(rowIndex: rowIndex, itemIndex: itemIndex)
        let isAnchored = anchoredCard == AnchoredCard(rowIndex: rowIndex, itemID: item.id)

        Button {
            onSelect(item)
        } label: {
            artwork(for: item)
        }
        // The card is built *inside* the style — see `FeedCardButtonStyle`. Putting it in the label
        // under `.buttonStyle(.plain)` is what drew a white plate over it and ate the frame growth.
        .buttonStyle(
            FeedCardButtonStyle(
                shape: shape(for: item),
                badgeWidth: badgeWidth(for: itemIndex),
                // While the menu is up the system has taken focus away from the card (the content
                // behind the panel is disabled), and without this the poster would visibly shrink and
                // lose its halo underneath its own menu. The shipped `StickyScrollList` solves the same
                // problem with a 1-second focus-retention timer (`:145-157`); an explicit "this is the
                // card the menu belongs to" needs no timer and cannot expire while the panel is open.
                forcesFocusedAppearance: isAnchored,
                badge: badge(for: itemIndex)
            )
        )
        .focused($focus, equals: tag)
        // **The trigger.** `simultaneousGesture`, not `onLongPressGesture`, so the button's own press
        // handling is untouched — the gesture fires at 500 ms *while Select is still down*, and the
        // button's action still arrives on release. `CardMenuPressArbiter` is what swallows that
        // release, exactly as React's `keyup` handler checks `isDropdownOpen` before calling
        // `onShortPress` (`usePressAndHoldEnter.ts:157-163`).
        .simultaneousGesture(
            LongPressGesture(minimumDuration: CardMenuPressArbiter.holdDuration)
                .onEnded { _ in onLongPress(itemIndex) }
        )
        // Published for the anchored card only. Every mounted card evaluates this closure, but a
        // windowed row mounts ~10 of them (`PosterRowWindow`), and returning `nil` costs nothing.
        .anchorPreference(key: FocusedCardAnchorKey.self, value: .bounds) { anchor in
            isAnchored ? anchor : nil
        }
    }

    private func artwork(for item: FeedItem) -> some View {
        let size = shape(for: item).restingSize
        return LazyImageView(
            url: FeedImageURL.make(from: item.poster ?? item.backdrop),
            // tvOS's own focus parallax — the tilt that follows the thumb on the remote, and the sheen
            // that sweeps with it. Drawn by the system from this artwork; see `ParallaxPosterImage` for
            // why it cannot be done from SwiftUI. The card's frame growth is unaffected: the system's
            // effect applies to the image inside the card, not to the item's footprint, so nothing in
            // `PosterCardLayout` moves.
            usesParallax: true
        ) {
            ShimmerBox(width: size.width, height: size.height)
        }
    }

    /// The Top-10 rank numeral, in its own band at the card's leading edge.
    ///
    /// The art lives in the **app's** asset catalog as `g1`…`g10` (`FeedSectionRowView.swift:1042-1048`),
    /// which a package cannot reach — so the host passes it in, exactly as `FeatureAuth` does for
    /// `brand-logo` (`AuthAssets`). `SidebarNavigationView.swift:477` supplies `Image("g\(rank)")`; the
    /// text stand-in below is only ever seen in a package preview or a test.
    ///
    /// ## S2 fix — the band, not an offset overlay
    ///
    /// This used to be `.frame(width:).offset(x: -width)` inside `PosterCard`'s leading **overlay**: an
    /// overlay consumes no layout width, so the numeral was drawn entirely *outside* the card and, with
    /// only the lane's 40 pt gap to live in, spilled 63 pt onto the neighbouring poster — and, being a
    /// later sibling in the `HStack`, painted *over* it.
    ///
    /// The shipped row instead reserves the numeral a real leading band inside a fixed-width item and
    /// draws the poster on top of it (`TopTenBadge`), which is what makes the focused poster grow over
    /// the numeral while every neighbour stays put. `PosterCard`'s badge slot now lays the badge out that
    /// way, so all this has to supply is the art and the band's width.
    @ViewBuilder
    private func badge(for itemIndex: Int) -> some View {
        if row.isTopTen {
            let rank = itemIndex + 1

            if let image = rankBadge(rank) {
                // `.fit` inside a band of `bandWidth` reproduces the shipped `badgeView`
                // (`FeedSectionRowView.swift:1042-1048`) exactly: the art's natural 103 × 140.
                image
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Text(String(rank))
                    .font(.system(size: TopTenBadge.bandHeight, weight: .heavy))
                    .foregroundStyle(ZebraColors.textPrimary)
                    .minimumScaleFactor(Self.rankFallbackMinimumScale)
                    .lineLimit(1)
                    .frame(height: TopTenBadge.bandHeight)
            }
        }
    }

    /// The leading band a card reserves for its rank numeral — `0` for every row but Top-10.
    private func badgeWidth(for itemIndex: Int) -> CGFloat {
        guard row.isTopTen else { return 0 }
        return TopTenBadge.bandWidth(rank: itemIndex + 1)
    }

    private func shape(for item: FeedItem) -> PosterShape {
        if row.isTopTen { return .topTen }
        switch item.type {
        case .movie, .series: return .portrait
        case .live: return .landscape
        case .genre: return .genre
        case .person: return .person
        }
    }

    /// How far the text stand-in may shrink to fit the band — rank 10 needs two digits in it.
    static let rankFallbackMinimumScale: CGFloat = 0.4
}

// MARK: - Card button style

/// Renders a `PosterCard` as a real `Button`'s body — the *only* sanctioned composition, and the one
/// `GallerySections` uses (`GalleryPosterCardStyle`) and the shipped app uses
/// (`FocusableCardButtonStyle`, applied at `FeedSectionRowView.swift:202`/`:541`/`:1031`).
///
/// ## Why the style and not the label
///
/// S2 put the `PosterCard` in the button's *label* under `.buttonStyle(.plain)`.
/// `NoSystemChromeButtonStyle` (T1.5d, `ZebraTextField.swift:444-482`) already recorded what that
/// does on tvOS: every **system** button style brings its own focus treatment, and `.plain` — despite
/// the name — still attaches the platform highlight to the label, an opaque rounded plate laid out
/// *outside* the label's bounds on all four sides. That plate is the flat white frame the owner saw,
/// it is drawn over the card's inset halo, and because it is sized and lifted by the system it
/// swallows the card's own
/// 240×360 → 320×452 frame growth. `.focusEffectDisabled()` does not switch it off: the plate is the
/// system style's own body, not `\.isFocusEffectEnabled` decoration.
///
/// The moment a **custom** `ButtonStyle` is supplied, SwiftUI resolves no system style at all, so the
/// button renders exactly what `makeBody` returns — the card, its halo, and its growth, and nothing
/// else. `@Environment(\.isFocused)` inside the style is the same seam `GalleryPosterCardStyle` and
/// `ZebraButtonStyle` read, so Home's card is now focus-rendered identically to the gallery's.
private struct FeedCardButtonStyle<Badge: View>: ButtonStyle {
    let shape: PosterShape
    /// The leading band the badge is laid out in — `0` for a card without one.
    let badgeWidth: CGFloat
    /// Renders as focused even when it is not — the card the open card menu belongs to.
    let forcesFocusedAppearance: Bool
    let badge: Badge

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(
            configuration: configuration,
            shape: shape,
            badgeWidth: badgeWidth,
            forcesFocusedAppearance: forcesFocusedAppearance,
            badge: badge
        )
    }

    private struct StyleBody: View {
        let configuration: Configuration
        let shape: PosterShape
        let badgeWidth: CGFloat
        let forcesFocusedAppearance: Bool
        let badge: Badge

        @Environment(\.isFocused) private var isFocused

        var body: some View {
            PosterCard(
                shape: shape,
                isFocused: isFocused || forcesFocusedAppearance,
                badgeWidth: badgeWidth
            ) {
                configuration.label
            } badge: {
                badge
            }
        }
    }
}

// MARK: - The menu's anchor

/// The frame of the one card the card menu is (or would be) about.
///
/// At most one card sets it, so `reduce` keeps whichever non-`nil` value arrives — there is nothing to
/// combine. An `Anchor<CGRect>` rather than a `CGRect` because the card lives inside a clipped,
/// offset lane inside a scroll view; resolving it against the screen's own `GeometryProxy` is the only
/// way to get a frame in the coordinate space the panel is placed in.
struct FocusedCardAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}
