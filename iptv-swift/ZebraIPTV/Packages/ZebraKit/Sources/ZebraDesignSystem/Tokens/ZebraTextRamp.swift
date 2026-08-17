import SwiftUI

// MARK: - The shipped app's Material ramp

/// **A second text ramp, and it stays a second one on purpose.**
///
/// `ZebraTypography` above is this project's ramp — sized from React and the Figma boards. This is the
/// Material 3 ramp the shipped tvOS components were built against, and of the nine cases still in use
/// only two have an exact twin here: `bodyLarge` (16 regular) is `body`, and `labelLarge` (14 medium) is
/// `footnote`. The other seven are genuinely different sizes, so folding them in would not be a
/// consolidation — it would be a silent redesign of every component that reads them.
///
/// What was wrong was its **location**, not its existence: it lived in the app target and, before
/// tonight, read its case names out of a Kotlin enum whose values were already written in Swift beside
/// it. Typography now has one home. Merging the two ramps is a design decision, and belongs to whoever
/// reworks those components.

/// The material-style text ramp these older components ask for.
///
/// It was `Shared.TextStyle`, a Kotlin enum — but every *value* was already written in Swift, right
/// below: the Kotlin side contributed nothing but the case names. `ZebraTypography` is the design
/// system's ramp and where new work goes; this exists for the handful of components that predate it and
/// have not been reworked.
public enum ZebraTextRamp {
    case displayLarge, displayMedium, displaySmall
    case headlineLarge, headlineMedium, headlineSmall
    case titleLarge, titleMedium, titleSmall
    case bodyLarge, bodyMedium, bodySmall
    case labelLarge, labelMedium, labelSmall
    /// Two names the table already answered and the enum did not carry.
    case title1, body
}

public extension View {
    
    func zebraiptvTypography(_ style: ZebraTextRamp) -> some View {
        let typography = SFProTypography.get(style)
        return AnyView(
            self
                .font(typography.font)
                .lineSpacing(typography.lineSpacing)
        )
    }

}


public struct SFProTypography {
    let font: Font
    let lineSpacing: CGFloat
    let size: CGFloat
    let weight: Font.Weight

    public static func get(_ style: ZebraTextRamp) -> SFProTypography {
        switch style {
        
        case .displayLarge:
            return SFProTypography(size: 57, weight: .bold, lineHeight: 64)
        case .displayMedium:
            return SFProTypography(size: 45, weight: .bold, lineHeight: 52)
        case .displaySmall:
            return SFProTypography(size: 36, weight: .bold, lineHeight: 44)

        
        case .headlineLarge:
            return SFProTypography(size: 32, weight: .semibold, lineHeight: 40)
        case .headlineMedium:
            return SFProTypography(size: 28, weight: .semibold, lineHeight: 36)
        case .headlineSmall:
            return SFProTypography(size: 24, weight: .semibold, lineHeight: 32)

        
        case .titleLarge:
            return SFProTypography(size: 22, weight: .semibold, lineHeight: 28)
        case .titleMedium:
            return SFProTypography(size: 16, weight: .semibold, lineHeight: 24)
        case .titleSmall:
            return SFProTypography(size: 14, weight: .medium, lineHeight: 20)

        
        case .bodyLarge:
            return SFProTypography(size: 16, weight: .regular, lineHeight: 24)
        case .bodyMedium:
            return SFProTypography(size: 14, weight: .regular, lineHeight: 20)
        case .bodySmall:
            return SFProTypography(size: 12, weight: .regular, lineHeight: 16)

        
        case .labelLarge:
            return SFProTypography(size: 14, weight: .medium, lineHeight: 20)
        case .labelMedium:
            return SFProTypography(size: 12, weight: .medium, lineHeight: 16)
        case .labelSmall:
            return SFProTypography(size: 11, weight: .medium, lineHeight: 16)

        
        case .title1:
            return SFProTypography(size: 22, weight: .semibold, lineHeight: 28)
        case .body:
            return SFProTypography(size: 16, weight: .regular, lineHeight: 24)

        default:
            return SFProTypography(size: 16, weight: .regular, lineHeight: 24)
        }
    }

    private init(size: CGFloat, weight: Font.Weight, lineHeight: CGFloat) {
        self.size = size
        self.weight = weight
        self.font = .system(size: size, weight: weight, design: .default)
        
        self.lineSpacing = lineHeight - size
    }
}
