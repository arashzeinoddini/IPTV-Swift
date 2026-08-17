import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// The left column below the hero: **a fixed head and a scrolling tail.**
///
/// ## Every row here is the app's button, because in React every row here is the app's button
///
/// Play, Add to Favorites and Play from Beginning are `<Button variant="ghost" className="!w-full h-20
/// !px-8 !rounded-full">` (`DetailsActionButtons.tsx:362-367, 388-393, 405-411`), and a tab row is the
/// **same component**: `<Button variant={isActive ? 'default' : 'ghost'} className="w-full text-3xl
/// py-4">` (`DetailsTabs.tsx:48-58`). So they are all `FocusableButton` here, and the bespoke row style
/// the previous round wrote is gone.
///
/// That answers the owner's report about the white background directly — see `Self.focusIsWhite`.
///
/// ## The split
///
/// React builds it as two siblings in a flex column (`Details.screen.tsx:89-97`): `DetailsActionButtons`
/// is a plain `<div className="space-y-2 mb-2">` (`:359`) with **no scroller**, and `DetailsTabs` is
/// `flex-1 min-h-0 overflow-y-auto` under a mask (`DetailsTabs.tsx:196`). The owner's description of the
/// same thing: when focus leaves the third button and lands on Season 1, *"that box scrolls up, and
/// scrolling up means it goes underneath Play from Beginning, while those three buttons stay where they
/// are, and the items that didn't fit on the screen appear one by one from the bottom."*
///
/// The tail is a plain stack translated by `.offset(y:)` — `PosterRow`'s construction, and for
/// `PosterRow`'s reason: no `ScrollView`, no `ScrollViewReader`, no `.clipped()`; the mask both fades the
/// tail and bounds it. Where it comes to rest is `ColumnFocusStop`.
struct DetailsActionColumn: View {
    let play: PlayActionResult
    /// The "choose another version" line, when there is one. There is **no** caption otherwise: React
    /// has nothing in that slot, so nothing is drawn and nothing is reserved.
    let subLine: String?
    let showsFavorite: Bool
    let isFavorite: Bool
    let isTogglingFavorite: Bool
    let showsPlayFromBeginning: Bool
    let tabs: [DetailsTab]
    /// Which tab's panel is currently showing. React styles that row `variant="default"` — a dark plate
    /// when it is not the focused row (`DetailsTabs.tsx:50`), which is how a viewer tells "this is the
    /// panel you are looking at" from "this is where focus is".
    let activeTabID: String?
    let onPlay: () -> Void
    let onPlayFromBeginning: () -> Void
    let onToggleFavorite: () -> Void
    @FocusState.Binding var focus: DetailsFocus?

    /// The tail's travel. Driven by `ColumnFocusStop`, never by a scroll view.
    @State private var advance: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0

    private let stop = ColumnFocusStop.standard

    /// **The white background is React's, and it is on every row.**
    ///
    /// The owner reported it as wrong; the coordinator asked for the trace rather than a flip. React's
    /// `Button` gives *both* variants used here the same focused treatment —
    /// `'bg-white text-black border-white scale-smooth shadow-lg'`, `components/ui/button.tsx:120-124`
    /// (`default`) and `:127-131` (`ghost`). There is no other focus style on these rows in React.
    ///
    /// So the fill stays, and what changed instead is everything about it that was *not* React:
    /// the capsule no longer overhangs the row (that 2 pt was `AnchoredMenu`'s design, not a house
    /// rule — see the owner's note on the version card), the Play button no longer sits on a second,
    /// non-scaling dark plate the board asked for, an inert Play button is no longer dimmed, and the
    /// active tab now has React's dark resting plate so that white means *focused* and nothing else.
    /// If the fill is still wrong after that, it is a change to React and needs to be recorded as one.
    static let focusIsWhite = true

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            pinnedHead
                // The head paints over the tail, so a row scrolling up passes beneath it.
                .zIndex(1)

            scrollingTail
        }
        // **The head is as tall as it is; the tail gets the rest.** Greedy, so the height the screen has
        // actually left over reaches the tail's `GeometryReader` — that measurement is
        // `ColumnFocusStop`'s viewport, and a viewport larger than the room available is a focus lock
        // that never engages. See `DetailsScreen.leftColumn`.
        .frame(maxHeight: .infinity, alignment: .top)
        // One grouping, so Left from anywhere in the column reaches the sidebar in one press rather
        // than walking row by row.
        .focusSection()
    }

    // MARK: - The head: three rows that never move

    private var pinnedHead: some View {
        VStack(alignment: .leading, spacing: Self.rowSpacing) {
            row(
                title: play.label,
                systemImage: play.icon.systemName,
                trailing: "",
                isActive: false,
                action: onPlay
            )
            .focused($focus, equals: .play)

            if let subLine {
                Text(subLine)
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(ZebraColors.textMuted)
                    .lineLimit(2)
                    .padding(.horizontal, Self.rowLabelInset)
            }

            if showsFavorite {
                row(
                    title: isFavorite ? DetailsStrings.removeFromFavorites : DetailsStrings.addToFavorites,
                    systemImage: isFavorite ? "xmark" : "star",
                    trailing: "",
                    isActive: false,
                    isLoading: isTogglingFavorite,
                    action: onToggleFavorite
                )
                .focused($focus, equals: .favorite)
            }

            if showsPlayFromBeginning {
                row(
                    title: DetailsStrings.playFromBeginning,
                    systemImage: "arrow.counterclockwise",
                    trailing: "",
                    isActive: false,
                    action: onPlayFromBeginning
                )
                .focused($focus, equals: .playFromBeginning)
            }
        }
        .padding(.bottom, Spacing.xSmall)
    }

    // MARK: - The tail

    /// The rows that scroll, and the two gradients that bound them.
    ///
    /// No `ScrollView` and no `.clipped()`: the mask does both jobs, which is `PosterRow`'s arrangement
    /// (see its lane's doc).
    ///
    /// **The mask is wider than the column, and that is what stops it cutting the focused row.** A mask
    /// bounds the view on *every* side, not only where it draws a gradient: its own frame is the masked
    /// view's frame, so everything outside that width is masked away. A focused button is
    /// `ZebraFocus.scaleButton` wide and casts `ZebraShadow.focusedControl`, both of which live outside it
    /// — so the row came out with a squared-off left edge and a clipped right one, while the same button in
    /// `pinnedHead`, which nothing masks, grew properly. The owner, comparing two screenshots of the two
    /// halves: *"the container that does the scrolling is cutting the buttons — I mean on the left and
    /// right."* Only the top and bottom edges are the mask's business, so it is relieved horizontally by
    /// exactly what the focused row needs.
    private var scrollingTail: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: Self.rowSpacing) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                    tabRow(tab, index: index)
                }
            }
            .frame(width: geometry.size.width, alignment: .top)
            .offset(y: -advance)
            .frame(height: geometry.size.height, alignment: .top)
            // Inside the `GeometryReader`, because the relief is a fraction of the row's own width.
            //
            // **A fade belongs on an edge where content is actually cut off, and nowhere else** — the
            // owner's rule for the feed rows (`PosterRowFade`), which is the same statement here: at rest
            // nothing has gone under the pinned buttons yet, and at the end there is nothing below.
            .mask {
                VStack(spacing: 0) {
                    edge(drawn: tailFade.top, colors: [.clear, .black], height: Self.tailTopFade)
                    Rectangle().fill(Color.black)
                    edge(drawn: tailFade.bottom, colors: [.black, .clear], height: Self.tailBottomFade)
                }
                .padding(.horizontal, -Self.focusRelief(rowWidth: geometry.size.width))
            }
            .onAppear { viewportHeight = geometry.size.height }
            .onChange(of: geometry.size.height) { _, height in viewportHeight = height }
        }
        .onChange(of: focusedTabIndex) { _, _ in settleTail() }
        .onChange(of: tabs.count) { _, _ in settleTail() }
        .animation(Self.tailAnimation, value: advance)
    }

    private var tailFade: ColumnFade {
        stop.fade(advance: advance, itemCount: tabs.count, viewportHeight: viewportHeight)
    }

    @ViewBuilder
    private func edge(drawn: Bool, colors: [Color], height: CGFloat) -> some View {
        if drawn {
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom).frame(height: height)
        } else {
            Rectangle().fill(Color.black).frame(height: height)
        }
    }

    /// The index of the focused tab row, or `nil` when focus is elsewhere — including on the pinned
    /// buttons, which is why the tail does not rewind when the user walks back up into them.
    private var focusedTabIndex: Int? {
        guard let id = focus?.tabID else { return nil }
        return tabs.firstIndex { $0.id == id }
    }

    private func settleTail() {
        advance = stop.advance(
            from: advance,
            focusedIndex: focusedTabIndex,
            itemCount: tabs.count,
            viewportHeight: viewportHeight
        )
    }

    @ViewBuilder
    private func tabRow(_ tab: DetailsTab, index: Int) -> some View {
        switch tab {
        case let .seasonPlaceholder(placeholderIndex):
            // Not focusable (focus-playbook rule 4) — and at the row's real height, so the list does
            // not resettle when the seasons arrive. The stagger is React's `index * 0.1s`.
            ShimmerBox(width: nil, height: Self.rowHeight, cornerRadius: CornerRadius.circle)
                .frame(maxWidth: .infinity)
                .opacity(Self.placeholderOpacity)
                .animation(
                    .easeInOut.delay(DetailsTabs.seasonPlaceholderStagger * Double(placeholderIndex)),
                    value: placeholderIndex
                )

        default:
            row(
                title: tab.title,
                systemImage: nil,
                trailing: tab.subtitle,
                isActive: tab.id == activeTabID,
                action: {}
            )
            .focused($focus, equals: .tab(tab.id))
        }
    }

    // MARK: - One row

    /// `variant: .default` for the row whose panel is showing, and for the rest React's `ghost` — which is
    /// `variant={isActive ? 'default' : 'ghost'}` (`DetailsTabs.tsx:50`). Both invert to white-on-black when
    /// focused; they differ only at rest, where `.default` is a dark plate and the others are nothing at all.
    ///
    /// **`.link`, not `.ghost`, and only because of the border.** The owner, on a screenshot of the column:
    /// *"go and remove the border on those buttons — nothing else, just take the border off."* React's
    /// `ghost` rests at `bg-transparent text-white border-transparent` (`ui/button.tsx:129`), so it has no
    /// border either; our `.ghost` carries a `white @ 0.2` hairline that `T1.5a` §5.3 introduced on its own.
    /// `.link` is the same variant without it — the spec's own row for it reads *"bg clear, fg white, no
    /// border"* — so this is a variant swap inside the design system rather than a restyle of a shared
    /// control, and `.ghost` stays as it is for the two auth screens that use it.
    ///
    /// **Left-aligned**, which is item 4 of the owner's report and also React's: its `Button` is
    /// `flex items-center space-x-2`, so the glyph and the label sit against the leading edge and the
    /// count is pushed to the trailing one by a `justify-between` span (`DetailsTabs.tsx:55-58`). Our
    /// `ButtonLabel` centres, so the label is built here instead.
    private func row(
        title: String,
        systemImage: String?,
        trailing: String,
        isActive: Bool,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        FocusableButton(
            variant: isActive ? .default : .link,
            size: .medium,
            isLoading: isLoading,
            isFullWidth: true,
            action: action
        ) {
            HStack(spacing: Spacing.small) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(Self.titleMinimumScale)
                Spacer(minLength: Spacing.medium)
                if !trailing.isEmpty {
                    Text(trailing)
                        .foregroundStyle(ZebraColors.textTertiary)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - Constants

    /// A row is a `.medium` `FocusableButton`, so its height is the button's — not a number of its own.
    static var rowHeight: CGFloat { ButtonSizeVariant.medium.metrics.restingHeight }
    static var rowSpacing: CGFloat { Spacing.xSmall }
    static var rowLabelInset: CGFloat { ZebraLayout.ButtonPadding.mediumHorizontal }
    static let placeholderOpacity: Double = 0.7
    static let titleMinimumScale: CGFloat = 0.7
    /// **Where the tail disappears under the head, and where it arrives from.** Both are one row, so the
    /// falloff each reserve is built from is half a row — which is exactly the "something is still there"
    /// the owner asked for at the bottom, and a clean dissolve rather than a cut at the top.
    static var tailTopFade: CGFloat { rowHeight }
    static var tailBottomFade: CGFloat { rowHeight }
    /// `PosterRow`'s lane curve: `easeOutCubic`, no overshoot. A spring on a whole column reads as a
    /// wobble rather than as a row lighting up.
    static var tailAnimation: Animation { PosterRowMetrics.laneAnimation }

    /// **How far a focused row reaches past the column, per side** — and therefore how far the tail's mask
    /// has to be relieved so it does not cut it (see `scrollingTail`).
    ///
    /// Two terms, both of them the focused button's own:
    ///  * the growth, which is centred, so half of `scaleButton - 1` lands on each side;
    ///  * the shadow, whose radius reaches that far again beyond the grown edge.
    ///
    /// Derived rather than typed in, so retuning `ZebraFocus.scaleButton` or `ZebraShadow.focusedControl`
    /// cannot leave a row clipped again.
    static func focusRelief(rowWidth: CGFloat) -> CGFloat {
        rowWidth * (ZebraFocus.scaleButton - 1) / 2 + ZebraShadow.focusedControl.radius
    }
}
