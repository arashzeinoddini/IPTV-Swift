import SwiftUI
import ZebraDesignSystem

/// The hero text column's geometry, as one pure value.
///
/// ## Why this type exists
///
/// S2 §4.6 is an acceptance criterion, not a detail: *"the shimmer layout must be geometrically
/// identical to the loaded layout … build the shimmer row from the **same** metrics constants as the
/// real row (not hand-copied numbers) so they cannot drift. The owner will check this by eye."*
///
/// So `HeroTextColumn` and `HeroTextColumnShimmer` do not each know their own numbers. They both read
/// this value, both wrap their slots in the same `HeroColumnFrame`, and both size every slot with the
/// same `…SlotHeight` property. There is no path by which one can move without the other.
///
/// The shipped app is the counter-example this replaces: its skeleton draws a 420×32 title bar
/// (`FocusedItemDetailsView.swift:503-506`) where the real title is 76 pt type in a ~96 pt line box —
/// so content visibly jumps when the shimmer is replaced. Every height below is derived from the
/// **text style that will occupy the slot**, which is what makes them agree.
public struct HeroMetrics: Equatable, Sendable {

    // MARK: Container

    /// `ZebraLayout.heroPanelHeight`. Fixed, so a focus move can never reflow the rows beneath.
    public let columnHeight: CGFloat
    public let maxWidth: CGFloat
    /// Gap between slots.
    public let blockSpacing: CGFloat
    /// Gap between cells inside the meta row.
    public let metaSpacing: CGFloat

    // MARK: Slots, in render order

    /// One line of the **large** title style. A two-line title grows past it, and the column's single
    /// animation driver interpolates that growth — §4.3.3's "reserve their space *or* animate the
    /// layout with the same curve", taking the second option for the title only.
    public let titleSlotHeight: CGFloat
    /// One line of `heroMeta`. Used by the meta row *and* by the genres/rating row.
    public let metaSlotHeight: CGFloat
    /// Exactly `HeroPresentation.overviewLineLimit` lines of `heroMeta`, floored at the shipped
    /// reservation (`ZebraLayout.heroOverviewSlotHeight`, 72 — which is a *minimum* there, not a clamp,
    /// so a real three-line overview overflows it).
    public let overviewSlotHeight: CGFloat

    // MARK: Progress bar

    public let progressBarWidth: CGFloat
    public let progressBarHeight: CGFloat
    public let progressBarCornerRadius: CGFloat

    // MARK: Motion

    /// **The one animation the hero has.**
    ///
    /// `.easeInOut(0.25)` is the shipped panel's curve (`FocusedItemDetailsView.swift:41`,
    /// `CurrentlyPlayingFocusedItemView.swift:44`). Applied once, to the whole column, keyed on the
    /// `HeroPresentation` — not per field, and never as a `.transition`, because a transition means
    /// SwiftUI is inserting and removing views and that is precisely the "it looks re-rendered" effect
    /// the owner is describing.
    public var valueTransition: Animation { .easeInOut(duration: valueTransitionDuration) }
    public let valueTransitionDuration: TimeInterval

    // MARK: Shimmer

    /// Title placeholder width, as a fraction of `maxWidth`. Widths may differ between the shimmer and
    /// the real text — **heights and positions may not**, because only those move the neighbours.
    /// **Every placeholder width is a fraction of `maxWidth`, not a point value.**
    ///
    /// They were absolute, and sized for text far shorter than the hero actually carries: the title bar
    /// was 0.55 of the panel against real titles that fill it, and the overview's three bars were roughly
    /// 60 % of the width its lines really run to. The owner's report on a cold start —
    /// *"the hero shimmers aren't the real size; after it loaded I was startled, because the text was much
    /// bigger."* A skeleton that under-promises is as bad as one that shifts the layout: the eye settles
    /// on the shape it was shown.
    ///
    /// Fractions rather than points so that a change to `heroPanelMaxWidth` cannot silently re-open the
    /// gap, and so the numbers read as *proportions of the panel*, which is how they were chosen against
    /// real content on device.
    public let titlePlaceholderWidthFraction: CGFloat
    /// Meta-cell placeholder widths, in order.
    public let metaPlaceholderFractions: [CGFloat]
    /// Genres/rating placeholder widths, in order.
    public let genrePlaceholderFractions: [CGFloat]
    /// Overview line placeholder widths, in order. Its `count` must equal
    /// `HeroPresentation.overviewLineLimit`.
    public let overviewPlaceholderFractions: [CGFloat]
    public let placeholderCornerRadius: CGFloat

    /// A placeholder bar is the height of the **glyphs** it stands in for, drawn top-aligned inside a
    /// slot the height of the **line box**. That way the bar reads as a line of text rather than a solid
    /// block, while the slot — the thing that positions everything below it — stays exact.
    public let titlePlaceholderBarHeight: CGFloat
    public let metaPlaceholderBarHeight: CGFloat

    // MARK: - The one instance

    /// The gap between a genre hero's name and its description — `space-y-3` (`GenereHero.tsx:29`).
    /// A constant rather than a field: it belongs to one component, and adding it to the shared metrics
    /// would put it in every hero's initialiser for no reader.
    public static let genreColumnSpacing: CGFloat = 12

    public static let standard = HeroMetrics(
        columnHeight: ZebraLayout.heroPanelHeight,
        maxWidth: ZebraLayout.heroPanelMaxWidth,
        blockSpacing: Spacing.small,
        metaSpacing: Spacing.xSmall,
        titleSlotHeight: ZebraTypography.heroTitleLarge.lineHeight,
        metaSlotHeight: ZebraTypography.heroMeta.lineHeight,
        overviewSlotHeight: max(
            ZebraLayout.heroOverviewSlotHeight,
            ZebraTypography.heroMeta.lineHeight * CGFloat(HeroPresentation.overviewLineLimit)
        ),
        progressBarWidth: ZebraLayout.heroProgressBarWidth,
        progressBarHeight: ZebraLayout.heroProgressBarHeight,
        progressBarCornerRadius: ZebraLayout.heroProgressBarCornerRadius,
        valueTransitionDuration: 0.25,
        // Measured against real heroes on device, as proportions of the 870 pt panel:
        // a title that fills most of the line ("A Knight of the Seven Kingdoms" runs to ~0.98);
        // a meta line of year · kind · runtime (~0.62 with its separators);
        // genres plus the rating star at the trailing end;
        // and an overview whose first two lines run nearly the full width before the last one trails off.
        titlePlaceholderWidthFraction: 0.8,
        metaPlaceholderFractions: [0.09, 0.19, 0.33],
        genrePlaceholderFractions: [0.5, 0.09],
        overviewPlaceholderFractions: [0.98, 0.92, 0.55],
        placeholderCornerRadius: CornerRadius.medium,
        titlePlaceholderBarHeight: ZebraTypography.heroTitleLarge.size,
        metaPlaceholderBarHeight: ZebraTypography.heroMeta.size
    )

    public init(
        columnHeight: CGFloat,
        maxWidth: CGFloat,
        blockSpacing: CGFloat,
        metaSpacing: CGFloat,
        titleSlotHeight: CGFloat,
        metaSlotHeight: CGFloat,
        overviewSlotHeight: CGFloat,
        progressBarWidth: CGFloat,
        progressBarHeight: CGFloat,
        progressBarCornerRadius: CGFloat,
        valueTransitionDuration: TimeInterval,
        titlePlaceholderWidthFraction: CGFloat,
        metaPlaceholderFractions: [CGFloat],
        genrePlaceholderFractions: [CGFloat],
        overviewPlaceholderFractions: [CGFloat],
        placeholderCornerRadius: CGFloat,
        titlePlaceholderBarHeight: CGFloat,
        metaPlaceholderBarHeight: CGFloat
    ) {
        self.columnHeight = columnHeight
        self.maxWidth = maxWidth
        self.blockSpacing = blockSpacing
        self.metaSpacing = metaSpacing
        self.titleSlotHeight = titleSlotHeight
        self.metaSlotHeight = metaSlotHeight
        self.overviewSlotHeight = overviewSlotHeight
        self.progressBarWidth = progressBarWidth
        self.progressBarHeight = progressBarHeight
        self.progressBarCornerRadius = progressBarCornerRadius
        self.valueTransitionDuration = valueTransitionDuration
        self.titlePlaceholderWidthFraction = titlePlaceholderWidthFraction
        self.metaPlaceholderFractions = metaPlaceholderFractions
        self.genrePlaceholderFractions = genrePlaceholderFractions
        self.overviewPlaceholderFractions = overviewPlaceholderFractions
        self.placeholderCornerRadius = placeholderCornerRadius
        self.titlePlaceholderBarHeight = titlePlaceholderBarHeight
        self.metaPlaceholderBarHeight = metaPlaceholderBarHeight
    }

    // MARK: - Derived

    /// The four slot heights, in render order. The shimmer and the real column must produce this exact
    /// sequence, which is what a test asserts.
    ///
    /// **Four, not five**: the progress bar used to own a slot of its own here. It is on the meta line now
    /// (`HeroTextColumn.progressInline`, React's layout), so the band it reserved — visible as a hole in
    /// the hero of anything without watch progress — is gone from the stack entirely.
    public var slotHeights: [CGFloat] {
        [titleSlotHeight, metaSlotHeight, metaSlotHeight, overviewSlotHeight]
    }

    /// Total height the slots and the gaps between them consume. Must be ≤ `columnHeight`, or the
    /// column's `Spacer` disappears and the overview is clipped.
    public var contentHeight: CGFloat {
        slotHeights.reduce(0, +) + blockSpacing * CGFloat(slotHeights.count - 1)
    }

    /// One overview placeholder line's height, so three of them fill `overviewSlotHeight` exactly.
    public var overviewPlaceholderLineHeight: CGFloat {
        overviewSlotHeight / CGFloat(max(1, overviewPlaceholderFractions.count))
    }

    /// A placeholder bar's width, from its fraction of the panel.
    public func placeholderWidth(_ fraction: CGFloat) -> CGFloat { maxWidth * fraction }

    /// The same metrics with the column shrunk to exactly its content, and optionally narrowed.
    ///
    /// `columnHeight` exists to stop a focus move reflowing the rows *beneath* the hero on a feed
    /// screen. Details has no rows beneath it — it has more of the same column — so there the
    /// reservation is a 100 pt hole between the overview and the version line. Everything else is
    /// carried over unchanged, so the shimmer and the real column still read one value.
    public func hugging(maxWidth newMaxWidth: CGFloat? = nil) -> HeroMetrics {
        HeroMetrics(
            columnHeight: contentHeight,
            maxWidth: newMaxWidth ?? maxWidth,
            blockSpacing: blockSpacing,
            metaSpacing: metaSpacing,
            titleSlotHeight: titleSlotHeight,
            metaSlotHeight: metaSlotHeight,
            overviewSlotHeight: overviewSlotHeight,
            progressBarWidth: progressBarWidth,
            progressBarHeight: progressBarHeight,
            progressBarCornerRadius: progressBarCornerRadius,
            valueTransitionDuration: valueTransitionDuration,
            titlePlaceholderWidthFraction: titlePlaceholderWidthFraction,
            metaPlaceholderFractions: metaPlaceholderFractions,
            genrePlaceholderFractions: genrePlaceholderFractions,
            overviewPlaceholderFractions: overviewPlaceholderFractions,
            placeholderCornerRadius: placeholderCornerRadius,
            titlePlaceholderBarHeight: titlePlaceholderBarHeight,
            metaPlaceholderBarHeight: metaPlaceholderBarHeight
        )
    }
}
