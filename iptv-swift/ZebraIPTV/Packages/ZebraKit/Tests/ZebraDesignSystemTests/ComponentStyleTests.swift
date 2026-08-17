import SwiftUI
import XCTest
@testable import ZebraDesignSystem

/// T1.5a §5, bullets 1–12 and 16.
///
/// SwiftUI bodies are not unit-testable without a snapshot dependency, and we are adding none. So
/// every styling decision lives in a pure `Equatable` value (`ButtonAppearance`, `TextFieldAppearance`,
/// `ZebraCardAppearance`, `ZebraToastAppearance`) and these tests assert those values, never pixels.
/// If you add a styling decision to a `body`, it is untested by construction — move it into the value.
final class ComponentStyleTests: XCTestCase {

    // MARK: - 1–6. FocusableButton

    /// §5.1 — the `.default` variant's inversion on focus.
    func testDefaultButtonInvertsOnFocus() {
        let resting = ButtonStyleVariant.default.appearance(focused: false, disabled: false)
        XCTAssertEqual(resting.background, ZebraColors.controlFill)
        XCTAssertEqual(resting.foreground, ZebraColors.textPrimary)
        XCTAssertNil(resting.shadow)

        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        let focused = ButtonStyleVariant.default.appearance(focused: true, disabled: false)
        XCTAssertEqual(focused.background, ZebraColors.invertedFill)
        XCTAssertEqual(focused.foreground, ZebraColors.textOnInverted)
        XCTAssertEqual(focused.shadow, ZebraShadow.focusedControl, "was ZebraShadow.large")
        XCTAssertEqual(focused.fontWeight, ZebraTypography.Weight.bold)
        XCTAssertEqual(resting.fontWeight, ZebraTypography.Weight.semibold)
    }

    /// `.primary` is a separate name in React with an identical class list — it must not drift.
    func testPrimaryVariantIsIdenticalToDefault() {
        for focused in [false, true] {
            XCTAssertEqual(
                ButtonStyleVariant.primary.appearance(focused: focused, disabled: false),
                ButtonStyleVariant.default.appearance(focused: focused, disabled: false),
                "focused=\(focused)"
            )
        }
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// §5.2 — `.destructive`. Was React's `red900 @ 0.5` fill with `red500` text; the shipped style
    /// is `#FF453A` @ 0.9 painted at a further 0.2, with **white** text
    /// (`CustomButton.swift:60-62,295`).
    func testDestructiveButtonAppearance() {
        let resting = ButtonStyleVariant.destructive.appearance(focused: false, disabled: false)
        XCTAssertEqual(resting.foreground, ZebraColors.textPrimary, "white, not red")
        XCTAssertEqual(
            resting.background,
            ZebraColors.destructiveFill.opacity(0.9).opacity(0.2)
        )
        XCTAssertEqual(ButtonStyleVariant.destructiveFillAlpha, 0.9)
        XCTAssertEqual(ButtonStyleVariant.destructiveDrawAlpha, 0.2)
        XCTAssertNotEqual(resting.background, ZebraColors.red900.opacity(0.5), "T1.5f overturned it")

        // Focused destructive inverts like every other variant — the shipped style decides the
        // focused look before it ever looks at the variant.
        let focused = ButtonStyleVariant.destructive.appearance(focused: true, disabled: false)
        XCTAssertEqual(focused, ButtonStyleVariant.focusedAppearance)
        XCTAssertEqual(focused.background, ZebraColors.invertedFill)
        XCTAssertEqual(focused.foreground, ZebraColors.textOnInverted)
        XCTAssertEqual(focused.shadow, ZebraShadow.focusedControl)
    }

    /// §5.3 — `.ghost`.
    func testGhostButtonAppearance() {
        let resting = ButtonStyleVariant.ghost.appearance(focused: false, disabled: false)
        XCTAssertEqual(resting.background, .clear)
        XCTAssertEqual(resting.borderColor, Color.white.opacity(0.2))

        let focused = ButtonStyleVariant.ghost.appearance(focused: true, disabled: false)
        XCTAssertEqual(focused.background, ZebraColors.invertedFill)
        XCTAssertEqual(focused.foreground, ZebraColors.textOnInverted)
    }

    /// §5.4 — disabled overrides *every* variant, focused or not.
    func testDisabledAppearanceIsUniformAcrossVariants() {
        for variant in ButtonStyleVariant.allCases {
            for focused in [false, true] {
                let appearance = variant.appearance(focused: focused, disabled: true)
                XCTAssertEqual(
                    appearance.background,
                    ZebraColors.controlFillDisabled,
                    "\(variant.rawValue) focused=\(focused)"
                )
                XCTAssertEqual(
                    appearance.foreground,
                    ZebraColors.textTertiary,
                    "\(variant.rawValue) focused=\(focused)"
                )
                XCTAssertNil(appearance.shadow, "\(variant.rawValue) focused=\(focused)")
            }
        }
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// **Replaces `testButtonsNeverScaleInAnyVariantOrState`.** That test pinned `scale == 1` in
    /// every state, reproducing React's inert `scale-smooth` (whose `--tw-scale-x/y` no `scale-N`
    /// class ever sets on a button). T1.5f overturned it: the shipped button grows to 1.05 and casts
    /// black @ 0.3 / r15 / y5, eased over 0.2 s (`CustomButton.swift:304-311`). The web-side fix is
    /// `REACT_DESIGN_DEBT.md` §4. Do not re-pin 1.0 for the focused state.
    func testFocusedButtonsScaleAndCastAShadow() {
        for variant in ButtonStyleVariant.allCases {
            let focused = variant.appearance(focused: true, disabled: false)
            XCTAssertEqual(focused.scale, ZebraFocus.scaleButton, variant.rawValue)
            XCTAssertEqual(focused.scale, 1.05, variant.rawValue)
            XCTAssertEqual(focused.shadow, ZebraShadow.focusedControl, variant.rawValue)
            XCTAssertEqual(focused.fontWeight, ZebraTypography.Weight.bold, variant.rawValue)
        }
    }

    /// The other half of the same rule: nothing *but* an enabled focused button scales.
    func testRestingAndDisabledButtonsDoNotScale() {
        for variant in ButtonStyleVariant.allCases {
            XCTAssertEqual(
                variant.appearance(focused: false, disabled: false).scale,
                1.0,
                "\(variant.rawValue) resting"
            )
            for focused in [false, true] {
                let disabled = variant.appearance(focused: focused, disabled: true)
                XCTAssertEqual(disabled.scale, 1.0, "\(variant.rawValue) disabled focused=\(focused)")
                XCTAssertEqual(
                    disabled.fontWeight,
                    ZebraTypography.Weight.semibold,
                    "a disabled button never goes bold — CustomButton.swift:333"
                )
            }
        }
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// The shipped button decides its focused look **once**, before the variant switch, so every
    /// variant's focused appearance must be byte-identical. A variant that drifts here is a bug.
    func testEveryVariantSharesOneFocusedAppearance() {
        for variant in ButtonStyleVariant.allCases {
            XCTAssertEqual(
                variant.appearance(focused: true, disabled: false),
                ButtonStyleVariant.focusedAppearance,
                variant.rawValue
            )
            // A bare Capsule fill: the shipped button strokes nothing, in any state.
            XCTAssertEqual(variant.appearance(focused: true, disabled: false).borderWidth, 0)
        }
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// §5.6 — size → padding + type size. The type size no longer varies: every size is the one
    /// shipped 28 pt ramp (see `testButtonRampIsSeparateFromTheOldControlRamp`). Since the
    /// 2026-08-05 control-height fix the **vertical** pad no longer varies either — only the
    /// horizontal one does (see `testUnfocusedButtonAndTextFieldShareOneControlHeight`).
    func testButtonSizeMetrics() {
        let small = ButtonSizeVariant.small.metrics
        XCTAssertEqual(small.horizontalPadding, ZebraLayout.ButtonPadding.smallHorizontal)
        XCTAssertEqual(small.verticalPadding, ZebraLayout.ButtonPadding.vertical)
        XCTAssertEqual(small.textStyle.size, 28, "was React's 14")

        let medium = ButtonSizeVariant.medium.metrics
        XCTAssertEqual(medium.horizontalPadding, ZebraLayout.ButtonPadding.mediumHorizontal)
        XCTAssertEqual(medium.verticalPadding, ZebraLayout.ButtonPadding.vertical)
        XCTAssertEqual(medium.horizontalPadding, 24, "the one shipped pad")
        XCTAssertEqual(
            medium.verticalPadding,
            16,
            "the shipped 18 made the pill 70 pt; 16 is what fits inside the pinned 66"
        )
        XCTAssertEqual(medium.textStyle.size, 28, "was React's 18")

        let large = ButtonSizeVariant.large.metrics
        XCTAssertEqual(large.horizontalPadding, ZebraLayout.ButtonPadding.largeHorizontal)
        XCTAssertEqual(large.verticalPadding, ZebraLayout.ButtonPadding.vertical)
        XCTAssertEqual(large.textStyle.size, 28, "was React's 20")

        // The size axis is horizontal-only now.
        XCTAssertEqual(small.verticalPadding, large.verticalPadding)
        XCTAssertNotEqual(small.horizontalPadding, large.horizontalPadding)

        // `.icon` is 8 all round; `ZebraLayout.ButtonPadding` has no icon member, so the value
        // comes from `Spacing.xSmall` (same number, spacing scale). See spec §6.
        let icon = ButtonSizeVariant.icon.metrics
        XCTAssertEqual(icon.horizontalPadding, Spacing.xSmall)
        XCTAssertEqual(icon.verticalPadding, Spacing.xSmall)

        // Every button in React is `rounded-full`, and the icon gap is `space-x-2`.
        for size in ButtonSizeVariant.allCases {
            XCTAssertEqual(size.metrics.cornerRadius, CornerRadius.circle, size.rawValue)
            XCTAssertEqual(size.metrics.iconSpacing, Spacing.xSmall, size.rawValue)
        }
    }

    // MARK: - 6a. One control height (added 2026-08-05, device report)

    /// **Owner, device report 2026-08-05:** *"the text fields in the auth wizard must be the same
    /// height as an unfocused button — i.e. 66 pt."*
    ///
    /// Before the fix the two numbers were unrelated: the field was 66 (`ZebraLayout.inputHeight`,
    /// the shipped `CustomTextField` frame) while the button's height was *implicit* — padding plus
    /// the label's line box, which came to 70 at `.medium` (18 + 34 + 18) and **79** at `.large`
    /// (22.5 + 34 + 22.5), and `.large` is what the wizard's steps use. This test is the thing that
    /// stops them drifting apart again: both sides are asserted against `ZebraLayout.controlHeight`
    /// *and* against each other, so a future token edit either moves both or fails here.
    func testUnfocusedButtonAndTextFieldShareOneControlHeight() {
        XCTAssertEqual(ZebraLayout.controlHeight, 66)
        XCTAssertEqual(ZebraLayout.inputHeight, ZebraLayout.controlHeight, "inputHeight is an alias")

        for buttonSize in [ButtonSizeVariant.small, .medium, .large] {
            let button = buttonSize.metrics
            XCTAssertEqual(button.minHeight, ZebraLayout.controlHeight, buttonSize.rawValue)
            XCTAssertEqual(button.restingHeight, ZebraLayout.controlHeight, buttonSize.rawValue)
            XCTAssertEqual(button.restingHeight, 66, buttonSize.rawValue)

            for fieldSize in TextFieldSizeVariant.allCases {
                XCTAssertEqual(
                    button.restingHeight,
                    fieldSize.metrics.height,
                    "button .\(buttonSize.rawValue) vs field .\(fieldSize.rawValue)"
                )
            }
        }

        // The pad is an inset *within* the pinned height, not an addition to it — the arithmetic the
        // shipped 18 pt pad could not satisfy.
        let medium = ButtonSizeVariant.medium.metrics
        XCTAssertEqual(
            2 * medium.verticalPadding + medium.textStyle.lineHeight,
            ZebraLayout.controlHeight,
            "label line box + insets must fill the control height exactly, not overflow it"
        )
        XCTAssertEqual(ZebraLayout.ButtonPadding.vertical, 16)

        // `.icon` is deliberately unpinned: a 66 pt floor on a square sized by its glyph would make
        // it a rectangle. T1.5f §7.
        XCTAssertNil(ButtonSizeVariant.icon.metrics.minHeight)
    }

    /// `minHeight`, not a fixed frame — the same rule `TextFieldMetrics.height` follows (T1.5c §3.2).
    /// A label that genuinely needs more room may grow the pill; nothing may shrink it below 66.
    func testControlHeightIsAFloorAndNotACeiling() {
        // A hypothetical taller label: the floor yields, it does not clip.
        let tall = ButtonMetrics(
            horizontalPadding: ZebraLayout.ButtonPadding.mediumHorizontal,
            verticalPadding: ZebraLayout.ButtonPadding.vertical,
            textStyle: ZebraTypography.heroTitle, // 66 pt line
            cornerRadius: CornerRadius.circle,
            iconSpacing: Spacing.xSmall
        )
        XCTAssertGreaterThan(tall.restingHeight, ZebraLayout.controlHeight)
        XCTAssertEqual(tall.restingHeight, ZebraTypography.heroTitle.lineHeight + 32)

        // And a label smaller than the floor is padded up to it rather than left short.
        let short = ButtonMetrics(
            horizontalPadding: ZebraLayout.ButtonPadding.smallHorizontal,
            verticalPadding: 0,
            textStyle: ZebraTypography.caption, // 16 pt line
            cornerRadius: CornerRadius.circle,
            iconSpacing: Spacing.xSmall
        )
        XCTAssertEqual(short.restingHeight, ZebraLayout.controlHeight)
    }

    /// Focus grows the pill by *scaling*, so it cannot desynchronize the resting heights: the metrics
    /// carry no focus axis at all, and `ButtonAppearance.scale` is the only thing that changes.
    func testFocusDoesNotChangeTheRestingHeight() {
        XCTAssertEqual(ButtonStyleVariant.restingScale, 1)
        XCTAssertGreaterThan(ButtonStyleVariant.focusedAppearance.scale, 1)
        XCTAssertEqual(
            ButtonSizeVariant.large.metrics.restingHeight * ButtonStyleVariant.focusedAppearance.scale,
            66 * ZebraFocus.scaleButton,
            accuracy: 0.0001
        )
    }

    // MARK: - 6b. The loading treatment (added 2026-08-05, S1 device report)

    /// React renders `<Loader className="w-10 h-10 animate-spin mx-auto" />` **instead of** the
    /// children while `isLoading`, and treats `isLoading` as `disabled`
    /// (`ui/button.tsx:155,183-185`). All three of those decisions are values here, not `body` code.
    func testLoadingAppearanceMatchesReactsLoader() {
        let loading = ButtonLoadingAppearance.standard(tint: ZebraColors.textPrimary)

        // `w-10 h-10` = 40 px, which is `Spacing.xxxLarge` on our grid (the two scales agree 1:1).
        XCTAssertEqual(loading.indicatorSize, 40)
        XCTAssertEqual(loading.indicatorSize, Spacing.xxxLarge)
        XCTAssertTrue(loading.hidesLabel, "the spinner replaces the title, it does not join it")
        XCTAssertTrue(loading.blocksActivation, "React: isDisabled = disabled || isLoading")
        XCTAssertEqual(loading.tint, ZebraColors.textPrimary)
    }

    /// The spinner takes the **label's** colour, so a focused loading button inverts exactly as its
    /// text would — one fewer thing to keep in sync by hand.
    func testLoadingIndicatorFollowsTheForegroundIntoEveryState() {
        for variant in ButtonStyleVariant.allCases {
            for (focused, disabled) in [(false, false), (true, false), (false, true)] {
                let appearance = variant.appearance(focused: focused, disabled: disabled)
                XCTAssertEqual(
                    ButtonLoadingAppearance.standard(tint: appearance.foreground).tint,
                    appearance.foreground,
                    "\(variant.rawValue) focused=\(focused) disabled=\(disabled)"
                )
            }
        }

        // Concretely: white-on-grey at rest, black-on-white while focused.
        XCTAssertEqual(
            ButtonLoadingAppearance.standard(
                tint: ButtonStyleVariant.focusedAppearance.foreground
            ).tint,
            ZebraColors.textOnInverted
        )
    }

    /// The loading state must **not** repaint the button as disabled: React keeps the variant classes
    /// and only sets the `disabled` attribute, so the pill stays its own colour while it spins.
    func testLoadingDoesNotBorrowTheDisabledPalette() {
        for variant in ButtonStyleVariant.allCases {
            let resting = variant.appearance(focused: false, disabled: false)
            XCTAssertNotEqual(
                resting.background,
                ZebraColors.controlFillDisabled,
                "\(variant.rawValue): the loading pill keeps its variant fill"
            )
        }
    }

    // MARK: - 7–9. ZebraTextField

    /// §5.7 — unlike the button, the text field genuinely inverts *and* thickens its border.
    func testDefaultTextFieldAppearance() {
        let focused = TextFieldVariant.default.appearance(focused: true)
        XCTAssertEqual(focused.borderWidth, ZebraFocus.controlBorderWidth)
        XCTAssertEqual(focused.borderWidth, 2)
        XCTAssertEqual(focused.borderColor, .white)
        XCTAssertEqual(focused.background, ZebraColors.invertedFill)
        XCTAssertEqual(focused.foreground, ZebraColors.textOnInverted)

        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        // Resting was React's `gray800 @ 0.5` fill / `gray600` 1 pt stroke; the shipped field is a
        // white @ 0.07 wash inside a white @ 0.2 stroke at 1.5 pt
        // (`CustomTextField.swift:121,142`).
        let resting = TextFieldVariant.default.appearance(focused: false)
        XCTAssertEqual(resting.borderWidth, 1.5, "was 1")
        XCTAssertEqual(resting.borderWidth, ZebraTextField.restingBorderWidth)
        XCTAssertEqual(resting.borderColor, Color.white.opacity(0.2))
        XCTAssertEqual(resting.background, Color.white.opacity(0.07))
        XCTAssertEqual(ZebraTextField.restingFillOpacity, 0.07)
        XCTAssertEqual(ZebraTextField.restingBorderOpacity, 0.2)
        XCTAssertNotEqual(resting.background, ZebraColors.gray800.opacity(0.5), "T1.5f overturned it")
        XCTAssertEqual(resting.foreground, ZebraColors.textPrimary)
    }

    /// §5.8 — the `.outline` focus ring.
    ///
    /// The **width** is asserted against `ZebraFocus.ringWidth`, as the spec requires. The
    /// **opacity** cannot be: `ZebraFocus.ringOpacity` is 0.4 (`ring-white/40`, the plan card),
    /// whereas the input's ring is `ring-white/20`. Spec §3.4 is authoritative → 0.2, kept as
    /// `ZebraTextField.ringOpacity`. Discrepancy recorded in spec §6.
    func testOutlineTextFieldRing() {
        let focused = TextFieldVariant.outline.appearance(focused: true)
        XCTAssertEqual(focused.ringWidth, ZebraFocus.ringWidth)
        XCTAssertEqual(focused.ringColor, Color.white.opacity(ZebraTextField.ringOpacity))
        XCTAssertEqual(ZebraTextField.ringOpacity, 0.2)
        XCTAssertNotEqual(
            ZebraTextField.ringOpacity,
            ZebraFocus.ringOpacity,
            "the input ring (0.2) and the plan-card ring (0.4) really do differ — see spec §6"
        )
        XCTAssertEqual(focused.background, .clear)

        let resting = TextFieldVariant.outline.appearance(focused: false)
        XCTAssertNil(resting.ringColor)
        XCTAssertEqual(resting.ringWidth, 0)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// §5.9 — one field, every size. Was React's 48/48/66 height ramp with a 14/16/36 type ramp; the
    /// shipping app has a single field at 66 pt / radius 12 / 25 medium / 24 pt pad
    /// (`CustomTextField.swift:120,135-139`).
    func testTextFieldSizeMetrics() {
        for size in TextFieldSizeVariant.allCases {
            let metrics = size.metrics
            XCTAssertEqual(metrics.height, ZebraLayout.inputHeight, size.rawValue)
            XCTAssertEqual(metrics.height, 66, size.rawValue)
            XCTAssertEqual(metrics.textStyle, ZebraTypography.field, size.rawValue)
            XCTAssertEqual(metrics.textStyle.size, 25, size.rawValue)
            XCTAssertEqual(metrics.cornerRadius, CornerRadius.large, size.rawValue)
            XCTAssertEqual(metrics.cornerRadius, 12, size.rawValue)
            XCTAssertEqual(metrics.horizontalPadding, Spacing.xLarge, size.rawValue)
            XCTAssertEqual(metrics.horizontalPadding, 24, size.rawValue)
        }
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// **Replaces `testTextFieldSizesStayOrdered`.** That test required the three sizes to be
    /// distinguishable and ascending, which was React's ramp. The shipping app has one field, so the
    /// invariant inverts: the three sizes must be *identical*, or a caller's choice of `.small` vs
    /// `.large` silently changes a control that the app renders one way.
    ///
    /// The enum itself is deliberately kept — it is public API `FeatureAuth` and the gallery already
    /// spell, and it is where a second field would land. T1.5f §7.
    func testEveryTextFieldSizeIsTheOneShippedField() {
        let all = TextFieldSizeVariant.allCases.map(\.metrics)
        for metrics in all {
            XCTAssertEqual(metrics, TextFieldMetrics.shipped)
        }
        XCTAssertEqual(Set(all.map(\.height)).count, 1)
        XCTAssertEqual(all.count, 3, "the size axis survives even though it no longer varies")
    }

    /// T1.5c §5.2 — the single-radius guarantee.
    ///
    /// The T1.5a defect was two nested shapes with two different radii (ours, plus the one tvOS's
    /// own `TextField` container draws). The structural fix is that there is exactly **one** radius
    /// constant, `ZebraTextField.cornerRadius`, that every size's metrics read and that the view's
    /// single `shape(cornerRadius:)` factory consumes — so a second radius cannot be introduced
    /// without changing this test.
    func testTextFieldHasExactlyOneCornerRadius() {
        let radii = Set(TextFieldSizeVariant.allCases.map(\.metrics.cornerRadius))
        XCTAssertEqual(radii.count, 1, "a Zebra text field must never render two radii")
        XCTAssertEqual(radii.first, ZebraTextField.cornerRadius)
        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        XCTAssertEqual(ZebraTextField.cornerRadius, CornerRadius.large, "was CornerRadius.medium (8)")
        XCTAssertEqual(ZebraTextField.cornerRadius, 12)
    }

    /// T1.5d §3 — **nothing the focused field draws may leave the field's own bounds.**
    ///
    /// The owner's defect was a system plate laid outside the control; the structural half of that
    /// fix (a custom `ButtonStyle` instead of `.plain`) lives in a `body` and cannot be asserted
    /// here. The half that *is* a value is where the two strokes sit, and T1.5a had the ring at a
    /// **negative** inset — a CSS ring paints outside the border box, so the overlay was padded by
    /// `-(border + ring) / 2` and bled 2 pt over its neighbours. That must never come back, for
    /// either stroke, in any variant or state.
    func testFocusedTextFieldDrawsInsideItsOwnBounds() {
        for variant in TextFieldVariant.allCases {
            for focused in [false, true] {
                let appearance = variant.appearance(focused: focused)
                let context = "\(variant.rawValue) focused=\(focused)"
                XCTAssertGreaterThanOrEqual(
                    ZebraTextField.ringInset(for: appearance), 0,
                    "\(context) — the ring must stay inside the field"
                )
                XCTAssertGreaterThanOrEqual(
                    ZebraTextField.borderInset(for: appearance), 0,
                    "\(context) — the border must stay inside the field"
                )
            }
        }
    }

    /// T1.5a §3.4 wants the ring *outside* the border; T1.5d §3 wants everything inside the field.
    /// Both hold because the strokes stack inward from the edge: ring `0 ..< 2`, border `2 ..< 4`.
    func testOutlineRingSitsJustOutsideTheBorderAndInsideTheField() {
        let focused = TextFieldVariant.outline.appearance(focused: true)
        XCTAssertEqual(ZebraTextField.ringInset(for: focused), 0)
        XCTAssertEqual(ZebraTextField.borderInset(for: focused), focused.ringWidth)
        XCTAssertEqual(ZebraTextField.borderInset(for: focused), 2)

        // The ring's band ends exactly where the border's begins: adjacent, never overlapping.
        XCTAssertEqual(
            ZebraTextField.ringInset(for: focused) + focused.ringWidth,
            ZebraTextField.borderInset(for: focused)
        )

        // Together they stay well inside the shortest field (48 pt) — 4 pt per side, not 4 pt out.
        XCTAssertLessThan(
            ZebraTextField.borderInset(for: focused) + focused.borderWidth,
            TextFieldSizeVariant.small.metrics.height / 2
        )
    }

    /// Ringless states are a single stroke flush with the edge — the border does not step inward
    /// when there is nothing outside it to make room for.
    func testRinglessTextFieldStatesDrawOneFlushBorder() {
        let ringless = [
            TextFieldVariant.outline.appearance(focused: false),
            TextFieldVariant.default.appearance(focused: false),
            TextFieldVariant.default.appearance(focused: true)
        ]
        for appearance in ringless {
            XCTAssertNil(appearance.ringColor)
            XCTAssertEqual(ZebraTextField.borderInset(for: appearance), 0)
            XCTAssertEqual(ZebraTextField.ringInset(for: appearance), 0)
        }
    }

    /// T1.5c — the secure field paints its own bullets on tvOS (the chrome is a `Button` label,
    /// not a `SecureField`), so the substitution character is part of the component's contract.
    func testSecureFieldBulletIsStable() {
        XCTAssertEqual(ZebraTextField.secureBullet, "●")
    }

    /// React's `placeholder:text-muted-foreground` names an undefined color and paints nothing
    /// (`REACT_DESIGN_DEBT.md` §2). We use a real one rather than porting the no-op.
    func testPlaceholderUsesARealColor() {
        for variant in TextFieldVariant.allCases {
            for focused in [false, true] {
                XCTAssertEqual(
                    variant.appearance(focused: focused).placeholderColor,
                    ZebraColors.textTertiary,
                    "\(variant.rawValue) focused=\(focused)"
                )
            }
        }
    }

    // MARK: - 10. ZebraCard

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// §5.10, re-pinned by T1.5f §4.3 to the shipped modal card (`ErrorModalView.swift:79-87`).
    /// React's `legacy-blur` recipe — r32, 1 pt white @ 0.2, `shadow-lg`, a white @ 0.1 wash — is
    /// now web debt.
    func testCardAppearance() {
        let appearance = ZebraCardAppearance.standard()
        XCTAssertEqual(appearance.cornerRadius, CornerRadius.xxxLarge, "was xxxxLarge (32)")
        XCTAssertEqual(appearance.cornerRadius, 24)
        XCTAssertEqual(appearance.borderColor, Color.white.opacity(0.3), "was 0.2")
        XCTAssertEqual(ZebraCardAppearance.borderOpacity, 0.3)
        XCTAssertEqual(appearance.borderWidth, 2, "was 1")
        XCTAssertEqual(appearance.shadow, ZebraShadow.modal, "was ZebraShadow.large")
        XCTAssertEqual(appearance.padding, Spacing.xLarge)
        XCTAssertEqual(appearance.padding, 24)
        // The shipped card is a PLAIN material — the white @ 0.1 `legacy-blur` wash is gone.
        XCTAssertEqual(appearance.tint, Color.clear)
        XCTAssertNotEqual(appearance.tint, Color.white.opacity(0.1), "T1.5f dropped the tint")

        XCTAssertEqual(ZebraCard<EmptyView>.fallbackFill, ZebraColors.overlayScrim)
    }

    /// T1.5d §4 — the card's glass flag reports the branch the body actually takes.
    ///
    /// `glassEffect(_:in:)` **is** declared for tvOS in this SDK (`AppleTVSimulator26.5` →
    /// `SwiftUICore`, `@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)`), but the
    /// deployment target is tvOS 18, so the call is runtime-gated. This recomputes the *same*
    /// availability condition `ZebraCard.surface` uses and requires the flag to agree — so the flag
    /// cannot rot into a hardcoded `true` and the two lists cannot drift apart.
    func testCardGlassFlagMatchesAvailability() {
        let platformHasGlass: Bool
        if #available(tvOS 26.0, macOS 26.0, *) {
            platformHasGlass = true
        } else {
            platformHasGlass = false
        }
        XCTAssertEqual(ZebraCardAppearance.usesNativeGlass, platformHasGlass)
    }

    /// The card and the toast must never disagree about whether this platform has glass: they gate
    /// on one condition, so one answer. A modal on glass over a toast on material would be a bug.
    func testCardAndToastAgreeOnGlassAvailability() {
        XCTAssertEqual(ZebraCardAppearance.usesNativeGlass, ZebraToastAppearance.usesNativeGlass)
    }

    /// Glass replaces the **fill only**. Every other value describing the modal surface — radius,
    /// border, shadow, padding — is asserted again here, independent of which path renders, so the
    /// swap cannot silently alter the surface 25 React modal/step files map onto.
    ///
    /// The fallback tint is asserted too: spec §4 says tvOS 18–25 keeps exactly the pre-T1.5d
    /// rendering, so it may not be "cleaned up" now that glass supplies its own tint.
    func testCardVisualContractIsUnchangedByTheGlassSwap() {
        for padding in [Spacing.xLarge, Spacing.large] {
            // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
            let appearance = ZebraCardAppearance.standard(padding: padding)
            XCTAssertEqual(appearance.cornerRadius, 24)
            XCTAssertEqual(appearance.borderColor, Color.white.opacity(0.3))
            XCTAssertEqual(appearance.borderWidth, 2)
            XCTAssertEqual(appearance.shadow, ZebraShadow.modal)
            XCTAssertEqual(appearance.padding, padding)
            XCTAssertEqual(appearance.tint, Color.clear)
        }

        // The documented opaque escape hatch survives the swap (spec §4).
        XCTAssertEqual(ZebraCard<EmptyView>.fallbackFill, ZebraColors.overlayScrim)
    }

    /// T1.5e — on the glass path the card draws **no** hairline of its own; on the fallback it does.
    ///
    /// Owner: *"better that only the glass remains."* T1.5d §7.2 flagged the doubled rim (glass has
    /// its own specular edge) and left the call to the owner; this is the call. The flag is derived
    /// from `usesNativeGlass`, so the two can never disagree about which branch is rendering, and
    /// the availability condition is recomputed here for the same reason `usesNativeGlass` is: so a
    /// hardcoded answer cannot rot in.
    func testCardDrawsItsOwnBorderOnlyOnTheFallbackPath() {
        let platformHasGlass: Bool
        if #available(tvOS 26.0, macOS 26.0, *) {
            platformHasGlass = true
        } else {
            platformHasGlass = false
        }
        XCTAssertEqual(ZebraCardAppearance.drawsOwnBorder, !platformHasGlass)
        XCTAssertEqual(ZebraCardAppearance.drawsOwnBorder, !ZebraCardAppearance.usesNativeGlass)

        // ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
        // The values describe the fallback. T1.5f changed *what* it draws (2 pt white @ 0.3, the
        // shipped stroke) but not *who* draws it, which is what this flag is about.
        let appearance = ZebraCardAppearance.standard()
        XCTAssertEqual(appearance.borderColor, Color.white.opacity(0.3))
        XCTAssertEqual(appearance.borderWidth, 2)
    }

    /// The toast is **not** part of the T1.5e edge change: the owner asked for it to be left alone.
    ///
    /// It keeps its 1 pt white @ 0.2 hairline on *both* paths, so unlike the card its border does
    /// not depend on `usesNativeGlass`. This test exists so that a later "make the toast match the
    /// card" tidy-up has to argue with a red test first.
    func testToastKeepsItsBorderOnBothPathsUnlikeTheCard() {
        let appearance = ZebraToastAppearance.standard
        XCTAssertEqual(appearance.borderColor, Color.white.opacity(0.2))
        XCTAssertEqual(appearance.borderWidth, 1)
        // ground rule 4: the toast keeps React's 1 pt @ 0.2; the card moved to 2 pt @ 0.3. That is
        // an owner decision (ZebraToast is out of T1.5f's scope), not drift.
        XCTAssertNotEqual(appearance.borderWidth, ZebraCardAppearance.standard().borderWidth)
        // The card is the one that changed; the two now legitimately differ on this one point.
        XCTAssertFalse(ZebraCardAppearance.drawsOwnBorder && ZebraCardAppearance.usesNativeGlass)
    }

    /// React `CardTitle` is `leading-none`: line height collapses onto the font size.
    func testCardTextParts() {
        XCTAssertEqual(ZebraCardTitle.textStyle.size, 24)
        XCTAssertEqual(ZebraCardTitle.textStyle.lineHeight, 24)
        XCTAssertEqual(ZebraCardTitle.textStyle.lineSpacing, 0)
        XCTAssertEqual(ZebraCardDescription.textStyle, ZebraTypography.footnote)
        XCTAssertEqual(ZebraCardDescription.color, ZebraColors.textTertiary)
    }

    // MARK: - 11. ZebraToast

    /// §5.11.
    func testToastAppearance() {
        let appearance = ZebraToast.appearance
        XCTAssertEqual(appearance.width, 352)
        XCTAssertEqual(appearance.height, 88)
        // 56 is a literal on purpose: `CornerRadius.giant` is 40 and the scale is not extended
        // for one component (spec §3.7 / §6).
        XCTAssertEqual(appearance.cornerRadius, 56)
        XCTAssertNotEqual(appearance.cornerRadius, CornerRadius.giant)
        XCTAssertEqual(appearance.messageLineLimit, 2)
        XCTAssertEqual(appearance.fill, Color.white.opacity(0.1))
        XCTAssertEqual(appearance.borderColor, Color.white.opacity(0.2))
        XCTAssertEqual(appearance.borderWidth, 1)
        XCTAssertEqual(appearance.horizontalPadding, Spacing.xLarge)
        XCTAssertEqual(appearance.iconDiameter, 24)
        XCTAssertEqual(appearance.iconGlyphSize, 16)
        XCTAssertEqual(appearance.iconSpacing, Spacing.medium)
        XCTAssertEqual(appearance.messageStyle.size, 20)

        XCTAssertEqual(ZebraToast.displayDuration, 5)
        XCTAssertEqual(ZebraToast.slideDuration, 0.3)
    }

    /// T1.5d §4 — the glass flag reports the branch the body actually takes.
    ///
    /// `glassEffect(_:in:)` is declared for tvOS in this SDK
    /// (`AppleTVSimulator26.5` → `SwiftUICore`, `@available(iOS 26.0, macOS 26.0, tvOS 26.0,
    /// watchOS 26.0, *)`), but the deployment target is tvOS 18, so the call is runtime-gated. This
    /// recomputes the *same* availability condition the body uses and requires the flag to agree —
    /// so the flag cannot rot into a hardcoded `true` and the two lists cannot drift apart.
    func testToastGlassFlagMatchesAvailability() {
        let platformHasGlass: Bool
        if #available(tvOS 26.0, macOS 26.0, *) {
            platformHasGlass = true
        } else {
            platformHasGlass = false
        }
        XCTAssertEqual(ZebraToastAppearance.usesNativeGlass, platformHasGlass)
    }

    /// The glass swap must be a **background-only** change: every value that describes the toast's
    /// geometry, chip, type and timing is asserted again here, independent of which path renders.
    ///
    /// The fallback tint and border are asserted too — spec §4 says tvOS 18–25 keeps exactly the
    /// pre-T1.5d rendering, so those values may not be "cleaned up" now that glass supplies its own.
    func testToastVisualContractIsUnchangedByTheGlassSwap() {
        let appearance = ZebraToast.appearance
        XCTAssertEqual(appearance.width, 352)
        XCTAssertEqual(appearance.height, 88)
        XCTAssertEqual(appearance.cornerRadius, 56)
        XCTAssertEqual(appearance.iconDiameter, 24)
        XCTAssertEqual(appearance.iconGlyphSize, 16)
        XCTAssertEqual(appearance.messageStyle.size, 20)
        XCTAssertEqual(appearance.messageStyle.font, .system(size: 20, weight: ZebraTypography.Weight.bold))
        XCTAssertEqual(appearance.messageLineLimit, 2)
        XCTAssertEqual(ZebraToast.displayDuration, 5)
        XCTAssertEqual(ZebraToast.slideDuration, 0.3)

        // Fallback-only values — still required for tvOS 18–25.
        XCTAssertEqual(appearance.fill, Color.white.opacity(0.1))
        XCTAssertEqual(appearance.borderColor, Color.white.opacity(0.2))
        XCTAssertEqual(appearance.borderWidth, 1)
    }

    // MARK: - 12. ZebraModal geometry

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// §5.12, re-pinned by T1.5f §4.3. Widths are **screen fractions** now, not React's fixed
    /// `max-w-5xl` / `max-w-6xl` point values, because the shipped modals size off a
    /// `GeometryReader`. The backdrop is a plain material at 0.7, not black at 0.8.
    func testModalWidthsAreScreenFractions() {
        XCTAssertEqual(ZebraModalStyle.Width.medium.fraction, 0.6)
        XCTAssertEqual(ZebraModalStyle.Width.large.fraction, 0.7)
        XCTAssertLessThan(ZebraModalStyle.Width.medium.fraction, ZebraModalStyle.Width.large.fraction)

        // Every fraction is a fraction — a stray point value here would silently make a modal 1024x
        // its container.
        for width in ZebraModalStyle.Width.allCases {
            XCTAssertGreaterThan(width.fraction, 0, "\(width)")
            XCTAssertLessThanOrEqual(width.fraction, 1, "\(width)")
        }

        // Resolved against a real container.
        XCTAssertEqual(ZebraModalStyle.Width.medium.points(inWidth: 1000), 600)
        XCTAssertEqual(ZebraModalStyle.Width.large.points(inWidth: 1000), 700)

        // `points` is the 1920-pt convenience the fraction-less callers keep. Values MOVED with the
        // switch: medium 1024 → 1152, large 1152 → 1344. T1.5f §7.
        XCTAssertEqual(ZebraModalStyle.referenceScreenWidth, 1920)
        XCTAssertEqual(ZebraModalStyle.Width.medium.points, 1152)
        XCTAssertEqual(ZebraModalStyle.Width.large.points, 1344)

        XCTAssertEqual(ZebraModalStyle.defaultScrimOpacity, 0.7, "was 0.8, and was black not material")
        XCTAssertEqual(ZebraModalStyle.defaultAutofocusDelay, .milliseconds(50))
    }

    // MARK: - 16. ZebraModal animation

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// §5.16, **rewritten by T1.5f §4.3.** The old test pinned T1.5a's restored-but-small fade +
    /// 2 % scale (`enterDuration` 0.2, `enterScale` 0.98) and forbade "a spring or a slide". The
    /// shipping app turned out to have exactly that: the card rises from the bottom on
    /// `interpolatingSpring(170, 15)` (`AnimatedModalView.swift:36-60`). React's instant pop remains
    /// a webOS workaround either way, so the restoration stands — it is the *shape* that changed.
    func testModalEntranceIsTheShippedSpringSlide() {
        XCTAssertEqual(ZebraModalStyle.enterAnimation, ZebraMotion.springModal)
        XCTAssertEqual(
            ZebraModalStyle.enterAnimation,
            Animation.interpolatingSpring(stiffness: 170, damping: 15)
        )

        // The exit is ours, not the shipped view's — `AnimatedModalView` only animates in.
        XCTAssertEqual(ZebraModalStyle.exitDuration, ZebraMotion.durationFast)
        XCTAssertEqual(ZebraModalStyle.exitDuration, 0.15)
        XCTAssertEqual(
            ZebraModalStyle.exitAnimation,
            ZebraMotion.curveSmoothOut(duration: ZebraModalStyle.exitDuration)
        )
        XCTAssertNotEqual(ZebraModalStyle.enterAnimation, ZebraModalStyle.exitAnimation)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// The brand-header slot T1.5f §4.3 added (`AnimatedModalView.swift:53-76`).
    func testModalBrandHeaderConstants() {
        XCTAssertEqual(ZebraModalStyle.brandTitle, "IPTV zebra")
        XCTAssertEqual(ZebraModalStyle.brandHeaderPadding, 60)
        XCTAssertEqual(ZebraModalStyle.brandHeaderSpacing, Spacing.medium)
        XCTAssertEqual(ZebraModalStyle.brandHeaderSpacing, 16)
        XCTAssertEqual(ZebraModalStyle.brandLogoWidthFraction, 0.025)
        XCTAssertEqual(ZebraTypography.brandWordmark.size, 32)
        XCTAssertEqual(
            ZebraTypography.brandWordmark.font,
            Font.system(size: 32, weight: ZebraTypography.Weight.bold)
        )
    }

    // MARK: - FocusGlow

    /// §3.1 — the colour still comes from `ZebraFocus`, and the dead second shadow layer is still
    /// not ported. `fadeDuration` became `animation` in T1.5f (a duration cannot express a spring).
    func testFocusGlowAppearanceComesFromTokens() {
        let appearance = FocusGlowAppearance.standard(cornerRadius: CornerRadius.xxxLarge)
        XCTAssertEqual(appearance.color, ZebraFocus.glowColor)
        XCTAssertEqual(
            appearance.animation,
            Animation.easeInOut(duration: ZebraFocus.glowFadeDuration)
        )
        XCTAssertEqual(appearance.cornerRadius, CornerRadius.xxxLarge)

        // A control has no hairline: that is the card's outline, not every focusable thing's.
        XCTAssertFalse(appearance.drawsHairline)
        XCTAssertEqual(appearance.hairlineColor, Color.clear)
        XCTAssertEqual(appearance.hairlineWidth(focused: false), 0)
        XCTAssertEqual(appearance.hairlineWidth(focused: true), 0)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// T1.5f §4.5 — the card flavour adds the shipped hairline (white @ 0.1, 1 → 4 pt) and rides the
    /// card spring rather than an independent 0.1 s fade, so the halo grows with the frame.
    func testFocusGlowCardFlavourAddsTheShippedHairline() {
        let card = FocusGlowAppearance.card(cornerRadius: CornerRadius.xxLarge)

        XCTAssertTrue(card.drawsHairline)
        XCTAssertEqual(card.hairlineColor, ZebraFocus.hairlineColor)
        XCTAssertEqual(card.hairlineColor, Color.white.opacity(0.1))
        XCTAssertEqual(card.hairlineWidth(focused: false), 1)
        XCTAssertEqual(card.hairlineWidth(focused: true), 4)
        XCTAssertGreaterThan(
            card.hairlineWidth(focused: true),
            card.hairlineWidth(focused: false),
            "the outline THICKENS on focus — it does not appear"
        )

        XCTAssertEqual(card.animation, ZebraMotion.springCard)
        XCTAssertNotEqual(
            card.animation,
            FocusGlowAppearance.standard(cornerRadius: CornerRadius.xxLarge).animation
        )

        // The halo itself is unchanged — only the hairline and the timing are new.
        let control = FocusGlowAppearance.standard(cornerRadius: CornerRadius.xxLarge)
        XCTAssertEqual(card.color, control.color)
        XCTAssertEqual(card.lineWidth, control.lineWidth)
        XCTAssertEqual(card.blurRadius, control.blurRadius)
    }

    /// T1.5c §3.5 — the geometry is the shipping tvOS card halo
    /// (`appleApp-tvOS/Components/ButtonStyles/FocusableCardButtonStyle.swift`), not T1.5a's
    /// blurred-`strokeBorder` reading of the CSS. Both numbers deliberately disagree with
    /// `ZebraFocus`; the working implementation wins (spec §6), so this pins the disagreement
    /// rather than papering over it. Same pattern as `ZebraTextField.ringOpacity` above.
    func testFocusGlowGeometryIsTheShippingTVOSHalo() {
        let appearance = FocusGlowAppearance.standard(cornerRadius: CornerRadius.xxxLarge)

        XCTAssertEqual(appearance.lineWidth, FocusGlow.strokeWidth)
        XCTAssertEqual(FocusGlow.strokeWidth, 10)
        XCTAssertNotEqual(
            FocusGlow.strokeWidth,
            ZebraFocus.glowSpread,
            "CSS's 2 pt is a *spread*; a 2 pt stroke smeared over 10 pt is invisible — see spec §6"
        )

        XCTAssertEqual(appearance.blurRadius, FocusGlow.blurRadius)
        XCTAssertEqual(FocusGlow.blurRadius, 10.3, accuracy: 0.0001)
        XCTAssertNotEqual(
            FocusGlow.blurRadius,
            ZebraFocus.glowBlur,
            "CSS blur is 2x the Gaussian sigma, SwiftUI's is ~1x — 10.3 ≈ 20 / 2, see spec §6"
        )

        // The clip only has something to remove because the stroke is centred and wide.
        XCTAssertGreaterThan(FocusGlow.strokeWidth, 0)
    }

    /// The modal's Back handler bails when *any* Zebra text field in the subtree is editing —
    /// React's `useModalBackButton` INPUT/TEXTAREA/contenteditable exemption.
    func testTextEditingPreferenceIsAnyChildEditing() {
        var value = false
        ZebraTextEditingPreferenceKey.reduce(value: &value) { false }
        XCTAssertFalse(value)
        ZebraTextEditingPreferenceKey.reduce(value: &value) { true }
        XCTAssertTrue(value)
        // Once true, a later non-editing sibling must not clear it.
        ZebraTextEditingPreferenceKey.reduce(value: &value) { false }
        XCTAssertTrue(value)
        XCTAssertFalse(ZebraTextEditingPreferenceKey.defaultValue)
    }
}
