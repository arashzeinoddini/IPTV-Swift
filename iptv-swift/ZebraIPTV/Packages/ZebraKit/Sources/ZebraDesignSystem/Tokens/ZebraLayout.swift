import SwiftUI

/// Fixed layout geometry the feed and app shell depend on.
///
/// These are **not** spacing-scale values and are kept out of `Spacing` on purpose so nobody rounds
/// them onto the 4-point grid. 1 token unit = 1 point = 1 CSS px (the web is authored 1:1 at
/// 1920×1080 with no TV scaling layer), so every number transfers directly.
///
/// ## T1.5f — reconciled with the shipping tvOS app (ground rule 4)
///
/// Card, row and shell geometry below is measured from `appleApp-tvOS`, **not** from React:
/// the shipped cards *grow their frame* on focus (`FocusableCardButtonStyle.swift:85-119`), so each
/// card now carries a resting **and** a focused size. React's values are recorded in
/// `refactor-flow/research/tvos-ui-reconciliation.md`; where the web should adopt ours, the note is
/// in `REACT_DESIGN_DEBT.md`.
public enum ZebraLayout {

    // MARK: - Cards
    //
    // Resting sizes are verbatim from `FocusableCardButtonStyle.swift:85-119`. The **focused** sizes
    // are no longer four independent pairs — see `cardFocusZoom`.

    /// VOD poster, resting (`.regular` tile).
    public static let posterCardWidth: CGFloat = 240
    public static let posterCardHeight: CGFloat = 360
    /// VOD poster, focused — the frame grows, it does not scale.
    ///
    /// **This is the one pair every portrait poster uses, Top-10 included** (owner, device report
    /// 2026-08-05: *"the normal size and the focused size must be the same in all rows, even
    /// Top-10."*). There is deliberately no `topTenCardFocused*` any more: the Top-10 tile is the same
    /// portrait artwork as an ordinary poster, and its old 280×400 made the identical shape zoom by a
    /// visibly different amount. Its band and item width are untouched (`TopTenBadge`) — only the
    /// poster's focused size changed.
    ///
    /// **Width was 320, now 300** (owner, 2026-08-05): the poster grows 30 pt per side instead of 40.
    /// The height is unchanged — it is still what fits under the row's title band.
    public static let posterCardFocusedWidth: CGFloat = 300
    public static let posterCardFocusedHeight: CGFloat = 452

    /// **The one focus zoom, and the only thing that decides a non-portrait card's focused size.**
    ///
    /// The portrait poster's own growth is not a single scale — 300/240 is 1.25 across but 452/360 is
    /// 1.256 down, because 452 is what fits under the row's 45 pt title band inside its 500 pt
    /// frame (45 + 452 = 497). So "match the portrait's zoom" needs one number chosen out of two, and
    /// this is the **area-equivalent** one: the uniform scale whose area growth equals the portrait's,
    /// `√((300·452)/(240·360))` ≈ 1.2528. Picking it means a focused live card reveals the same
    /// *proportion* of extra artwork as a focused poster, which is what "the zoom reads the same
    /// everywhere" means to an eye that never sees the two rows side by side.
    ///
    /// The two rejected candidates, for the record: the width ratio (1.25) and the height ratio
    /// (1.256) each pick one of the poster's two axes and undershoot the other. Either is a one-line
    /// change here if the owner prefers it.
    ///
    /// Unlike the portrait pair, a shape scaled by this **keeps its aspect ratio** (to within the
    /// whole-point rounding below): only the poster is allowed to change shape as it grows, because
    /// only the poster's focused size is fixed by the shipped app and the row's height.
    public static let cardFocusZoom: CGFloat =
        ((posterCardFocusedWidth * posterCardFocusedHeight)
            / (posterCardWidth * posterCardHeight)).squareRoot()

    /// A resting dimension at focus size: the zoom applied, then rounded so the **growth is an even
    /// number of points**.
    ///
    /// Not merely rounded to a whole point. A card grows about its own centre inside a footprint that is
    /// its *resting* size (`PosterCardLayout`), so it is the per-side growth — half the difference — that
    /// lands on the pixel grid or does not. An odd difference would put every focused edge on a half
    /// point and resample the artwork, tvOS rendering 1080p at 1×. The poster pair has this property on
    /// both axes (240 → 300 and 360 → 452, growing 30 and 46 per side), which is some evidence it was
    /// not an accident there either.
    static func focused(_ resting: CGFloat) -> CGFloat {
        resting + 2 * ((resting * (cardFocusZoom - 1)) / 2).rounded()
    }

    /// The shipped "wide" tile covers live channels *and* genres (`.wide`), resting.
    public static let liveCardWidth: CGFloat = 380
    public static let liveCardHeight: CGFloat = 214
    /// Wide tile, focused — the resting tile at `cardFocusZoom`, 476×268. **Was 430×264**, which grew
    /// 13 % across and 23 % down: not the poster's zoom, and not even its own aspect ratio.
    public static let liveCardFocusedWidth: CGFloat = focused(liveCardWidth)
    public static let liveCardFocusedHeight: CGFloat = focused(liveCardHeight)

    /// Genre tile — same wide tile as live in the shipping app.
    public static let genreCardWidth: CGFloat = liveCardWidth
    public static let genreCardHeight: CGFloat = liveCardHeight
    public static let genreCardFocusedWidth: CGFloat = liveCardFocusedWidth
    public static let genreCardFocusedHeight: CGFloat = liveCardFocusedHeight

    /// Person card, resting. **No longer a circle** — the shipped card is a 220×270 rounded rect.
    public static let personCardWidth: CGFloat = 220
    public static let personCardHeight: CGFloat = 270
    /// Person card, focused — 276×338. Was 280×340, which is within a few points of the shared zoom
    /// already; it is derived now so it cannot drift away from it.
    public static let personCardFocusedWidth: CGFloat = focused(personCardWidth)
    public static let personCardFocusedHeight: CGFloat = focused(personCardHeight)

    /// `w-[34.4rem]` (React — no shipped counterpart audited yet).
    public static let planCardWidth: CGFloat = 550.4
    /// `h-[24rem]`.
    public static let planCardHeight: CGFloat = 384

    // MARK: - Feed rows
    //
    // `FeedSectionRowView.swift`: `.frame(height: 500)`, lane `.padding(.top, 45)`,
    // item spacing `Spacing.xxxLarge` (40).

    /// The shipped row frame.
    public static let feedRowHeight: CGFloat = 500
    /// The lane's top padding — the band the row title renders in.
    public static let feedRowTopPadding: CGFloat = 45
    /// Spacing between cards in a lane — the **floor**. See `laneItemSpacing(focusOverhang:)`.
    public static let feedRowItemSpacing: CGFloat = 40

    /// The gap left between a **focused** card and the neighbour it grows towards.
    ///
    /// Owner, 2026-08-09: *"for the genres, give them a bit more room between each other so the focused
    /// item doesn't stick to the one next to it — a very thin gap between them."*
    public static let focusedCardNeighbourGap: CGFloat = 8

    /// A lane's gutter, given how far its cards grow sideways on focus.
    ///
    /// A card grows about its own centre, so it takes `focusOverhang` out of the gutter on each side. At
    /// the shipped 40 that is fine for a poster (30) and for a person tile (28), and it is **not** fine
    /// for a genre or live tile, which grows 48 and so overruns the gutter by 8 and lands on its
    /// neighbour — which is what the owner saw. So the gutter is the larger of the shipped spacing and
    /// what the shape actually needs.
    ///
    /// | shape | growth / 2 | gutter | gap while focused |
    /// |---|---|---|---|
    /// | portrait poster (240 → 300) | 30 | 40 | 10 |
    /// | person (220 → 276) | 28 | 40 | 12 |
    /// | landscape / genre (380 → 476) | 48 | **56** | 8 — was −8, an overlap |
    ///
    /// Top-10 is unchanged at 40, and deliberately: its poster is *meant* to reach its neighbour's
    /// numeral band, and `TopTenBadge.trailingOverhang` pins that the growth fills the gutter exactly.
    public static func laneItemSpacing(focusOverhang: CGFloat) -> CGFloat {
        max(feedRowItemSpacing, focusOverhang + focusedCardNeighbourGap)
    }
    /// `px-8` — horizontal inset of the lane content.
    public static let feedRowHorizontalPadding: CGFloat = 32

    /// Width of the lane's **leading** gradient fade mask (`FeedSectionRowView.swift:267`).
    ///
    /// **Was 500, now 250** (owner, 2026-08-05: *"the left fade is far too much — halve it"*). The shipped
    /// row's 500 was written for a lane the system scrolled, where the fade had to swallow a whole focused
    /// card growing off the left edge. The row owns its offset now and `PosterRowFocusStop.leadingReserve`
    /// keeps the focused card out of the gradient by construction, so the width is free to be a fade again
    /// rather than a curtain — and since the reserve is *derived* from it, halving the fade also brings
    /// focus one slot further left before the lane retreats.
    public static let feedRowLeadingFadeWidth: CGFloat = 250
    /// Width of the lane's **trailing** gradient fade mask (`FeedSectionRowView.swift:273`).
    public static let feedRowTrailingFadeWidth: CGFloat = 300

    // MARK: - Home hero
    //
    // S2 §4.1/§4.4. Measured from the shipped Home
    // (`ContentFeedView.swift`, `Views/Components/BackgroundImageView.swift`,
    // `Views/Home/Components/FocusedItemDetailsView.swift`), not from React.

    /// **The band reserved above the first row.**
    ///
    /// `ContentFeedView.swift:1571` is a literal `Color.clear.frame(height: 400)` — a fixed,
    /// *non-scrolling* spacer outside the vertical `ScrollView`, which is what makes the shipped hero
    /// look pinned. Verified against the code, not inferred: the `width * 0.50 * 9/16` arithmetic at
    /// `:311-316` computes a `topOverlayHeight` that is threaded through two functions and **never
    /// read**, and the shipped loading skeleton uses `padding(.top, 500)` — a third, unrelated number
    /// (`:1512`). 400 is the only one that positions real content.
    /// **380, was 400** (owner, 2026-08-05: *"the row has to go a bit higher"*). Every point taken off the
    /// hero band is a point the rows region gains, and with the focused row pinned to that region's top
    /// (`HomeScreen.verticalAdvance`) it is also a point more of the next row showing at the bottom.
    /// The hero panel itself is unaffected: it is `heroPanelTopInset + heroPanelHeight` tall only in the
    /// sense that its last block is a `Spacer`, and its text ends well above 380.
    public static let homeHeroHeight: CGFloat = 380

    /// Leading inset of the rows column, **on top of tvOS's own 80 pt horizontal safe area**.
    ///
    /// **Was 80 (the shipped `ContentFeedView.swift:1393`), now 0** — owner, 2026-08-05, from the Figma
    /// board: *"the rows have to sit against the sidebar. The sidebar opens **over** them, it doesn't push
    /// them — but when it's closed it's a thin column, and the row has to stick to it."*
    ///
    /// The sidebar is not a layout sibling: it is a `zIndex(1)` overlay 70 pt wide over content that fills
    /// the screen (`SidebarNavigationView.swift:27,355`), so nothing but this inset was holding the rows
    /// off it. Stacked on the safe area, 80 put the rows' left edge at 160 — 90 pt of dead air past a 70 pt
    /// column. At 0 the column's edge and the safe area very nearly coincide and the lane's own 32 pt
    /// padding becomes the gap, which is the relationship the board draws.
    ///
    /// **Now `focusedCardRailClearance` past the rail, not flush against it** — owner, 2026-08-09:
    /// *"give it 8 px from the left and stop it going under the sidebar."*
    ///
    /// At 0 a **focused** first card slid under the rail: it grows about its own centre, so its leading
    /// edge moves left of the resting one by half the focus growth, and for a genre or live tile that is
    /// 48 pt against a rail that paints to 90. Two other fixes were tried for that and both are dead ends
    /// worth naming — raising the content above the rail hides the rail outright, because they are two
    /// layers of one `ZStack` and the content paints an opaque full-screen background (`3b5b7ba`, reverted
    /// in `40fe19e`); redrawing the focused card in an overlay above both works, and is a second copy of
    /// every focused first card carried through the whole shell for 8 pt of artwork (`200c992`…`b35b9fe`,
    /// reverted here). This inset is the boring fix and it is the right one.
    public static let homeRowsLeadingInset: CGFloat =
        sidebarRailPaintedWidth + focusedCardRailClearance - tvSafeAreaHorizontalInset
    /// Trailing breathing room under the last row, so a focused card in the bottom row is not clipped
    /// against the screen edge (`ContentFeedView.swift:1635` uses 300).
    public static let homeRowsBottomInset: CGFloat = 300

    /// The rows column's **top** gradient, and the runway of empty space it sits over
    /// (`VerticalScrollFadeMask`). There is no bottom one: the Figma board keeps the next row down plainly
    /// visible, because that half-seen row is the affordance that says the page continues.
    ///
    /// **This number is the distance between the two lines the owner drew**: where content starts being
    /// clipped, and where a resting row's top edge sits. The band comes out of the hero's reservation, not
    /// out of the rows' space — so shrinking it walks the clip boundary *down* toward the rows and costs
    /// nothing: rows rest at `homeHeroHeight` either way, and the next row still shows the same 140 pt.
    ///
    /// **15, from 80 then 30** (owner, 2026-08-05, in two steps: *"can't you make the fade thinner?"*, then
    /// *"bring its start a bit lower, say 10 or 15 pixels — that way when a row goes up you don't see its
    /// tail any more and the app is cleaner"*). At 80 there was a whole strip above every resting row where
    /// the row above showed through, half-faded, beside the hero's own text. At 15 the dissolve still has
    /// somewhere to happen and the tail is gone; at 0 the outgoing row would be cut at a hard edge, which
    /// is the thing this exists to prevent.
    public static let homeRowsTopFadeHeight: CGFloat = 15

    // How far the focused row rises is **not** a number any more. A bottom inset was tried and the focus
    // engine ignored it; the answer turned out to be in the app already — `VerticalFadingList` tells its
    // scroll view what its targets are (`scrollTargetLayout` + `viewAligned` + `.top`) and the system
    // snaps the focused row to the region's top edge on its own. See `HomeScreen.rowsColumn`.

    /// **The sidebar's surface: black over the blur.** React's `bg-black/20`, and the one dial that darkens
    /// the rail.
    ///
    /// Four rounds went into this because the layer being adjusted was not the one doing the work. The rail
    /// is a blur *plus* a colour, and the order of those two is the whole thing:
    ///
    /// - **Under the blur, it does nothing.** Liquid Glass frosts *upwards* — it refracts what is behind it,
    ///   so black underneath is something to refract, not something that darkens. 0.3 under
    ///   `.ultraThinMaterial` read as *"the sidebar's blur is far too much"*, 0.55 under `.glassEffect` as a
    ///   flat grey panel, 0.15 as pale grey, and tinting the glass itself 0.55 → 0.70 barely moved:
    ///   *"it's still very bright, it needs to be a bit darker."*
    /// - **Over the blur, it is exactly a dimmer.** Which is what CSS does and always did: `backdrop-filter`
    ///   blurs what is behind the element, then `background-color` composites *on top* of the result. Our
    ///   arrangement was the inverse of the thing being copied.
    ///
    /// So the value is React's — `bg-black/20` on `Sidebar.tsx:88-92`, the same in both states — and it is
    /// now applied where React applies it. Raise it if the owner wants darker still; it dims linearly now,
    /// and the ceiling is only that at 1.0 there is no artwork left to see through.
    ///
    /// **Not** ported: `legacy-blur`, which overrides this to `rgba(255,255,255,0.1)`. The owner, asked:
    /// *"legacy-blur was for browsers that don't support blur, so we show them something else — bear that in
    /// mind."* It is a webOS fallback, not the design, and tvOS has no need of it.
    public static let sidebarSurfaceOpacity: Double = 0.20

    /// tvOS's own horizontal title-safe inset, per side. Not ours to choose — the system applies it to the
    /// content and every inset above stacks on top of it. Recorded because the lane's width is derived
    /// from it, and because it is the number that made the shipped 80 pt rows inset add up to 160.
    public static let tvSafeAreaHorizontalInset: CGFloat = 80

    /// tvOS's own vertical title-safe inset, per side. The bottom one is reclaimed by the rows column
    /// (`HomeScreen.rowsColumn`); the top one belongs to the hero.
    public static let tvSafeAreaVerticalInset: CGFloat = 60

    /// What the rows region measures on a 1080 p Apple TV: the screen, less the top title-safe inset,
    /// less the hero band. The bottom inset is **not** subtracted — the column reclaims it, which is what
    /// leaves 140 pt of the next row showing under the focused one.
    public static let homeRowsViewportHeight1080p: CGFloat =
        1080 - tvSafeAreaVerticalInset - homeHeroHeight

    /// What Home's lane actually measures on a 1080 p Apple TV: `1920 − 80 − homeRowsLeadingInset`.
    ///
    /// The trailing safe area is **not** subtracted: the rows column reclaims it
    /// (`HomeScreen.rowsColumn`'s `.ignoresSafeArea(edges: .trailing)`), so the lane runs to the screen's
    /// edge and the trailing gradient dissolves over a card instead of over an 80 pt strip of nothing.
    ///
    /// **Verified on device**, not assumed — the row logs its measured width and reported exactly this
    /// (`settle(geometry) w=…`). It is here so the focus-stop tests can reason about the geometry the owner
    /// is actually looking at instead of a plausible number, and so that a future change to the insets
    /// fails those tests loudly rather than quietly moving the focus lock.
    public static let homeLaneWidth1080p: CGFloat =
        1920 - tvSafeAreaHorizontalInset - homeRowsLeadingInset

    /// The hero text panel's inset from the top-left — `.padding(.top, 50)` and, in the shipped app,
    /// `.padding(.leading, 100)` (`ContentFeedView.swift:1396-1398`). Note the panel is **left**-aligned;
    /// the artwork is what sits top-right.
    ///
    /// **Not 100 but the rows' own left edge**, so that the panel and the row titles below it share one
    /// line. The Figma board draws them flush — the header card's left edge and the first poster's are the
    /// same line — and the shipped 100 was measured against a rows column that was itself inset 80.
    ///
    /// Derived rather than written down, because the hero is **not** inside the rows column: it is the
    /// other layer of the same `ZStack` (`HomeScreen.body`), so it does not inherit
    /// `homeRowsLeadingInset` and a literal 32 silently fell 18 pt short of the titles the day that inset
    /// stopped being 0.
    public static let heroPanelLeadingInset: CGFloat =
        homeRowsLeadingInset + feedRowHorizontalPadding
    public static let heroPanelTopInset: CGFloat = 50
    /// The panel's fixed height — `containerMinHeight` in both shipped panel variants
    /// (`FocusedItemDetailsView.swift:14`, `CurrentlyPlayingFocusedItemView.swift:16`). Fixed on
    /// purpose: a hero whose height tracked its content would reflow the rows below it on every focus
    /// move, which is exactly the "it looks re-rendered" effect S2 §4.3 forbids.
    public static let heroPanelHeight: CGFloat = 360
    /// `.frame(maxWidth: 870)` (`FocusedItemDetailsView.swift:456`).
    public static let heroPanelMaxWidth: CGFloat = 870
    /// The overview's reserved slot — `summaryHeight` (`FocusedItemDetailsView.swift:15`). A three-line
    /// overview and a one-line overview must occupy the same box or the block below them jumps.
    public static let heroOverviewSlotHeight: CGFloat = 72

    /// The sharp artwork tile, as a fraction of the screen width, and its aspect ratio
    /// (`BackgroundImageView.swift:64-65`: `width * 0.55`, 16:9).
    public static let heroArtworkWidthFraction: CGFloat = 0.55
    public static let heroArtworkAspectRatio: CGFloat = 16.0 / 9.0
    /// Where the artwork's edge fades reach full opacity, as a fraction of the tile
    /// (`BackgroundImageView.swift:88-96, 121-129`: both masks are clear→black by 0.3).
    public static let heroArtworkFadeStop: CGFloat = 0.3

    /// Blur radius of the full-bleed copy behind the artwork.
    ///
    /// The shipped view gets this from a `UIBlurEffect(style: .dark)` in a `UIViewRepresentable`
    /// (`BackgroundImageView.swift:141-144, 165-175`), which has no radius to copy and does not exist
    /// on macOS — and `ZebraKit` must compile for macOS so `swift test` runs. 40 pt plus
    /// `heroBackdropScrimOpacity` is the SwiftUI-native equivalent; declared in S2 §7.
    public static let heroBackdropBlurRadius: CGFloat = 40
    /// The dark wash over the blurred copy, standing in for `UIBlurEffect(style: .dark)`'s tint.
    public static let heroBackdropScrimOpacity: Double = 0.45

    /// **How much of the blurred artwork must survive at the leading edge — tuned for the sidebar's
    /// Liquid Glass, not chosen for its own sake.**
    ///
    /// Owner, device report 2026-08-06: *"there's something on the blurred background — I think we've
    /// put a black layer towards the left that gets very, very black. Make it less, so the sidebar's
    /// glass effect shows."*
    ///
    /// The sidebar is a glass surface (ground rule 5) sitting over this backdrop, and glass has nothing
    /// to refract over black: it degrades to flat grey, which cancels the one treatment the owner asked
    /// for everywhere. Measured on device before the fix, the screen columns under the rail read
    /// **0–14 / 255** — the artwork was contributing between 0 % and 6 %.
    ///
    /// The number is React's. `BackgroundFader` paints the blurred backdrop at `opacity: 0.4` over a
    /// black page and draws **no** left-hand darkening at all (`BackgroundFader.tsx:106`), so 40 % of the
    /// artwork survives everywhere on the web — including behind React's own sidebar. That is the floor
    /// this reproduces at the leading edge; everywhere to the right of the mask's falloff we are lighter
    /// than React, because our uniform scrim is only 0.45.
    ///
    /// It stays a *floor* rather than a free knob: `heroLeftMaskEdgeOpacity` is derived from it, so
    /// raising the scrim automatically lightens the mask instead of silently going black again.
    public static let heroBackdropArtworkFloor: Double = 0.4

    /// The left-hand black mask over the blurred copy — an *overlay*, not a `.mask`.
    ///
    /// The **shape** is `BackgroundImageView.swift:148-152` unchanged: darkest at the leading edge,
    /// `heroLeftMaskMidFraction` of that at `heroLeftMaskMidStop` of the width, clear at the right.
    /// Only the **amplitude** moved, and it is no longer a chosen number: the edge stop is whatever
    /// leaves `heroBackdropArtworkFloor` of the artwork showing once `heroBackdropScrimOpacity` has
    /// already been applied. It was an implicit `1.0` (fully opaque black) with a `0.6` mid, which
    /// composited with the scrim to ~100 % black across the whole rail.
    ///
    /// `1 − 0.4/0.55` ≈ **0.273**, against the old 1.0.
    public static let heroLeftMaskEdgeOpacity: Double =
        1 - heroBackdropArtworkFloor / (1 - heroBackdropScrimOpacity)

    /// The mid stop as a fraction of the edge stop — `0.6 / 1.0` in the original stops, kept so the
    /// gradient's falloff is the shipped one and only its amplitude changed.
    static let heroLeftMaskMidFraction: Double = 0.6

    public static let heroLeftMaskMidStop: CGFloat = 0.2
    public static let heroLeftMaskMidOpacity: Double =
        heroLeftMaskEdgeOpacity * heroLeftMaskMidFraction

    /// The share of the blurred artwork that survives **both** dark layers at `widthFraction` across the
    /// screen — 0 is the leading edge, 1 the trailing one.
    ///
    /// This is the quantity the owner is actually looking at, so it is the one that is tested rather
    /// than the two opacities that produce it. `heroBackdropArtworkFloor` at 0, rising monotonically to
    /// `1 − heroBackdropScrimOpacity` once the mask has faded out.
    public static func heroBackdropArtworkTransmission(atWidthFraction widthFraction: Double) -> Double {
        let x = min(max(widthFraction, 0), 1)
        let mask: Double
        if x <= Double(heroLeftMaskMidStop) {
            let t = x / Double(heroLeftMaskMidStop)
            mask = heroLeftMaskEdgeOpacity + (heroLeftMaskMidOpacity - heroLeftMaskEdgeOpacity) * t
        } else {
            let t = (x - Double(heroLeftMaskMidStop)) / (1 - Double(heroLeftMaskMidStop))
            mask = heroLeftMaskMidOpacity * (1 - t)
        }
        return (1 - heroBackdropScrimOpacity) * (1 - mask)
    }

    /// Continue-watching bar geometry (`CurrentlyPlayingFocusedItemView.swift:321-342`).
    public static let heroProgressBarWidth: CGFloat = 300
    public static let heroProgressBarHeight: CGFloat = 15
    public static let heroProgressBarCornerRadius: CGFloat = 7.5

    // MARK: - Shell
    //
    // `SidebarNavigationView.swift:25-26`.

    public static let sidebarExpandedWidth: CGFloat = 350
    public static let sidebarCollapsedWidth: CGFloat = 70
    /// The rail's own padding, applied **before** its `.background(...)`
    /// (`SidebarNavigationView.swift:357-358, 384`).
    public static let sidebarHorizontalPadding: CGFloat = 10

    /// **What the collapsed rail actually paints: 90 pt, not 70.**
    ///
    /// The width everyone quotes is the *content* frame; the glass panel behind it is that frame plus
    /// `sidebarHorizontalPadding` on each side, because `.padding(.horizontal, 10)` is applied before
    /// `.background(backgroundView)`. Measured on device: the panel's trailing edge is a one-pixel step
    /// at screen x = 90.
    ///
    /// This is the number the feed has to clear, and it is why `homeRowsLeadingInset = 0` was not quite
    /// enough on its own — see `homeFocusedCardLeadingEdge1080p`.
    public static let sidebarRailPaintedWidth: CGFloat =
        sidebarCollapsedWidth + 2 * sidebarHorizontalPadding

    /// The gap the owner asked for between the rail and a **focused** first card — 8 pt, 2026-08-09.
    ///
    /// It is a floor, not an exact figure. `homeRowsLeadingInset` is one number for every row, so the
    /// shape with the widest focus growth is the one it is sized against and every other shape clears by
    /// a little more (see `homeFocusedCardLeadingEdge1080p`). Rows still line up at rest, which is what
    /// the Figma board draws; only the grown card's edge varies, by 4 pt across the whole feed.
    public static let focusedCardRailClearance: CGFloat = 8

    /// Where a **focused** first card's leading edge lands on a 1080 p screen, per shape.
    ///
    /// A card grows about its own centre, so its leading edge moves left of its footprint's by
    /// `focusOverhang`. The lane pays for part of that itself: it keeps
    /// `max(feedRowHorizontalPadding, overhang)` at its start (`PosterRowFocusStop.edgeInset`) and is
    /// allowed to slide `minAdvance` — a negative number — past its own content so the whole grown card
    /// is drawn. The two cancel down to
    ///
    ///     80 + homeRowsLeadingInset + max(feedRowHorizontalPadding − focusOverhang, 0)
    ///
    /// which is what this returns, and which is why the worst case is any shape whose overhang has already
    /// eaten the lane's 32 pt padding.
    ///
    /// Against `sidebarRailPaintedWidth` (90), with `homeRowsLeadingInset` now 18:
    ///
    /// | shape | growth / 2 | focused edge | clear of the rail by |
    /// |---|---|---|---|
    /// | landscape / genre (380 → 476) | 48 | 98 | **8** — the case the inset is sized on |
    /// | portrait poster (240 → 300) | 30 | 100 | 10 |
    /// | person (220 → 276) | 28 | 102 | 12 |
    ///
    /// Every one of these was *negative* before: −8, −10 and −26 respectively.
    public static func homeFocusedCardLeadingEdge1080p(focusOverhang: CGFloat) -> CGFloat {
        tvSafeAreaHorizontalInset
            + homeRowsLeadingInset
            + max(feedRowHorizontalPadding - focusOverhang, 0)
    }

    /// `h-12`.
    public static let sidebarItemHeight: CGFloat = 48
    /// `pl-24`.
    public static let contentLeadingInset: CGFloat = 96

    // MARK: - Controls

    /// **The one height every full-size Zebra control has: 66 pt.**
    ///
    /// Owner, device report 2026-08-05, testing the auth wizard: *"the text fields in the auth wizard
    /// must be the same height as an unfocused button — i.e. 66 pt."*
    ///
    /// Until now the two were unrelated numbers that happened to sit near each other:
    ///
    /// | control | height | where it came from |
    /// |---|---|---|
    /// | `ZebraTextField`, every size | **66** | `.frame(minHeight:)` off `inputHeight`, itself the shipped `CustomTextField.swift:139` fixed frame |
    /// | `FocusableButton` `.medium`, unfocused | **70** | *implicit* — `18 + 34 + 18` (`ButtonPadding.mediumVertical` twice plus `ZebraTypography.buttonLabel.lineHeight`) |
    /// | `FocusableButton` `.large`, unfocused | **79** | *implicit* — `22.5 + 34 + 22.5`, and `.large` is what the wizard's steps use |
    ///
    /// So the field was 13 pt shorter than the button beside it on the very screen the owner was
    /// looking at. Both now derive from this token: the field as its `minHeight` and the button as
    /// its `ButtonMetrics.minHeight`, with `ButtonPadding.vertical` reduced to the inset that
    /// *remains inside* 66 once the label's line is centred (see that property).
    ///
    /// `ComponentStyleTests.testUnfocusedButtonAndTextFieldShareOneControlHeight` pins the equality
    /// in both directions, so changing this token moves both controls or fails.
    ///
    /// Corroboration that 66 is the design's number rather than a compromise: the Figma login export
    /// draws its pill at 872 × **66** (focused 902 × 70) — see `LoginActionButton`'s type doc. The
    /// shipped tvOS button's ~70 pt is the outlier, and it is the one the owner asked us off.
    public static let controlHeight: CGFloat = 66

    /// The text-field height — **the same `controlHeight`**, and the shipping app's own value
    /// (`CustomTextField.swift:139`) for every size.
    ///
    /// Kept as its own name because "the height of an input" is what call sites and the
    /// `TextFieldMetrics` doc talk about; it is an alias, never a second number.
    public static let inputHeight: CGFloat = controlHeight
    /// React's `h-12` tier, kept for the record only. **Unused** — the shipped app has no compact
    /// field (T1.5f §3).
    public static let inputHeightCompact: CGFloat = 48
    /// `w-16 h-16`.
    public static let backButtonDiameter: CGFloat = 64
    /// `size={28}`.
    public static let backButtonIconSize: CGFloat = 28
    /// `w-6 h-6` (16 uses).
    public static let iconSize: CGFloat = 24

    /// Button padding.
    ///
    /// **Horizontal still varies per size**; `medium` is the shipped pad
    /// (`CustomButton.swift:110-126` — the app has exactly one) and `small` / `large` keep T1.4's
    /// proportions around it (×0.5 / ×1.25), since the audit produced no shipped values for them
    /// (T1.5f §7).
    ///
    /// **Vertical does not vary any more** — see `vertical`.
    public enum ButtonPadding {
        /// medium × 0.5.
        public static let smallHorizontal: CGFloat = 12
        /// **Shipped**: 24.
        public static let mediumHorizontal: CGFloat = 24
        /// medium × 1.25.
        public static let largeHorizontal: CGFloat = 30

        /// **The one vertical inset, shared by every text size: 16 pt.**
        ///
        /// Not a padding that *adds* to the button's height — an inset that lives *inside*
        /// `ZebraLayout.controlHeight`: `(66 − 34) / 2`, where 34 is
        /// `ZebraTypography.buttonLabel.lineHeight`. Derived rather than written down so the button
        /// cannot drift off 66 when either input changes.
        ///
        /// ## Why the shipped 18 had to bend (owner report, 2026-08-05)
        ///
        /// The old ramp was 9 / **18** / 22.5, and 18 is genuinely what `CustomButton` pads by. But
        /// `18 + 34 + 18 = 70`, and the owner's instruction is that an unfocused button must be
        /// exactly as tall as the 66 pt field. Both cannot hold: the height is what was specified,
        /// so the padding is what gives. 2 pt off the shipped pad, and the *type size stays 28* —
        /// the label is untouched.
        ///
        /// The shipped 24/18 pad survives verbatim where it is still literally true: the intro
        /// screen's `LoginPillButtonStyle` (`FeatureAuth/LoginActionButton.swift`), which reproduces
        /// `CustomButton.normal` rather than deriving from these tokens.
        ///
        /// The old ×0.5 / ×1.25 vertical ramp is gone with it: every text size is one 66 pt box, so
        /// a per-size vertical inset would only decide where the label sits inside an identical
        /// frame — which, because the frame centres its content, is nothing at all.
        public static var vertical: CGFloat {
            (ZebraLayout.controlHeight - ZebraTypography.buttonLabel.lineHeight) / 2
        }
    }
}
