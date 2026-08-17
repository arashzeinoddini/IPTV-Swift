import SwiftUI
import ZebraDesignSystem

/// React `wizard-login/steps/EmailVerifiedStep.tsx` — the wizard's terminal screen.
///
/// ⚠️ **KI-27: there are no buttons on either variant**, success or failure. That is React's, ported
/// on purpose: a "Try again" control would be one button, and adding it is the owner's call, not
/// this task's. The consequence is that Back is the only way out, which is why
/// `WizardLoginScreen.onExitCommand` exists — without it this step would be a focus trap and tvOS
/// review would reject it (spec §4.6 / §8).
///
/// Nothing here is focusable, matching React.
struct EmailVerifiedStep: View {

    static let successTitle = "Your email is already verified"
    static let failureTitle = "Verification Error"

    /// ⚠️ **KI-30** — see `successBody`.
    static let successBody = """
        Looks like you've already confirmed this email. Safely close this tab; enjoy zebra iptv on \
        your device.
        """

    static let failureFallbackMessage = "An error occurred during verification"
    static let failureHint = "Please try again or contact support if the problem persists."

    /// The status chip behind the ✓ / ✕.
    static let iconDiameter: CGFloat = 96
    static let iconGlyphSize: CGFloat = 44
    static let bodySpacing: CGFloat = Spacing.xxLarge
    static let bodyMaxWidth: CGFloat = 672

    let viewModel: LoginWizardViewModel
    let status: VerificationStatus

    var body: some View {
        VStack(spacing: Self.bodySpacing) {
            switch status {
            case .success:
                success
            case .failure(let message):
                failure(message: message)
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .overlay(alignment: .topTrailing) { toast }
    }

    // MARK: Success

    private var success: some View {
        Group {
            Text(Self.successTitle)
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textPrimary)

            chip(fill: ZebraColors.invertedFill, glyph: "checkmark", glyphColor: ZebraColors.textOnInverted)

            // KI-30: "close this tab" is web copy on a television. Shipped verbatim for parity and
            // flagged; the owner decides the rewrite. Do not silently reword this string.
            Text(Self.successBody)
                .zebraTextStyle(ZebraTypography.control)
                .foregroundStyle(ZebraColors.gray300)
                .frame(maxWidth: Self.bodyMaxWidth)
        }
    }

    // MARK: Failure

    private func failure(message: String) -> some View {
        Group {
            Text(Self.failureTitle)
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textPrimary)

            chip(fill: ZebraColors.red500, glyph: "xmark", glyphColor: ZebraColors.textPrimary)

            Text(message.isEmpty ? Self.failureFallbackMessage : message)
                .zebraTextStyle(failureMessageStyle)
                .foregroundStyle(ZebraColors.red500)
                .frame(maxWidth: Self.bodyMaxWidth)

            Text(Self.failureHint)
                .zebraTextStyle(ZebraTypography.control)
                .foregroundStyle(ZebraColors.textTertiary)
                .frame(maxWidth: Self.bodyMaxWidth)
        }
    }

    /// `control` is already semibold, which is the weight React uses on the error line; naming it
    /// here keeps the intent visible next to the color.
    private var failureMessageStyle: ZebraTextStyle {
        ZebraTypography.control
    }

    // MARK: Pieces

    private func chip(fill: Color, glyph: String, glyphColor: Color) -> some View {
        Circle()
            .fill(fill)
            .frame(width: Self.iconDiameter, height: Self.iconDiameter)
            .overlay {
                Image(systemName: glyph)
                    .font(.system(size: Self.iconGlyphSize, weight: ZebraTypography.Weight.bold))
                    .foregroundStyle(glyphColor)
            }
    }

    /// The wizard decides *whether* there is a toast (`qualifiesForWelcomeBackToast`, T1.3) and
    /// *when* — 2 s after the success screen appears. This only renders it.
    @ViewBuilder
    private var toast: some View {
        if let message = viewModel.welcomeBackToast {
            ZebraToast(message: message)
                .transition(.opacity)
        }
    }
}
