import SwiftUI
import XCTest
@testable import ZebraDesignSystem

/// Token value parity with spec T1.4 §3 (tests §5, bullets 1–6),
/// plus the palette consolidation of T1.4b §3 (tests §5, bullets 1–6).
final class TokenValueTests: XCTestCase {

    private let colorTolerance = 0.01

    // MARK: - 0. Palette consolidation (T1.4b)

    /// T1.4b §5.1 — every rewired semantic member is now *exactly* its scale member, not a
    /// near-duplicate literal. Owner-approved 2026-08-04; rationale in `REACT_DESIGN_DEBT.md` §1.
    /// If one of these fails, someone re-introduced React's original hex — read the doc comment
    /// at the top of `ZebraColors.swift` before "fixing" it.
    func testRewiredSemanticColorsResolveToScaleMembers() {
        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        // `textSecondary` LEFT this list in T1.5f — it is `#E0E0E0` now, not `gray500`. See
        // `testTextSecondaryIsTheShippedValue`.
        XCTAssertNotEqual(ZebraColors.textSecondary, ZebraColors.gray500, "T1.5f overturned #808080")
        XCTAssertEqual(ZebraColors.controlFill, ZebraColors.gray700, "was #4d4d4d")
        XCTAssertEqual(ZebraColors.controlFillDisabled, ZebraColors.gray800, "was #3A3A3C")
        // The *coupling* survives T1.5f even though `surface`'s value changed.
        XCTAssertEqual(ZebraColors.shimmerMid, ZebraColors.surface, "was #2a2a2e")
        XCTAssertEqual(ZebraColors.shimmerStart, ZebraColors.gray900, "was #1a1a1e")
        XCTAssertEqual(ZebraColors.shimmerEnd, ZebraColors.gray900, "was #1a1a1e")

        // Unchanged by T1.4b, asserted here so the whole mapping reads in one place.
        XCTAssertEqual(ZebraColors.textTertiary, ZebraColors.gray400)
        XCTAssertEqual(ZebraColors.hoverScrim, Color(hex: "#4f4f4f", opacity: 0.3))
    }

    /// T1.4b §5.4 — the three members added so T1.5 components never need a raw hex.
    func testNewSemanticColorsResolveToScaleMembers() {
        XCTAssertEqual(ZebraColors.borderSubtle, ZebraColors.gray600, "React #5a5a5a / #606060")
        XCTAssertEqual(ZebraColors.textQuaternary, ZebraColors.gray400, "React #b0b0b0")
        XCTAssertEqual(ZebraColors.surfaceRaised, ZebraColors.gray800, "React #333")
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// `textSecondary` is `#E0E0E0` — the KMP palette's `onSurfaceVariant`, which is what
    /// `ZebraIPTVTheme.Colors.textSecondary` resolves to and therefore what the app renders. It is
    /// **not** a scale member on purpose: the nearest, `gray200` `#dcdcdc`, is a different semantic
    /// step. React's 16-site `text-[#808080]` is now web debt (REACT_DESIGN_DEBT §1).
    func testTextSecondaryIsTheShippedValue() throws {
        XCTAssertEqual(ZebraColors.textSecondary, Color(hex: "#E0E0E0"))
        XCTAssertNotEqual(ZebraColors.textSecondary, ZebraColors.gray200)

        let components = try XCTUnwrap(HexColor.components(from: "#E0E0E0"))
        XCTAssertEqual(components.red, 224.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(components.green, 224.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(components.blue, 224.0 / 255.0, accuracy: 0.0001)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// The two colours T1.5f added for the shipped components.
    func testT15fColorAdditions() {
        XCTAssertEqual(ZebraColors.textMuted, Color.white.opacity(0.6), "ZebraIPTVTheme white60")
        XCTAssertEqual(ZebraColors.destructiveFill, Color(hex: "#FF453A"), "ZebraIPTVTheme error90")
        XCTAssertNotEqual(
            ZebraColors.destructiveFill,
            ZebraColors.red500,
            "the shipped destructive is Apple systemRed, not Tailwind red-500"
        )
    }

    /// T1.4b §5.2 — the ten scale values are the source of truth and did **not** change.
    /// Uses the same `HexColor.components(from:)` round-trip helper as `ColorHexTests`.
    func testGrayScaleValuesAreUnchangedByTheConsolidation() throws {
        let scale: [(name: String, hex: String, byte: UInt8, color: Color)] = [
            ("gray50", "#f7f7f7", 0xf7, ZebraColors.gray50),
            ("gray100", "#ededed", 0xed, ZebraColors.gray100),
            ("gray200", "#dcdcdc", 0xdc, ZebraColors.gray200),
            ("gray300", "#c4c4c4", 0xc4, ZebraColors.gray300),
            ("gray400", "#a6a6a6", 0xa6, ZebraColors.gray400),
            ("gray500", "#8a8a8a", 0x8a, ZebraColors.gray500),
            ("gray600", "#6b6b6b", 0x6b, ZebraColors.gray600),
            ("gray700", "#4f4f4f", 0x4f, ZebraColors.gray700),
            ("gray800", "#343434", 0x34, ZebraColors.gray800),
            ("gray900", "#1f1f1f", 0x1f, ZebraColors.gray900)
        ]

        for step in scale {
            let components = try XCTUnwrap(HexColor.components(from: step.hex), step.name)
            let expected = Double(step.byte) / 255.0
            XCTAssertEqual(components.red, expected, accuracy: 0.0001, "\(step.name) red")
            XCTAssertEqual(components.green, expected, accuracy: 0.0001, "\(step.name) green")
            XCTAssertEqual(components.blue, expected, accuracy: 0.0001, "\(step.name) blue")
            XCTAssertEqual(components.alpha, 1, accuracy: 0.0001, "\(step.name) alpha")
            XCTAssertEqual(step.color, Color(hex: step.hex), "\(step.name) must still be \(step.hex)")
        }

        // The two merge targets called out in the spec, spelled as decimals.
        let gray500 = try XCTUnwrap(HexColor.components(from: "#8a8a8a"))
        XCTAssertEqual(gray500.red, 0.541, accuracy: colorTolerance)
        XCTAssertEqual(gray500.green, 0.541, accuracy: colorTolerance)
        XCTAssertEqual(gray500.blue, 0.541, accuracy: colorTolerance)

        let gray700 = try XCTUnwrap(HexColor.components(from: "#4f4f4f"))
        XCTAssertEqual(gray700.red, 0.310, accuracy: colorTolerance)
        XCTAssertEqual(gray700.green, 0.310, accuracy: colorTolerance)
        XCTAssertEqual(gray700.blue, 0.310, accuracy: colorTolerance)
    }

    /// T1.4b §5.3 — the two deliberate non-merges keep their own literals.
    ///
    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// T1.4b §5.3, with `surface` re-pinned by T1.5f: **`#1E1E1E`**, the KMP `ColorPalette.kt` dark
    /// `surface` the shipping app renders, not React's `#2A2A2C`.
    ///
    /// *Why these two and nothing else:* `background` `#121212` is the app shell background, the
    /// one neutral a drift would be visible on across every screen, so it is pinned rather than
    /// pulled to `gray900` `#1f1f1f` (Δ 13). `surface` is the card surface and is also the shimmer
    /// base, so it carries two roles and must stay exact. They are the only semantic members allowed
    /// to hold a hex literal.
    func testDeliberateNonMergesKeepTheirOwnLiterals() throws {
        XCTAssertEqual(ZebraColors.background, Color(hex: "#121212"))
        XCTAssertNotEqual(ZebraColors.background, ZebraColors.gray900)

        XCTAssertEqual(ZebraColors.surface, Color(hex: "#1E1E1E"))
        XCTAssertNotEqual(ZebraColors.surface, Color(hex: "#2A2A2C"), "T1.5f overturned React's value")
        XCTAssertNotEqual(ZebraColors.surface, ZebraColors.gray800)
        XCTAssertNotEqual(ZebraColors.surface, ZebraColors.gray900)

        // Exact components, so a typo in either literal fails loudly.
        let background = try XCTUnwrap(HexColor.components(from: "#121212"))
        XCTAssertEqual(background.red, 18.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(background.green, 18.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(background.blue, 18.0 / 255.0, accuracy: 0.0001)

        let surface = try XCTUnwrap(HexColor.components(from: "#1E1E1E"))
        XCTAssertEqual(surface.red, 30.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(surface.green, 30.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(surface.blue, 30.0 / 255.0, accuracy: 0.0001)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// Replaces T1.4b §5.5's `testShimmerGradientStillHasContrast`. That test guarded a *dark*
    /// three-stop gradient (start/end darker than mid). T1.5f inverted the model — the shine is
    /// white and the tile is `shimmerMid` — so the contrast that matters now is shine-vs-tile.
    ///
    /// `shimmerStart` / `shimmerEnd` survive as the record of the web's gradient; the guard is that
    /// no component reads them, which is why nothing here asserts a relationship between them.
    func testShimmerShineContrastsWithItsTile() {
        let style = ShimmerStyle.standard(animated: true)
        let tile = style.baseColor.resolve(in: EnvironmentValues())
        let crest = style.midColor.resolve(in: EnvironmentValues())

        // The shine must be the *lighter* layer, or the skeleton reads as a dark band.
        XCTAssertGreaterThan(Double(crest.red), Double(tile.red))
        XCTAssertGreaterThan(Double(crest.green), Double(tile.green))
        XCTAssertGreaterThan(Double(crest.blue), Double(tile.blue))

        // And the crest must be brighter than the shine's own edges, or there is no travelling band.
        let edge = style.startColor.resolve(in: EnvironmentValues())
        XCTAssertGreaterThan(Double(crest.opacity), Double(edge.opacity))
    }

    /// T1.4b §5.6 — status colors are Tailwind values with meaning; T1.4b left them alone.
    func testStatusColorsAreUntouchedByTheConsolidation() {
        XCTAssertEqual(ZebraColors.red500, Color(hex: "#ef4444"))
        XCTAssertEqual(ZebraColors.green500, Color(hex: "#22c55e"))
        XCTAssertEqual(ZebraColors.red600, Color(hex: "#dc2626"))
        XCTAssertEqual(ZebraColors.green600, Color(hex: "#16a34a"))
        XCTAssertEqual(ZebraColors.yellow500, Color(hex: "#eab308"))
        XCTAssertEqual(ZebraColors.blue500, Color(hex: "#3b82f6"))
    }

    // MARK: - 1. Spacing and CornerRadius scales (§3.3, §3.4)

    func testSpacingMembersMatchSpec() {
        XCTAssertEqual(Spacing.none, 0)
        XCTAssertEqual(Spacing.xxxSmall, 2)
        XCTAssertEqual(Spacing.xxSmall, 4)
        XCTAssertEqual(Spacing.xSmall, 8)
        XCTAssertEqual(Spacing.small, 12)
        XCTAssertEqual(Spacing.medium, 16)
        XCTAssertEqual(Spacing.large, 20)
        XCTAssertEqual(Spacing.xLarge, 24)
        XCTAssertEqual(Spacing.xxLarge, 32)
        XCTAssertEqual(Spacing.xxxLarge, 40)
        XCTAssertEqual(Spacing.giant, 48)
        XCTAssertEqual(Spacing.xGiant, 64)
    }

    func testCornerRadiusMembersMatchSpec() {
        XCTAssertEqual(CornerRadius.none, 0)
        XCTAssertEqual(CornerRadius.xSmall, 4)
        XCTAssertEqual(CornerRadius.small, 6)
        XCTAssertEqual(CornerRadius.medium, 8)
        XCTAssertEqual(CornerRadius.large, 12)
        XCTAssertEqual(CornerRadius.xLarge, 16)
        XCTAssertEqual(CornerRadius.xxLarge, 20)
        XCTAssertEqual(CornerRadius.xxxLarge, 24)
        XCTAssertEqual(CornerRadius.xxxxLarge, 32)
        XCTAssertEqual(CornerRadius.giant, 40)
        XCTAssertEqual(CornerRadius.circle, 999)
    }

    // MARK: - 2. Typography (§3.2)

    func testTypographyStylesHaveSpecSizesAndLineHeights() {
        let expected: [(name: String, style: ZebraTextStyle, size: CGFloat, lineHeight: CGFloat)] = [
            ("caption", ZebraTypography.caption, 12, 16),
            ("footnote", ZebraTypography.footnote, 14, 20),
            ("body", ZebraTypography.body, 16, 24),
            ("control", ZebraTypography.control, 18, 28),
            ("controlLarge", ZebraTypography.controlLarge, 20, 28),
            // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
            ("buttonLabel", ZebraTypography.buttonLabel, 28, 34),
            ("field", ZebraTypography.field, 25, 30),
            ("brandWordmark", ZebraTypography.brandWordmark, 32, 38),
            ("bodyLarge", ZebraTypography.bodyLarge, 24, 32),
            // ground rule 4: shipped tvOS value — 31, not React's `text-3xl` 30.
            ("rowTitle", ZebraTypography.rowTitle, 31, 36),
            ("title", ZebraTypography.title, 36, 40),
            ("titleLarge", ZebraTypography.titleLarge, 48, 48),
            ("heroSubtitle", ZebraTypography.heroSubtitle, 38, 48),
            ("heroTitle", ZebraTypography.heroTitle, 56, 66),
            ("heroTitleLarge", ZebraTypography.heroTitleLarge, 76, 96)
        ]

        for entry in expected {
            XCTAssertEqual(entry.style.size, entry.size, "\(entry.name) size")
            XCTAssertEqual(entry.style.lineHeight, entry.lineHeight, "\(entry.name) lineHeight")
            XCTAssertEqual(
                entry.style.lineSpacing,
                entry.lineHeight - entry.size,
                "\(entry.name) lineSpacing must be lineHeight - size"
            )
        }
    }

    func testTypographyLineSpacingNeverNegative() {
        // `titleLarge` is the flat case (48/48) — the clamp must keep it at 0, not go negative.
        XCTAssertEqual(ZebraTypography.titleLarge.lineSpacing, 0)
        XCTAssertEqual(ZebraTextStyle(font: .body, lineHeight: 10, size: 20).lineSpacing, 0)
        XCTAssertEqual(ZebraTypography.bodyLineHeightRatio, 1.5)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// T1.5f §3/§4.1: buttons stopped reading `control`/`controlLarge`, and the 18/20 tier survives
    /// only because `FeatureAuth`, `ZebraToast` and the gallery still read it. The guard is that the
    /// button ramp and the old control ramp are genuinely different styles — if someone "tidies" one
    /// onto the other, one of those two readers changes size silently.
    func testButtonRampIsSeparateFromTheOldControlRamp() {
        XCTAssertEqual(ZebraTypography.buttonLabel.size, 28)
        XCTAssertNotEqual(ZebraTypography.buttonLabel.size, ZebraTypography.control.size)
        XCTAssertNotEqual(ZebraTypography.buttonLabel.size, ZebraTypography.controlLarge.size)
        XCTAssertEqual(ZebraTypography.control.size, 18, "kept for FeatureAuth / toast / gallery")
        XCTAssertEqual(ZebraTypography.controlLarge.size, 20)

        // Every button size reads the one ramp.
        for size in ButtonSizeVariant.allCases {
            XCTAssertEqual(size.metrics.textStyle, ZebraTypography.buttonLabel, "\(size)")
        }
    }

    // MARK: - 3. Focus (§3.6)

    func testFocusTreatmentMatchesSpec() {
        XCTAssertEqual(ZebraFocus.scalePortrait, 1.16)
        XCTAssertEqual(ZebraFocus.scaleLandscape, 1.10)
        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        XCTAssertEqual(ZebraFocus.scaleButton, 1.05, "CustomButton.swift:304")
        XCTAssertEqual(ZebraFocus.scaleControl, 1.10)
        XCTAssertEqual(ZebraFocus.scalePlanCard, 1.02)

        XCTAssertEqual(ZebraFocus.scaleDuration, 0.1, accuracy: 0.0001)
        XCTAssertEqual(ZebraFocus.glowFadeDuration, 0.1, accuracy: 0.0001)

        XCTAssertEqual(ZebraFocus.glowOpacity, 0.7, accuracy: 0.0001)
        XCTAssertEqual(ZebraFocus.glowBlur, 20)
        XCTAssertEqual(ZebraFocus.glowSpread, 2)
        XCTAssertEqual(ZebraFocus.glowColor, Color.white.opacity(0.7))

        XCTAssertEqual(ZebraFocus.controlBorderWidth, 2)
        XCTAssertEqual(ZebraFocus.sidebarBorderWidth, 4)
        XCTAssertEqual(ZebraFocus.ringWidth, 2)
        XCTAssertEqual(ZebraFocus.ringOpacity, 0.4, accuracy: 0.0001)

        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        // The card hairline (FocusableCardButtonStyle.swift:133-141) — T1.5f §4.5.
        XCTAssertEqual(ZebraFocus.hairlineOpacity, 0.1, accuracy: 0.0001)
        XCTAssertEqual(ZebraFocus.hairlineColor, Color.white.opacity(0.1))
        XCTAssertEqual(ZebraFocus.hairlineWidth, 1)
        XCTAssertEqual(ZebraFocus.hairlineFocusedWidth, 4)
    }

    // MARK: - 4. Motion (§3.7)

    func testMotionDurationsMatchSpec() {
        XCTAssertEqual(ZebraMotion.durationQuick, 0.1, accuracy: 0.0001)
        XCTAssertEqual(ZebraMotion.durationFast, 0.15, accuracy: 0.0001)
        XCTAssertEqual(ZebraMotion.durationNormal, 0.2, accuracy: 0.0001)
        XCTAssertEqual(ZebraMotion.durationSlow, 0.3, accuracy: 0.0001)
        XCTAssertEqual(ZebraMotion.smoothScrollDuration, 0.15, accuracy: 0.0001)
        XCTAssertEqual(ZebraMotion.heroDebounce, 0.12, accuracy: 0.0001)

        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        // Was 4.0 (React's shipped CSS class, which shadows the Tailwind config's 2 s). Neither
        // number is ours any more — the shipped ShimmerEffect default is 1 s.
        XCTAssertEqual(ZebraMotion.shimmerDuration, 1.0, accuracy: 0.0001)
        XCTAssertNotEqual(ZebraMotion.shimmerDuration, 4.0)

        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        // The two cross-cutting shipped durations T1.5f added.
        XCTAssertEqual(ZebraMotion.controlDuration, 0.2, accuracy: 0.0001)
        XCTAssertEqual(ZebraMotion.glassyDuration, 0.15, accuracy: 0.0001)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// T1.5f §3 — **the first spring tokens in the system.** They have no React counterpart, so
    /// there is nothing to compare them against; what a test can do is prove they exist, are
    /// distinct, and are exactly the shipped constructions. `Animation` is `Equatable`, so an
    /// identical re-construction is the assertion.
    func testSpringTokensExistAndAreTheShippedSprings() {
        // The shipped spring, and it stays the shipped spring. It was briefly a timing curve, while the
        // rows column drove its own vertical offset and the spring's overshoot fought a slide happening at
        // the same time; the column handed the scrolling back to tvOS, and with the system moving the rows
        // there is nothing left for it to fight.
        XCTAssertEqual(
            ZebraMotion.springCard,
            Animation.spring(response: 0.3, dampingFraction: 0.7),
            "FocusableCardButtonStyle.swift:124"
        )
        XCTAssertEqual(
            ZebraMotion.springSidebar,
            Animation.spring(response: 0.55, dampingFraction: 0.75),
            "SidebarNavigationView"
        )
        XCTAssertEqual(
            ZebraMotion.springModal,
            Animation.interpolatingSpring(stiffness: 170, damping: 15),
            "AnimatedModalView.swift:59"
        )

        // Three distinct springs, not three names for one.
        XCTAssertNotEqual(ZebraMotion.springCard, ZebraMotion.springSidebar)
        XCTAssertNotEqual(ZebraMotion.springCard, ZebraMotion.springModal)
        XCTAssertNotEqual(ZebraMotion.springSidebar, ZebraMotion.springModal)

        // And the pre-bound control curve is the shipped `.easeInOut(0.2)`.
        XCTAssertEqual(ZebraMotion.control, Animation.easeInOut(duration: 0.2))
    }

    // MARK: - 5. Layout (§3.8)

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// Every card, row and shell number here was re-measured by T1.5f. The React values this test
    /// used to pin are in the research digest; where the web should adopt ours, the note is in
    /// `REACT_DESIGN_DEBT.md`.
    func testLayoutConstantsMatchSpec() {
        // Cards — resting → focused, `FocusableCardButtonStyle.swift:85-119`.
        XCTAssertEqual(ZebraLayout.posterCardWidth, 240)
        XCTAssertEqual(ZebraLayout.posterCardHeight, 360)
        XCTAssertEqual(ZebraLayout.posterCardFocusedWidth, 300, "was 320 — owner, 2026-08-05")
        XCTAssertEqual(ZebraLayout.posterCardFocusedHeight, 452)

        // There is no `topTenCardFocused*` any more: one pair serves every portrait poster, Top-10
        // included (owner, 2026-08-05). `FeedComponentTests` pins the shapes' side of that.

        // The one zoom every non-portrait shape is derived from — the portrait's own area growth.
        XCTAssertEqual(ZebraLayout.cardFocusZoom, 1.25277, accuracy: 0.00001, "was 1.29386 at 320 wide")
        XCTAssertEqual(
            ZebraLayout.cardFocusZoom * ZebraLayout.cardFocusZoom,
            (ZebraLayout.posterCardFocusedWidth * ZebraLayout.posterCardFocusedHeight)
                / (ZebraLayout.posterCardWidth * ZebraLayout.posterCardHeight),
            accuracy: 0.00001,
            "the zoom squared is the poster's area growth — that is its whole definition"
        )

        XCTAssertEqual(ZebraLayout.liveCardWidth, 380, "was React's 360")
        XCTAssertEqual(ZebraLayout.liveCardHeight, 214, "was React's 240")
        XCTAssertEqual(ZebraLayout.liveCardFocusedWidth, 476, "the shared zoom — 492 when it was 1.294")
        XCTAssertEqual(ZebraLayout.liveCardFocusedHeight, 268, "was 276")

        // The shipped "wide" tile serves live *and* genre — one geometry, not two.
        XCTAssertEqual(ZebraLayout.genreCardWidth, ZebraLayout.liveCardWidth)
        XCTAssertEqual(ZebraLayout.genreCardHeight, ZebraLayout.liveCardHeight)
        XCTAssertEqual(ZebraLayout.genreCardFocusedWidth, ZebraLayout.liveCardFocusedWidth)
        XCTAssertEqual(ZebraLayout.genreCardFocusedHeight, ZebraLayout.liveCardFocusedHeight)

        // No longer a circle's diameter — a 220×270 rounded rect.
        XCTAssertEqual(ZebraLayout.personCardWidth, 220)
        XCTAssertEqual(ZebraLayout.personCardHeight, 270)
        XCTAssertEqual(ZebraLayout.personCardFocusedWidth, 276, "the shared zoom — 284 when it was 1.294")
        XCTAssertEqual(ZebraLayout.personCardFocusedHeight, 338, "was 350")

        // Rows — `FeedSectionRowView.swift:113-127,267,273`.
        XCTAssertEqual(ZebraLayout.feedRowHeight, 500, "was React's 456")
        XCTAssertEqual(ZebraLayout.feedRowTopPadding, 45)
        XCTAssertEqual(ZebraLayout.feedRowItemSpacing, 40, "was React's 32")
        XCTAssertEqual(ZebraLayout.feedRowItemSpacing, Spacing.xxxLarge, "the shipped row uses the token")
        XCTAssertEqual(ZebraLayout.feedRowHorizontalPadding, 32)
        // Halved from the shipped 500 (owner, 2026-08-05) — see the token's own comment: the reserve that
        // keeps a focused card out of the gradient is derived from this width, so the width is a behaviour
        // knob now, not only a look.
        XCTAssertEqual(ZebraLayout.feedRowLeadingFadeWidth, 250)
        XCTAssertEqual(ZebraLayout.feedRowTrailingFadeWidth, 300)

        // Shell — `SidebarNavigationView.swift:25-26`.
        XCTAssertEqual(ZebraLayout.sidebarExpandedWidth, 350, "was React's 256")
        XCTAssertEqual(ZebraLayout.sidebarCollapsedWidth, 70, "was React's 96")
        XCTAssertEqual(ZebraLayout.sidebarItemHeight, 48)
        XCTAssertEqual(ZebraLayout.contentLeadingInset, 96)

        XCTAssertEqual(ZebraLayout.planCardWidth, 550.4, accuracy: 0.0001)
        XCTAssertEqual(ZebraLayout.planCardHeight, 384)

        // Controls — one height for the field *and* the unfocused button (owner, 2026-08-05); the
        // field's own 66 is `CustomTextField.swift:139`.
        XCTAssertEqual(ZebraLayout.controlHeight, 66)
        XCTAssertEqual(ZebraLayout.inputHeight, 66, "was React's 48")
        XCTAssertEqual(ZebraLayout.inputHeight, ZebraLayout.controlHeight, "an alias, not a 2nd value")
        XCTAssertEqual(ZebraLayout.inputHeightCompact, 48, "React's tier, kept unused for the record")
        XCTAssertEqual(ZebraLayout.backButtonDiameter, 64)
        XCTAssertEqual(ZebraLayout.backButtonIconSize, 28)
        XCTAssertEqual(ZebraLayout.iconSize, 24)

        // Button padding — `medium` is the one shipped horizontal pad
        // (`CustomButton.swift:110-126`); `small` / `large` keep T1.4's proportions around it
        // (×0.5 / ×1.25). T1.5f §7.
        XCTAssertEqual(ZebraLayout.ButtonPadding.mediumHorizontal, 24, "was React's 32")
        XCTAssertEqual(ZebraLayout.ButtonPadding.smallHorizontal, 12)
        XCTAssertEqual(ZebraLayout.ButtonPadding.largeHorizontal, 30)

        XCTAssertEqual(
            ZebraLayout.ButtonPadding.smallHorizontal,
            ZebraLayout.ButtonPadding.mediumHorizontal * 0.5,
            accuracy: 0.0001
        )

        // The vertical inset is **one value for every size** and is *derived* from the control
        // height, not written down: `(66 − 34) / 2`. It replaced the 9 / 18 / 22.5 ramp on
        // 2026-08-05 — 18 is the shipped pad, but 18 + 34 + 18 = 70, and the owner specified 66.
        // See `ComponentStyleTests.testUnfocusedButtonAndTextFieldShareOneControlHeight`.
        XCTAssertEqual(ZebraLayout.ButtonPadding.vertical, 16)
        XCTAssertEqual(
            2 * ZebraLayout.ButtonPadding.vertical + ZebraTypography.buttonLabel.lineHeight,
            ZebraLayout.controlHeight
        )
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// Every card grows on focus, and grows in **both** axes. A shape whose focused size equalled its
    /// resting size would silently lose the entire T1.5f focus effect.
    func testEveryCardFocusedSizeIsLargerThanItsRestingSize() {
        for shape in PosterShape.allCases {
            let resting = shape.restingSize
            let focused = shape.focusedSize
            XCTAssertGreaterThan(focused.width, resting.width, "\(shape) width")
            XCTAssertGreaterThan(focused.height, resting.height, "\(shape) height")
        }
    }

    // MARK: - 6. Spacing grid sanity (typo guard, not a design rule)

    func testSpacingIsANonNegativeEvenGrid() {
        let all: [CGFloat] = [
            Spacing.none, Spacing.xxxSmall, Spacing.xxSmall, Spacing.xSmall,
            Spacing.small, Spacing.medium, Spacing.large, Spacing.xLarge,
            Spacing.xxLarge, Spacing.xxxLarge, Spacing.giant, Spacing.xGiant
        ]

        for value in all {
            XCTAssertGreaterThanOrEqual(value, 0, "no spacing member may be negative")
            XCTAssertEqual(value.truncatingRemainder(dividingBy: 2), 0, "\(value) must be divisible by 2")
        }

        // Bonus: the scale is in fact a 4-point grid everywhere except the 2-pt hairline
        // (`xxxSmall`). The spec only requires divisibility by 2; this is the tighter typo guard.
        let fourPointGrid = all.filter { $0 != Spacing.xxxSmall }
        for value in fourPointGrid {
            XCTAssertEqual(value.truncatingRemainder(dividingBy: 4), 0, "\(value) must be on the 4-pt grid")
        }

        // Strictly ascending — catches a copy/paste that duplicates or reorders a step.
        XCTAssertEqual(all, all.sorted())
        XCTAssertEqual(Set(all).count, all.count)
    }

    // MARK: - Shadows (§3.5)

    func testShadowTokensMatchSpec() {
        XCTAssertEqual(ZebraShadow.small, ZebraShadow(color: .black.opacity(0.1), radius: 3, x: 0, y: 1))
        XCTAssertEqual(ZebraShadow.medium, ZebraShadow(color: .black.opacity(0.1), radius: 6, x: 0, y: 4))
        XCTAssertEqual(ZebraShadow.large, ZebraShadow(color: .black.opacity(0.1), radius: 15, x: 0, y: 10))
        XCTAssertEqual(ZebraShadow.xLarge, ZebraShadow(color: .black.opacity(0.1), radius: 25, x: 0, y: 20))
        XCTAssertEqual(ZebraShadow.xxLarge, ZebraShadow(color: .black.opacity(0.25), radius: 50, x: 0, y: 25))

        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        // The two shipped tvOS shadows T1.5f added. Not Tailwind tiers — measured off the app.
        XCTAssertEqual(
            ZebraShadow.focusedControl,
            ZebraShadow(color: .black.opacity(0.3), radius: 15, x: 0, y: 5),
            "CustomButton.swift:305-310"
        )
        XCTAssertEqual(
            ZebraShadow.modal,
            ZebraShadow(color: .black.opacity(0.5), radius: 30, x: 0, y: 15),
            "ErrorModalView.swift:86"
        )

        // `large` is still React's `shadow-lg`; the shipped ones are heavier, which is the point.
        XCTAssertNotEqual(ZebraShadow.focusedControl, ZebraShadow.large)
        XCTAssertNotEqual(ZebraShadow.modal, ZebraShadow.large)
    }
}
