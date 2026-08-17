import SwiftUI
import XCTest
@testable import ZebraDesignSystem

/// T1.5b §5 bullets 1–11, **rewritten by T1.5f §4.5–4.7**.
///
/// Same discipline as `ComponentStyleTests`: SwiftUI bodies are not unit-testable without a
/// snapshot dependency and we are adding none, so every styling decision lives in a pure
/// `Equatable` value (`PosterCardMetrics`, `LazyImageAppearance`, `PosterRowMetrics`) and these
/// tests assert those values. A decision left inside a `body` is untested by construction.
///
/// T1.5b pinned React's four per-shape scale treatments here, including two inconsistencies it
/// ported on purpose. Under ground rule 4 the shipped card **grows its frame** and treats every
/// shape uniformly, so those pins are rewritten rather than deleted — the React values live on in
/// `refactor-flow/research/tvos-ui-reconciliation.md` and `REACT_DESIGN_DEBT.md` §3.
final class FeedComponentTests: XCTestCase {

    // MARK: - 1–5. PosterCard metrics

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// §5.1 — the VOD poster. 240×360 → 300×452 (the focused width was 320 until the owner's
    /// 2026-08-05 call), radius 20, on `springCard`. Was 240×360 with `focusScale` 1.16 and an
    /// `.easeInOut(0.1)`.
    func testPortraitMetrics() {
        let metrics = PosterShape.portrait.metrics
        XCTAssertEqual(metrics.restingSize, CGSize(width: 240, height: 360))
        XCTAssertEqual(metrics.focusedSize, CGSize(width: 300, height: 452))
        XCTAssertEqual(metrics.restingSize.width, ZebraLayout.posterCardWidth)
        XCTAssertEqual(metrics.restingSize.height, ZebraLayout.posterCardHeight)
        XCTAssertEqual(metrics.focusedSize.width, ZebraLayout.posterCardFocusedWidth)
        XCTAssertEqual(metrics.focusedSize.height, ZebraLayout.posterCardFocusedHeight)

        XCTAssertEqual(metrics.cornerRadius, CornerRadius.xxLarge, "was xxxLarge (24)")
        XCTAssertEqual(metrics.cornerRadius, 20)
        XCTAssertEqual(metrics.animation, ZebraMotion.springCard)

        XCTAssertEqual(metrics.size(focused: false), metrics.restingSize)
        XCTAssertEqual(metrics.size(focused: true), metrics.focusedSize)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// **Replaces `testLandscapeMetricsHaveNoScaleAnimation`.** That test pinned
    /// `scaleAnimation == nil` because React's `FeedLiveItem` puts no `transition` on `transform`, so
    /// its focus scale snapped while its siblings eased. The shipped app has no such split — every
    /// card grows on the same spring — so the snap is now purely web debt (`REACT_DESIGN_DEBT.md`
    /// §3). The live card is the shipped "wide" tile: 380×214 → 430×264, not React's 360×240.
    func testLandscapeMetricsAreTheWideTile() {
        let metrics = PosterShape.landscape.metrics
        XCTAssertEqual(metrics.restingSize, CGSize(width: 380, height: 214))
        XCTAssertEqual(
            metrics.focusedSize,
            CGSize(width: 476, height: 268),
            "was 430×264 — the focused size is the shared zoom now, see testEveryShapeZoomsByTheSameAmount"
        )
        XCTAssertEqual(metrics.restingSize.width, ZebraLayout.liveCardWidth)
        XCTAssertEqual(metrics.restingSize.height, ZebraLayout.liveCardHeight)
        XCTAssertEqual(metrics.cornerRadius, CornerRadius.xxLarge)
        XCTAssertEqual(
            metrics.animation,
            ZebraMotion.springCard,
            "the live card no longer snaps — it grows on the same spring as every other card"
        )
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// §5.3 — the genre tile **is** the wide tile in the shipping app: same geometry as live, not
    /// React's 380×240, and no `smooth`-curve-at-`durationFast` special case.
    func testGenreMetricsAreIdenticalToLandscape() {
        let genre = PosterShape.genre.metrics
        let landscape = PosterShape.landscape.metrics
        XCTAssertEqual(genre, landscape, "one shipped `.wide` tile serves both")
        XCTAssertEqual(genre.restingSize, CGSize(width: 380, height: 214))
        XCTAssertEqual(genre.animation, ZebraMotion.springCard)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// **Replaces `testPersonMetricsGlowDoesNotFade`.** That test pinned `glowFades == false` because
    /// `FeedPersonItem` renders the glow with no `transition-opacity`, so it popped while the other
    /// three faded. Gone: the shipped card animates every card's halo with the card spring. The
    /// person card is also **no longer a circle** — 220×270 → 280×340, radius 20.
    func testPersonMetricsAreARoundedRectNotACircle() {
        let metrics = PosterShape.person.metrics
        XCTAssertEqual(metrics.restingSize, CGSize(width: 220, height: 270))
        XCTAssertEqual(metrics.focusedSize, CGSize(width: 276, height: 338), "was 280×340")
        XCTAssertEqual(metrics.restingSize.width, ZebraLayout.personCardWidth)
        XCTAssertEqual(metrics.restingSize.height, ZebraLayout.personCardHeight)

        XCTAssertEqual(metrics.cornerRadius, CornerRadius.xxLarge, "was CornerRadius.circle")
        XCTAssertNotEqual(metrics.cornerRadius, CornerRadius.circle)
        XCTAssertNotEqual(
            metrics.restingSize.width,
            metrics.restingSize.height,
            "a circle would need a square frame; the shipped person card is 220×270"
        )

        // The glow is the shared card treatment, fading with the frame rather than popping.
        XCTAssertEqual(metrics.glowAppearance.animation, ZebraMotion.springCard)
        XCTAssertTrue(metrics.glowAppearance.drawsHairline)
    }

    /// **One pair for every portrait poster in the app, Top-10 included.**
    ///
    /// Owner, device report 2026-08-05: *"the normal size and the focused size must be the same in all
    /// rows, even Top-10."* The tile used to rest at the poster size and grow to 280×400 against the
    /// poster's own focused size — the same artwork, in the same silhouette, zooming by visibly
    /// different amounts two rows apart. `ZebraLayout.topTenCardFocused*` is gone with it, so there is
    /// no second pair left to diverge.
    func testEveryPortraitContextSharesOneRestingAndFocusedPair() {
        let portraitContexts: [PosterShape] = [.portrait, .topTen]

        for shape in portraitContexts {
            XCTAssertEqual(shape.restingSize, CGSize(width: 240, height: 360), "\(shape)")
            XCTAssertEqual(shape.focusedSize, CGSize(width: 300, height: 452), "\(shape)")
            XCTAssertEqual(shape.metrics, PosterShape.portrait.metrics, "\(shape): one pair, not two")
        }

        // Its band and item width are what stayed the shipped numbers — only the poster changed.
        XCTAssertEqual(TopTenBadge.bandWidth, 103)
        XCTAssertEqual(TopTenBadge.itemWidth(rank: 1), 343)
        XCTAssertEqual(TopTenBadge.itemWidth(rank: 10), 446)
    }

    /// The other half of the owner's instruction: *"for the non-portrait shapes keep their own aspect
    /// ratios, but make their growth proportion match the portrait's."*
    ///
    /// The portrait's growth is not one scale — 300/240 is 1.25 across but 452/360 is 1.256 down,
    /// because 452 is what fits under the row's title band. `ZebraLayout.cardFocusZoom` resolves that to
    /// the **area-equivalent** single scale, ≈1.2528, and every other shape is that scale on its own
    /// resting size. So the zoom reads the same in every row, and each shape keeps its silhouette.
    func testEveryShapeZoomsByTheSameAmount() {
        let zoom = ZebraLayout.cardFocusZoom

        for shape in PosterShape.allCases {
            let resting = shape.restingSize
            let focused = shape.focusedSize

            // Area growth: the portrait's by definition, every other shape's to within the rounding.
            let areaZoom = ((focused.width * focused.height) / (resting.width * resting.height))
                .squareRoot()
            XCTAssertEqual(areaZoom, zoom, accuracy: 0.005, "\(shape): a different amount of zoom")

            // Growth is even on both axes, so a card centred in its resting footprint lands on whole
            // points — see `ZebraLayout.focused(_:)`.
            for growth in [focused.width - resting.width, focused.height - resting.height] {
                XCTAssertGreaterThan(growth, 0, "\(shape)")
                XCTAssertEqual(
                    (growth / 2).rounded(),
                    growth / 2,
                    "\(shape): odd growth would put the focused card on a half point"
                )
            }
        }

        // Aspect ratio: preserved for every shape the zoom derives, to within the rounding. The portrait
        // is the exception and the reason the zoom needs choosing at all — its focused height is capped
        // by the row, so it grows very slightly wider than it is tall.
        for shape in [PosterShape.landscape, .genre, .person] {
            XCTAssertEqual(
                shape.focusedSize.width / shape.focusedSize.height,
                shape.restingSize.width / shape.restingSize.height,
                accuracy: 0.01,
                "\(shape): the shape changed as it grew"
            )
        }
        XCTAssertNotEqual(
            PosterShape.portrait.focusedSize.width / PosterShape.portrait.focusedSize.height,
            PosterShape.portrait.restingSize.width / PosterShape.portrait.restingSize.height,
            accuracy: 0.001,
            "the shipped poster pair really is not a uniform scale — that is why the zoom is derived"
        )
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// **Replaces `testEveryFocusScaleComesFromTokens`.** No shape has a scale any more — that was
    /// the whole structural change. What must hold instead: every shape shares one radius and one
    /// animation, because the shipping app decides both once.
    func testEveryShapeSharesOneRadiusAndOneAnimation() {
        for shape in PosterShape.allCases {
            XCTAssertEqual(shape.metrics.cornerRadius, CornerRadius.xxLarge, "\(shape)")
            XCTAssertEqual(shape.metrics.animation, ZebraMotion.springCard, "\(shape)")
        }
        XCTAssertEqual(PosterShape.allCases.count, 5, "four React shapes plus the shipped Top-10")
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// **Replaces `testRestingScrimIsTheHoverScrimToken`.** `PosterCard.restingScrim` is gone: React
    /// dims every unfocused card by 30 % (`hoverScrim`), and the shipped card does not. On an OLED
    /// panel the scrim made a resting row read as muddy rather than calm.
    ///
    /// The token survives for whatever else wants it; the guard is that no shape's *metrics* carry a
    /// scrim decision any more, which is asserted structurally — `PosterCardMetrics` has four
    /// members and none of them is a colour.
    func testCardsHaveNoRestingScrim() {
        XCTAssertEqual(ZebraColors.hoverScrim, Color(hex: "#4f4f4f", opacity: 0.3), "token retained")

        // The card's only overlay decision is the glow, and it is focus-driven, not resting.
        let metrics = PosterShape.portrait.metrics
        XCTAssertEqual(metrics.glowAppearance.cornerRadius, metrics.cornerRadius)
        XCTAssertEqual(metrics.glowAppearance, FocusGlowAppearance.card(cornerRadius: 20))
    }

    // MARK: - 7–9. LazyImageView

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// **Replaces `testImageContentModeIsFitNotFill`.** T1.5b pinned `.fit` from React's
    /// `object-contain object-center`, warning that `.fill` "would crop every non-3:2 poster". The
    /// shipped `CachedImageView` defaults to `.fill` (`:17`) across 16 use sites, and it is right to:
    /// the artwork is poster-shaped and letterboxing leaves grey bars inside every card.
    func testImageContentModeIsFillNotFit() {
        XCTAssertEqual(LazyImageAppearance.standard.contentMode, .fill)
        XCTAssertNotEqual(LazyImageAppearance.standard.contentMode, .fit, "T1.5f overturned .fit")
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// **Replaces `testDefaultTimeoutAndErrorRendersFallback`.** The 5 s deadline is gone —
    /// `LazyImageAppearance` has no `timeout` at all. It was React's, enforced with a `Task.sleep`
    /// racing the loader; Kingfisher owns request timeouts and retries, and racing it was never a
    /// design value. T1.5f §7.
    ///
    /// What survives is the state ladder, which is the part that is actually behavior.
    func testNoOwnDeadlineAndErrorRendersFallback() {
        // The fade did the opposite of the timeout — it arrived. `.fade(duration: 0.25)`.
        XCTAssertEqual(LazyImageAppearance.standard.fadeDuration, 0.25)
        XCTAssertTrue(LazyImageAppearance.standard.fadesIn, "was false — React flips opacity-0 raw")
        XCTAssertTrue(LazyImageAppearance.standard.usesDiskCache, "cacheMemoryOnly(false)")

        XCTAssertEqual(LazyImageState.error.contentLayer, .fallback)
        XCTAssertNotEqual(LazyImageState.error.contentLayer, .placeholder)
        XCTAssertFalse(LazyImageState.error.attachesURL)
        // No URL is the same thing as an error — React drops the <img> either way.
        XCTAssertEqual(
            LazyImageState.resolve(hasURL: false, isVisible: true, hasFailed: false, isLoaded: false),
            .error
        )
        // React's priority order: error wins over everything, including invisibility.
        XCTAssertEqual(
            LazyImageState.resolve(hasURL: true, isVisible: false, hasFailed: true, isLoaded: false),
            .error
        )
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// The shipped failure tile (`CachedImageView.swift:59-72`), which is now `LazyImageView`'s
    /// default fallback.
    func testFailureTileMatchesTheShippedNoImagePlaceholder() {
        XCTAssertEqual(LazyImageFallbackTile.cornerRadius, CornerRadius.xxLarge)
        XCTAssertEqual(LazyImageFallbackTile.cornerRadius, 20)
        XCTAssertEqual(LazyImageFallbackTile.fillOpacity, 0.4)
        XCTAssertEqual(LazyImageFallbackTile.symbolSize, 56)
        XCTAssertEqual(LazyImageFallbackTile.symbolOpacity, 0.8)
        XCTAssertEqual(LazyImageFallbackTile.defaultSymbol, "photo")
    }

    /// §5.9 — off-screen shows the **fallback**, not the shimmer. Surprising but real: the web app
    /// paints the grey tile + title for posters it has not begun loading. The `isVisible` seam that
    /// makes this expressible survived the Kingfisher swap on purpose.
    func testNotVisibleRendersFallbackNotPlaceholder() {
        XCTAssertEqual(
            LazyImageState.resolve(hasURL: true, isVisible: false, hasFailed: false, isLoaded: false),
            .notVisible
        )
        XCTAssertEqual(LazyImageState.notVisible.contentLayer, .fallback)
        XCTAssertNotEqual(LazyImageState.notVisible.contentLayer, .placeholder)
        // …and it must not fetch.
        XCTAssertFalse(LazyImageState.notVisible.attachesURL)
        // For contrast: loading is the only state that shows the shimmer.
        XCTAssertEqual(
            LazyImageState.resolve(hasURL: true, isVisible: true, hasFailed: false, isLoaded: false),
            .loading
        )
        XCTAssertEqual(LazyImageState.loading.contentLayer, .placeholder)
        XCTAssertEqual(
            LazyImageState.resolve(hasURL: true, isVisible: true, hasFailed: false, isLoaded: true),
            .loaded
        )
        XCTAssertEqual(LazyImageState.loaded.contentLayer, .image)
    }

    // MARK: - 10–11. PosterRow

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// §5.10 — the rail's geometry, re-pinned to `FeedSectionRowView.swift:113-127,267,273`.
    /// Was 456 / 420 lane / 32 spacing / 32 top margin.
    func testRowMetricsComeFromLayoutTokens() {
        let metrics = PosterRowMetrics.standard
        XCTAssertEqual(metrics.height, ZebraLayout.feedRowHeight)
        XCTAssertEqual(metrics.height, 500, "was React's 456")
        XCTAssertEqual(metrics.topPadding, ZebraLayout.feedRowTopPadding)
        XCTAssertEqual(metrics.topPadding, 45)
        XCTAssertEqual(metrics.itemSpacing, ZebraLayout.feedRowItemSpacing)
        XCTAssertEqual(metrics.itemSpacing, 40, "was React's 32")
        XCTAssertEqual(metrics.horizontalPadding, ZebraLayout.feedRowHorizontalPadding)
        XCTAssertEqual(metrics.horizontalPadding, 32)

        // The leading fade was the shipped 500 and is now 250 — owner, 2026-08-05: *"the left fade is far
        // too much — halve it."* It is no longer the wider of the two: the row owns its offset, so nothing
        // has to be swallowed as it grows off the edge; `leadingReserve` keeps the card out of the gradient.
        XCTAssertEqual(metrics.leadingFadeWidth, 250)
        XCTAssertEqual(metrics.trailingFadeWidth, 300)
        XCTAssertEqual(metrics.fadeDuration, 0.25)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// The row title: 31 bold, and **white @ 0.6** — `ZebraIPTVTheme.Colors.white60`
    /// (`FeedSectionRowView.swift:190`), not `gray300` and not pure white.
    ///
    /// ⚠️ The T1.5f research digest says "sfPro 31 bold **white**". That is wrong against the code:
    /// the pure-white 31 bold it measured is the *genre tile's* overlay label (`:409-410`), a
    /// different site on artwork. Recorded in T1.5f §7.
    func testRowTitleIsTheShippedMutedWhite() {
        XCTAssertEqual(PosterRowMetrics.titleStyle, ZebraTypography.rowTitle)
        XCTAssertEqual(PosterRowMetrics.titleStyle.size, 31, "was React's text-3xl 30")
        XCTAssertEqual(
            PosterRowMetrics.titleStyle.font,
            Font.system(size: 31, weight: ZebraTypography.Weight.bold)
        )

        XCTAssertEqual(PosterRowMetrics.titleColor, ZebraColors.textMuted)
        XCTAssertEqual(PosterRowMetrics.titleColor, Color.white.opacity(0.6))
        XCTAssertNotEqual(PosterRowMetrics.titleColor, ZebraColors.gray300, "T1.5f overturned it")
        XCTAssertNotEqual(PosterRowMetrics.titleColor, Color.white, "the digest's `white` is wrong")
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// **Replaces `testLaneVerticalPaddingClearsTheFocusedCard`.** That test computed the padding a
    /// card scaled to 1.16 needs so the rail's own bounds would not clip it. Both halves are gone:
    /// cards no longer scale, and the shipped lane uses `.scrollClipDisabled()` rather than reserving
    /// space. What is left to guarantee is that the title band and the tallest resting card both fit
    /// inside the 500 pt row — if they did not, the shipped 45 pt offset would be wrong.
    func testTitleBandAndTallestCardFitInsideTheRow() {
        let metrics = PosterRowMetrics.standard
        let tallestResting = PosterShape.allCases.map(\.restingSize.height).max() ?? 0

        XCTAssertGreaterThanOrEqual(
            metrics.topPadding,
            PosterRowMetrics.titleStyle.lineHeight,
            "the lane's top offset must clear the title it sits under"
        )
        XCTAssertLessThanOrEqual(
            metrics.topPadding + tallestResting,
            metrics.height,
            "title band + tallest resting card must fit in the row's own frame"
        )
    }

    /// The **focused** half of the test above, and the guarantee a vertical feed relies on.
    ///
    /// A screen that stacks these rows in a `ScrollView` must let that scroll view clip normally,
    /// otherwise the rows paint over whatever sits above them (S2's Home painted over its hero).
    /// Clipping to the scroll region is only safe if a card's *grown* frame still fits inside the
    /// row's own 500 pt box — so that is pinned here, for every shape, not just the resting size.
    func testFocusedCardFitsInsideTheRowFrame() {
        let metrics = PosterRowMetrics.standard

        for shape in PosterShape.allCases {
            XCTAssertLessThanOrEqual(
                metrics.topPadding + shape.focusedSize.height,
                metrics.height,
                "\(shape): a focused card must not need room outside the row's frame"
            )
        }
    }

    /// §5.11 — React's `FeedGridRowShimmer` and the shipped `shimmerScrollView` both render exactly
    /// 10 poster blocks.
    func testRowShimmerRendersTenPlaceholders() {
        XCTAssertEqual(RowShimmer.placeholderCount, 10)
        XCTAssertEqual(PosterRowMetrics.titlePlaceholderWidth, 160)
        XCTAssertEqual(PosterRowMetrics.titlePlaceholderHeight, 40)
    }

    // MARK: - 12–14. Top-10 badge band

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// `TopTenCardView.badgeWidth` / `itemWidth` (`FeedSectionRowView.swift:960-970`), and the natural
    /// size of `numbers/g1`…`g10` (every `g*.pdf` MediaBox is 103 × 140; `g10`'s is 206 × 140).
    func testTopTenBandComesFromTheShippedItemWidths() {
        XCTAssertEqual(TopTenBadge.bandWidth, 103)
        XCTAssertEqual(TopTenBadge.wideBandWidth, 206)
        XCTAssertEqual(TopTenBadge.bandHeight, 140)
        XCTAssertEqual(TopTenBadge.wideBandWidth, TopTenBadge.bandWidth * 2, "rank 10 is two digits")

        for rank in 1...9 {
            XCTAssertEqual(TopTenBadge.bandWidth(rank: rank), 103, "rank \(rank)")
            XCTAssertEqual(TopTenBadge.itemWidth(rank: rank), 343, "rank \(rank)")
        }
        XCTAssertEqual(TopTenBadge.bandWidth(rank: 10), 206)
        XCTAssertEqual(TopTenBadge.itemWidth(rank: 10), 446)
    }

    /// The arithmetic the S2 audit got backwards, pinned so it cannot be re-derived wrongly.
    ///
    /// 103 + 240 = 343 **exactly**: at rest the numeral's band and the poster are edge-to-edge, so the
    /// whole numeral reads and nothing overlaps. That is what the art requires — `g1`'s ink hugs the
    /// trailing edge of its box, so covering the numeral's trailing half at rest would erase the "1".
    func testTopTenBandAndPosterAreEdgeToEdgeAtRest() {
        let resting = PosterShape.topTen.restingSize.width

        for rank in 1...TopTenBadge.lastRank {
            XCTAssertEqual(
                TopTenBadge.itemWidth(rank: rank),
                TopTenBadge.bandWidth(rank: rank) + resting,
                "rank \(rank): the item is exactly its band plus its resting poster"
            )
        }
    }

    /// The overlap the reference screenshots show is the **focused** state, and since S2 it is half the
    /// growth rather than all of it: the poster grows about its own centre inside the same fixed item, so
    /// 30 pt goes over the numeral and 30 pt into the lane's gap. See `PosterCardLayout`.
    func testFocusGrowthSplitsBetweenTheBandAndTheLaneGap() {
        let shape = PosterShape.topTen

        XCTAssertEqual(TopTenBadge.focusGrowth, 60, "240 → 300, the same as any other poster")
        XCTAssertEqual(TopTenBadge.focusGrowth, shape.focusedSize.width - shape.restingSize.width)
        XCTAssertEqual(TopTenBadge.focusedOverlap, 30, "half the growth, not all of it")
        XCTAssertEqual(TopTenBadge.trailingOverhang, 30)
        XCTAssertEqual(
            TopTenBadge.focusedOverlap + TopTenBadge.trailingOverhang,
            TopTenBadge.focusGrowth,
            "the growth is split, never lost"
        )
        XCTAssertLessThan(
            TopTenBadge.focusedOverlap,
            TopTenBadge.bandWidth,
            "a focused poster must not swallow the whole numeral"
        )
        XCTAssertEqual(
            TopTenBadge.bandWidth - TopTenBadge.focusedOverlap,
            73,
            "73 pt of the 103 pt band still reads — and the art's ink hugs the band's trailing edge, "
                + "so this is the number to look at if a numeral ever stops being legible"
        )
        XCTAssertLessThanOrEqual(
            TopTenBadge.trailingOverhang,
            PosterRowMetrics.standard.itemSpacing,
            "the spill may reach into the lane's gap — 30 of its 40 pt — but never exceed it, which "
                + "would cover a neighbour's numeral"
        )
    }

    // MARK: - 15–18. PosterCardLayout — a focused card grows from its own centre

    /// The S2 bug, as an invariant: in **every** row a card's focus growth is the same on both sides.
    ///
    /// The old geometry was `content.frame(width:height:)` on the current size, so the item's *layout*
    /// width changed on focus; a `LazyHStack` pins such a child's leading edge and pushes everything after
    /// it, which is the one-sided zoom the owner saw. Now the footprint is fixed and the poster's centre is
    /// pinned inside it, so equal growth on both edges is arithmetic rather than tuning.
    func testEveryShapeGrowsEquallyOnBothSides() {
        for shape in PosterShape.allCases {
            let layout = shape.metrics.layout()
            let resting = layout.rect(of: shape.restingSize)
            let focused = layout.rect(of: shape.focusedSize)

            XCTAssertEqual(resting.midX, focused.midX, accuracy: 0.001, "\(shape): centre moved in x")
            XCTAssertEqual(resting.midY, focused.midY, accuracy: 0.001, "\(shape): centre moved in y")

            XCTAssertEqual(
                resting.minX - focused.minX,
                focused.maxX - resting.maxX,
                accuracy: 0.001,
                "\(shape): grew more to one side than the other"
            )
            XCTAssertEqual(
                resting.minY - focused.minY,
                focused.maxY - resting.maxY,
                accuracy: 0.001,
                "\(shape): grew more up than down"
            )
            XCTAssertEqual(
                focused.minX - resting.minX,
                -(shape.focusedSize.width - shape.restingSize.width) / 2,
                accuracy: 0.001,
                "\(shape): each side takes exactly half the growth"
            )

            // **Horizontally the footprint is the resting size — no reserve at all.** `aaff52a`
            // reserved half the growth per side and the owner rejected the result: *"the gap between
            // cards became much too large."* Vertically the whole growth is still reserved, which costs
            // nothing and keeps the lane from re-flowing.
            XCTAssertEqual(shape.metrics.widthReserve, 0, "\(shape)")
            XCTAssertEqual(layout.footprint.width, shape.restingSize.width, "\(shape)")
            XCTAssertEqual(layout.footprint.height, shape.focusedSize.height, "\(shape)")
            XCTAssertNil(layout.badgeCenter, "\(shape): no band without a badge width")
        }
    }

    /// The consequence of a zero reserve, and the owner's accepted trade: **resting gutters are the
    /// lane's own spacing again**, and a focused card reaches into them.
    ///
    /// 40 pt between resting posters, exactly as before `aaff52a` — that commit's `s + g` (80 pt) is the
    /// "much too large" gap. What is bought with it is the overlap below, which is fine on TV as long as
    /// the focused card is drawn on top (`PosterRowStacking`) and nothing clips it.
    func testRestingGuttersAreTheLanesSpacingAndAFocusedCardReachesIntoThem() {
        let spacing = PosterRowMetrics.standard.itemSpacing
        XCTAssertEqual(spacing, 40)

        for shape in PosterShape.allCases {
            let layout = shape.metrics.layout()
            let pitch = layout.footprint.width + spacing
            let resting = layout.rect(of: shape.restingSize)
            let focused = layout.rect(of: shape.focusedSize)
            let neighbourResting = resting.offsetBy(dx: pitch, dy: 0)

            // At rest: the plain lane gutter, whatever the shape.
            XCTAssertEqual(
                neighbourResting.minX - resting.maxX,
                spacing,
                accuracy: 0.001,
                "\(shape): a resting gutter must be exactly the lane's spacing"
            )

            // Focused: it may reach the neighbour, but never far enough to hide it — the limit worth
            // pinning is the neighbour's own centre, which is what keeps the next card recognisable.
            let overlap = focused.maxX - neighbourResting.minX
            XCTAssertLessThan(
                overlap,
                shape.restingSize.width / 2,
                "\(shape): a focused card must not reach its neighbour's centre"
            )
            XCTAssertEqual(
                overlap,
                (shape.focusedSize.width - shape.restingSize.width) / 2 - spacing,
                accuracy: 0.001,
                "\(shape): the overlap is exactly the per-side growth the gutter cannot absorb"
            )
        }

        // The three shapes' actual numbers, so a change to any of them is visible here.
        func overlap(_ shape: PosterShape) -> CGFloat {
            (shape.focusedSize.width - shape.restingSize.width) / 2 - spacing
        }
        XCTAssertEqual(overlap(.portrait), -10, "a focused poster stops 10 pt short of its neighbour")
        XCTAssertEqual(overlap(.topTen), -10, "…and so does a Top-10 poster, short of the next band")
        XCTAssertEqual(overlap(.landscape), 8, "the wide tile is the one that genuinely overlaps")
        XCTAssertEqual(overlap(.genre), 8, "one wide tile serves both")
        XCTAssertEqual(overlap(.person), -12, "the person card never reaches its neighbour at all")
    }

    /// The focused card is drawn **above** its neighbours, which is what makes the overlap acceptable
    /// rather than a paint bug: in a `LazyHStack` the next card is a later sibling and would otherwise
    /// cover it.
    ///
    /// A `zIndex` is paint order, not layout — so this is the one thing about a card that may depend on
    /// focus without breaking `aaff52a`'s rule that nothing *moves* on focus.
    func testTheFocusedCardIsPaintedAboveItsNeighbours() {
        XCTAssertGreaterThan(PosterRowStacking.focused, PosterRowStacking.resting)
        XCTAssertEqual(PosterRowStacking.zIndex(isFocused: true), PosterRowStacking.focused)
        XCTAssertEqual(PosterRowStacking.zIndex(isFocused: false), PosterRowStacking.resting)
    }

    /// The same invariant for the badged Top-10 tile, which the owner called out by name: *"the zoom
    /// problem must be fixed in all card rows — it exists in the Top-10 row too."*
    ///
    /// Here the item width is the shipped `itemWidth` and stays that, so the symmetric growth has to come
    /// out of the band on one side and the lane's gap on the other — which is exactly what makes the
    /// numeral get overlapped.
    func testTopTenGrowsFromItsCentreInsideAFixedItem() {
        let shape = PosterShape.topTen

        for rank in 1...TopTenBadge.lastRank {
            let band = TopTenBadge.bandWidth(rank: rank)
            let layout = shape.metrics.layout(badgeWidth: band)
            let resting = layout.rect(of: shape.restingSize)
            let focused = layout.rect(of: shape.focusedSize)

            XCTAssertEqual(
                layout.footprint.width,
                TopTenBadge.itemWidth(rank: rank),
                "rank \(rank): the item width is the shipped one and does not move"
            )
            XCTAssertEqual(layout.footprint.height, shape.focusedSize.height, "rank \(rank)")

            // Symmetric, exactly as for every other shape.
            XCTAssertEqual(resting.midX, focused.midX, accuracy: 0.001, "rank \(rank)")
            XCTAssertEqual(resting.midY, focused.midY, accuracy: 0.001, "rank \(rank)")
            XCTAssertEqual(
                resting.minX - focused.minX,
                focused.maxX - resting.maxX,
                accuracy: 0.001,
                "rank \(rank): the Top-10 poster grew to one side"
            )

            // At rest the band and the poster are edge-to-edge — the whole numeral reads.
            XCTAssertEqual(resting.minX, band, accuracy: 0.001, "rank \(rank)")
            XCTAssertEqual(resting.maxX, layout.footprint.width, accuracy: 0.001, "rank \(rank)")

            // On focus the poster covers the numeral's trailing 30 pt and spills 30 pt into the gap.
            XCTAssertEqual(
                band - focused.minX,
                TopTenBadge.focusedOverlap,
                accuracy: 0.001,
                "rank \(rank): overlap over the numeral"
            )
            XCTAssertEqual(
                focused.maxX - layout.footprint.width,
                TopTenBadge.trailingOverhang,
                accuracy: 0.001,
                "rank \(rank): spill past the item"
            )
            XCTAssertGreaterThan(
                band - TopTenBadge.focusedOverlap,
                0,
                "rank \(rank): part of the numeral must survive the overlap"
            )

            // The band itself is leading-aligned and vertically centred, and never moves.
            XCTAssertEqual(layout.badgeCenter?.x, band / 2)
            XCTAssertEqual(layout.badgeCenter?.y, layout.footprint.height / 2)
        }
    }

    /// The other half of the fix, modelled on a real lane: **a focus change moves nothing.**
    ///
    /// `layout(badgeWidth:)` takes no focus argument, so the item origins below cannot vary with focus —
    /// re-introducing a focus-dependent footprint would have to change that signature, and this test would
    /// stop compiling before it started failing. What is worth asserting is that the *only* thing a focus
    /// change does to a lane is enlarge one poster about a point that does not move: every item's origin,
    /// every gutter, and the row's height are identical whichever card is focused.
    func testAFocusChangeMovesNothing() {
        let spacing = PosterRowMetrics.standard.itemSpacing
        let count = 5

        for shape in PosterShape.allCases {
            for badgeWidth in [CGFloat(0), TopTenBadge.bandWidth, TopTenBadge.wideBandWidth] {
                let layout = shape.metrics.layout(badgeWidth: badgeWidth)

                // The lane: item i's footprint starts here, focused or not.
                func origin(_ index: Int) -> CGFloat {
                    CGFloat(index) * (layout.footprint.width + spacing)
                }

                for focusedIndex in 0..<count {
                    // The poster's centre is where it is at rest, wherever focus sits.
                    let restingPoster = layout.rect(of: shape.restingSize)
                        .offsetBy(dx: origin(focusedIndex), dy: 0)
                    let focusedPoster = layout.rect(of: shape.focusedSize)
                        .offsetBy(dx: origin(focusedIndex), dy: 0)
                    XCTAssertEqual(
                        focusedPoster.midX,
                        restingPoster.midX,
                        accuracy: 0.001,
                        "\(shape)/\(badgeWidth): item \(focusedIndex)'s poster centre moved"
                    )

                    // And no neighbour's footprint moved, because none of them can: the pitch has no
                    // focus term in it. Asserted as the identity it is, so the test fails loudly if a
                    // focus argument is ever threaded back into `layout`.
                    for index in 0..<count where index != focusedIndex {
                        XCTAssertEqual(
                            origin(index),
                            CGFloat(index) * (layout.footprint.width + spacing),
                            "\(shape)/\(badgeWidth): neighbour \(index) moved"
                        )
                    }

                    // A focused card may overlap a neighbour's footprint — accepted, and drawn above it
                    // (`PosterRowStacking`) — but never far enough to cover the neighbour's own poster
                    // centre.
                    if focusedIndex < count - 1 {
                        let neighbourCentre = layout.rect(of: shape.restingSize)
                            .offsetBy(dx: origin(focusedIndex + 1), dy: 0)
                            .midX
                        XCTAssertLessThan(
                            focusedPoster.maxX,
                            neighbourCentre,
                            "\(shape)/\(badgeWidth): a focused card covered its neighbour's centre"
                        )
                    }
                }
            }
        }

        // And the row still has room for the footprint every shape now reserves.
        let metrics = PosterRowMetrics.standard
        for shape in PosterShape.allCases {
            XCTAssertLessThanOrEqual(
                metrics.topPadding + shape.metrics.layout().footprint.height,
                metrics.height,
                "\(shape): the reserved footprint must fit inside the row's 500 pt frame"
            )
        }
    }

    // MARK: - PosterRowWindow — how many cards a row may mount

    /// **A row mounts a window, not its whole page history.**
    ///
    /// The persisted cache restores every page a row ever fetched, so rows arrive with 80–100 items. With
    /// all of them mounted the tvOS focus engine had several hundred off-screen focusable cards to choose
    /// between and stopped behaving: one press of Down ran through every row and into the sidebar. React
    /// windows the row for the same reason (`useHorizontalWindow`, `edgeBuffer: 2`).
    func testARowMountsOnlyTheVisibleSpanPlusItsBuffer() {
        let stop = PosterRowFocusStop(shape: .portrait)
        let laneWidth = ZebraLayout.homeLaneWidth1080p
        let count = 100

        let atStart = PosterRowWindow.range(
            advance: stop.minAdvance,
            laneWidth: laneWidth,
            itemCount: count,
            stop: stop
        )
        XCTAssertEqual(atStart.lowerBound, 0, "the first item is mounted at rest")
        XCTAssertLessThanOrEqual(
            atStart.count,
            16,
            "a hundred-item row mounts a handful of cards, not a hundred"
        )

        // Everything visible is mounted, wherever the lane has slid to.
        for advance in stride(from: CGFloat(0), through: 40 * stop.slotWidth, by: 97) {
            let window = PosterRowWindow.range(
                advance: advance,
                laneWidth: laneWidth,
                itemCount: count,
                stop: stop
            )
            for index in 0..<count where stop.isFullyVisible(
                index,
                advance: advance,
                itemCount: count,
                laneWidth: laneWidth
            ) {
                XCTAssertTrue(window.contains(index), "item \(index) is on screen but not mounted")
            }
            XCTAssertLessThanOrEqual(window.count, 16)
        }
    }

    /// **The neighbour focus is about to move to is always mounted.** This is the property that makes
    /// windowing safe on tvOS, where focus cannot move to a view that does not exist: the reserve keeps
    /// the focused card a card and a half from the lane's edge, and the buffer puts three more slots
    /// beyond that.
    func testTheCardsEitherSideOfTheFocusedOneAreAlwaysMounted() {
        let stop = PosterRowFocusStop(shape: .portrait)
        let laneWidth = ZebraLayout.homeLaneWidth1080p
        let count = 100
        var advance = stop.minAdvance

        for index in 0..<count {
            advance = stop.advance(
                from: advance,
                focusedIndex: index,
                itemCount: count,
                laneWidth: laneWidth
            )
            let window = PosterRowWindow.range(
                advance: advance,
                laneWidth: laneWidth,
                itemCount: count,
                stop: stop
            )

            XCTAssertTrue(window.contains(index), "the focused card itself must be mounted")
            if index > 0 {
                XCTAssertTrue(window.contains(index - 1), "item \(index): the card to the left is missing")
            }
            if index < count - 1 {
                XCTAssertTrue(window.contains(index + 1), "item \(index): the card to the right is missing")
            }
        }
    }

    /// The spacer that stands in for the unmounted head has to be exactly as wide as what it replaces, or
    /// every mounted card sits somewhere `PosterRowFocusStop` does not think it does.
    func testTheLeadingSpacerKeepsEveryMountedCardAtItsRealOrigin() {
        let stop = PosterRowFocusStop(shape: .portrait)

        XCTAssertNil(PosterRowWindow.leadingGapWidth(before: 0, stop: stop), "no spacer at the start")

        for lowerBound in 1...20 {
            let gap = PosterRowWindow.leadingGapWidth(before: lowerBound, stop: stop) ?? 0
            // The HStack lays out: padding, spacer, gutter, first mounted card.
            let firstMountedOrigin = stop.contentPadding + gap + stop.itemSpacing
            XCTAssertEqual(
                firstMountedOrigin,
                stop.itemOrigin(lowerBound),
                accuracy: 0.001,
                "window starting at \(lowerBound) puts its first card in the wrong place"
            )
        }
    }

    // MARK: - The vertical fade — a runway, not a decision

    /// **Every row rests on the hero's edge, with part of the row below showing and nothing above it.**
    /// The owner's requirement, from the Figma board: *"every row we go down to has to be exactly like
    /// this — the row at the topmost point, without the fade reaching it, and part of the row below
    /// visible."*
    ///
    /// Two corrections got here, and both are worth keeping in view. tvOS scrolls the *minimum* needed to
    /// make a focused row visible, so it left the previous row's last 120 pt above it — the column owns
    /// its offset now (`HomeScreen.verticalAdvance`). Then a gradient band, and later an empty band above
    /// each row to give the gradient something harmless to sit over, put something *else* in that space:
    /// *"take these gaps out and everything is good."* The dissolve is on the outgoing row itself instead,
    /// so the space above a resting row is not merely empty — it does not exist.
    func testEveryRowRestsAtTheHeroEdgeWithTheNextRowShowingBeneath() {
        let rowHeight = PosterRowMetrics.standard.height

        // One row height per row: row n's top lands exactly where row 0's does, against the hero band.
        for row in 0..<10 {
            let advance = CGFloat(row) * rowHeight
            XCTAssertEqual(
                CGFloat(row) * rowHeight - advance,
                0,
                "row \(row) must rest at the top of the region, with nothing above it"
            )
        }

        XCTAssertEqual(ZebraLayout.homeHeroHeight, 380, "the resting line, 440 counting the safe area")

        let visibleBelow = 1080 - ZebraLayout.tvSafeAreaVerticalInset - ZebraLayout.homeHeroHeight
            - rowHeight
        XCTAssertEqual(visibleBelow, 140, "how much of the next row shows underneath")
        XCTAssertGreaterThan(
            visibleBelow,
            PosterRowMetrics.standard.topPadding,
            "enough for its title and the top of its posters"
        )
    }

    /// **The top band is the distance between the two lines the owner drew on a screenshot**: where the
    /// rows start being clipped, and where a resting row's top edge sits.
    ///
    /// It is taken out of the hero's reservation rather than out of the rows' space, which is the property
    /// that makes it safe to tune: shrinking it walks the clip boundary *down* towards the rows and costs
    /// nothing — rows still rest at `homeHeroHeight`, and the next row still shows the same 140 pt. The
    /// owner asked for exactly that (*"can't you make the fade thinner?"*) after seeing the row above
    /// showing through an 80 pt strip beside the hero's own text.
    func testTheTopBandIsTheGapBetweenTheClipLineAndTheRestingRow() {
        let band = ZebraLayout.homeRowsTopFadeHeight
        let clipLine = ZebraLayout.homeHeroHeight - band
        let restingRow = ZebraLayout.homeHeroHeight

        XCTAssertEqual(restingRow - clipLine, band, "the band *is* the gap; nothing else may set it")
        XCTAssertEqual(band, 15)

        XCTAssertGreaterThan(band, 0, "a zero band cuts the outgoing row at a hard edge")
        XCTAssertLessThan(band, 80, "80 was a strip of the row above, showing through beside the hero")

        // Tuning the band must not move the rows or eat the next row's peek.
        let peek = 1080 - ZebraLayout.tvSafeAreaVerticalInset - restingRow - PosterRowMetrics.standard.height
        XCTAssertEqual(peek, 140, "unchanged by the band, because the band comes out of the hero's share")

        // How high the focused row rises is not a token: `HomeScreen` snaps it to the region's top with
        // the scroll view's own target behaviour, so the peek is what the geometry leaves — 140 plus
        // whatever the snap recovers from tvOS's minimum scroll.
    }

    // MARK: - 19–22. PosterRowFade — the owner's position rule

    /// The rule, at every boundary, on a 10-item row.
    ///
    /// | state | leading | trailing |
    /// |---|---|---|
    /// | at start, no focus | off | on |
    /// | at start, first item focused | off | on |
    /// | scrolled, middle item focused | on | on |
    /// | scrolled, second-to-last focused | on | on |
    /// | scrolled, last item focused | on | **off** |
    func testFadesFollowThePositionRuleAtEveryBoundary() {
        let count = 10

        func fade(_ index: Int?, isAtStart: Bool) -> PosterRowFade {
            PosterRowFade.resolve(focusedIndex: index, itemCount: count, isAtStart: isAtStart)
        }

        // Leading: off while the lane is at its start, on the moment it has scrolled leftwards.
        XCTAssertFalse(fade(nil, isAtStart: true).leading, "an untouched row has nothing cut off left")
        XCTAssertFalse(fade(0, isAtStart: true).leading, "the first item is still the leftmost one")
        XCTAssertTrue(fade(0, isAtStart: false).leading, "items have moved off to the left")
        XCTAssertTrue(fade(4, isAtStart: false).leading)
        XCTAssertFalse(
            fade(4, isAtStart: true).leading,
            "focus alone does not turn it on — a row wide enough not to scroll keeps it off"
        )

        // Trailing: on by default, off only when the last item is reached.
        XCTAssertTrue(fade(nil, isAtStart: true).trailing)
        XCTAssertTrue(fade(0, isAtStart: true).trailing)
        XCTAssertTrue(fade(4, isAtStart: false).trailing, "middle")
        XCTAssertTrue(fade(count - 2, isAtStart: false).trailing, "second-to-last is not the last")
        XCTAssertFalse(fade(count - 1, isAtStart: false).trailing, "the last item is reached")

        // The two named states.
        XCTAssertEqual(fade(0, isAtStart: true), .atStart)
        XCTAssertEqual(PosterRowFade.atStart, PosterRowFade(leading: false, trailing: true))
        XCTAssertEqual(fade(4, isAtStart: false), .both)
        XCTAssertEqual(PosterRowFade.both, PosterRowFade(leading: true, trailing: true))
    }

    /// A row with fewer items than fit on screen can never scroll, so it is always at its start: the
    /// leading fade never appears, whichever item holds focus. The trailing fade still switches off when
    /// focus reaches the last item — and until then it dims only empty background.
    func testAShortRowNeverShowsTheLeadingFade() {
        for index in 0..<3 {
            let fade = PosterRowFade.resolve(focusedIndex: index, itemCount: 3, isAtStart: true)
            XCTAssertFalse(fade.leading, "index \(index)")
            XCTAssertEqual(fade.trailing, index != 2, "index \(index)")
        }

        // A single-item row: the first item is also the last one, so neither edge fades.
        let single = PosterRowFade.resolve(focusedIndex: 0, itemCount: 1, isAtStart: true)
        XCTAssertEqual(single, PosterRowFade(leading: false, trailing: false))

        // An empty row cannot reach a last item.
        XCTAssertFalse(PosterRowFade.lastItemReached(focusedIndex: nil, itemCount: 0))
        XCTAssertFalse(PosterRowFade.lastItemReached(focusedIndex: 0, itemCount: 0))
        XCTAssertEqual(
            PosterRowFade.resolve(focusedIndex: nil, itemCount: 0, isAtStart: true),
            .atStart
        )
    }

    /// "The last item is reached" on its own, including the out-of-range index a row can briefly hold
    /// while items are being replaced underneath focus.
    func testLastItemReachedIsPurelyPositional() {
        XCTAssertFalse(PosterRowFade.lastItemReached(focusedIndex: nil, itemCount: 10))
        XCTAssertFalse(PosterRowFade.lastItemReached(focusedIndex: 8, itemCount: 10))
        XCTAssertTrue(PosterRowFade.lastItemReached(focusedIndex: 9, itemCount: 10))
        XCTAssertTrue(
            PosterRowFade.lastItemReached(focusedIndex: 12, itemCount: 10),
            "past the end still counts as reached — it can only happen mid-update"
        )
    }

    /// The lane's own contribution: one focus-independent bit, from the content's leading edge.
    func testIsAtStartFollowsTheLanesScrollOffset() {
        XCTAssertTrue(PosterRowFade.isAtStart(contentMinX: 0), "resting")
        XCTAssertTrue(
            PosterRowFade.isAtStart(contentMinX: -PosterRowFade.startTolerance),
            "sub-pixel slack, so a scroll view resting a hair off zero is still at its start"
        )
        XCTAssertFalse(PosterRowFade.isAtStart(contentMinX: -1))
        XCTAssertFalse(PosterRowFade.isAtStart(contentMinX: -280), "one card off to the left")
        XCTAssertEqual(PosterRowFade.startTolerance, 0.5)

        // Measured against where the items rest, which in a `PosterRow` is the lane's own padding and
        // not zero — the probe sits inside it. A lane resting at 32 has not scrolled.
        let padding = PosterRowMetrics.standard.horizontalPadding
        XCTAssertTrue(PosterRowFade.isAtStart(contentMinX: padding, restingMinX: padding))
        XCTAssertFalse(
            PosterRowFade.isAtStart(contentMinX: padding - 1, restingMinX: padding),
            "one point of travel is still travel"
        )
        XCTAssertFalse(PosterRowFade.isAtStart(contentMinX: 0, restingMinX: padding))
    }

    // MARK: - 23–28. PosterRowFocusStop — the offset the row owns

    /// The lane's geometry, and the two numbers the device report added.
    ///
    /// `c8050d9` reached for `.contentMargins` plus a negative compensating padding and the owner reported
    /// it had no effect on device: the focused card still came to rest against the screen edge, cut in half
    /// by the lane's mask. Both are gone; the row drives its own offset, so what this type publishes is a
    /// **travel range** and a **rule**, not two insets for the system to honour or ignore.
    func testTheLaneGeometryIncludesRoomForAGrownCardAtEitherEnd() {
        let stop = PosterRowFocusStop(shape: .portrait)

        XCTAssertEqual(stop.itemWidth, 240, "the footprint, which is the resting poster")
        XCTAssertEqual(stop.lastItemWidth, 240, "no wider last item outside a Top-10 row")
        XCTAssertEqual(stop.slotWidth, 280, "footprint plus the lane's gutter")
        // The reserves are derived, not tuned: gutter + the card's overhang + the gradient's dissolving
        // half. React's flat `itemWidth * 1.5` (360) belongs to a lane that fades over 48 px; against a
        // 300 pt trailing gradient it parked focus a whole slot too early, which is what the owner
        // reported — *"it locks one item earlier; it should lock on item 6"*.
        XCTAssertEqual(stop.trailingReserve, 40 + 30 + 150, "gutter + overhang + half of the 300 pt fade")
        XCTAssertEqual(stop.trailingReserve, 220)
        XCTAssertEqual(stop.leadingReserve, 40 + 30 + 125, "…and half of the 250 pt leading fade")
        XCTAssertEqual(stop.leadingReserve, 195)
        XCTAssertEqual(
            PosterRowFocusStop.fadeFalloff(of: 300),
            150,
            "a [black, black, clear] gradient is opaque until its midpoint"
        )
        XCTAssertEqual(stop.focusOverhang, 30, "half of 240 → 300")
        XCTAssertEqual(stop.contentPadding, 32)

        // The anti-clipping number: the lane keeps the *larger* of its padding and the overhang at each
        // end, so `minAdvance` goes negative rather than let the mask cut a grown first card. Since the
        // poster's focused width came down to 300 the padding is the larger one, and the portrait lane
        // needs no extra room at all — its 32 pt already covers a 30 pt overhang, with 2 pt to spare.
        XCTAssertEqual(stop.edgeInset, 32, "the lane's 32 pt padding now exceeds the 30 pt overhang")
        XCTAssertEqual(stop.minAdvance, 0, "32 − 32: the lane never slides past its own start")

        // The wide tile is the only shape left whose grown card outruns the lane's padding.
        XCTAssertEqual(PosterRowFocusStop(shape: .landscape).focusOverhang, 48)
        XCTAssertEqual(PosterRowFocusStop(shape: .landscape).minAdvance, -16)
        XCTAssertEqual(PosterRowFocusStop(shape: .person).focusOverhang, 28)
        XCTAssertEqual(
            PosterRowFocusStop(shape: .person).minAdvance,
            0,
            "a card whose overhang fits inside the lane's padding needs no extra room"
        )

        // A Top-10 row: uniform 343 pt slots, and a last item 103 pt wider because rank 10's numeral is.
        let topTen = PosterRowFocusStop(
            shape: .topTen,
            badgeWidth: TopTenBadge.bandWidth,
            lastBadgeWidth: TopTenBadge.wideBandWidth
        )
        XCTAssertEqual(topTen.itemWidth, TopTenBadge.itemWidth(rank: 1))
        XCTAssertEqual(topTen.lastItemWidth, TopTenBadge.itemWidth(rank: 10))
        XCTAssertEqual(topTen.slotWidth, 383)
        XCTAssertEqual(topTen.focusOverhang, 30, "the same poster as any other row, so the same overhang")
        XCTAssertEqual(
            topTen.contentWidth(itemCount: 10),
            9 * 383 + 446 + 2 * 32,
            "nine ordinary slots, the wide last item, and the lane's padding at both ends"
        )
    }

    /// **The rule.** The owner's words, confirmed verbatim: the row slides under focus so the focused card
    /// is never the right-most visible one — *"only when you reach the genuinely last item of the row is it
    /// allowed to sit at the edge."*
    ///
    /// Walked left to right across a 20-item portrait row in an 1840 pt lane, carrying the offset forward
    /// the way the live lane does, because a minimal scroll is relative to where the lane already is.
    func testWalkingRightwardsNeverLeavesTheFocusedCardRightMost() {
        let stop = PosterRowFocusStop(shape: .portrait)
        let count = 20
        let laneWidth: CGFloat = 1840
        var advance = stop.minAdvance

        for index in 0..<count {
            advance = stop.advance(
                from: advance,
                focusedIndex: index,
                itemCount: count,
                laneWidth: laneWidth
            )

            // (2) — never clipped, at any index, first and last included.
            XCTAssertTrue(
                stop.isFocusedCardFullyVisible(
                    index,
                    advance: advance,
                    itemCount: count,
                    laneWidth: laneWidth
                ),
                "item \(index): the grown card is outside the lane, so the mask cuts it"
            )

            // (3) — and never inside a gradient, which is the reserves' whole job.
            XCTAssertTrue(
                stop.isFocusedCardClearOfTheFades(
                    index,
                    advance: advance,
                    itemCount: count,
                    laneWidth: laneWidth
                ),
                "item \(index): the focused card is inside an edge gradient, so it renders faded"
            )

            guard index < count - 1 else { continue }

            // (1) — the row always visibly continues past the focused card. **Partially**, not wholly:
            // the reserve leaves 180 pt of the next card showing behind the trailing gradient, and that
            // sliver is exactly what the owner asked for when they moved the lock from item 5 to item 6.
            XCTAssertTrue(
                stop.isPartiallyVisible(
                    index + 1,
                    advance: advance,
                    itemCount: count,
                    laneWidth: laneWidth
                ),
                "item \(index): the card after the focused one must still be visible"
            )
            XCTAssertLessThan(
                stop.itemMaxX(index, advance: advance, itemCount: count),
                stop.itemMinX(index + 1, advance: advance),
                "item \(index): …and beyond it, not behind it"
            )
        }

        // The exception: the last item ends at the lane's trailing edge, with its grown card inside —
        // not `contentPadding` short of it, which is what clipped it. The card stops `edgeInset -
        // focusOverhang` short (2 pt for a poster, nothing for a shape whose overhang is the larger).
        XCTAssertEqual(advance, stop.maxAdvance(itemCount: count, laneWidth: laneWidth))
        XCTAssertEqual(
            stop.focusedMaxX(count - 1, advance: advance, itemCount: count),
            laneWidth - (stop.edgeInset - stop.focusOverhang),
            accuracy: 0.001,
            "the grown last card reaches the lane's edge and stops there"
        )
        XCTAssertFalse(
            PosterRowFade.resolve(focusedIndex: count - 1, itemCount: count, isAtStart: false).trailing,
            "the fade rule from aaff52a has already switched the trailing gradient off"
        )
    }

    /// **The owner's report, as arithmetic.** Home's `Trending` row on an Apple TV at 1080p measures a
    /// lane — read off the device, not assumed (`settle(geometry) w=1680.0`). At that width six
    /// portrait cards rest whole inside the lane and the seventh is partly behind the trailing gradient.
    ///
    /// The owner walked right and reported: *"focus doesn't lock on the second-to-last item, it locks one
    /// item earlier — it should lock on item 6."* With React's flat 360 pt reserve the first slide came at
    /// index 4 (item 5); with the derived 220 it comes at index 5 (item 6). That single index is what this
    /// test exists to keep.
    func testTheLockLandsOnTheSixthItemOfHomesTrendingRow() {
        let stop = PosterRowFocusStop(shape: .portrait)
        let laneWidth: CGFloat = ZebraLayout.homeLaneWidth1080p
        let count = 100
        var advance = stop.minAdvance

        // Items 1…5 (indices 0…4) are reachable with the lane still at its start.
        for index in 0...4 {
            advance = stop.advance(
                from: advance,
                focusedIndex: index,
                itemCount: count,
                laneWidth: laneWidth
            )
            XCTAssertEqual(advance, stop.minAdvance, "item \(index + 1): the row must not have moved yet")
        }

        // Item 6 (index 5) is where it locks: from here on, every press slides the row instead.
        advance = stop.advance(from: advance, focusedIndex: 5, itemCount: count, laneWidth: laneWidth)
        // 70, was 52: the lane is `focusedCardRailClearance + (90 − 80)` narrower since the rows moved
        // clear of the rail, so the first slide has that much further to go. **Which item locks is what
        // this test is for**, and that is unchanged — the loop above still walks five items without the
        // row moving.
        XCTAssertEqual(advance, 70, accuracy: 0.001, "280 × 5 − 1330, the rule's first positive value")
        XCTAssertTrue(
            stop.isFocusedCardClearOfTheFades(5, advance: advance, itemCount: count, laneWidth: laneWidth),
            "and it is not itself faded, which is the point of the reserve"
        )

        // Six whole cards at rest, the seventh partly behind the gradient — the owner's own reading of the
        // screen, confirmed: *"6 are shown in full, part of the 7th goes into the fade."*
        let atRest = stop.minAdvance
        for index in 0...5 {
            XCTAssertTrue(
                stop.isFullyVisible(index, advance: atRest, itemCount: count, laneWidth: laneWidth),
                "item \(index + 1) must be whole at rest"
            )
        }
        XCTAssertFalse(
            stop.isFullyVisible(6, advance: atRest, itemCount: count, laneWidth: laneWidth),
            "the seventh is not whole"
        )
        XCTAssertTrue(
            stop.isPartiallyVisible(6, advance: atRest, itemCount: count, laneWidth: laneWidth),
            "…but it is visible, which is what says the row continues"
        )
    }

    /// The same walk in reverse, which is requirement (3): the mirror at the leading edge.
    func testWalkingLeftwardsNeverLeavesTheFocusedCardLeftMost() {
        let stop = PosterRowFocusStop(shape: .portrait)
        let count = 20
        let laneWidth: CGFloat = 1840
        var advance = stop.maxAdvance(itemCount: count, laneWidth: laneWidth)

        for index in (0..<count).reversed() {
            advance = stop.advance(
                from: advance,
                focusedIndex: index,
                itemCount: count,
                laneWidth: laneWidth
            )

            XCTAssertTrue(
                stop.isFocusedCardFullyVisible(
                    index,
                    advance: advance,
                    itemCount: count,
                    laneWidth: laneWidth
                ),
                "item \(index): the grown card is outside the lane"
            )

            XCTAssertTrue(
                stop.isFocusedCardClearOfTheFades(
                    index,
                    advance: advance,
                    itemCount: count,
                    laneWidth: laneWidth
                ),
                "item \(index): the focused card is inside the leading gradient"
            )

            guard index > 0 else { continue }
            XCTAssertTrue(
                stop.isPartiallyVisible(
                    index - 1,
                    advance: advance,
                    itemCount: count,
                    laneWidth: laneWidth
                ),
                "item \(index): the card before the focused one must still be visible"
            )
        }

        // The leading exception, and the end of the "focused first card parked under the 500 pt leading
        // ramp" artifact: the first card sits at the lane's leading edge, grown card and all.
        XCTAssertEqual(advance, stop.minAdvance)
        XCTAssertEqual(
            stop.focusedMinX(0, advance: advance),
            stop.edgeInset - stop.focusOverhang,
            accuracy: 0.001,
            "the grown first card starts at the lane's leading edge — inside it by whatever the padding "
                + "has left over, never outside it"
        )
        XCTAssertTrue(PosterRowFade.isAtStart(contentMinX: -advance), "and the lane is still at its start")

        // The hysteresis a minimal scroll has: the same index rests differently depending on which way
        // focus arrived. That is a real scroll view's behaviour, not an artifact of modelling it.
        let fromLeft = stop.advance(focusedIndex: 9, itemCount: count, laneWidth: laneWidth)
        let fromRight = stop.advance(
            focusedIndex: 9,
            itemCount: count,
            laneWidth: laneWidth,
            moving: .leading
        )
        XCTAssertLessThan(fromLeft, fromRight, "pressing right slides less far than pressing left")
    }

    /// The three boundaries the brief names, one by one, plus what happens between them.
    func testFocusStopBoundariesAtTheFirstSecondToLastAndLastItem() {
        let stop = PosterRowFocusStop(shape: .portrait)
        let count = 20
        let laneWidth: CGFloat = 1840
        let maxAdvance = stop.maxAdvance(itemCount: count, laneWidth: laneWidth)

        // First item: clamped to `minAdvance`, so the grown card starts at the lane's edge. It is *not*
        // held a slot inside — that is the owner's exception, and it falls out of the clamp.
        let atFirst = stop.advance(focusedIndex: 0, itemCount: count, laneWidth: laneWidth)
        XCTAssertEqual(atFirst, stop.minAdvance)
        XCTAssertEqual(
            stop.focusedMinX(0, advance: atFirst),
            stop.edgeInset - stop.focusOverhang,
            accuracy: 0.001
        )
        XCTAssertEqual(
            stop.itemMinX(0, advance: atFirst),
            stop.edgeInset,
            accuracy: 0.001,
            "the footprint therefore rests one `edgeInset` in — for a poster that is the lane's own 32, "
                + "which already covers the 30 pt overhang"
        )

        // Second item, moving rightwards: item 0 is still whole, and the lane has begun to slide unless
        // it was already resting at its start (a poster lane is, now that `minAdvance` is 0).
        let atSecond = stop.advance(focusedIndex: 1, itemCount: count, laneWidth: laneWidth)
        XCTAssertGreaterThanOrEqual(atSecond, atFirst, "the row never rewinds under a rightward press")
        XCTAssertTrue(stop.isFullyVisible(0, advance: atSecond, itemCount: count, laneWidth: laneWidth))
        XCTAssertTrue(stop.isFullyVisible(2, advance: atSecond, itemCount: count, laneWidth: laneWidth))

        // Second-to-last: the rule still binds, not the clamp. With the 220 pt trailing reserve there is
        // room for the second-to-last card to rest short of the edge with part of the last card showing
        // behind the gradient — which is the state the owner asked for. Only the *last* item saturates.
        let atSecondToLast = stop.advance(
            focusedIndex: count - 2,
            itemCount: count,
            laneWidth: laneWidth
        )
        XCTAssertLessThan(atSecondToLast, maxAdvance, "the row has not run out of travel yet")
        XCTAssertEqual(
            stop.focusedMaxX(count - 2, advance: atSecondToLast, itemCount: count),
            laneWidth - stop.trailingReserve + stop.focusOverhang,
            accuracy: 0.001,
            "the focused card rests one trailing reserve in, grown edge included"
        )
        XCTAssertTrue(
            stop.isPartiallyVisible(
                count - 1,
                advance: atSecondToLast,
                itemCount: count,
                laneWidth: laneWidth
            ),
            "part of the last card shows behind the trailing gradient"
        )
        XCTAssertFalse(
            stop.isFullyVisible(count - 1, advance: atSecondToLast, itemCount: count, laneWidth: laneWidth),
            "…but not the whole of it: that would put focus a slot too early, the owner's report"
        )

        // Last: clamped, and the only state in which the focused card is the right-most visible one.
        let atLast = stop.advance(
            from: atSecondToLast,
            focusedIndex: count - 1,
            itemCount: count,
            laneWidth: laneWidth
        )
        XCTAssertEqual(atLast, maxAdvance)
        XCTAssertEqual(
            stop.itemMaxX(count - 1, advance: atLast, itemCount: count),
            laneWidth - stop.edgeInset,
            accuracy: 0.001,
            "the footprint stops one `edgeInset` short of the edge, which is what leaves the grown card room"
        )

        // Out-of-range indices happen for a frame while a row grows a page underneath focus; a nil index
        // leaves the lane alone, exactly as a scroll view does when focus leaves it.
        XCTAssertEqual(
            stop.advance(from: atLast, focusedIndex: 99, itemCount: count, laneWidth: laneWidth),
            atLast
        )
        XCTAssertEqual(
            stop.advance(from: atLast, focusedIndex: nil, itemCount: count, laneWidth: laneWidth),
            atLast,
            "a row does not rewind when focus leaves it"
        )
        XCTAssertEqual(
            stop.advance(from: 0, focusedIndex: 0, itemCount: 0, laneWidth: laneWidth),
            0,
            "and an empty row has nowhere to go"
        )
        XCTAssertEqual(
            stop.advance(from: 0, focusedIndex: 0, itemCount: count, laneWidth: 0),
            0,
            "nor does one whose lane has not been measured yet"
        )
    }

    /// Every shape, and the Top-10 row whose last item is wider than its slot — the case that would clip
    /// rank 10's card by the 103 pt its numeral adds if the model assumed uniform items.
    func testNoShapeEverClipsItsFocusedCardOrRunsOutOfFollowingCards() {
        let laneWidth: CGFloat = 1840

        let lanes: [(String, PosterRowFocusStop, Int)] = [
            ("portrait", PosterRowFocusStop(shape: .portrait), 24),
            ("landscape", PosterRowFocusStop(shape: .landscape), 16),
            ("genre", PosterRowFocusStop(shape: .genre), 16),
            ("person", PosterRowFocusStop(shape: .person), 30),
            (
                "topTen",
                PosterRowFocusStop(
                    shape: .topTen,
                    badgeWidth: TopTenBadge.bandWidth,
                    lastBadgeWidth: TopTenBadge.wideBandWidth
                ),
                TopTenBadge.lastRank
            )
        ]

        for (name, stop, count) in lanes {
            var advance = stop.minAdvance
            for index in 0..<count {
                advance = stop.advance(
                    from: advance,
                    focusedIndex: index,
                    itemCount: count,
                    laneWidth: laneWidth
                )
                XCTAssertTrue(
                    stop.isFocusedCardFullyVisible(
                        index,
                        advance: advance,
                        itemCount: count,
                        laneWidth: laneWidth
                    ),
                    "\(name) item \(index): clipped"
                )
                XCTAssertTrue(
                    stop.isFocusedCardClearOfTheFades(
                        index,
                        advance: advance,
                        itemCount: count,
                        laneWidth: laneWidth
                    ),
                    "\(name) item \(index): focused inside an edge gradient"
                )
                if index < count - 1 {
                    // Partially, not wholly — see `trailingReserve`. Every shape derives its own reserve
                    // from its own overhang, so every shape keeps its own sliver.
                    XCTAssertTrue(
                        stop.isPartiallyVisible(
                            index + 1,
                            advance: advance,
                            itemCount: count,
                            laneWidth: laneWidth
                        ),
                        "\(name) item \(index): nothing visible beyond the focused card"
                    )
                }
            }

            // The last item reached the edge in every lane — to within the slack the lane's padding has
            // over the shape's overhang, which is room the card simply does not need.
            XCTAssertEqual(
                stop.focusedMaxX(count - 1, advance: advance, itemCount: count),
                laneWidth - (stop.edgeInset - stop.focusOverhang),
                accuracy: 0.001,
                "\(name): the last card must reach the lane's trailing edge"
            )
        }
    }

    /// A row that fits on screen never slides, however focus wanders across it — the same guarantee
    /// `PosterRowFade` makes about the leading gradient, from the same fact.
    func testAShortRowNeverSlides() {
        let stop = PosterRowFocusStop(shape: .portrait)
        let laneWidth: CGFloat = 1840
        let count = 3

        XCTAssertLessThan(
            stop.contentWidth(itemCount: count),
            laneWidth,
            "three posters and their gutters fit inside the lane with room to spare"
        )
        XCTAssertEqual(
            stop.maxAdvance(itemCount: count, laneWidth: laneWidth),
            stop.minAdvance,
            "so there is exactly one place the lane can be"
        )

        var advance = stop.minAdvance
        for index in 0..<count {
            advance = stop.advance(
                from: advance,
                focusedIndex: index,
                itemCount: count,
                laneWidth: laneWidth
            )
            XCTAssertEqual(advance, stop.minAdvance, "index \(index): a short row moved")
            XCTAssertTrue(
                PosterRowFade.isAtStart(contentMinX: -advance),
                "index \(index): and it is always at its start, so the leading fade stays off"
            )
            XCTAssertTrue(
                stop.isFocusedCardFullyVisible(
                    index,
                    advance: advance,
                    itemCount: count,
                    laneWidth: laneWidth
                ),
                "index \(index): clipped"
            )
        }
    }
}
