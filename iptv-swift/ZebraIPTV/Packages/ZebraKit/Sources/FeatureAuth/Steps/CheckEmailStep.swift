import SwiftUI
import ZebraDesignSystem

/// React `wizard-login/steps/CheckEmailStep.tsx`.
///
/// ⚠️ React passes `isConnected` and `wsError` into this step and renders **neither** — there is no
/// connection indicator anywhere in the shipped flow. Do not add one: a silent wait is the ported
/// behavior, and the dead end it can produce is KI-26, an owner decision, not a UI gap.
struct CheckEmailStep: View {

    static let title = "Check your email"
    static let sentPrefix = "We've sent a link to "
    static let instruction = "Open the email and tap the link to continue"
    static let changeEmailTitle = "Change Email"
    static let resendTitle = "Resend Link"

    /// React inlines an envelope SVG; SF Symbols carry the same glyph. Recorded in §8.
    static let envelopeSymbol = "envelope"
    static let envelopeSize: CGFloat = 56

    static let instructionMaxWidth: CGFloat = 672
    static let bodySpacing: CGFloat = Spacing.giant

    /// **KI-29 deviation.** React sets no entry focus on this step at all, which on a television is
    /// a dead remote: after the step swap focus is wherever the engine left it, and there may be
    /// nothing focused to move *from*. `Change Email` is given entry focus deliberately — recorded
    /// in the spec's §8. `ZebraModalStyle.defaultAutofocusDelay` is reused rather than inventing a
    /// number React never had.
    static let entryFocusDelay: Duration = ZebraModalStyle.defaultAutofocusDelay

    let viewModel: LoginWizardViewModel

    @FocusState.Binding var focus: WizardFocus?

    init(viewModel: LoginWizardViewModel, focus: FocusState<WizardFocus?>.Binding) {
        self.viewModel = viewModel
        self._focus = focus
    }

    var body: some View {
        VStack(spacing: Self.bodySpacing) {
            VStack(spacing: Spacing.medium) {
                Text(Self.title)
                    .zebraTextStyle(ZebraTypography.title)
                    .foregroundStyle(ZebraColors.textPrimary)

                sentLine
            }

            Image(systemName: Self.envelopeSymbol)
                .font(.system(size: Self.envelopeSize))
                .foregroundStyle(ZebraColors.textPrimary)

            Text(Self.instruction)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: Self.instructionMaxWidth)

            buttons
        }
        .frame(maxWidth: .infinity)
        .task {
            try? await Task.sleep(for: Self.entryFocusDelay)
            guard !Task.isCancelled else { return }
            focus = .changeEmail // KI-29 — see `entryFocusDelay`.
        }
    }

    /// The address itself is white; the sentence around it is `gray300`.
    private var sentLine: some View {
        (
            Text(Self.sentPrefix).foregroundColor(ZebraColors.gray300)
                + Text(viewModel.email).foregroundColor(ZebraColors.textPrimary)
        )
        .zebraTextStyle(ZebraTypography.bodyLarge)
        .multilineTextAlignment(.center)
    }

    /// Both buttons span the card's content width (`WizardButtonLayout` — React's `w-[98%] mx-auto`)
    /// and stand `ZebraLayout.controlHeight` (66 pt) tall, the same as the email step's field. Neither
    /// height nor width is overridden here: the size token and `isFullWidth` say it all.
    ///
    /// `Resend Link` is the one that loads: React passes `isLoading={isLoading}` to it and **not** to
    /// `Change Email` (`CheckEmailStep.tsx:52,64`), so only the resend swaps its title for a spinner
    /// and stops responding while `login-or-register` is in flight.
    private var buttons: some View {
        VStack(spacing: Spacing.medium) {
            FocusableButton(
                Self.changeEmailTitle,
                size: WizardButtonLayout.buttonSize,
                isFullWidth: true
            ) {
                viewModel.changeEmail()
            }
            .focused($focus, equals: .changeEmail)

            // KI-28: a failed resend says nothing, shows nothing and blocks nothing — no cooldown,
            // no counter, no confirmation. Ported as-is from React's empty `catch`. The spinner is
            // **not** an exception to that: it reports that a request is in flight, and it stops
            // whether the request succeeded or failed. Silence is about the *outcome*.
            FocusableButton(
                Self.resendTitle,
                variant: .ghost,
                size: WizardButtonLayout.buttonSize,
                isLoading: viewModel.isBusy,
                isFullWidth: true
            ) {
                Task { await viewModel.resendLink() }
            }
            .focused($focus, equals: .resendLink)
        }
        .padding(.horizontal, WizardButtonLayout.horizontalInset)
        .focusSection()
    }
}
