import SwiftUI

// MARK: - Shape

/// The card silhouettes in the feed.
///
/// React ships four near-identical components (`FeedGridItem`, `FeedLiveItem`, `FeedPersonItem`, and
/// the genre variant); the shipped tvOS app has one `ContentCardView` behind a
/// `FocusableCardButtonStyle` whose `tileType` picks the geometry
/// (`FocusableCardButtonStyle.swift:85-119`). This enum is that `tileType`, plus `.topTen`, which the
/// shipped row has and React does not.
public enum PosterShape: Sendable, CaseIterable {
    /// VOD poster — the `.regular` tile.
    case portrait
    /// Live channel card — the `.wide` tile.
    case landscape
    /// Genre tile — **also** the `.wide` tile. Identical geometry to `.landscape` in the shipping
    /// app; kept as its own case because the *content* differs (a genre tile carries a title overlay).
    case genre
    /// Cast / person card — the `.person` tile. **Not a circle** since T1.5f: a 220×270 rounded rect.
    case person
    /// Top-10 tile. **The same portrait poster, at the same two sizes** — it is the identical artwork,
    /// so a different zoom is what the owner reported as "the sizes differ between rows". What is
    /// special about it is the numeral band beside it (`TopTenBadge`), not its geometry.
    case topTen
}

// MARK: - Metrics (the testable decision)

/// Everything that differs between the cards, as a pure value (T1.5a §2 testability rule).
/// `PosterCard`'s `body` only applies it.
///
/// ## T1.5f — structural change (§4.5, ground rule 4)
///
/// The shipped card **grows its frame** on focus; it does not scale. So this type no longer carries a
/// `focusScale` — it carries two sizes, and the card animates between them with
/// `ZebraMotion.springCard`. Consequences, all deliberate:
///
/// - `focusScale` / `scaleAnimation` / `glowFades` are gone. The two React quirks T1.5b ported
///   verbatim went with them — the live card's untransitioned snap and the person card's unfading
///   glow — because the shipping app treats every card **uniformly**. They remain logged in
///   `REACT_DESIGN_DEBT.md` §3 as web inconsistencies for the web to fix.
/// - ⚠️ T1.5f also concluded that "a growing frame means the card's neighbours are pushed". That was
///   the bug the owner reported on device — see `PosterCardLayout`. The two sizes stay; what changed is
///   that they are no longer the item's *layout* size, so growth pushes nothing.
/// - The corner radius is 20 (`CornerRadius.xxLarge`, `ContentCardView.swift:50`), not 24.
public struct PosterCardMetrics: Equatable, Sendable {
    public let restingSize: CGSize
    public let focusedSize: CGSize
    public let cornerRadius: CGFloat
    /// How the frame grows — `ZebraMotion.springCard` for every shape.
    public let animation: Animation

    public init(
        restingSize: CGSize,
        focusedSize: CGSize,
        cornerRadius: CGFloat,
        animation: Animation
    ) {
        self.restingSize = restingSize
        self.focusedSize = focusedSize
        self.cornerRadius = cornerRadius
        self.animation = animation
    }

    /// The frame for a given focus state.
    public func size(focused: Bool) -> CGSize {
        focused ? focusedSize : restingSize
    }

    /// The glow + hairline treatment, on this card's radius and spring.
    public var glowAppearance: FocusGlowAppearance {
        .card(cornerRadius: cornerRadius)
    }

    /// How much room the item reserves **beside** the resting poster, per side: **none**.
    ///
    /// It was half the growth until the owner tested that (device report 2026-08-05: *"the gap between
    /// cards became much too large"*) — reserving `g/2` per side widened every resting gutter from the
    /// lane's 40 pt to 40 + `g`, which is what they saw. An item's horizontal footprint is its
    /// **resting** size, so the resting row is pixel-identical to the row before the reserve existed.
    /// The accepted consequence is that a focused card reaches into, and past, the gutter; see
    /// `PosterCardLayout`.
    ///
    /// Kept as a named zero rather than deleted so the choice stays visible at the site that would
    /// otherwise be a bare `restingSize.width` — and so `FeedComponentTests` can pin it.
    public var widthReserve: CGFloat { 0 }

    /// The focus-invariant footprint this card occupies in a row — see `PosterCardLayout`.
    ///
    /// - Parameter badgeWidth: the leading numeral band, `0` for an ordinary card.
    public func layout(badgeWidth: CGFloat = 0) -> PosterCardLayout {
        // Vertically the reserve *is* the whole growth — a lane has no neighbour above or below, so
        // reserving the grown height costs nothing and the row can never re-flow vertically either.
        let height = focusedSize.height

        guard badgeWidth > 0 else {
            let width = restingSize.width + 2 * widthReserve
            return PosterCardLayout(
                footprint: CGSize(width: width, height: height),
                posterCenter: CGPoint(x: width / 2, y: height / 2),
                badgeCenter: nil
            )
        }

        // A band: the item keeps the shipped `TopTenBadge.itemWidth` exactly, and the poster keeps the
        // centre it has at rest. The band *is* this card's leading reserve, which is what lets the growth
        // land on the numeral.
        let width = badgeWidth + restingSize.width
        return PosterCardLayout(
            footprint: CGSize(width: width, height: height),
            posterCenter: CGPoint(x: badgeWidth + restingSize.width / 2, y: height / 2),
            badgeCenter: CGPoint(x: badgeWidth / 2, y: height / 2)
        )
    }
}

// MARK: - Layout (the focus-invariant footprint)

/// How much room a whole card item takes in a row, and where its poster's centre sits inside that room.
/// **Neither value is a function of focus**, which is the entire point.
///
/// ## The bug this replaces (S2 — "the zoom must come from all directions, not one")
///
/// `PosterCard` used to have exactly one piece of geometry: `content.frame(width:height:)` on the
/// *current* size. So the item's **layout width** changed when focus arrived — 240 → 300 for a poster.
/// Inside the row's `LazyHStack` that reads as a one-sided zoom, and it is not an illusion:
///
/// - a `LazyHStack` places children leading-to-trailing, so the focused item's **leading edge stays
///   exactly where it was**, its trailing edge travels the whole 60 pt, and every item after it is
///   pushed along by 60 pt. The card grows rightwards out of a pinned left edge.
/// - the badged Top-10 path had the mirror-image version: a fixed-width item with the poster
///   **trailing**-aligned, so its right edge was pinned and it grew leftwards only.
///
/// Both are the same defect — focus taking part in layout — so both get the same fix:
///
/// 1. the item reserves a **fixed footprint**, and
/// 2. the poster is drawn centred on a **fixed point** inside it.
///
/// Symmetry is then structural rather than tuned: the centre cannot move, so on focus both edges must
/// travel the same distance; and since no layout value depends on focus, a focus change cannot move a
/// neighbour, cannot re-flow the lane, and cannot change the row's height.
///
/// ## How wide the footprint is — the **resting** size, and nothing more
///
/// Any fixed footprint satisfies the two rules, so the width is a real choice. Call the per-side growth
/// `g` (30 pt for a poster: 240 → 300) and the lane's spacing `s` (40). The item reserves `r` per side
/// beside the resting poster, and the remaining `g - r` spills into the gap:
///
/// | | resting gutter | clear space between a **focused** poster and its neighbour's poster |
/// |---|---|---|
/// | **`r = 0` (footprint = resting size)** | **`s` — unchanged** | `s - g` → 10 pt for a poster; negative for the wide tile |
/// | `r = g / 2` | `s + g` — 70 pt | `s` |
/// | `r = g` (footprint = focused size) | `s + 2g` — 100 pt, over a card per screen | `s + g` |
///
/// `aaff52a` shipped `r = g / 2`, on the reasoning that it kept the *focused* state identical to what
/// the row looked like when growth still pushed neighbours. The owner tested it and rejected it — *"the
/// gap between cards became much too large"* — which is the `s + g` in that middle row: every resting
/// gutter, on every row, all the time, paying for clearance that only matters while one card is focused.
///
/// So `r = 0`. The resting row is exactly the lane's `PosterRowMetrics.itemSpacing` again, and the
/// consequence is accepted rather than engineered away: **a focused card overlaps its neighbours.** It
/// reaches `g - s` past the neighbour's resting edge — nothing for a poster (10 pt of gutter survives),
/// 8 pt for the 380 → 476 wide tile, nothing for the person card. Overlapping while focused is normal on
/// TV; what is not acceptable is being *painted over*, so the two things that must hold are:
///
/// 1. the focused item draws **above** its siblings — `PosterRowStacking`, applied by `PosterRow`, and
///    the reason a `zIndex` (paint order, not layout) is the right tool: it changes nothing about where
///    anything sits;
/// 2. nothing in the item's ancestry clips — the lane is `.scrollClipDisabled()` and adds no
///    `.clipped()`.
///
/// The alternative to accepting the overlap would be shrinking the growth, and the owner's other
/// instruction fixes the growth: one resting/focused pair for every portrait poster in the app.
///
/// Vertically the reserve is still the **whole** growth, because there is nothing beside a card to give
/// room to: reserving the grown height costs nothing and stops the lane re-flowing vertically as focus
/// moves. The owner's complaint was horizontal only.
///
/// ## Top-10 follows the same rule, with the band as its leading reserve
///
/// A badged item cannot reserve room of its own, because the numeral has to *get* covered. It does not
/// need to: the band already sits inside the item, so the item's width stays the shipped
/// `TopTenBadge.itemWidth` (band + resting poster) and the poster keeps its resting centre. Since the
/// Top-10 poster now grows exactly like every other poster, its 40 pt of per-side growth lands 40 pt
/// over the numeral (63 pt of a 103 pt band still reads) and 40 pt into the lane's 40 pt gap, where it
/// stops precisely at the next item's band. Same rule, different reserve.
public struct PosterCardLayout: Equatable, Sendable {
    /// The size the item claims in the row, focused or not.
    public let footprint: CGSize
    /// The poster's centre, measured from the footprint's top-leading corner.
    public let posterCenter: CGPoint
    /// The numeral band's centre, in the same space. `nil` when there is no band.
    public let badgeCenter: CGPoint?

    public init(footprint: CGSize, posterCenter: CGPoint, badgeCenter: CGPoint?) {
        self.footprint = footprint
        self.posterCenter = posterCenter
        self.badgeCenter = badgeCenter
    }

    /// The footprint's own centre — where a `ZStack` would put a child before any offset.
    public var center: CGPoint {
        CGPoint(x: footprint.width / 2, y: footprint.height / 2)
    }

    /// The `.offset` that moves a centred child to `point`. Layout-neutral by definition, which is what
    /// keeps the footprint fixed.
    public func offset(to point: CGPoint) -> CGSize {
        CGSize(width: point.x - center.x, height: point.y - center.y)
    }

    /// The rect a poster of `size` occupies, given the fixed centre. The test of this whole type is that
    /// `rect(of: restingSize)` and `rect(of: focusedSize)` share a centre.
    public func rect(of size: CGSize) -> CGRect {
        CGRect(
            x: posterCenter.x - size.width / 2,
            y: posterCenter.y - size.height / 2,
            width: size.width,
            height: size.height
        )
    }
}

public extension PosterShape {
    /// The per-shape geometry, verbatim from `FocusableCardButtonStyle.swift:85-119`.
    ///
    /// Everything except the two sizes is now identical across shapes — see `PosterCardMetrics`.
    var metrics: PosterCardMetrics {
        PosterCardMetrics(
            restingSize: restingSize,
            focusedSize: focusedSize,
            cornerRadius: CornerRadius.xxLarge,
            animation: ZebraMotion.springCard
        )
    }

    var restingSize: CGSize {
        switch self {
        case .portrait, .topTen:
            return CGSize(width: ZebraLayout.posterCardWidth, height: ZebraLayout.posterCardHeight)
        case .landscape:
            return CGSize(width: ZebraLayout.liveCardWidth, height: ZebraLayout.liveCardHeight)
        case .genre:
            return CGSize(width: ZebraLayout.genreCardWidth, height: ZebraLayout.genreCardHeight)
        case .person:
            return CGSize(width: ZebraLayout.personCardWidth, height: ZebraLayout.personCardHeight)
        }
    }

    /// How far the card reaches past its footprint on each side while focused — half its focus growth,
    /// because it grows about its own centre (`PosterCardLayout`).
    ///
    /// The one number the rail clearance and the lane's gutter are both sized on: `ZebraLayout`
    /// `.homeFocusedCardLeadingEdge1080p` and `.laneItemSpacing(focusOverhang:)`.
    var focusOverhang: CGFloat {
        (focusedSize.width - restingSize.width) / 2
    }

    var focusedSize: CGSize {
        switch self {
        case .portrait, .topTen:
            return CGSize(
                width: ZebraLayout.posterCardFocusedWidth,
                height: ZebraLayout.posterCardFocusedHeight
            )
        case .landscape:
            return CGSize(
                width: ZebraLayout.liveCardFocusedWidth,
                height: ZebraLayout.liveCardFocusedHeight
            )
        case .genre:
            return CGSize(
                width: ZebraLayout.genreCardFocusedWidth,
                height: ZebraLayout.genreCardFocusedHeight
            )
        case .person:
            return CGSize(
                width: ZebraLayout.personCardFocusedWidth,
                height: ZebraLayout.personCardFocusedHeight
            )
        }
    }
}

// MARK: - Top-10 badge band

/// The Top-10 rank numeral's geometry, as a pure value.
///
/// ## What the shipped row actually does (S2 fix, ground rule 4)
///
/// `TopTenCardView` (`FeedSectionRowView.swift:953-1050`) is a `ZStack(alignment: .center)` pinned to
/// a **fixed** `itemWidth`, with two layers:
///
/// 1. the numeral, leading-aligned in a band of `badgeWidth` — `:974-982`;
/// 2. the poster, **trailing**-aligned and therefore drawn *over* the band — `:984-1032`.
///
/// The numbers are `badgeWidth` 103 (206 for rank 10) and `itemWidth` 343 (446), with a 240 pt resting
/// poster (`FocusableCardButtonStyle.swift:89,98`). 103 + 240 = 343 **exactly**, so at rest the band
/// and the poster are edge-to-edge: the whole numeral is visible and nothing overlaps.
///
/// The art is the evidence that this is intentional: `numbers/g1` is a 103 × 140 PDF whose ink hugs the
/// **trailing** edge of its box (the stem of the "1" sits at ~45–80 % of the width). Covering the
/// numeral's trailing portion at rest would erase most of a "1" and all of a "10"; the glyphs are drawn
/// box-fitted precisely so the full numeral reads while butted against the poster.
///
/// ## The one deliberate deviation (owner-directed, S2 device test)
///
/// The shipped row's poster is **trailing**-aligned, so its focus growth is taken entirely out of the
/// band: it grows leftwards only. The owner tested that and rejected it — *"the zoom problem must be
/// fixed in all card rows — it exists in the Top-10 row too"* — so the poster is **centred** on its
/// resting centre instead (`PosterCardLayout`). `itemWidth` is untouched, so the shipped guarantee that
/// no neighbour moves survives; the growth simply splits in half.
///
/// The second override, from the same device report: *"the normal size and the focused size must be the
/// same in all rows, even Top-10."* The tile used to grow 240 → 280 while an ordinary poster of the same
/// artwork grew wider still, so the two rows zoomed by visibly different amounts. It now grows 240 → 300
/// like every other poster, and the split is 30 pt of `focusedOverlap` over the numeral (73 pt of the
/// 103 pt band still reads) plus 30 pt of `trailingOverhang`, which reaches into the lane's 40 pt gap
/// without closing it. Both are places ground rule 4 is overridden, and only because the owner overrode
/// it.
public enum TopTenBadge {
    /// Ranks 1…9 — `TopTenCardView.badgeWidth` (`:965-967`), and the natural width of `numbers/g1`…`g9`.
    public static let bandWidth: CGFloat = 103
    /// Rank 10 — two digits, so twice the band, and the natural width of `numbers/g10`.
    public static let wideBandWidth: CGFloat = 206
    /// The numeral art's natural height (`TopTenCardView.badgeSize`, and every `g*.pdf`'s MediaBox).
    public static let bandHeight: CGFloat = 140
    /// The last rank the row renders — the row is capped at 10 items in both sources.
    public static let lastRank = 10

    /// The band a rank's numeral occupies.
    public static func bandWidth(rank: Int) -> CGFloat {
        rank >= lastRank ? wideBandWidth : bandWidth
    }

    /// `TopTenCardView.itemWidth` — the fixed width of a whole Top-10 item, numeral included.
    public static func itemWidth(rank: Int) -> CGFloat {
        bandWidth(rank: rank) + PosterShape.topTen.restingSize.width
    }

    /// The poster's total focus growth — 240 → 300, the same as any other poster's.
    public static let focusGrowth: CGFloat =
        PosterShape.topTen.focusedSize.width - PosterShape.topTen.restingSize.width

    /// How much of the numeral a focused poster covers: **half** the growth, because the poster grows
    /// about its own centre (see the deviation note above). 30 pt of a 103 pt band.
    public static let focusedOverlap: CGFloat = focusGrowth / 2

    /// How far a focused poster spills past the item's trailing edge — the other half of the growth. It
    /// lands in the lane's gutter and, at 30 pt against 40, stops 10 pt short of the next item's band
    /// without covering any of it. `FeedComponentTests` pins that it never *exceeds* the gutter, which
    /// is what would hide a neighbour's numeral — and it is why Top-10 needs none of the widening
    /// `ZebraLayout.laneItemSpacing(focusOverhang:)` gives a genre row.
    public static let trailingOverhang: CGFloat = focusGrowth / 2
}

// MARK: - View

/// A feed card: the caller's content, clipped to the shape, with the focus treatment on top.
///
/// The card is **not focusable and owns no `@FocusState`** — it takes `isFocused` and renders
/// (focus-playbook rule 1). Whoever owns focus (a `Button`, a focusable container, a feature
/// screen) passes it down. That is what keeps the card usable inside a button, inside a row, and
/// inside a preview.
///
/// ## T1.5f (§4.5)
///
/// Focus **grows the frame** on `ZebraMotion.springCard` rather than scaling it, and the resting
/// hover scrim is gone: the shipped card sits at full brightness at rest and gains a halo plus a
/// thicker hairline on focus. React dimmed every unfocused card by 30 % — that is web behavior, and
/// on an OLED TV it made a resting row look muddy rather than calm.
///
/// ## S2 — the frame grows about the card's own centre
///
/// The growing frame is **not** the item's layout size. `PosterCardLayout` reserves a fixed footprint and
/// pins the poster's centre inside it, so the frame grows outwards in both directions and the lane never
/// re-flows. Read that type before touching any geometry in this file.
public struct PosterCard<Content: View, Badge: View>: View {
    public let metrics: PosterCardMetrics

    private let isFocused: Bool
    private let badgeWidth: CGFloat
    private let content: Content
    private let badge: Badge

    /// - Parameters:
    ///   - badgeWidth: the width of the **leading band** the badge is laid out in — `TopTenBadge`
    ///     `.bandWidth(rank:)`, in practice. `0` (the default, and the only value an ordinary card
    ///     uses) means no band and no change to the card's own geometry.
    ///   - badge: the band's content — the Top-10 rank numeral. It is drawn **under** the poster and
    ///     is non-interactive, so it cannot steal a press, exactly like the shipped row's numerals
    ///     (`FeedSectionRowView.swift:974-982` is layer 1 of the `ZStack`; the poster is layer 2).
    public init(
        shape: PosterShape,
        isFocused: Bool,
        badgeWidth: CGFloat = 0,
        @ViewBuilder content: () -> Content,
        @ViewBuilder badge: () -> Badge
    ) {
        self.metrics = shape.metrics
        self.isFocused = isFocused
        self.badgeWidth = badgeWidth
        self.content = content()
        self.badge = badge()
    }

    private var clipShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
    }

    private var size: CGSize { metrics.size(focused: isFocused) }

    /// The item's fixed footprint and the poster's fixed centre. **Not** derived from `isFocused` — that
    /// is what makes the growth symmetric and the row still. See `PosterCardLayout`.
    private var layout: PosterCardLayout { metrics.layout(badgeWidth: badgeWidth) }

    /// A `ZStack` of the (optional) numeral band and the poster, each `.offset` onto its fixed centre,
    /// inside a frame that never changes.
    ///
    /// `.offset` is load-bearing: it moves pixels and not layout, so the outer `.frame` stays the item's
    /// whole contribution to the lane. The poster is the **last** layer, so it draws over the band
    /// exactly as the shipped row's second `ZStack` layer does.
    public var body: some View {
        ZStack {
            if badgeWidth > 0, let badgeCenter = layout.badgeCenter {
                badge
                    .frame(width: badgeWidth)
                    // Non-interactive, so the numeral can never steal a press — the shipped row's
                    // layer 1 (`FeedSectionRowView.swift:974-982`).
                    .allowsHitTesting(false)
                    .offset(layout.offset(to: badgeCenter))
            }

            poster
                .offset(layout.offset(to: layout.posterCenter))
        }
        .frame(width: layout.footprint.width, height: layout.footprint.height)
    }

    /// The card itself. Its frame is the focus effect; where that frame sits is `layout`'s job.
    private var poster: some View {
        content
            .frame(width: size.width, height: size.height)
            .clipShape(clipShape)
            .overlay {
                FocusGlow(isFocused: isFocused, appearance: metrics.glowAppearance)
            }
            // The frame *is* the focus effect. No `scaleEffect` anywhere in this file, and no alignment
            // on the frame either — a non-centre alignment here would re-introduce the one-sided zoom.
            .animation(metrics.animation, value: isFocused)
    }
}

public extension PosterCard where Badge == EmptyView {
    /// The common case: a card with no badge.
    init(shape: PosterShape, isFocused: Bool, @ViewBuilder content: () -> Content) {
        self.init(shape: shape, isFocused: isFocused, badgeWidth: 0, content: content) { EmptyView() }
    }
}
