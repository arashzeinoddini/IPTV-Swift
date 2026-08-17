import SwiftUI
import ZebraDesignSystem

/// The two pill buttons on `LoginScreen`.
///
/// ## Where the metrics come from
///
/// **`appleApp-tvOS/Components/Common/CustomButton.swift`, style `.normal`** — the button the
/// shipping `IntroView` puts on this exact screen (ground rule 4). Lifted rather than imported: the
/// package cannot depend on the app target, and `CustomButton` carries a `Shared`-era API surface
/// (seven booleans, a selection model, a loading spinner) that none of this slice needs.
///
/// | | `CustomButton` `.normal` | here |
/// |---|---|---|
/// | label | 28 pt, semibold → **bold on focus** | same |
/// | padding | 24 horizontal, 18 vertical | same |
/// | shape | `Capsule()` | same |
/// | unfocused | fill `#4d4d4d`, white label | `ZebraColors.controlFill` (`#4f4f4f`, the T1.4b merge of the same value), white label |
/// | focused | fill white, **black** label, `scale 1.05`, shadow `black 0.3 / r15 / y5` | same |
/// | motion | `.easeInOut(0.2)` on focus | same |
/// | overflow | `lineLimit(1)`, `minimumScaleFactor(0.7)` | same |
///
/// The one deliberate change is label alignment: `CustomButton`'s `Text` convenience defaults to
/// `.leading`, and `IntroView` never overrides it, so the shipping intro's labels sit against the
/// left edge of a full-width pill. Both the Figma export and React centre them, and the default
/// reads as incidental rather than chosen. Centred here, recorded in §8.
///
/// The Figma export corroborates the native metrics rather than contradicting them: its pill
/// measures 872 × 66 (focused 902 × 70) against this one's ~69 pt height at the same 28-ish label —
/// the design was clearly drawn from the tvOS app, not from the web.
struct LoginActionButton: View {
    let title: String
    /// The width the pill fills. `IntroView`'s buttons stretch across their column.
    let slotWidth: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(LoginPillButtonStyle())
        .frame(width: slotWidth)
    }
}

/// `CustomButton.ButtonStyle.normal`'s appearance, as a plain `ButtonStyle`.
struct LoginPillButtonStyle: ButtonStyle {

    /// `CustomButton`'s `fontSize(isFocused:)` — 28 for every style except `.keyboard`.
    static let labelSize: CGFloat = 28
    /// `CustomButton`'s `horizontalPadding`.
    static let horizontalPadding: CGFloat = 24
    /// `CustomButton`'s `verticalPadding`.
    static let verticalPadding: CGFloat = 18
    /// `CustomFocusButtonStyle`: `.scaleEffect(… ? 1.05 : 1.0)`.
    static let focusScale: CGFloat = 1.05
    /// `CustomFocusButtonStyle`: `.shadow(color: .black.opacity(0.3), radius: 15, x: 0, y: 5)`.
    static let focusShadow = ZebraShadow(color: .black.opacity(0.3), radius: 15, x: 0, y: 5)
    /// `CustomFocusButtonStyle`: `.animation(.easeInOut(duration: 0.2), value: isFocused)`.
    static let focusAnimation: Animation = .easeInOut(duration: 0.2)
    /// `CustomFocusButtonStyle`: `.minimumScaleFactor(0.7)` on a single line.
    static let minimumScaleFactor: CGFloat = 0.7

    /// What the pill occupies before focus scales it: a 28 pt line box plus 18 pt above and below.
    /// Used by the layout tests, not by `body` — the label sizes the pill.
    static var nominalHeight: CGFloat { (labelSize * 1.2).rounded() + verticalPadding * 2 }

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    /// A nested `View` so `@Environment` actually tracks focus changes — the same reason
    /// `ZebraButtonStyle` nests one.
    private struct StyleBody: View {
        let configuration: Configuration

        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .lineLimit(1)
                .minimumScaleFactor(LoginPillButtonStyle.minimumScaleFactor)
                .font(.system(
                    size: LoginPillButtonStyle.labelSize,
                    weight: isFocused ? ZebraTypography.Weight.bold : ZebraTypography.Weight.semibold
                ))
                .foregroundStyle(isFocused ? ZebraColors.textOnInverted : ZebraColors.textPrimary)
                .padding(.horizontal, LoginPillButtonStyle.horizontalPadding)
                .padding(.vertical, LoginPillButtonStyle.verticalPadding)
                .background(Capsule().fill(isFocused ? ZebraColors.invertedFill : ZebraColors.controlFill))
                .scaleEffect(isFocused ? LoginPillButtonStyle.focusScale : 1)
                .shadow(
                    color: isFocused ? LoginPillButtonStyle.focusShadow.color : .clear,
                    radius: isFocused ? LoginPillButtonStyle.focusShadow.radius : 0,
                    x: 0,
                    y: isFocused ? LoginPillButtonStyle.focusShadow.y : 0
                )
                .animation(LoginPillButtonStyle.focusAnimation, value: isFocused)
        }
    }
}
