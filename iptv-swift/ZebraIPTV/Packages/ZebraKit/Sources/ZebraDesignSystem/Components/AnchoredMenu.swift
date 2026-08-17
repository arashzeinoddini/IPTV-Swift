import SwiftUI

// MARK: - Placement (the testable decision)

/// Where the panel goes relative to the card it belongs to.
///
/// Pure value, per the T1.5a §2 testability rule: the `body` only applies it. Every number it needs
/// arrives as an argument, so the whole placement rule — including the two fallbacks — is exercisable
/// without a view.
///
/// ## The rule, and whose it is
///
/// This is the **shipped tvOS placement**, lifted from `AnchoredContextMenu.swift:44-58` under ground
/// rule 4: prefer the space to the card's **trailing** side, fall back to the **leading** side, and if
/// neither fits, centre the panel horizontally on the card and clamp it. Vertically the panel is always
/// centred on the card and clamped.
///
/// React does something different — `left: clamp(anchorRect.left, …)`
/// (`FeedGridItemDropdown.tsx:143-150`), i.e. the panel's left edge lines up with the *card's* left
/// edge, so the panel sits **over** the card. That works on a mouse-driven page where the pointer is
/// already on the card; on a TV it would hide the poster the menu is about, so the shipped behaviour is
/// the one ported. Recorded as a deliberate divergence.
public struct AnchoredMenuPlacement: Equatable, Sendable {
    /// Which of the three branches produced `origin` — exposed so a test can name the branch rather
    /// than inferring it from coordinates.
    public enum Side: Equatable, Sendable {
        /// Beside the card, on its trailing edge. The preferred outcome.
        case trailing
        /// Beside the card, on its leading edge.
        case leading
        /// Neither side had room: horizontally centred on the card and clamped to the container.
        case centered
    }

    /// The panel's **top-left corner**, in the container's coordinate space.
    public let origin: CGPoint
    public let side: Side

    public init(origin: CGPoint, side: Side) {
        self.origin = origin
        self.side = side
    }

    /// - Parameters:
    ///   - target: the card's frame, in the container's coordinate space.
    ///   - menuSize: the **panel's** measured size.
    ///   - containerSize: the space the panel must stay inside.
    ///   - margin: the clearance kept from every container edge, and between panel and card.
    ///   - horizontalOverflow: how far the focused row's pill hangs past the panel on **each** side
    ///     (`AnchoredMenuMetrics.pillOverflow`). Every fit test and clamp below is computed against the
    ///     panel *inflated by this*, because the pill is what the viewer sees reach the screen edge —
    ///     clamping the panel alone would cut the pill off on exactly the cards near an edge, which are
    ///     the ones the placement was written for.
    ///
    ///     The returned `origin` is still the **panel's** top-left, so the caller positions the panel
    ///     and the pill takes care of itself.
    public static func resolve(
        target: CGRect,
        menuSize: CGSize,
        containerSize: CGSize,
        margin: CGFloat = AnchoredMenuMetrics.standard.margin,
        horizontalOverflow: CGFloat = 0
    ) -> AnchoredMenuPlacement {
        // The widest thing drawn: the panel plus the pill's overhang on both sides.
        let visualWidth = menuSize.width + 2 * horizontalOverflow

        let proposedTrailing = target.maxX + margin
        let proposedLeading = target.minX - visualWidth - margin

        // ⚠️ The trailing test counts `margin` **twice** — once as the gap from the card and once as
        // the clearance from the container's own edge (`AnchoredContextMenu.swift:46`). That is not a
        // slip: it is what stops the panel from ending flush against the screen edge, where tvOS's
        // title-safe area would clip it. Reproduced deliberately, and pinned by a test.
        let fitsTrailing = proposedTrailing + visualWidth + margin <= containerSize.width
        let fitsLeading = proposedLeading >= margin

        // The leading edge of the *pill*, i.e. of everything.
        let visualX: CGFloat
        let side: Side
        if fitsTrailing {
            visualX = proposedTrailing
            side = .trailing
        } else if fitsLeading {
            visualX = proposedLeading
            side = .leading
        } else {
            visualX = clamp(
                target.midX - visualWidth / 2,
                lower: margin,
                upper: containerSize.width - visualWidth - margin
            )
            side = .centered
        }

        let y = clamp(
            target.midY - menuSize.height / 2,
            lower: margin,
            upper: containerSize.height - menuSize.height - margin
        )

        // Back from the pill's leading edge to the panel's.
        return AnchoredMenuPlacement(
            origin: CGPoint(x: visualX + horizontalOverflow, y: y),
            side: side
        )
    }

    /// `min(max(value, lower), max(lower, upper))`.
    ///
    /// The inner `max(lower, upper)` matters: when the panel is **taller than the container** the
    /// clamp's own bounds invert, and a naive `min(max(…))` would return the *upper* (negative) bound
    /// and push the panel off the top. This keeps `lower` winning, so an oversized panel is pinned to
    /// the leading/top margin and overflows the far edge instead — the same guard the shipped
    /// `clamp` closure has (`AnchoredContextMenu.swift:52,57`).
    static func clamp(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        min(max(value, lower), max(lower, upper))
    }
}

// MARK: - Metrics (the other testable value)

/// The panel's geometry and type. Pure value; the `body` only applies it.
///
/// ## Provenance
///
/// The four sizes below are **exact Figma values supplied by the owner, 2026-08-05**. They are not
/// derived from the spacing scale and must not be rounded onto it:
///
/// ```
/// panel                 440 × 274      (three rows)
/// row, unfocused        440 × 74
/// row, focused          470 × 78
/// ```
///
/// Three facts fall out of those numbers, and each is enforced below rather than approximated:
///
/// 1. **An unfocused row is exactly the panel's width** (440 = 440), so rows are full-bleed and
///    `horizontalPadding` is **zero**. The inset you see on a label belongs to the *label*
///    (`labelInset`), inside the row.
/// 2. **The focused capsule overhangs 15 pt per side horizontally and 2 pt per side vertically**
///    — `(470 − 440) / 2` and `(78 − 74) / 2` — growing about the row's centre in both axes, so the
///    label does not move when a row takes focus.
/// 3. **274 = 3 × 74 + 2 × 13 + 2 × 13**: the 52 pt left over after the rows divides evenly into
///    inter-row spacing and top/bottom padding. `height(rowCount:)` derives from that, so a two-row
///    menu (a card with no removal option) and a four-row one are right by construction.
public struct AnchoredMenuMetrics: Equatable, Sendable {
    /// **440** — Figma, owner 2026-08-05. (For the record: the shipped panel is a fixed 340,
    /// `AnchoredContextMenu.swift:28`, and React's is `w-[28rem]` = 448,
    /// `FeedGridItemDropdown.tsx:199`. Figma sits between them and wins.)
    public let width: CGFloat
    /// The **unfocused** row's height, and the height of the slot every row occupies. **74** — Figma,
    /// owner 2026-08-05.
    ///
    /// The focused capsule is 78, but that is 2 pt of *overhang* per side, not a taller slot — see
    /// `pillVerticalOverflow`. There is deliberately no focused row height here, because a focused row
    /// must not change the layout.
    public let rowHeight: CGFloat
    /// `VStack(spacing:)` between rows. **13** — Figma, owner 2026-08-05, via the 274 arithmetic.
    public let rowSpacing: CGFloat
    /// The panel's top and bottom padding. **13** — Figma, owner 2026-08-05, via the 274 arithmetic.
    /// Equal to `rowSpacing`: the crop's vertical rhythm is even.
    public let verticalPadding: CGFloat
    /// The panel's leading and trailing padding. **0** — Figma, owner 2026-08-05: an unfocused row is
    /// exactly as wide as the panel, so there is nothing to pad. Kept as a named zero rather than
    /// omitted, because "the rows are full-bleed" is a decision and a future reader will otherwise
    /// assume it was forgotten.
    public let horizontalPadding: CGFloat
    /// The panel's corner. **`CornerRadius.xxxxLarge` (32)** — the crop's radius is 0.072 of the
    /// panel's width, and 0.072 × 440 = 31.7. The one value here that *does* land on a scale member;
    /// 24 (`ZebraCard`'s) and 20 both undershoot the crop's *"noticeably rounder than a card"*.
    public let cornerRadius: CGFloat
    /// How far the focused capsule hangs past the row, per side, horizontally. **15** — Figma, owner
    /// 2026-08-05: `(470 − 440) / 2`.
    ///
    /// ⚠️ **This is what makes the pill break out of the panel** — the owner's correction to the first
    /// styling pass: *"in Figma, when you focus a button, the button itself goes outside the dropdown's
    /// frame."* Three things depend on it, each load-bearing: `pillNegativePadding` (how it is drawn,
    /// and why it cannot resize anything), the absence of any clip between the row and the screen
    /// (`AnchoredMenu.panel`), and `AnchoredMenuPlacement.resolve`'s `horizontalOverflow` (how it stays
    /// on screen).
    public let pillHorizontalOverflow: CGFloat
    /// The same, vertically. **2** — Figma, owner 2026-08-05: `(78 − 74) / 2`.
    public let pillVerticalOverflow: CGFloat
    /// The label's inset from the row's leading edge — **which is the panel's leading edge**, since the
    /// rows are full-bleed.
    ///
    /// **56**, measured off the board frame (`returning user- active playlists 11.png`: the label
    /// starts 55 pt inside a 437 pt panel). A Figma value, not a scale member — `Spacing.giant` (48)
    /// would move the label 8 pt.
    ///
    /// Constant across focus states by construction, which is the crop's own giveaway for a correct
    /// implementation: *"Details", "Remove From Favorites" and "Cancel" all begin on the same vertical
    /// line.* A test pins it.
    public let labelInset: CGFloat
    /// Clearance from the card and from every container edge.
    public let margin: CGFloat
    /// The trailing glyph's point size. **28** — 0.064 of the panel's width, the ratio the board's
    /// circle-minus measures.
    public let iconSize: CGFloat
    /// The glyph's weight. **`.light`** — the crop's icons are thin outlined marks (ⓘ, ⊖, ☆), not the
    /// filled or semibold ones the first pass drew.
    public let iconWeight: Font.Weight
    /// The row label. **`ZebraTypography.buttonLabel` (28)**, the size the board's rows measure.
    /// Rendered **bold in every state** — see `AnchoredMenuRowAppearance`.
    public let titleStyle: ZebraTextStyle
    /// The dimming behind the panel. **0.45, the shipped value** (`AnchoredContextMenu.swift:68`).
    /// React has no scrim at all; on a TV the panel needs the row behind it pushed back or the glass
    /// has nothing to separate it from.
    public let scrimOpacity: Double
    /// The panel's hairline.
    ///
    /// **1 pt white @ 0.15** — the crop's *"subtle lighter hairline border, not a hard edge"*, the same
    /// kind of stroke `ZebraCard`'s fallback wears. Drawn on **both** rendering paths, which departs
    /// from `ZebraCard`, where T1.5e removed it on the glass path because a 2 pt @ 0.3 line doubled the
    /// glass's own specular rim (`ZebraCardAppearance.drawsOwnBorder`). At half that weight the crop
    /// asks for a visible edge; if it reads doubled on device this is the value to take to 0.
    public let borderOpacity: Double
    public let borderWidth: CGFloat

    public init(
        width: CGFloat,
        rowHeight: CGFloat,
        rowSpacing: CGFloat,
        verticalPadding: CGFloat,
        horizontalPadding: CGFloat,
        cornerRadius: CGFloat,
        pillHorizontalOverflow: CGFloat,
        pillVerticalOverflow: CGFloat,
        labelInset: CGFloat,
        margin: CGFloat,
        iconSize: CGFloat,
        iconWeight: Font.Weight,
        titleStyle: ZebraTextStyle,
        scrimOpacity: Double,
        borderOpacity: Double,
        borderWidth: CGFloat
    ) {
        self.width = width
        self.rowHeight = rowHeight
        self.rowSpacing = rowSpacing
        self.verticalPadding = verticalPadding
        self.horizontalPadding = horizontalPadding
        self.cornerRadius = cornerRadius
        self.pillHorizontalOverflow = pillHorizontalOverflow
        self.pillVerticalOverflow = pillVerticalOverflow
        self.labelInset = labelInset
        self.margin = margin
        self.iconSize = iconSize
        self.iconWeight = iconWeight
        self.titleStyle = titleStyle
        self.scrimOpacity = scrimOpacity
        self.borderOpacity = borderOpacity
        self.borderWidth = borderWidth
    }

    public static let standard = AnchoredMenuMetrics(
        width: 440,
        rowHeight: 74,
        rowSpacing: 13,
        verticalPadding: 13,
        horizontalPadding: 0,
        cornerRadius: CornerRadius.xxxxLarge,
        pillHorizontalOverflow: 15,
        pillVerticalOverflow: 2,
        labelInset: 56,
        margin: Spacing.medium,
        iconSize: 28,
        iconWeight: ZebraTypography.Weight.light,
        titleStyle: ZebraTypography.buttonLabel,
        scrimOpacity: 0.45,
        borderOpacity: 0.15,
        borderWidth: 1
    )

    /// How far the capsule is pushed **outside the row's own bounds**, per side.
    ///
    /// Applied as a **negative padding on the row's `.background`**, and that is the whole trick: a
    /// `.background` is measured by its foreground and never the reverse, so the capsule cannot widen
    /// or heighten the row, the row cannot resize the panel, and **the panel's size does not change
    /// when focus moves**. Padding the row itself would have produced the overhang too — and would
    /// also have shifted the label, which is the crop's giveaway for a wrong implementation.
    public var pillNegativePadding: CGSize {
        CGSize(
            width: horizontalPadding + pillHorizontalOverflow,
            height: pillVerticalOverflow
        )
    }

    /// The focused capsule's full size — **the largest thing the panel draws**, and therefore what the
    /// placement clamp has to keep on screen. 470 × 78 at the standard metrics.
    public var pillSize: CGSize {
        CGSize(
            width: rowWidth + 2 * pillNegativePadding.width,
            height: rowHeight + 2 * pillVerticalOverflow
        )
    }

    /// The panel's content width: what every row occupies, focused or not. 440 — the panel's own width,
    /// because `horizontalPadding` is 0.
    public var rowWidth: CGFloat { width - 2 * horizontalPadding }

    /// The panel's height for a given number of rows.
    ///
    /// `n × rowHeight + (n − 1) × rowSpacing + 2 × verticalPadding`, which at n = 3 is
    /// `3 × 74 + 2 × 13 + 2 × 13 = 274` — the owner's figure. Content-driven rather than a second
    /// literal, so a two-row live menu and a four-row continue-watching favourite are right without
    /// anyone supplying another number.
    public func height(rowCount: Int) -> CGFloat {
        let rows = max(0, rowCount)
        guard rows > 0 else { return 2 * verticalPadding }
        return CGFloat(rows) * rowHeight
            + CGFloat(rows - 1) * rowSpacing
            + 2 * verticalPadding
    }

    public func size(rowCount: Int) -> CGSize {
        CGSize(width: width, height: height(rowCount: rowCount))
    }
}


/// The row's two colour states.
///
/// Transparent with white ink at rest; a **solid white capsule with black ink** when focused. The
/// treatment `CustomButton.ButtonStyle.noBackground` gives the shipped `AnchoredContextMenu`
/// (`Components/Common/CustomButton.swift:49-50, 73-74`), and what the Figma crop shows.
///
/// **The label is bold in both states** — the crop's rows are bold throughout, so unlike
/// `CustomButton` (which swaps semibold → bold on focus, `:82-86`) the weight does not carry any
/// signal here. It stays a stored property because "both states are bold" is a decision worth a test,
/// not an omission.
///
/// The **icon takes `foreground` too**, so it goes black on the focused row along with the label.
public struct AnchoredMenuRowAppearance: Equatable, Sendable {
    public let background: Color
    public let foreground: Color
    public let fontWeight: Font.Weight

    public init(background: Color, foreground: Color, fontWeight: Font.Weight) {
        self.background = background
        self.foreground = foreground
        self.fontWeight = fontWeight
    }

    public static func resolve(isFocused: Bool) -> AnchoredMenuRowAppearance {
        isFocused
            ? AnchoredMenuRowAppearance(
                background: ZebraColors.textPrimary,
                foreground: .black,
                fontWeight: ZebraTypography.Weight.bold
            )
            : AnchoredMenuRowAppearance(
                background: .clear,
                foreground: ZebraColors.textPrimary,
                fontWeight: ZebraTypography.Weight.bold
            )
    }
}

// MARK: - The panel

/// One row's data, as the caller describes it.
public struct AnchoredMenuRow<ID: Hashable>: Identifiable, Equatable {
    public let id: ID
    public let title: String
    /// SF Symbol, drawn at the row's trailing edge. `nil` leaves the slot empty.
    public let systemImage: String?
    /// Swaps the trailing glyph for a spinner — React's `isLoading` on the dropdown's buttons
    /// (`FeedGridItemDropdown.tsx:231,243`). **The label stays**; see `trailingSlot`.
    public let isLoading: Bool
    /// Whether pressing the row does anything.
    ///
    /// Separate from `isLoading` on purpose. React derives one from the other
    /// (`isDisabled = disabled || isLoading`, `ui/button.tsx:155`), but the two answer different
    /// questions here — *what does this row look like* and *may it fire* — and the caller's model is
    /// what decides the second (`CardMenu.rowState(for:pending:)`). Notably this is **not** wired to
    /// SwiftUI's `.disabled`, which on tvOS would also remove the row from the focus engine.
    public let canActivate: Bool

    public init(
        id: ID,
        title: String,
        systemImage: String? = nil,
        isLoading: Bool = false,
        canActivate: Bool = true
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.isLoading = isLoading
        self.canActivate = canActivate
    }
}

/// A glass panel of rows, anchored beside a card.
///
/// ## Why this exists rather than `.contextMenu` or `Menu`
///
/// tvOS gives "hold Select" for free through `.contextMenu` (`StickyScrollList.swift:193`) and through
/// `Menu(content:label:primaryAction:)` (`FeedSectionRowView.swift:534`, `LiveTVPageView.swift:1571`),
/// and either would have been the smaller change. **Neither can carry Liquid Glass**: both present a
/// system-owned surface whose material, radius, scrim and row treatment are not addressable from
/// SwiftUI, so `.glassEffect` has nothing to attach to. Ground rule 5 makes glass mandatory for chrome,
/// which decides the presentation: a panel we draw.
///
/// The shipped app had already reached the same conclusion once —
/// `Components/ContextMenu/AnchoredContextMenu.swift` is a hand-rolled anchored panel with a focus
/// scope, used by `PlaylistsContentView`. This is that component, cleaned up: its placement rule and
/// its row treatment kept verbatim, its `Shared.*` tokens swapped for `ZebraDesignSystem`, its fixed
/// 340×220 frame replaced by content sizing, and its `.ultraThinMaterial` replaced by the same
/// glass/material fork `ZebraCard` uses.
///
/// ## Focus
///
/// This component owns a **local** `@FocusState`, which focus-playbook rule 1 permits for a component's
/// own styling and which the shipped panel does for the same reason: the panel is a focus *scope*, not
/// part of the screen's focus enum, and its rows come and go with the menu. The screen still owns the
/// focus it had before the panel opened and puts it back afterwards.
///
/// Containment is the shipped trio — `.focusScope`, `.focusSection`, `.prefersDefaultFocus` — plus the
/// caller disabling the content behind, which is what actually stops the focus engine from walking off
/// the panel onto a card. `.onExitCommand` dismisses, so Back is never swallowed (playbook rule 7).
public struct AnchoredMenu<ID: Hashable>: View {
    private let rows: [AnchoredMenuRow<ID>]
    private let target: CGRect
    private let initialFocus: ID?
    private let metrics: AnchoredMenuMetrics
    private let onSelect: (ID) -> Void
    private let onDismiss: () -> Void

    @FocusState private var focusedRow: ID?
    @Namespace private var menuScope
    @State private var hasTakenFocus = false

    public init(
        rows: [AnchoredMenuRow<ID>],
        target: CGRect,
        initialFocus: ID? = nil,
        metrics: AnchoredMenuMetrics = .standard,
        onSelect: @escaping (ID) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.rows = rows
        self.target = target
        self.initialFocus = initialFocus
        self.metrics = metrics
        self.onSelect = onSelect
        self.onDismiss = onDismiss
    }

    public var body: some View {
        GeometryReader { proxy in
            let size = metrics.size(rowCount: rows.count)
            let placement = AnchoredMenuPlacement.resolve(
                target: target,
                menuSize: size,
                containerSize: proxy.size,
                margin: metrics.margin,
                // The capsule, not the panel, is what reaches the screen edge.
                horizontalOverflow: metrics.pillHorizontalOverflow
            )

            ZStack(alignment: .topLeading) {
                Color.black.opacity(metrics.scrimOpacity)
                    .ignoresSafeArea()
                    .onExitCommand(perform: onDismiss)

                panel
                    .frame(width: size.width, height: size.height)
                    .offset(x: placement.origin.x, y: placement.origin.y)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .focusScope(menuScope)
        .focusSection()
        // Back anywhere inside the panel closes it — React binds the same key in the capture phase so
        // it beats the global navigation handler (`FeedGridItemDropdown.tsx:176-191`).
        .onExitCommand(perform: onDismiss)
        // …and the same thing again for the window-level catch, which is above every `onExitCommand` in
        // the app and so cannot see this one. See `ZebraDismissStack`. Without it Back on an open
        // dropdown threw focus to the sidebar and left the dropdown hanging — the owner, twice.
        .dismissRegistration(onDismiss: onDismiss)
        .task {
            guard !hasTakenFocus else { return }
            hasTakenFocus = true
            // The playbook's `setFocus` translation: a `@FocusState` write before the target exists in
            // the layout is dropped silently. React waits 100 ms for exactly this
            // (`FeedGridItemDropdown.tsx:165-172`).
            try? await Task.sleep(for: Self.focusDelay)
            focusedRow = initialFocus ?? rows.first?.id
        }
    }

    /// React's dropdown autofocus delay, and the same one `HomeScreen.entryFocusDelay` uses.
    static var focusDelay: Duration { .milliseconds(100) }

    // MARK: Surface

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
    }

    /// The rows over the glass — **with nothing between the rows and the screen that clips.**
    ///
    /// The glass is a `.background`, not a wrapper. That is not a stylistic preference: `GlassSurface`
    /// clips to its own shape, so while the rows were its *children* the focused pill's 22 pt overhang
    /// was cut off flush at the panel's edge. As a background it is sized by the rows and painted
    /// behind them, and the pill is free to hang over it.
    ///
    /// Consequences that are deliberate:
    /// * the panel's **hairline is painted under the pill**, so the pill interrupts the panel's edge
    ///   exactly as it does on the board;
    /// * the **shadow belongs to the background**, not to the composed view, or it would trace the
    ///   pill's silhouette and read as a floating white lozenge with its own drop shadow.
    private var panel: some View {
        content
            // Asymmetric on purpose: 13 top and bottom, **0 leading and trailing**. An unfocused row is
            // exactly the panel's width (440 = 440), so there is nothing to inset it by.
            .padding(.vertical, metrics.verticalPadding)
            .padding(.horizontal, metrics.horizontalPadding)
            .background {
                GlassPanelSurface(
                    shape: shape,
                    borderOpacity: metrics.borderOpacity,
                    borderWidth: metrics.borderWidth
                )
                .shadow(
                    color: ZebraShadow.modal.color,
                    radius: ZebraShadow.modal.radius,
                    x: ZebraShadow.modal.x,
                    y: ZebraShadow.modal.y
                )
            }
    }

    private var content: some View {
        VStack(spacing: metrics.rowSpacing) {
            ForEach(rows) { row in
                MenuRowButton(
                    row: row,
                    metrics: metrics,
                    isFocused: focusedRow == row.id,
                    action: { onSelect(row.id) }
                )
                .focused($focusedRow, equals: row.id)
                .prefersDefaultFocus(row.id == initialFocus, in: menuScope)
            }
        }
    }
}

// MARK: - Glass

/// The panel's surface: native Liquid Glass on tvOS 26+, `ZebraCard`'s material fallback below it.
///
/// Extracted as a `ViewModifier` rather than inlined because this is the **third** place in the design
/// system to need the fork (`ZebraCard.surface`, `ZebraToast.surface`, here), and the two existing ones
/// are already held together only by a test asserting their availability lists match. New glass code
/// was not written: the branch structure, the clip-before-glass ordering, and the "no stroke on the
/// glass path" rule are `ZebraCard.swift:182-203` verbatim.
///
/// The availability list must stay identical to `ZebraCardAppearance.usesNativeGlass`; a test pins it.
///
/// ## The hairline is drawn on both paths here, unlike `ZebraCard`
///
/// `ZebraCard` paints no stroke on the glass path (T1.5e — the flat 2 pt @ 0.3 hairline sitting just
/// inside Liquid Glass's own specular rim read as a doubled edge). The board asks this panel for "a
/// subtle lighter hairline border, not a hard edge", so the stroke stays on both paths at **half that
/// weight** — 1 pt @ 0.15. The caller supplies both numbers, so if it reads doubled on device the fix
/// is one value in `AnchoredMenuMetrics`, not a branch here.
/// ## A shape, not a wrapper
///
/// `ZebraCard`'s glass is a modifier that wraps and clips its content. This one is a standalone view
/// the caller puts *behind* its content, because the card menu's focused pill has to escape the panel's
/// bounds and any clip in the chain would cut it (`AnchoredMenu.panel`).
struct GlassPanelSurface<S: InsettableShape>: View {
    let shape: S
    let borderOpacity: Double
    let borderWidth: CGFloat

    var body: some View {
        fill.overlay { hairline }
    }

    @ViewBuilder
    private var fill: some View {
        if #available(tvOS 26.0, macOS 26.0, *) {
            // Glass applied to an empty view *in* the shape gives a glass shape — the surface itself,
            // with nothing of ours inside it to be clipped.
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
        }
    }

    private var hairline: some View {
        shape.strokeBorder(.white.opacity(borderOpacity), lineWidth: borderWidth)
    }
}

// MARK: - Row

/// One focusable row: title leading, glyph trailing, white plate when focused.
///
/// A custom `ButtonStyle` rather than `.plain`, for the reason `FeedCardButtonStyle` records: every
/// *system* button style on tvOS attaches its own opaque focus plate outside the label's bounds, and
/// `.focusEffectDisabled()` does not switch it off. Supplying a custom style makes SwiftUI resolve no
/// system style at all.
private struct MenuRowButton<ID: Hashable>: View {
    let row: AnchoredMenuRow<ID>
    let metrics: AnchoredMenuMetrics
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button {
            // **Not `.disabled(row.isLoading)`.** React blocks the second press that way
            // (`ui/button.tsx:155`, `:159`), but on tvOS a disabled view leaves the focus engine — that
            // is exactly the mechanism the panel's focus trap uses — so disabling the row the user is
            // standing on would throw their focus somewhere else mid-request. Refusing here keeps the
            // row focusable and still unpressable, which is React's intent without its side effect.
            guard row.canActivate else { return }
            action()
        } label: {
            EmptyView()
        }
        .buttonStyle(
            MenuRowButtonStyle(row: row, metrics: metrics)
        )
    }
}

private struct MenuRowButtonStyle<ID: Hashable>: ButtonStyle {
    let row: AnchoredMenuRow<ID>
    let metrics: AnchoredMenuMetrics

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(row: row, metrics: metrics)
    }

    private struct StyleBody: View {
        let row: AnchoredMenuRow<ID>
        let metrics: AnchoredMenuMetrics

        @Environment(\.isFocused) private var isFocused

        var body: some View {
            let appearance = AnchoredMenuRowAppearance.resolve(isFocused: isFocused)

            HStack(spacing: Spacing.small) {
                Text(row.title)
                    .zebraTextStyle(metrics.titleStyle)
                    .fontWeight(appearance.fontWeight)
                    .foregroundStyle(appearance.foreground)
                    .lineLimit(1)
                    .minimumScaleFactor(Self.titleMinimumScale)

                Spacer(minLength: Spacing.xSmall)

                trailingSlot(appearance: appearance)
            }
            // The label's inset. Measured from the **row's** edge, which is the panel's edge — the rows
            // are full-bleed (`horizontalPadding == 0`). It is inside the frame and outside the
            // background, so it is the same number focused or not, and the label does not move.
            .padding(.horizontal, metrics.labelInset)
            // The slot: 440 × 74, unchanged by focus.
            .frame(maxWidth: .infinity, minHeight: metrics.rowHeight, alignment: .leading)
            // **The selection capsule.** A `Capsule`, not a rounded rectangle with a guessed radius:
            // the crop's highlight is fully rounded, and a capsule is that by definition at any
            // `rowHeight` — the two cannot drift apart.
            //
            // Drawn as a **background with negative padding**, which is what makes it 470 × 78 around
            // a 440 × 74 slot: 15 pt out on each side, 2 pt top and bottom, growing about the row's
            // centre. A `.background` is measured by its foreground and never the reverse, so this
            // cannot resize the row, and the row cannot resize the panel — *the panel's size does not
            // change when focus moves*. Building the overhang as a `.frame` or as padding on the row
            // would have grown the stack by 4 pt and shifted the label sideways; both are tested.
            .background {
                Capsule(style: .continuous)
                    .fill(appearance.background)
                    .padding(.horizontal, -metrics.pillNegativePadding.width)
                    .padding(.vertical, -metrics.pillNegativePadding.height)
            }
            // No `scaleEffect`. The shipped `AnchoredContextMenu` scales its focused row 1.2 (`:156`);
            // Figma gets the same emphasis from the capsule's fixed 15 pt overhang, which is a constant
            // rather than a multiplier and so reads identically on every row.
            .animation(ZebraMotion.focusScale, value: isFocused)
        }

        /// The trailing slot: the row's glyph, or its spinner while the row's request is in flight.
        ///
        /// **One fixed `iconSize × iconSize` frame holds both**, and that is the point. The spinner and
        /// the glyph have different intrinsic sizes, so without the frame the `HStack` would re-measure
        /// when one replaced the other and the label would jump sideways at exactly the moment the user
        /// is watching it. Same invariant as the capsule: *state may not change geometry.* A test pins
        /// that the two states resolve to the same slot.
        ///
        /// The spinner's size and tint come from `ButtonLoadingAppearance` — the treatment the auth
        /// screens' buttons already use (`FocusableButton.content(appearance:)`) — so there is one
        /// spinner idiom in the package. Only `hidesLabel` differs, and it differs on purpose: that
        /// type's `standard()` keeps React's replace-the-whole-label behaviour for buttons, while the
        /// menu row keeps its label so the user can still read *which* action is running. The tint is
        /// `appearance.foreground`, so the spinner goes black on the focused white capsule exactly as
        /// the glyph it stands in for does.
        @ViewBuilder
        private func trailingSlot(appearance: AnchoredMenuRowAppearance) -> some View {
            ZStack {
                if row.isLoading {
                    let loading = ButtonLoadingAppearance.standard(tint: appearance.foreground)
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(loading.tint)
                        // Scaled to the glyph's slot rather than to `loading.indicatorSize` (40): that
                        // is the button ramp's spinner, and a 40 pt disc in a 74 pt row would out-weigh
                        // the 28 pt marks beside it. The *idiom* is shared, the size is the row's.
                        .scaleEffect(Self.spinnerScale)
                } else if let systemImage = row.systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: metrics.iconSize, weight: metrics.iconWeight))
                        .foregroundStyle(appearance.foreground)
                }
            }
            .frame(width: metrics.iconSize, height: metrics.iconSize)
        }

        /// tvOS's circular `ProgressView` has a fixed intrinsic size and ignores `.frame`, so the only
        /// way to bring it down to the glyph's weight is to scale it. 0.6 is what puts its disc inside
        /// the 28 pt slot; the slot itself is what keeps the label still, so an imprecise scale costs
        /// nothing but a slightly smaller spinner.
        static var spinnerScale: CGFloat { 0.6 }

        /// "Remove from Continue Watching" is the longest string the menu can hold; at 28 pt inside
        /// `440 − 2 × 56 (label inset) − 28 (icon) − 12 = 288` it is tight, so the row is allowed to
        /// shrink rather than truncate. A longer localization degrades the same way.
        static var titleMinimumScale: CGFloat { 0.7 }
    }
}
