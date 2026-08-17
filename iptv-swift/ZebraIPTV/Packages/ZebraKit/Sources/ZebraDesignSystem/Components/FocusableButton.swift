import SwiftUI

// MARK: - Variants

/// React `ui/button.tsx` variants, restricted to the five the app actually uses.
public enum ButtonStyleVariant: String, CaseIterable, Sendable {
    case `default`
    /// React keeps `primary` as a separate name but gives it the identical class list.
    case primary
    case ghost
    case link
    case destructive
}

/// React `ui/button.tsx` sizes.
public enum ButtonSizeVariant: String, CaseIterable, Sendable {
    case small
    case medium
    case large
    case icon
}

// MARK: - Appearance (the testable value)

/// Everything the button's `body` needs to know about color. Pure, per T1.5a §2.
public struct ButtonAppearance: Equatable, Sendable {
    public let background: Color
    public let foreground: Color
    public let borderColor: Color
    public let borderWidth: CGFloat
    public let shadow: ZebraShadow?
    /// `ZebraFocus.scaleButton` (1.05) while focused and enabled, `1` otherwise (T1.5f §4.1).
    public let scale: CGFloat
    /// **Bold while focused, `semibold` at rest** — the shipped button swaps weight, not just colour
    /// (`CustomButton.swift:330-345`). The size comes from `ButtonMetrics.textStyle`; this overrides
    /// only the weight, so one 28 pt token serves both states.
    public let fontWeight: Font.Weight

    public init(
        background: Color,
        foreground: Color,
        borderColor: Color,
        borderWidth: CGFloat,
        shadow: ZebraShadow?,
        scale: CGFloat,
        fontWeight: Font.Weight
    ) {
        self.background = background
        self.foreground = foreground
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.shadow = shadow
        self.scale = scale
        self.fontWeight = fontWeight
    }
}

/// Everything the button's `body` needs to know about geometry and type. Pure, per T1.5a §2.
public struct ButtonMetrics: Equatable, Sendable {
    public let horizontalPadding: CGFloat
    /// The vertical inset **inside** `minHeight`, not an addition to it — see
    /// `ZebraLayout.ButtonPadding.vertical`.
    public let verticalPadding: CGFloat
    /// **The floor on the pill's height: `ZebraLayout.controlHeight` (66) for every text size.**
    ///
    /// A *minimum*, deliberately, exactly as `TextFieldMetrics.height` is: a two-line or
    /// oversized-glyph label may grow the pill, but nothing may make it shorter than the text field
    /// standing next to it (owner report, 2026-08-05). With the shipped label
    /// (`buttonLabel`, 34 pt line) and `ButtonPadding.vertical` (16) the content measures exactly 66,
    /// so at rest the floor *is* the height.
    ///
    /// `nil` for `.icon` only: that one is a square sized by its glyph, and pinning it to 66 tall
    /// without also pinning 66 wide would just make it a rectangle. Noted in T1.5f §7.
    public let minHeight: CGFloat?
    public let textStyle: ZebraTextStyle
    /// Every button in React is `rounded-full`.
    public let cornerRadius: CGFloat
    /// React's `space-x-2` between a leading icon and its label.
    public let iconSpacing: CGFloat

    public init(
        horizontalPadding: CGFloat,
        verticalPadding: CGFloat,
        minHeight: CGFloat? = ZebraLayout.controlHeight,
        textStyle: ZebraTextStyle,
        cornerRadius: CGFloat,
        iconSpacing: CGFloat
    ) {
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.minHeight = minHeight
        self.textStyle = textStyle
        self.cornerRadius = cornerRadius
        self.iconSpacing = iconSpacing
    }

    /// **The height an unfocused, single-line button occupies** — the value the owner's "same height
    /// as an unfocused button" is measured against, and the one the tests pin to
    /// `TextFieldMetrics.height`.
    ///
    /// The label's line box plus its insets, floored at `minHeight`. Focus does not appear here: it
    /// multiplies this by `ZebraFocus.scaleButton` without changing the layout.
    public var restingHeight: CGFloat {
        max(minHeight ?? 0, textStyle.lineHeight + 2 * verticalPadding)
    }
}

/// The loading treatment: React swaps the **label** for a spinner rather than adding one beside it.
///
/// `ui/button.tsx:183-185` renders `<Loader className="w-10 h-10 animate-spin mx-auto" />` when
/// `isLoading`, and `{!isLoading && children}` — so the title is *gone*, not dimmed — while
/// `isDisabled = disabled || isLoading` (`:155`) makes the button unpressable and
/// `data-focusable="false"` takes it out of spatial navigation entirely.
///
/// Pure value, per the T1.5a §2 testability rule: the `body` only applies it.
public struct ButtonLoadingAppearance: Equatable, Sendable {
    /// **40** — React's `w-10 h-10`, which is `Spacing.xxxLarge` on our 4-pt scale (the two grids
    /// agree 1:1, see `Spacing`). One size at every `ButtonSizeVariant`, as in React.
    public let indicatorSize: CGFloat
    /// The spinner takes the **label's** color, so it inverts on focus exactly as the text does.
    public let tint: Color
    /// `true` — the label is replaced, not accompanied.
    public let hidesLabel: Bool
    /// `true` — React's `isDisabled = disabled || isLoading`: not pressable, and on tvOS therefore
    /// not focusable either.
    public let blocksActivation: Bool

    public init(indicatorSize: CGFloat, tint: Color, hidesLabel: Bool, blocksActivation: Bool) {
        self.indicatorSize = indicatorSize
        self.tint = tint
        self.hidesLabel = hidesLabel
        self.blocksActivation = blocksActivation
    }

    /// The one loading treatment every variant and size shares.
    public static func standard(tint: Color) -> ButtonLoadingAppearance {
        ButtonLoadingAppearance(
            indicatorSize: Spacing.xxxLarge,
            tint: tint,
            hidesLabel: true,
            blocksActivation: true
        )
    }
}

public extension ButtonStyleVariant {
    /// The button's colors for a given interactive state.
    ///
    /// **`focused` is the only interactive state that matters on TV** — there is no hover, and
    /// React's `:hover` rules are unreachable on webOS too.
    ///
    /// ## T1.5f — the shipped `CustomButton` look (ground rule 4)
    ///
    /// The focused treatment is **the same for every variant**, because the shipping app's
    /// `CustomButton` decides it once, ahead of the variant switch (`CustomButton.swift:307-311`,
    /// `:330-345`): white fill, black text, **bold**, `ZebraFocus.scaleButton` (1.05) and
    /// `ZebraShadow.focusedControl`. Only the *resting* appearance varies.
    ///
    /// ⚠️ **This overturns T1.5a's "buttons never scale" pin.** That pin reproduced a React bug —
    /// `scale-smooth` reads `--tw-scale-x/y`, which no `scale-N` class ever sets on a button, so the
    /// web's focused button only inverts. Under ground rule 4 the shipped tvOS scale wins; the
    /// web-side fix is now recorded in `refactor-flow/REACT_DESIGN_DEBT.md` §4. Do not re-pin
    /// `scale == 1` for the focused state.
    ///
    /// Focused buttons also draw **no border**: the shipped button is a bare `Capsule` fill
    /// (`:299-303`). `.ghost`'s resting hairline survives as the only stroke left in this file.
    func appearance(focused: Bool, disabled: Bool) -> ButtonAppearance {
        // Disabled short-circuits every variant: React's `disabled:` classes override the
        // variant classes, and a disabled button is not focusable at all on tvOS. The shipping app
        // agrees — `.disabled` is excluded from the scale, shadow and bold branches alike.
        if disabled {
            return ButtonAppearance(
                background: ZebraColors.controlFillDisabled,
                foreground: ZebraColors.textTertiary,
                borderColor: .clear,
                borderWidth: 0,
                shadow: nil,
                scale: Self.restingScale,
                fontWeight: Self.restingWeight
            )
        }

        if focused {
            return Self.focusedAppearance
        }

        switch self {
        case .default, .primary:
            return ButtonAppearance(
                background: ZebraColors.controlFill,
                foreground: ZebraColors.textPrimary,
                borderColor: .clear,
                borderWidth: 0,
                shadow: nil,
                scale: Self.restingScale,
                fontWeight: Self.restingWeight
            )

        case .ghost:
            return ButtonAppearance(
                background: .clear,
                foreground: ZebraColors.textPrimary,
                borderColor: .white.opacity(0.2),
                borderWidth: Self.borderWidth,
                shadow: nil,
                scale: Self.restingScale,
                fontWeight: Self.restingWeight
            )

        case .link:
            return ButtonAppearance(
                background: .clear,
                foreground: ZebraColors.textPrimary,
                borderColor: .clear,
                borderWidth: 0,
                shadow: nil,
                scale: Self.restingScale,
                fontWeight: Self.restingWeight
            )

        case .destructive:
            return ButtonAppearance(
                // The shipped destructive fill, reproduced with both of its alphas:
                // `error90` is `#FF453A` @ 0.9, and the style paints *that* at 0.2
                // (`CustomButton.swift:295`). White text, not red — the fill carries the meaning.
                background: ZebraColors.destructiveFill
                    .opacity(Self.destructiveFillAlpha)
                    .opacity(Self.destructiveDrawAlpha),
                foreground: ZebraColors.textPrimary,
                borderColor: .clear,
                borderWidth: 0,
                shadow: nil,
                scale: Self.restingScale,
                fontWeight: Self.restingWeight
            )
        }
    }

    /// The one focused appearance every variant shares. See `appearance(focused:disabled:)`.
    static var focusedAppearance: ButtonAppearance {
        ButtonAppearance(
            background: ZebraColors.invertedFill,
            foreground: ZebraColors.textOnInverted,
            borderColor: .clear,
            borderWidth: 0,
            shadow: .focusedControl,
            scale: ZebraFocus.scaleButton,
            fontWeight: focusedWeight
        )
    }

    /// Unfocused and disabled buttons sit at their natural size.
    static var restingScale: CGFloat { 1.0 }

    /// `CustomButton.swift:344` — the default arm of `fontWeight(isFocused:)`.
    static var restingWeight: Font.Weight { ZebraTypography.Weight.semibold }
    /// `CustomButton.swift:333` — bold whenever focused and not disabled.
    static var focusedWeight: Font.Weight { ZebraTypography.Weight.bold }

    /// `error90`'s own alpha (`ZebraIPTVExtensions.swift:165`).
    static var destructiveFillAlpha: Double { 0.9 }
    /// The further alpha the destructive style paints it at (`CustomButton.swift:295`).
    static var destructiveDrawAlpha: Double { 0.2 }

    /// React's `border` utility is 1 px. Only `.ghost`'s resting hairline still uses it — the
    /// shipped button has no stroke in any state.
    static var borderWidth: CGFloat { 1 }
}

public extension ButtonSizeVariant {
    /// Padding, height and radius per size. **Only the horizontal padding still varies**
    /// (T1.5f §4.1, plus the 2026-08-05 control-height fix).
    ///
    /// The shipping app has exactly one button, at `ZebraTypography.buttonLabel` (28 semibold), so
    /// every size here reads it: React's 14 / 18 / 20 three-tier ramp had no shipped counterpart and
    /// is now web-only debt.
    ///
    /// The **height** is `ZebraLayout.controlHeight` (66) at every text size, and the vertical inset
    /// is the single `ZebraLayout.ButtonPadding.vertical` that fits inside it — so an unfocused
    /// button is exactly as tall as a `ZebraTextField`, which is what the owner asked for. What is
    /// left of the size axis is horizontal: 12 / 24 / 30.
    ///
    /// `.icon` is React's square icon button: 8 pt all round, and the only size with no height pin
    /// (`ButtonMetrics.minHeight`). `ZebraLayout.ButtonPadding` has no `icon` member (T1.4 shipped
    /// only the three text sizes), so the 8 comes from `Spacing.xSmall` — the same number, from the
    /// spacing scale rather than the button scale.
    var metrics: ButtonMetrics {
        switch self {
        case .small:
            return ButtonMetrics(
                horizontalPadding: ZebraLayout.ButtonPadding.smallHorizontal,
                verticalPadding: ZebraLayout.ButtonPadding.vertical,
                textStyle: ZebraTypography.buttonLabel,
                cornerRadius: CornerRadius.circle,
                iconSpacing: Spacing.xSmall
            )
        case .medium:
            return ButtonMetrics(
                horizontalPadding: ZebraLayout.ButtonPadding.mediumHorizontal,
                verticalPadding: ZebraLayout.ButtonPadding.vertical,
                textStyle: ZebraTypography.buttonLabel,
                cornerRadius: CornerRadius.circle,
                iconSpacing: Spacing.xSmall
            )
        case .large:
            return ButtonMetrics(
                horizontalPadding: ZebraLayout.ButtonPadding.largeHorizontal,
                verticalPadding: ZebraLayout.ButtonPadding.vertical,
                textStyle: ZebraTypography.buttonLabel,
                cornerRadius: CornerRadius.circle,
                iconSpacing: Spacing.xSmall
            )
        case .icon:
            // Square: no label, so the type ramp is only there for a glyph rendered as text — and no
            // `minHeight`, or the square would become a 44 × 66 rectangle.
            return ButtonMetrics(
                horizontalPadding: Spacing.xSmall,
                verticalPadding: Spacing.xSmall,
                minHeight: nil,
                textStyle: ZebraTypography.buttonLabel,
                cornerRadius: CornerRadius.circle,
                iconSpacing: Spacing.xSmall
            )
        }
    }
}

// MARK: - ButtonStyle

/// Applies a `ButtonAppearance` + `ButtonMetrics` to a SwiftUI `Button`.
///
/// Reads `@Environment(\.isFocused)` rather than owning any `@FocusState`: per focus-playbook
/// rule 1, a component never owns screen-level focus.
public struct ZebraButtonStyle: ButtonStyle {
    private let variant: ButtonStyleVariant
    private let size: ButtonSizeVariant
    private let isDisabled: Bool
    private let isLoading: Bool
    private let isFullWidth: Bool

    /// - Parameters:
    ///   - isLoading: swaps the label for a spinner (`ButtonLoadingAppearance`). It does **not**
    ///     switch to the disabled palette: React's loading button keeps its variant colors and only
    ///     stops being pressable, and `FocusableButton` is what stops it.
    ///   - isFullWidth: the pill fills the width offered instead of hugging its label. Off by
    ///     default — a call site opts in, so no existing button moves.
    public init(
        variant: ButtonStyleVariant,
        size: ButtonSizeVariant,
        isDisabled: Bool = false,
        isLoading: Bool = false,
        isFullWidth: Bool = false
    ) {
        self.variant = variant
        self.size = size
        self.isDisabled = isDisabled
        self.isLoading = isLoading
        self.isFullWidth = isFullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        StyleBody(
            configuration: configuration,
            variant: variant,
            size: size,
            isDisabled: isDisabled,
            isLoading: isLoading,
            isFullWidth: isFullWidth
        )
    }

    /// A nested `View` is required so `@Environment` actually tracks changes — property wrappers
    /// declared on the `ButtonStyle` itself are never updated. (It cannot be called `Body`: that
    /// name is `ButtonStyle`'s own associated type.)
    private struct StyleBody: View {
        let configuration: Configuration
        let variant: ButtonStyleVariant
        let size: ButtonSizeVariant
        let isDisabled: Bool
        let isLoading: Bool
        let isFullWidth: Bool

        @Environment(\.isFocused) private var isFocused

        var body: some View {
            let appearance = variant.appearance(focused: isFocused, disabled: isDisabled)
            let metrics = size.metrics
            let shape = RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .circular)

            return content(appearance: appearance)
                .zebraTextStyle(metrics.textStyle)
                // The weight is re-bound after the text style, so `buttonLabel` supplies the size
                // and the appearance supplies bold-on-focus. Order matters: `.fontWeight` only wins
                // if it comes second.
                .fontWeight(appearance.fontWeight)
                .foregroundStyle(appearance.foreground)
                .padding(.horizontal, metrics.horizontalPadding)
                .padding(.vertical, metrics.verticalPadding)
                // Inside the style, and *before* the background: a `.frame` applied to the
                // `FocusableButton` from outside only widens the button's slot — the pill itself
                // keeps hugging its label, which is why the wizard's buttons looked short.
                //
                // `minHeight`, not `height`: the pill must never be shorter than the text field
                // beside it (`ButtonMetrics.minHeight`, owner report 2026-08-05) and must still be
                // free to grow for a label that genuinely needs two lines.
                .frame(maxWidth: isFullWidth ? .infinity : nil, minHeight: metrics.minHeight)
                .background(shape.fill(appearance.background))
                .overlay(shape.strokeBorder(appearance.borderColor, lineWidth: appearance.borderWidth))
                .clipShape(shape)
                .shadow(
                    color: appearance.shadow?.color ?? .clear,
                    radius: appearance.shadow?.radius ?? 0,
                    x: appearance.shadow?.x ?? 0,
                    y: appearance.shadow?.y ?? 0
                )
                // T1.5f: 1.05 while focused. The shadow is applied *before* the scale so the scale
                // grows the shadow with the button, which is the shipped order
                // (`CustomButton.swift:304-310` scales first, then shadows — SwiftUI applies
                // modifiers outward, so shadow-then-scale here is the same composition).
                .scaleEffect(appearance.scale)
                // T1.5f: the shipped button eases every focus change over `controlDuration`.
                // T1.5a had no animation, reproducing React's missing transition — overturned.
                .animation(ZebraMotion.control, value: isFocused)
        }

        /// The spinner **replaces** the label (`ui/button.tsx:183-185`), so the pill keeps a sane
        /// height while loading instead of collapsing onto a bare glyph.
        @ViewBuilder
        private func content(appearance: ButtonAppearance) -> some View {
            if isLoading {
                let loading = ButtonLoadingAppearance.standard(tint: appearance.foreground)
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(loading.tint)
                    .frame(width: loading.indicatorSize, height: loading.indicatorSize)
            } else {
                configuration.label
            }
        }
    }
}

// MARK: - FocusableButton

/// The app's button. A real SwiftUI `Button`, so tvOS gives us the press/lift feedback for free
/// (focus-playbook: prefer real controls over `.focusable()` on a custom view).
///
/// Focused buttons **invert and grow**: white fill, black text, bold, `ZebraFocus.scaleButton`
/// (1.05) and `ZebraShadow.focusedControl`, eased over `ZebraMotion.controlDuration` — the shipped
/// `CustomButton` treatment. See `ButtonStyleVariant.appearance(focused:disabled:)`; T1.5a's
/// "buttons never scale" React-parity pin was overturned by T1.5f under ground rule 4.
///
/// An **unfocused** button is `ZebraLayout.controlHeight` (66 pt) tall at every text size — the same
/// height as a `ZebraTextField`, per the owner's 2026-08-05 device report. The height was implicit
/// until then (padding + line height, which gave 70 at `.medium` and 79 at `.large`);
/// `ButtonMetrics.minHeight` / `restingHeight` make it explicit and testable.
public struct FocusableButton<Label: View>: View {
    private let variant: ButtonStyleVariant
    private let size: ButtonSizeVariant
    private let isEnabled: Bool
    private let isLoading: Bool
    private let isFullWidth: Bool
    private let action: () -> Void
    private let label: Label

    /// - Parameters:
    ///   - isLoading: shows a spinner **in place of** the label and stops the button responding, the
    ///     way React's `Button` does (`ButtonLoadingAppearance`). The colors stay the variant's.
    ///   - isFullWidth: the pill fills the width it is offered rather than hugging its label. Off by
    ///     default: filling is a *layout* decision, so the screen opts in (React does the same, with
    ///     a `w-[98%]` class per call site rather than in the component).
    public init(
        variant: ButtonStyleVariant = .default,
        size: ButtonSizeVariant = .medium,
        isEnabled: Bool = true,
        isLoading: Bool = false,
        isFullWidth: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.variant = variant
        self.size = size
        self.isEnabled = isEnabled
        self.isLoading = isLoading
        self.isFullWidth = isFullWidth
        self.action = action
        self.label = label()
    }

    public var body: some View {
        Button(action: action) { label }
            .buttonStyle(
                ZebraButtonStyle(
                    variant: variant,
                    size: size,
                    isDisabled: !isEnabled,
                    isLoading: isLoading,
                    isFullWidth: isFullWidth
                )
            )
            // A disabled button is not focusable on tvOS — which is exactly React's
            // `disabled` + `focusable: false` pairing. `isLoading` joins it because React's
            // `isDisabled = disabled || isLoading` does: a button mid-request cannot be pressed
            // again, which is the other half of "Resend Link has no loading state".
            .disabled(!isEnabled || isLoading)
    }
}

public extension FocusableButton where Label == ButtonLabel {
    /// Convenience for the overwhelmingly common "optional SF Symbol + title" label.
    init(
        _ title: String,
        systemImage: String? = nil,
        variant: ButtonStyleVariant = .default,
        size: ButtonSizeVariant = .medium,
        isEnabled: Bool = true,
        isLoading: Bool = false,
        isFullWidth: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(
            variant: variant,
            size: size,
            isEnabled: isEnabled,
            isLoading: isLoading,
            isFullWidth: isFullWidth,
            action: action
        ) {
            ButtonLabel(title: title, systemImage: systemImage, spacing: size.metrics.iconSpacing)
        }
    }
}

/// Icon + title laid out with React's `space-x-2`.
public struct ButtonLabel: View {
    private let title: String
    private let systemImage: String?
    private let spacing: CGFloat

    public init(title: String, systemImage: String?, spacing: CGFloat = Spacing.xSmall) {
        self.title = title
        self.systemImage = systemImage
        self.spacing = spacing
    }

    public var body: some View {
        HStack(spacing: spacing) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title)
        }
    }
}
