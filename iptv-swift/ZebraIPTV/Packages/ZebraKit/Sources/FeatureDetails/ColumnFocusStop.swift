import Foundation
import ZebraDesignSystem

/// Where the left column's scrolling tail comes to rest when focus lands on one of its rows.
///
/// **The focused row is held in the middle of the viewport** — the owner's rule, after the one-from-the-end
/// lock the feed rows use was tried here and could not be made to work on device. `advance` carries that
/// history; this is what survives of the original construction and why:
///
/// * **The reserves are derived from the gradients**, not chosen. A `[clear, black]` fade is opaque for
///   its second half, so only `height / 2` of it is a band a focused row must stay out of; add the gutter
///   and that is the reserve. `PosterRowFocusStop.trailingReserve` is the same sum. Centring satisfies
///   them comfortably rather than by construction, and `isClearOfFades` is how a test still says so.
/// * **No `ScrollViewReader`, no `scrollTo`, no `ScrollView` at all.** The tail is a plain stack the
///   column translates with `.offset(y:)` — pixels, not layout — and the mask both fades it and bounds
///   it. Combining a programmatic scroll with the focus engine is what produced KI-40.
///
/// What is gone is the *minimal* move: the tail used to travel only as far as a reserve demanded, which
/// gave it a real scroll view's hysteresis. Centring moves it on every step instead. That is the trade the
/// owner asked for, and it is also the one that cannot fail quietly — see `advance`.
///
/// Both ends here are the same kind of edge, so the two reserves differ only if the two fades do.
public struct ColumnFocusStop: Equatable, Sendable {
    /// One row's height. Uniform: every row in this column is a `FocusableButton` at the same size.
    public let itemHeight: CGFloat
    public let itemSpacing: CGFloat
    /// The fade over the top edge, where rows disappear under the pinned buttons.
    public let topFade: CGFloat
    /// The fade over the bottom edge, where rows arrive from.
    public let bottomFade: CGFloat

    public init(itemHeight: CGFloat, itemSpacing: CGFloat, topFade: CGFloat, bottomFade: CGFloat) {
        self.itemHeight = itemHeight
        self.itemSpacing = itemSpacing
        self.topFade = topFade
        self.bottomFade = bottomFade
    }

    /// The column's own numbers.
    public static let standard = ColumnFocusStop(
        itemHeight: DetailsActionColumn.rowHeight,
        itemSpacing: DetailsActionColumn.rowSpacing,
        topFade: DetailsActionColumn.tailTopFade,
        bottomFade: DetailsActionColumn.tailBottomFade
    )

    /// How far the tail advances per row.
    public var slotHeight: CGFloat { itemHeight + itemSpacing }

    /// Where a `[clear, black]` gradient of `height` actually stops dissolving: **its midpoint**.
    /// `PosterRowFocusStop.fadeFalloff(of:)`, vertically.
    public static func fadeFalloff(of height: CGFloat) -> CGFloat { height / 2 }

    /// The band at the bottom a focused row may not come to rest in — the gutter plus the gradient's
    /// falloff. What is left below the focused row is that falloff: half a row of the next one, showing
    /// through the fade, which is the "the list goes on" signal.
    public var bottomReserve: CGFloat { itemSpacing + Self.fadeFalloff(of: bottomFade) }

    public var topReserve: CGFloat { itemSpacing + Self.fadeFalloff(of: topFade) }

    public func itemOrigin(_ index: Int) -> CGFloat { CGFloat(index) * slotHeight }

    public func contentHeight(itemCount: Int) -> CGFloat {
        guard itemCount > 0 else { return 0 }
        return CGFloat(itemCount) * itemHeight + CGFloat(itemCount - 1) * itemSpacing
    }

    /// The tail never scrolls past its own end, and never above its start.
    public func maxAdvance(itemCount: Int, viewportHeight: CGFloat) -> CGFloat {
        max(0, contentHeight(itemCount: itemCount) - viewportHeight)
    }

    /// **The rule: the focused row rests in the middle of the viewport.**
    ///
    /// ## Why this is not the one-from-the-end lock any more
    ///
    /// It was, and the rule was sound — `PosterRowFocusStop` turned on its side, with the reserves above
    /// derived from the gradients. What it depended on was an accurate viewport, and on device it never
    /// got one: the column was sized to its own ideal instead of to the row it sits in, and then the
    /// column ran past the display's bottom edge so the gradient that says *the list goes on* was drawn
    /// off screen. Both were fixed and the owner's verdict was still *"it doesn't work at all — forget it,
    /// lock it in the middle."*
    ///
    /// Centring is the owner's call and it is also the more robust rule, which is why it is worth stating
    /// plainly rather than apologising for: it asks the viewport only *how tall it is*, not whether a
    /// particular band at its edge is visible. A viewport measured a little wrong moves the resting place
    /// a little; it cannot silently stop the tail from moving at all, which is the failure this replaces.
    /// The reserves survive because `isClearOfFades` still answers with them, and because the ends still
    /// clamp — but nothing depends on them being exactly right for the tail to travel.
    ///
    /// The clamps are what keep the two ends honest: a row near the top cannot be centred without pulling
    /// the list away from its start, so it simply sits where it is, and the same at the end. Focus
    /// therefore walks down the column, meets the middle, and stays there — which is what the owner asked
    /// for.
    ///
    /// A `nil` index leaves the tail exactly where it is: a list does not rewind when focus leaves it, any
    /// more than a scroll view does. That is what makes Left-to-the-sidebar-and-back land where the user
    /// was.
    public func advance(
        from current: CGFloat,
        focusedIndex: Int?,
        itemCount: Int,
        viewportHeight: CGFloat
    ) -> CGFloat {
        guard let focusedIndex, itemCount > 0, viewportHeight > 0 else { return current }
        let index = min(max(0, focusedIndex), itemCount - 1)

        // The row's centre on the viewport's centre.
        let wanted = itemOrigin(index) + itemHeight / 2 - viewportHeight / 2
        return min(max(wanted, 0), maxAdvance(itemCount: itemCount, viewportHeight: viewportHeight))
    }

    /// Item `index`'s top edge once the tail has travelled `advance`.
    public func itemMinY(_ index: Int, advance: CGFloat) -> CGFloat {
        itemOrigin(index) - advance
    }

    /// **Which gradients are actually drawn.** `PosterRowFade`'s rule, transposed.
    ///
    /// The owner specified it for the feed rows and it is the same statement here: *a fade belongs on an
    /// edge where content is actually cut off, and nowhere else.* At rest nothing has gone under the
    /// pinned buttons yet, so the top gradient would only dim the first row for no reason; at the end
    /// there is nothing below, so the bottom one would only dim the last.
    public func fade(advance: CGFloat, itemCount: Int, viewportHeight: CGFloat) -> ColumnFade {
        let maximum = maxAdvance(itemCount: itemCount, viewportHeight: viewportHeight)
        return ColumnFade(
            top: advance > Self.fadeTolerance,
            bottom: advance < maximum - Self.fadeTolerance
        )
    }

    /// Sub-pixel slack for "the tail is still at its start" / "…at its end".
    public static let fadeTolerance: CGFloat = 0.5

    /// Whether the row at `index` rests clear of every gradient **that is drawn** — what a test asserts
    /// instead of a screenshot.
    public func isClearOfFades(_ index: Int, advance: CGFloat, itemCount: Int, viewportHeight: CGFloat) -> Bool {
        let drawn = fade(advance: advance, itemCount: itemCount, viewportHeight: viewportHeight)
        let top = itemMinY(index, advance: advance)
        let clearOfTop = !drawn.top || top >= Self.fadeFalloff(of: topFade) - Self.fadeTolerance
        let clearOfBottom = !drawn.bottom
            || top + itemHeight <= viewportHeight - Self.fadeFalloff(of: bottomFade) + Self.fadeTolerance
        return clearOfTop && clearOfBottom
    }
}

/// Which of the tail's two gradients are drawn. See `ColumnFocusStop.fade(advance:itemCount:viewportHeight:)`.
public struct ColumnFade: Equatable, Sendable {
    public let top: Bool
    public let bottom: Bool

    public init(top: Bool, bottom: Bool) {
        self.top = top
        self.bottom = bottom
    }
}
