import SwiftUI

// MARK: - Metrics (the testable geometry)

/// The rail's geometry, as a pure value (T1.5a §2 testability rule). Every number comes from
/// `ZebraLayout`; nothing here is a literal.
///
/// ## T1.5f — the shipped row (§4.6, ground rule 4)
///
/// `FeedSectionRowView.swift:113-127`: a `ZStack(alignment: .topLeading)` 500 pt tall, with the title
/// pinned to the top-leading corner and the lane pushed down by 45 pt — the title is *inside* the
/// row's own frame, not stacked above it. So the React model this type used to carry (a 456 pt row
/// = 36 pt title + 420 pt lane, plus a 32 pt top margin, plus lane padding computed to clear a
/// scaled card) is gone entirely:
///
/// - `laneMinHeight` — the shipped lane has no minimum; the row's 500 pt frame is the constraint.
/// - `topMargin` — the shipped row has no outer margin. `topPadding` (45) is the *inner* offset.
/// - `laneVerticalPadding` — this existed to give a card scaled to 1.16 room to grow without being
///   clipped. Cards no longer scale (§4.5), and the shipped lane uses `.scrollClipDisabled()`
///   instead, so the arithmetic has nothing left to compute.
public struct PosterRowMetrics: Equatable, Sendable {
    /// `.frame(height: 500)`.
    public let height: CGFloat
    /// The lane's `.padding(.top, 45)` — the band the title renders in.
    public let topPadding: CGFloat
    /// `Spacing.xxxLarge` (40).
    public let itemSpacing: CGFloat
    /// Horizontal inset of the lane content.
    public let horizontalPadding: CGFloat
    /// Leading gradient fade width.
    public let leadingFadeWidth: CGFloat
    /// Trailing gradient fade width.
    public let trailingFadeWidth: CGFloat
    /// How long a fade takes to appear or vanish — `FeedSectionRowView.swift:275-276`.
    public let fadeDuration: TimeInterval

    public init(
        height: CGFloat,
        topPadding: CGFloat,
        itemSpacing: CGFloat,
        horizontalPadding: CGFloat,
        leadingFadeWidth: CGFloat,
        trailingFadeWidth: CGFloat,
        fadeDuration: TimeInterval
    ) {
        self.height = height
        self.topPadding = topPadding
        self.itemSpacing = itemSpacing
        self.horizontalPadding = horizontalPadding
        self.leadingFadeWidth = leadingFadeWidth
        self.trailingFadeWidth = trailingFadeWidth
        self.fadeDuration = fadeDuration
    }

    public static let standard = PosterRowMetrics(
        height: ZebraLayout.feedRowHeight,
        topPadding: ZebraLayout.feedRowTopPadding,
        itemSpacing: ZebraLayout.feedRowItemSpacing,
        horizontalPadding: ZebraLayout.feedRowHorizontalPadding,
        leadingFadeWidth: ZebraLayout.feedRowLeadingFadeWidth,
        trailingFadeWidth: ZebraLayout.feedRowTrailingFadeWidth,
        fadeDuration: 0.25
    )

    /// How long the lane takes to slide — **React's number**, `feed-grid-utils.ts:14`:
    ///
    /// > `const SMOOTH_SCROLL_DURATION = Number(import.meta.env.VITE_SMOOTH_SCROLL_DURATION) || 150`
    ///
    /// Nothing in the webOS build sets that variable, so 150 ms is what ships there. It also happens to
    /// agree with the one horizontal precedent in this app (`StickyScrollList.swift:79` —
    /// `.easeInOut(duration: 0.15)`).
    public static let laneAnimationDuration: TimeInterval = 0.15

    /// How the lane slides when focus moves — see `PosterRowFocusStop`.
    ///
    /// React's easing, `feed-grid-utils.ts:23-25`:
    ///
    /// > ```
    /// > function easeOutCubic(t: number): number {
    /// >   return 1 - Math.pow(1 - t, 3)
    /// > }
    /// > ```
    ///
    /// `1 - (1-t)³` is `cubic-bezier(0.215, 0.61, 0.355, 1)` to within a fraction of a percent, which is
    /// what `.timingCurve` takes. Deliberately **not** `ZebraMotion.springCard`, which the card's own
    /// growth uses: at `dampingFraction` 0.7 a spring overshoots, and several hundred points of overshoot
    /// on a whole lane reads as a wobble rather than as a card lighting up. React's curve has no
    /// overshoot at all — it decelerates into the stop, which is exactly the "row slides under the focus"
    /// the owner described.
    ///
    /// React also cancels any in-flight animation when a new one starts (`:42-47`, the `activeAnimations`
    /// map). SwiftUI's `.animation(_, value:)` does that for us: a new target retargets the running
    /// animation rather than queueing behind it.
    public static let laneAnimation: Animation = .timingCurve(
        0.215,
        0.61,
        0.355,
        1,
        duration: laneAnimationDuration
    )

    /// Row titles are `ZebraTypography.rowTitle` — 31 bold (`FeedSectionRowView.swift:189`).
    public static let titleStyle = ZebraTypography.rowTitle

    /// ⚠️ **White @ 0.6, not white.** The T1.5f research digest recorded the shipped row title as
    /// pure white; the code renders `ZebraIPTVTheme.Colors.white60`
    /// (`FeedSectionRowView.swift:190` and `:780`, both row types). The pure-white 31 bold the audit
    /// measured is the **genre tile's** overlay label (`:409-410`), which is a different site — it
    /// sits on artwork and needs the contrast. Ground rule 4 says the code wins, so this is `white60`.
    /// Recorded in T1.5f §7.
    public static let titleColor = ZebraColors.textMuted

    /// React's row shimmer: `h-10 max-w-40 rounded-3xl`.
    public static let titlePlaceholderWidth: CGFloat = 160
    public static let titlePlaceholderHeight: CGFloat = 40
}

// MARK: - Fade state (the testable decision)

/// Which of the lane's two edge gradients are drawn.
///
/// ## The rule (owner-specified, S2 device test — this is verbatim)
///
/// > *"the fade we have on the left and right of rows must be disabled for the first item, and the same
/// > for the last item. Only once focus moves and the row shifts items to the left does the left fade
/// > become active — but the right fade only becomes disabled when we reach the last item."*
///
/// A fade belongs on an edge **where content is actually cut off**, and nowhere else:
///
/// | state | leading | trailing |
/// |---|---|---|
/// | lane at its start (untouched row, or focus on the first item) | **off** | on |
/// | lane scrolled leftwards, focus mid-row | on | on |
/// | lane scrolled, focus on the second-to-last item | on | on |
/// | focus on the **last** item | on | **off** |
/// | row shorter than the lane, so it can never scroll | **off** | on until the last item is focused |
///
/// So: `leading = !isAtStart` and `trailing = !lastItemReached`. Nothing else is consulted.
///
/// ## What this replaced, and why the measurement is gone
///
/// `df955d1` resolved the fades from the focused card's **measured frame** — an edge's gradient was drawn
/// only while the focused card was clear of the half of it that dims. That protected the focused card from
/// being dimmed, but it also switched a fade off while content genuinely was cut off behind it, and it
/// re-derived the row's appearance from a `CGRect` that changes every frame of a scroll. The owner
/// replaced it with the position rule above, so all of it — `resolve(focusedFrame:laneWidth:metrics:)`,
/// the ramp widths, the per-item probe — is deleted.
///
/// React's other half, `calculateHorizontalScrollOffset` (`feed-grid-utils.ts:187-224`), keeps the focused
/// item 1.5 items clear of both container edges. The owner has since asked for that outcome too, and it
/// arrives in `PosterRowFocusStop` — declaratively, still with no `ScrollViewReader.scrollTo` anywhere, so
/// the combination the shipped app refuses and T1.5f removed from this file stays refused (see
/// `PosterRow`'s type doc and Focus-lab Q5). The two rules meet at the last item: the focus stop lets it
/// reach the lane's edge, and this rule has already switched the trailing fade off by the time it does.
/// The shipped row's own rule is the index-based half only
/// (`leadingFade: !isLeadingItemFocused`, `FeedSectionRowView.swift:246`); the owner's rule is that with a
/// sharper leading test — *has the lane actually scrolled*, rather than *is the first item focused* — so a
/// still-visible first card is not dimmed the moment focus steps to the second one.
public struct PosterRowFade: Equatable, Sendable {
    /// Draw the leading gradient.
    public let leading: Bool
    /// Draw the trailing gradient.
    public let trailing: Bool

    public init(leading: Bool, trailing: Bool) {
        self.leading = leading
        self.trailing = trailing
    }

    /// Both gradients — a scrolled row with focus somewhere in the middle.
    public static let both = PosterRowFade(leading: true, trailing: true)

    /// The value a row starts at: nothing is cut off on the left yet, and the content runs off to the
    /// right. Also what a row that cannot scroll at all shows, forever.
    public static let atStart = PosterRowFade(leading: false, trailing: true)

    /// Sub-pixel slack for "the lane is still at its start" — a scroll view can rest a hair off zero.
    public static let startTolerance: CGFloat = 0.5

    /// The whole decision, as a pure function of position.
    ///
    /// - Parameters:
    ///   - focusedIndex: the index of the focused item, or `nil` when this row holds no focus.
    ///   - itemCount: how many items the lane holds.
    ///   - isAtStart: whether the lane is still at its start — the first item is the leftmost visible one
    ///     and nothing has moved off to the left. A lane whose content fits is always at its start.
    public static func resolve(focusedIndex: Int?, itemCount: Int, isAtStart: Bool) -> PosterRowFade {
        PosterRowFade(
            leading: !isAtStart,
            trailing: !lastItemReached(focusedIndex: focusedIndex, itemCount: itemCount)
        )
    }

    /// "The last item is reached" — the only thing that switches the trailing fade off.
    public static func lastItemReached(focusedIndex: Int?, itemCount: Int) -> Bool {
        guard itemCount > 0, let focusedIndex else { return false }
        return focusedIndex >= itemCount - 1
    }

    /// Whether a lane whose items' box starts at `contentMinX` (in the lane's own space) is still at its
    /// start.
    ///
    /// - Parameters:
    ///   - contentMinX: the measured leading edge of the items' box.
    ///   - restingMinX: where that edge sits when the lane has not moved — `horizontalPadding` for a
    ///     lane laid out by `PosterRow`, and **not** zero, because the first card is inset by the lane's
    ///     own padding. A focus-stopped lane (`PosterRowFocusStop`) also carries a content margin, and
    ///     the compensation inside the content is what keeps this the same number either way.
    public static func isAtStart(contentMinX: CGFloat, restingMinX: CGFloat = 0) -> Bool {
        contentMinX >= restingMinX - startTolerance
    }
}

// MARK: - Paint order

/// Which card is drawn on top of which, inside a lane.
///
/// Since the item's footprint is its **resting** size (`PosterCardLayout`), a focused card grows past
/// its own footprint and into — sometimes past — the lane's 40 pt gutter. Overlapping neighbours while
/// focused is normal on TV; being painted *over* by the next card is not, and in a `LazyHStack` the next
/// card is a later sibling, so by default it wins.
///
/// A `zIndex` is the whole fix, and it is the right tool for a reason worth stating: it is **paint
/// order, not layout**. `aaff52a`'s rule is that no *layout* value may depend on focus — that is what
/// keeps neighbours still — and a `zIndex` moves nothing, measures nothing, and re-flows nothing. It only
/// decides who draws last.
public enum PosterRowStacking {
    /// The focused card's layer.
    public static let focused: Double = 1
    /// Every other card's layer.
    public static let resting: Double = 0

    public static func zIndex(isFocused: Bool) -> Double {
        isFocused ? focused : resting
    }
}

// MARK: - Focus stop (the testable decision)

/// **The focused card is never the right-most visible card.**
///
/// Owner, device report 2026-08-05, confirmed verbatim when asked: *"when you press right, the row
/// slides under the focus so that focus effectively stays on the second-to-last visible item — the
/// focused card never sticks to the right edge of the screen — and only when you reach the genuinely
/// last item of the row is it allowed to sit at the edge."* — **"exactly."**
///
/// This is **React's `calculateHorizontalScrollOffset` (`feed-grid-utils.ts:187-224`), ported**, after two
/// invented schemes were rejected on device. The owner's instruction was to read the working
/// implementation rather than design a third one, so what follows is that function, line for line, with
/// the DOM measurements replaced by the arithmetic that produces them.
///
/// ## React's algorithm, quoted
///
/// The whole of it is an *edge padding* of one and a half items, measured from the container's own visible
/// box, plus a **minimal** correction when the focused element lands inside it:
///
/// > ```ts
/// > // Item width for padding calculation
/// > const itemWidth = elRect.width
/// > // Edge padding: 1.5 items from each edge (half item visible beyond focused item)
/// > const edgePadding = itemWidth * 1.5
/// >
/// > const elementLeftInContainer  = elRect.left  - containerRect.left
/// > const elementRightInContainer = elRect.right - containerRect.left
/// >
/// > const leftBoundary  = edgePadding
/// > const rightBoundary = containerRect.width - edgePadding
/// >
/// > // If element is within visible bounds with padding, don't scroll (focus moves freely)
/// > if (elementLeftInContainer >= leftBoundary && elementRightInContainer <= rightBoundary) {
/// >   return currentScrollLeft
/// > }
/// > if (elementLeftInContainer < leftBoundary) {
/// >   return currentScrollLeft + (elementLeftInContainer - leftBoundary)
/// > }
/// > if (elementRightInContainer > rightBoundary) {
/// >   return currentScrollLeft + (elementRightInContainer - rightBoundary)
/// > }
/// > ```
///
/// Substituting `elementLeftInContainer = itemLeft − scrollLeft` turns each branch into a *bound on the
/// scroll offset itself*, which is what makes it portable to a lane that has no DOM to measure:
///
/// - the leading branch returns `itemLeft − edgePadding` — an **upper** bound on the offset;
/// - the trailing branch returns `itemRight + edgePadding − containerWidth` — a **lower** bound;
/// - between them, the offset is returned untouched. That is the hysteresis: *"focus moves freely"* inside
///   the band, and the row only slides when focus would otherwise enter one of the two edge bands.
///
/// **`N` is 1.5, and it comes from `feed-grid-utils.ts:198`.** So the guarantee is: the focused card's own
/// edge is a card and a half clear of both of the lane's edges — one whole neighbour, its gutter, and part
/// of the one after — and the card can therefore never be the outermost visible thing, at either end.
///
/// ## The three inputs React reads from the DOM, and where they come from here
///
/// | React | here |
/// |---|---|
/// | `elRect.width` / `.left` / `.right` | `itemWidth`, `itemOrigin(_:)`, `focusOverhang` |
/// | `containerRect.width` | `laneWidth`, read off the lane's box by `onGeometryChange` |
/// | `container.scrollLeft` | `advance`, the `@State` the row owns |
/// | the browser clamping `scrollLeft` to `[0, scrollWidth − clientWidth]` | `minAdvance` … `maxAdvance` |
///
/// Two of those are worth spelling out.
///
/// **`elRect.width` is the *grown* card.** `getBoundingClientRect` reports the CSS transform, and React's
/// card is `!scale-[1.16]` while focused, so both the boundaries and the element's edges are measured
/// against a card that has grown. The Swift equivalent is `focusOverhang` on each side of the footprint,
/// which is why the bounds below are computed from `focusedMinX`/`focusedMaxX` and not from the
/// footprint. The one place a faithful port has to *choose* is `edgePadding` itself: React's is `1.5 ×`
/// whatever width the transition happens to have reached in the `requestAnimationFrame` after focus
/// arrived (`FeedGridItem.tsx:96-105`), which is a different number every time. `itemWidth` — the resting
/// footprint, the row's own slot — is the stable reading of "1.5 items", and it is the one this uses.
///
/// **The browser's clamp is the "last item may sit at the edge" rule.** React never clamps: it hands the
/// browser an out-of-range `scrollLeft` and lets it saturate. At the first item the trailing branch asks
/// for a negative offset and gets 0; at the last, the leading branch asks for more than `scrollWidth −
/// clientWidth` and gets the maximum. Both ends of the travel are therefore *exceptions that fall out of
/// the clamp*, not special cases — which is precisely the owner's *"only when you reach the genuinely
/// last item of the row is it allowed to sit at the edge."*
///
/// ## Why the mechanism is an offset and not a scroll view
///
/// React's other half is that the row **assigns** the number it computed
/// (`smoothScrollTo(horizontalScrollRef.current, scrollOffset, 'horizontal')`,
/// `FeedGridItem.tsx:104`) — nothing hands the browser a "scroll this into view" request and hopes. The
/// mechanism here is the shipped app's, for the same reason: **the lane owns its scroll offset.**
///
/// ## Why the lane owns the offset (`c8050d9` → this)
///
/// `c8050d9` tried to get the outcome declaratively — a `.contentMargins` reserve at each end plus a
/// negative compensating padding — on the theory that tvOS's own "scroll the focused item into view"
/// respects a scroll view's inset content region. **The owner tested it on device and it does not.**
/// `.contentMargins` did not hold the focused card back at all: it still came to rest flush against the
/// screen's right edge, where the lane's own `.mask` cut it off with a hard vertical line.
///
/// So the offset is ours, computed here and applied by `PosterRow` as a plain `.offset(x:)` on the lane's
/// content. That is precisely what the shipping app does, and for precisely this reason —
/// `StickyScrollList.swift:51-55` records it: *"Offset-based scrolling … This completely avoids ScrollView
/// + ScrollViewReader + proxy.scrollTo, which on tvOS with scrollDisabled(true) causes the focus engine to
/// emit nil after every programmatic scroll."* There is still **no `ScrollViewReader`, no `scrollTo`, and
/// now no `ScrollView` in the lane at all**, so there is no second scroller to race: the focus engine moves
/// focus, and the lane follows it.
///
/// ## The rule
///
/// Two bands, each `edgePadding` — one and a half items — wide, one at each end of the lane. A focused
/// card may not come to rest inside either, so there is always a further card *and part of the one after
/// it* in the band beyond. Both requirements are expressed against the lane's own coordinates, and the
/// lane's travel is then clamped:
///
/// | focus lands on | what happens | what the owner sees |
/// |---|---|---|
/// | the first item | the clamp binds at `minAdvance` | it sits at the leading edge |
/// | anything in between | neither bound binds, or one does and the lane slides the minimum | a card and a half beyond it, both sides |
/// | the last item | the clamp binds at `maxAdvance` | it sits at the trailing edge |
///
/// so the owner's exception — *"only when you reach the genuinely last item is it allowed to sit at the
/// edge"* — is the clamp, not a special case. Near the end of a long row the clamp starts to bind one item
/// early: it can be cheaper to show the whole of the last card than to keep 1.5 items of air beyond the
/// second-to-last one. React saturates in exactly the same place and for the same reason.
///
/// ## Why the travel bounds are not simply the content's length
///
/// The second half of the device report: the focused card was **clipped**, cut by a hard vertical line.
/// Two things cut at exactly that x — the lane's `.mask(edgeFadeMask)`, whose gradient ends at the lane's
/// frame and discards anything drawn outside it (and which is a *hard* edge, not a fade, at the last item,
/// because `PosterRowFade` has switched the trailing gradient off by then), and Home's vertical
/// `ScrollView`, which clips to its own bounds. Neither can be removed: the mask is the row's design and
/// the scroll clip is what stops rows painting over the hero (`HomeScreen.rowsColumn`). So the offset has
/// to keep the grown card inside the lane, and that is the one place React's implicit clamp needs help:
/// React gets it for free because its scroller carries 80 px of trailing padding (`px-8` plus the mask's
/// `--mask-width: 48px`) against a 19 px overhang, so a saturated `scrollLeft` still leaves the scaled
/// card room. Our lane's padding is 32 pt and the wide tile's overhang is 48.
///
/// So the bounds reserve `edgeInset` — the larger of the lane's padding and the card's overhang — at each
/// end, and `minAdvance` is *negative* when the overhang is the larger. The lane is allowed to slide a few
/// points **past** its content's nominal start, because that is what it costs to draw the whole of a grown
/// first card. It is the same guarantee React's padding gives, computed rather than assumed.
public struct PosterRowFocusStop: Equatable, Sendable {
    /// Which way focus moved into `focusedIndex` — the two ends of the travel a focus move can start from.
    /// Only meaningful in tests and previews: the live lane always knows its current offset and passes it
    /// to `advance(from:…)`, because a minimal scroll is by definition relative to where the lane already
    /// is. Arriving from the left and arriving from the right genuinely rest at different offsets.
    public enum Direction: Sendable, Equatable {
        /// Pressing right, from the start of the row: the item must clear the **trailing** reserve.
        case trailing
        /// Pressing left, from the end of the row: it must clear the **leading** reserve.
        case leading
    }

    /// One item's focus-invariant footprint — `PosterCardLayout.footprint.width`.
    public let itemWidth: CGFloat
    /// The **last** item's footprint, which is the only one allowed to differ: a Top-10 row's rank 10
    /// carries a double-width numeral band (446 against 343). Equal to `itemWidth` in every other row.
    public let lastItemWidth: CGFloat
    /// The lane's gutter.
    public let itemSpacing: CGFloat
    /// The lane's own inset, and therefore where the first card rests: `horizontalPadding`.
    public let contentPadding: CGFloat
    /// How far a **focused** card spills past its footprint, per side — half the focus growth. The lane
    /// has to keep this much room at each end or the mask cuts the grown card.
    public let focusOverhang: CGFloat
    /// The two edge gradients' widths — `PosterRowMetrics.leadingFadeWidth` / `trailingFadeWidth`. They are
    /// what the reserves are built from: a focused card inside a gradient is a *faded* focused card, which
    /// is the thing the owner has rejected twice.
    public let leadingFade: CGFloat
    public let trailingFade: CGFloat

    public init(
        itemWidth: CGFloat,
        lastItemWidth: CGFloat? = nil,
        itemSpacing: CGFloat,
        contentPadding: CGFloat,
        focusOverhang: CGFloat,
        leadingFade: CGFloat,
        trailingFade: CGFloat
    ) {
        self.itemWidth = itemWidth
        self.lastItemWidth = lastItemWidth ?? itemWidth
        self.itemSpacing = itemSpacing
        self.contentPadding = contentPadding
        self.focusOverhang = focusOverhang
        self.leadingFade = leadingFade
        self.trailingFade = trailingFade
    }

    /// The stop for a lane of one shape — the only initializer a feature screen needs.
    ///
    /// - Parameters:
    ///   - badgeWidth: the Top-10 numeral band, `0` elsewhere.
    ///   - lastBadgeWidth: the band on the row's **last** item, if it differs — `TopTenBadge.wideBandWidth`
    ///     for a full Top-10 row, since rank 10 is always last. Defaults to `badgeWidth`.
    public init(
        shape: PosterShape,
        badgeWidth: CGFloat = 0,
        lastBadgeWidth: CGFloat? = nil,
        metrics: PosterRowMetrics = .standard
    ) {
        self.init(
            itemWidth: shape.metrics.layout(badgeWidth: badgeWidth).footprint.width,
            lastItemWidth: shape.metrics.layout(badgeWidth: lastBadgeWidth ?? badgeWidth).footprint.width,
            // **Per shape, not `metrics.itemSpacing`.** A genre or live tile grows 48 pt each way into a
            // 40 pt gutter and lands on its neighbour; a poster's 30 fits. See
            // `ZebraLayout.laneItemSpacing(focusOverhang:)` — and note the whole row reads its gutter back
            // off this stop, so there is one value and not two that have to agree.
            itemSpacing: ZebraLayout.laneItemSpacing(focusOverhang: shape.focusOverhang),
            contentPadding: metrics.horizontalPadding,
            focusOverhang: shape.focusOverhang,
            leadingFade: metrics.leadingFadeWidth,
            trailingFade: metrics.trailingFadeWidth
        )
    }

    /// How far the lane advances per item — a footprint plus a gutter.
    public var slotWidth: CGFloat { itemWidth + itemSpacing }

    /// Where a `[black, black, clear]` gradient of `width` actually starts dissolving: **its midpoint**.
    /// The first half is opaque, so only the second half is a band a focused card must stay out of.
    public static func fadeFalloff(of width: CGFloat) -> CGFloat { width / 2 }

    /// The band at each end of the lane a focused card may not come to rest in.
    ///
    /// ## Why this is not React's constant
    ///
    /// React uses a flat `edgePadding = itemWidth * 1.5` (`feed-grid-utils.ts:196-198`) — 360 pt here — and
    /// it is right *for React*, whose lane fades over `--mask-width: 48px`. Ours are the shipped tvOS row's
    /// gradients: **500 pt leading and 300 pt trailing**. Against those, 360 is both wrong and wrong in two
    /// different directions, which is why one flat number could not satisfy the owner:
    ///
    /// - trailing, 360 held the focused card a whole further card *plus* a sliver away from the edge, so
    ///   focus came to rest one slot earlier than the owner wants (measured on device at a 1680 pt lane:
    ///   the lock landed on item 5, and the ask is item 6);
    /// - leading, 360 is *less* than the 500 pt gradient's 250 pt falloff, so walking left would have
    ///   parked the focused card inside the fade — the exact defect the reserve exists to prevent.
    ///
    /// So the reserve is derived from what it is protecting the card from, per end: the gutter, the card's
    /// own overhang, and the gradient's falloff. Trailing: 40 + 30 + 150 = **220**. Leading:
    /// 40 + 30 + 250 = **320**. The asymmetry is not a tuning knob — it is the two gradients' asymmetry.
    ///
    /// At the 1680 pt lane the device reported, 220 puts the lock on item 6 with 40 pt of gutter and 180 pt
    /// of the next card showing behind the trailing gradient, which is what tells the eye the row goes on.
    public var trailingReserve: CGFloat {
        itemSpacing + focusOverhang + Self.fadeFalloff(of: trailingFade)
    }

    public var leadingReserve: CGFloat {
        itemSpacing + focusOverhang + Self.fadeFalloff(of: leadingFade)
    }

    /// The room the lane keeps at each end for the first and last card: its own padding, or the focused
    /// card's overhang if that is larger. See the type doc — this is the anti-clipping half.
    public var edgeInset: CGFloat { max(contentPadding, focusOverhang) }

    /// The footprint of item `index` — `lastItemWidth` for the last one.
    public func width(ofItem index: Int, itemCount: Int) -> CGFloat {
        index >= itemCount - 1 ? lastItemWidth : itemWidth
    }

    /// Where item `index`'s footprint starts when the lane has not moved. Uniform: only the *last* item
    /// may be wider, and the extra width is all trailing, so no origin depends on it.
    public func itemOrigin(_ index: Int) -> CGFloat {
        contentPadding + CGFloat(index) * slotWidth
    }

    /// The lane's content length — items, gutters, and the lane's padding at both ends.
    public func contentWidth(itemCount: Int) -> CGFloat {
        guard itemCount > 0 else { return 2 * contentPadding }
        return itemOrigin(itemCount - 1) + lastItemWidth + contentPadding
    }

    /// The lane's travel range. Negative at the low end when a grown first card needs more room than the
    /// lane's padding leaves it; extended at the high end for the same reason at the other edge.
    public var minAdvance: CGFloat { min(0, contentPadding - edgeInset) }

    public func maxAdvance(itemCount: Int, laneWidth: CGFloat) -> CGFloat {
        let natural = contentWidth(itemCount: itemCount) - laneWidth
        return max(minAdvance, natural + edgeInset - contentPadding)
    }

    /// **The rule.** Where the lane comes to rest when focus settles on `focusedIndex`, given where it
    /// already is.
    ///
    /// A *minimal* move, exactly like the scroll-into-view it replaces: the lane advances only if the
    /// focused card is too far trailing, retreats only if it is too far leading, and otherwise stays put.
    /// That is what makes the offset stable while focus moves around inside the visible band, and what
    /// gives the hysteresis a real scroll view has.
    ///
    /// A `nil` focused index leaves the lane exactly where it is — a row does not rewind when focus leaves
    /// it, any more than a scroll view does.
    public func advance(
        from current: CGFloat,
        focusedIndex: Int?,
        itemCount: Int,
        laneWidth: CGFloat
    ) -> CGFloat {
        guard let focusedIndex, itemCount > 0, laneWidth > 0 else { return current }
        let index = min(max(0, focusedIndex), itemCount - 1)

        // The focused card must clear the trailing reserve…
        let lower =
            itemOrigin(index) + width(ofItem: index, itemCount: itemCount) + trailingReserve - laneWidth
        // …and the leading one, which is the wider of the two because the leading gradient is.
        let upper = itemOrigin(index) - leadingReserve

        // `max(lower, upper)` keeps the trailing requirement winning in a lane too narrow to honour both,
        // which is the safe way round: the trailing edge is the screen edge.
        let wanted = min(max(current, lower), max(lower, upper))
        return min(max(wanted, minAdvance), maxAdvance(itemCount: itemCount, laneWidth: laneWidth))
    }

    /// The same rule for a focus move arriving from one end of the row — the two extremes of `current`,
    /// and how the tests reason about a walk in one direction.
    public func advance(
        focusedIndex: Int?,
        itemCount: Int,
        laneWidth: CGFloat,
        moving direction: Direction = .trailing
    ) -> CGFloat {
        let start: CGFloat
        switch direction {
        case .trailing:
            start = minAdvance
        case .leading:
            start = maxAdvance(itemCount: itemCount, laneWidth: laneWidth)
        }
        return advance(
            from: start,
            focusedIndex: focusedIndex,
            itemCount: itemCount,
            laneWidth: laneWidth
        )
    }

    /// Item `index`'s leading edge in the lane's own space, once the lane has travelled `advance`.
    public func itemMinX(_ index: Int, advance: CGFloat) -> CGFloat {
        itemOrigin(index) - advance
    }

    /// Item `index`'s trailing edge in the lane's own space.
    public func itemMaxX(_ index: Int, advance: CGFloat, itemCount: Int) -> CGFloat {
        itemMinX(index, advance: advance) + width(ofItem: index, itemCount: itemCount)
    }

    /// Where the card **grows to** when item `index` is focused. Conservative on the leading side for a
    /// badged item, whose numeral band already fills the overhang, so the bound is never too small.
    public func focusedMinX(_ index: Int, advance: CGFloat) -> CGFloat {
        itemMinX(index, advance: advance) - focusOverhang
    }

    public func focusedMaxX(_ index: Int, advance: CGFloat, itemCount: Int) -> CGFloat {
        itemMaxX(index, advance: advance, itemCount: itemCount) + focusOverhang
    }

    /// Whether the whole of item `index`'s footprint is inside the lane.
    public func isFullyVisible(_ index: Int, advance: CGFloat, itemCount: Int, laneWidth: CGFloat) -> Bool {
        itemMinX(index, advance: advance) >= 0
            && itemMaxX(index, advance: advance, itemCount: itemCount) <= laneWidth
    }

    /// Whether the focused card at `index` sits entirely outside **both** gradients' dissolving halves —
    /// the invariant `leadingReserve` / `trailingReserve` exist to produce, and the one the owner has stated
    /// twice: a focused card is never a faded card.
    ///
    /// The bands are the halves that actually dissolve: `[0, leadingFade/2]` at the leading edge (the
    /// gradient runs clear → black) and `[laneWidth - trailingFade/2, laneWidth]` at the trailing one
    /// (black → clear). The opaque halves are ordinary lane.
    public func isFocusedCardClearOfTheFades(
        _ index: Int,
        advance: CGFloat,
        itemCount: Int,
        laneWidth: CGFloat
    ) -> Bool {
        let clampedIndex = min(max(0, index), max(0, itemCount - 1))
        // At either extreme the card is *meant* to reach the edge, and the fade rule has switched that
        // gradient off (`PosterRowFade`), so there is no gradient to be inside.
        let leadingLimit = clampedIndex == 0 ? 0 : Self.fadeFalloff(of: leadingFade)
        let trailingLimit =
            clampedIndex >= itemCount - 1 ? laneWidth : laneWidth - Self.fadeFalloff(of: trailingFade)

        return focusedMinX(clampedIndex, advance: advance) >= leadingLimit
            && focusedMaxX(clampedIndex, advance: advance, itemCount: itemCount) <= trailingLimit
    }

    /// Whether any part of item `index` is inside the lane — what makes the row read as continuing past the
    /// focused card. The reserves leave the next card **partially** visible, not wholly: 180 pt of it behind
    /// the trailing gradient at the lane the device reported.
    public func isPartiallyVisible(
        _ index: Int,
        advance: CGFloat,
        itemCount: Int,
        laneWidth: CGFloat
    ) -> Bool {
        itemMaxX(index, advance: advance, itemCount: itemCount) > 0
            && itemMinX(index, advance: advance) < laneWidth
    }

    /// Whether the whole of item `index` **as a focused card** — grown, halo included — is inside the
    /// lane, and therefore not cut by the edge mask. The requirement the device report added.
    public func isFocusedCardFullyVisible(
        _ index: Int,
        advance: CGFloat,
        itemCount: Int,
        laneWidth: CGFloat
    ) -> Bool {
        focusedMinX(index, advance: advance) >= 0
            && focusedMaxX(index, advance: advance, itemCount: itemCount) <= laneWidth
    }
}

// MARK: - Windowing

/// Which items of a row are actually mounted.
///
/// ## Why a row may not mount everything
///
/// T1.5f chose a plain `HStack` over a `LazyHStack` deliberately: without a scroll view there is no
/// visible rect for laziness to key off, and **an item the focus engine cannot see is an item focus cannot
/// step onto**. Mounting everything made that impossible by construction.
///
/// It also made the focus engine unusable. The persisted query cache restores every page a row has ever
/// fetched, so on the owner's device `Trending` came back with **100 items** and `Mystery & Drama` with 80
/// (`[ROWS] apply Trending → 100 items from 10 page(s)`). That is several hundred focusable cards laid out
/// across thousands of points, nearly all of them off-screen, in six rows at once. One press of Down ran
/// focus through every row and on into the sidebar — *"I pressed down once from the first row and it
/// started going down; when it reached the last row it went to the sidebar and ran down that too."*
///
/// React never had this problem because it windows the row: `useHorizontalWindow` mounts the visible span
/// plus `edgeBuffer: 2` on each side and nothing else. This is that, with the buffer widened to 3.
///
/// ## Why windowing is safe here, when laziness was not
///
/// The row owns its offset (`PosterRowFocusStop`), so the visible span is arithmetic, not a measurement
/// that arrives a frame late. And the focused card is never at the lane's edge — the reserve guarantees a
/// card and a half of clearance past it — so the neighbour focus is about to move to is always inside the
/// window, several slots before the boundary. The buffer is what turns "always" into "with room to spare".
public enum PosterRowWindow {
    /// Slots mounted beyond each end of the visible span. React's `edgeBuffer` is 2; 3 costs one card per
    /// side and puts three slots between the focused card and the nearest unmounted one.
    public static let buffer = 3

    /// The mounted range, given where the lane has slid to.
    ///
    /// Before the lane has been measured (`laneWidth == 0`) it returns a window from the start rather than
    /// nothing: a row that mounts no items would have nothing for focus to land on at all.
    public static func range(
        advance: CGFloat,
        laneWidth: CGFloat,
        itemCount: Int,
        stop: PosterRowFocusStop
    ) -> Range<Int> {
        guard itemCount > 0 else { return 0..<0 }
        guard laneWidth > 0, stop.slotWidth > 0 else {
            return 0..<min(itemCount, 2 * buffer)
        }

        let firstVisible = Int(floor((advance - stop.contentPadding) / stop.slotWidth))
        let lastVisible = Int(ceil((advance + laneWidth - stop.contentPadding) / stop.slotWidth))

        let lower = max(0, firstVisible - buffer)
        let upper = min(itemCount, lastVisible + buffer)
        return lower..<max(lower, upper)
    }

    /// The width of the spacer that stands in for the items before the window, or `nil` when the window
    /// starts at the first item.
    ///
    /// One gutter short of the slots it replaces, because the `HStack` puts its own gutter after the
    /// spacer. That is what keeps every mounted card at exactly the origin `PosterRowFocusStop.itemOrigin`
    /// computes for it — the whole scroll model depends on those two agreeing.
    public static func leadingGapWidth(before lowerBound: Int, stop: PosterRowFocusStop) -> CGFloat? {
        guard lowerBound > 0 else { return nil }
        return CGFloat(lowerBound) * stop.slotWidth - stop.itemSpacing
    }
}

// MARK: - Measurement
//
// The lane's visible width is the one quantity the row cannot compute, and it is now read straight off
// the lane's box with `onGeometryChange` (see `PosterRow.lane`). There is deliberately no `PreferenceKey`
// here any more: the old `PosterRowLaneWidthKey` was set inside a `.background`, and on tvOS the value
// never reached `onPreferenceChange` — it stayed at the key's `defaultValue` of 0, which is precisely
// what stopped the rows sliding. A measurement whose failure mode is a plausible-looking zero is worse
// than no measurement at all.

// MARK: - Row

/// The horizontal rail: an optional title over a horizontally scrolling lane of cards.
///
/// Focus-playbook compliance:
/// - the lane is a `.focusSection()`, the rail's only focus concept (rule 2);
/// - there is **no** `onMoveCommand` — the geometry does the work (rule 3);
/// - focus only moves the scroll position, it never triggers a load (rule 5).
///
/// ## No `ScrollViewReader`, and now no `ScrollView` (T1.5f §4.6, Focus-lab Q5, and the S2 device reports)
///
/// T1.5b kept a private `@FocusState` holding the focused item's `ID` purely so it could
/// `proxy.scrollTo(_:anchor: .center)` when focus moved. **That is removed and stays removed.** The
/// shipping app deliberately does not combine `ScrollViewReader.scrollTo` with the focus engine — the
/// `StickyScrollList` comment records why: a programmatic scroll racing the focus engine is what produced
/// the jump-back-and-forth the app used to have.
///
/// What T1.5f concluded from that was "rely on the system's own scroll-into-view", and two device reports
/// have now rejected the result: the system parks a focused card flush against the screen's trailing edge,
/// where the lane's edge mask cuts it in half. `c8050d9`'s attempt to bias the system declaratively, with
/// `.contentMargins`, had no effect at all on device.
///
/// So the lane **owns its offset**: a plain `HStack` translated by `.offset(x:)`, exactly the construction
/// `StickyScrollList.swift:51-55,145-157` uses for the same reason, with the target computed by
/// `PosterRowFocusStop` from the focused index. There is no scroll view in the lane, so there is no second
/// scroller for the focus engine to fight — the engine moves focus, the row observes where focus landed and
/// slides. Read `PosterRowFocusStop` before touching any of it.
///
/// The row still keeps no `@FocusState`; feature screens own focus and attach their own
/// `.focused(_:equals:)` to the item views they build.
public struct PosterRow<Item: Identifiable, ItemView: View>: View {
    public static var metrics: PosterRowMetrics { .standard }

    private let title: String?
    private let items: [Item]
    private let showsTitlePlaceholder: Bool
    private let focusedItemID: Item.ID?
    private let focusStop: PosterRowFocusStop
    private let itemView: (Item) -> ItemView

    /// How far the lane has slid, in points, leftwards-positive. **The row's own scroll offset** — see
    /// `PosterRowFocusStop`. Nothing else writes it, and it only changes when focus moves, the lane is
    /// measured, or the item count changes.
    @State private var advance: CGFloat = 0

    /// The lane's measured width. `0` until the first layout, which is why `settle()` waits for it.
    @State private var laneWidth: CGFloat = 0

    /// - Parameters:
    ///   - focusedItemID: the id of the item that currently holds focus, or `nil` if none does.
    ///     The row still owns **no** `@FocusState` (focus-playbook rule 1) — the screen that owns focus
    ///     reports it here, and the lane turns it into an index for `PosterRowFade`, into the paint
    ///     order for `PosterRowStacking`, and into its own scroll offset via `PosterRowFocusStop`.
    ///   - focusStop: the lane's geometry — **required**, because a lane that owns its offset has to know
    ///     how wide one item is. `PosterRowFocusStop(shape:)` is the whole of it for a row of one shape.
    public init(
        title: String?,
        items: [Item],
        showsTitlePlaceholder: Bool = false,
        focusedItemID: Item.ID? = nil,
        focusStop: PosterRowFocusStop,
        @ViewBuilder itemView: @escaping (Item) -> ItemView
    ) {
        self.title = title
        self.items = items
        self.showsTitlePlaceholder = showsTitlePlaceholder
        self.focusedItemID = focusedItemID
        self.focusStop = focusStop
        self.itemView = itemView
    }

    private var metrics: PosterRowMetrics { Self.metrics }

    /// The shipped structure: a `ZStack` with the title in the top-leading corner and the lane
    /// inset below it — *not* a `VStack`. The difference is real: in a `VStack` a tall focused card
    /// pushes the title, in the `ZStack` it cannot.
    public var body: some View {
        ZStack(alignment: .topLeading) {
            header
            lane
                .padding(.top, metrics.topPadding)
        }
        .frame(height: metrics.height, alignment: .topLeading)
    }

    @ViewBuilder
    private var header: some View {
        if showsTitlePlaceholder {
            ShimmerBox(
                width: PosterRowMetrics.titlePlaceholderWidth,
                height: PosterRowMetrics.titlePlaceholderHeight
            )
            .padding(.horizontal, metrics.horizontalPadding)
        } else if let title {
            Text(title)
                // The shipped title is one line and does not wrap.
                .zebraTextStyle(PosterRowMetrics.titleStyle)
                .foregroundStyle(PosterRowMetrics.titleColor)
                .lineLimit(1)
                .padding(.horizontal, metrics.horizontalPadding)
        }
    }

    /// **The lane the row scrolls itself.** No `ScrollView`, no `ScrollViewReader`, no `.clipped()`.
    ///
    /// - a plain `HStack`, not a `LazyHStack`: without a scroll view to define a visible rect there is
    ///   nothing for laziness to key off, and an item the focus engine cannot see is an item focus cannot
    ///   step onto — which would dead-end the row at the screen edge. Every card in a row exists. That is
    ///   also what the shipped row does for any section it has not marked for lazy loading
    ///   (`FeedSectionRowView.swift:222-232`);
    /// - `.offset(x:)` on the whole stack, from `advance`: pixels, not layout, so no item's position
    ///   inside the lane depends on it and `aaff52a`'s stillness rule is untouched — the lane slides as a
    ///   single sheet;
    /// - `.frame(maxWidth: .infinity, alignment: .leading)` is what pins the lane's *box* to the width the
    ///   row was offered. Without it the row would size itself to the whole content and there would be no
    ///   lane to slide inside;
    /// - the mask both fades and bounds the lane. There must be no `.clipped()` anywhere between here and
    ///   the card, and the offset must keep a grown card inside this box — `PosterRowFocusStop.edgeInset`
    ///   is that guarantee, and the reason the owner's card was cut in half before it existed.
    private var lane: some View {
        // **The box comes first, the content hangs off it.** `Color.clear` is the only thing in this
        // stack whose width is the width the row was *offered*, and the cards ride in an `.overlay`,
        // which by definition cannot resize what it is drawn over.
        //
        // The previous construction put `.frame(maxWidth: .infinity, alignment: .leading)` on the
        // content itself and measured that. It looked equivalent and is not: **a frame with
        // `maxWidth: .infinity` does not clamp a child that is wider than the proposal** — it reports
        // the child's size. So the "lane width" it measured was the whole content's width (measured:
        // 4952 pt for a 888 pt box; on tvOS the preference never resolved at all and stayed 0), which
        // collapsed `maxAdvance` to zero and pinned `advance` at 0 forever. That is the whole reason the
        // rows did not slide: focus tracking and the ported arithmetic were both correct and were being
        // handed a lane width that could not be right.
        //
        // This is the shipped app's own construction — `StickyScrollList.swift:71-95`: a flexible box,
        // the scrolling content in an `overlay`, and the offset on the content. Verified side by side:
        // this reports 888 for a 888 pt box, the old chain reports 4952.
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) { laneContent }
            // Measured off the box directly. No `PreferenceKey`: a preference set inside a `.background`
            // has to survive every modifier between there and `onPreferenceChange`, and on tvOS it did
            // not. `onGeometryChange` reads the box this modifier is attached to, so there is nothing in
            // between to lose.
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                laneWidth = width
                settle()
            }
            .focusSection()
            .mask(edgeFadeMask)
            // The row does not watch focus, it is *told* about it: `focusedItemID` arrives from the screen
            // that owns the `@FocusState`, and this is where a change in it becomes a slide.
            .onChange(of: focusedIndex) { _, _ in settle() }
            // A page arriving under focus changes both the origins and the travel limit.
            .onChange(of: items.count) { _, _ in settle() }
            .onAppear { settle() }
    }

    /// The cards themselves — the sheet that slides. Its width is its content's width, which is the whole
    /// point: it is *not* the lane's box (see `lane`), so nothing here can corrupt the measurement.
    ///
    /// **Only the window is mounted** — see `PosterRowWindow` for why a row that mounts all of its items
    /// broke the focus engine outright. The items outside it are replaced by one spacer of exactly their
    /// combined width, so every mounted card sits where it would have sat anyway and `PosterRowFocusStop`'s
    /// arithmetic is untouched.
    private var laneContent: some View {
        let window = PosterRowWindow.range(
            advance: advance,
            laneWidth: laneWidth,
            itemCount: items.count,
            stop: focusStop
        )

        // **The gutter comes from the stop, not from `metrics`.** It is per shape now, and the stop's
        // arithmetic — origins, reserves, the window — is all built on its own `itemSpacing`. Reading a
        // second copy off `metrics` here is how the lane and its own geometry would drift apart.
        return HStack(spacing: focusStop.itemSpacing) {
            if let gap = PosterRowWindow.leadingGapWidth(before: window.lowerBound, stop: focusStop) {
                Color.clear.frame(width: gap, height: 1)
            }

            ForEach(items[window]) { item in
                itemView(item)
                    .id(item.id)
                    // Paint order only — see `PosterRowStacking`.
                    .zIndex(PosterRowStacking.zIndex(isFocused: item.id == focusedItemID))
            }
        }
        .padding(.horizontal, metrics.horizontalPadding)
        .offset(x: -advance)
        .animation(PosterRowMetrics.laneAnimation, value: advance)
    }

    /// Move the lane to where `PosterRowFocusStop` says it belongs, given where it already is.
    ///
    /// The only writer of `advance`, and it is idempotent: calling it twice with the same inputs is a
    /// no-op, which is what makes it safe to call from three places.
    private func settle() {
        guard laneWidth > 0 else { return }
        advance = focusStop.advance(
            from: advance,
            focusedIndex: focusedIndex,
            itemCount: items.count,
            laneWidth: laneWidth
        )
    }

    /// The lane's two gradients, from position only — see `PosterRowFade`.
    private var fade: PosterRowFade {
        PosterRowFade.resolve(
            focusedIndex: focusedIndex,
            itemCount: items.count,
            isAtStart: isAtStart
        )
    }

    /// Whether the lane is still at its start — now plain arithmetic on the offset the row owns, where
    /// `aaff52a` had to measure the scrolling content's origin to find out. A lane that has not advanced
    /// has nothing cut off on its left.
    ///
    /// `advance` can rest slightly *negative* (`PosterRowFocusStop.minAdvance`), when a grown first card
    /// needs more room than the lane's padding leaves it; that is still the start, which the sign of the
    /// comparison already handles.
    private var isAtStart: Bool {
        PosterRowFade.isAtStart(contentMinX: -advance)
    }

    /// The focused item's position in the lane. The row is handed an *id* (feature screens tag focus by
    /// position, and an id is what survives a row growing a page underneath it), and both the fade rule and
    /// the focus stop reason in indices, so this is where the two meet.
    private var focusedIndex: Int? {
        guard let focusedItemID else { return nil }
        return items.firstIndex { $0.id == focusedItemID }
    }

    /// The shipped leading/trailing gradient fades (`FeedSectionRowView.swift:261-277`), which are
    /// what make a card look like it dissolves at the lane's edge instead of being cut off — and, per
    /// `PosterRowFade`, an edge with nothing cut off behind it drops to plain opaque black (the shipped
    /// row's `[.black, .black]`, `:264`/`:270`).
    private var edgeFadeMask: some View {
        HStack(spacing: 0) {
            LinearGradient(
                colors: fade.leading ? [.clear, .black, .black] : [.black, .black],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: metrics.leadingFadeWidth)

            Rectangle()

            LinearGradient(
                colors: fade.trailing ? [.black, .black, .clear] : [.black, .black],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: metrics.trailingFadeWidth)
        }
        .animation(.easeInOut(duration: metrics.fadeDuration), value: fade)
    }
}

// MARK: - Loading state

/// The loading rail — React's `FeedGridRowShimmer`, and the shipped `shimmerScrollView`: a title
/// placeholder over **10** poster-sized blocks.
///
/// The shimmers animate, unlike React's `no-animate` poster placeholders: that class is a webOS
/// compositing workaround, not design intent (owner-confirmed; see `ShimmerBox`). They are not
/// focusable and take no hit test, so focus stays where it was while a row loads
/// (focus-playbook rule 4).
public struct RowShimmer: View {
    /// Both apps render exactly 10.
    public static let placeholderCount = 10

    private let count: Int

    public init(count: Int = RowShimmer.placeholderCount) {
        self.count = count
    }

    public var body: some View {
        PosterRow(
            title: nil,
            items: (0..<count).map(Slot.init(id:)),
            showsTitlePlaceholder: true,
            // Shimmers are not focusable, so the stop can never fire here; it is declared anyway so the
            // loading lane and the loaded one have identical geometry and the row does not shift when
            // the real cards arrive.
            focusStop: PosterRowFocusStop(shape: .portrait)
        ) { _ in
            ShimmerBox(
                width: ZebraLayout.posterCardWidth,
                height: ZebraLayout.posterCardHeight
            )
        }
    }

    private struct Slot: Identifiable {
        let id: Int
    }
}
