import SwiftUI
import ZebraDesignSystem

/// React `wizard-login/steps/EnterEmailStep.tsx`.
///
/// Validation runs **on submit only**, and re-validates on every change *after* that first submit —
/// react-hook-form's default `onSubmit` mode. The rule lives in `LoginWizardViewModel.setEmail(_:)`;
/// this view just types into it.
struct EnterEmailStep: View {

    static let title = "Let's get you started"
    static let subtitle = "Enter your email to continue"
    static let placeholder = "Enter your email address"
    static let submitTitle = "Send Link"
    static let submitBusyTitle = "Sending..."
    static let cancelTitle = "Cancel"

    /// React `useFocusOnMount(key, 200)`.
    static let entryFocusDelay: Duration = .milliseconds(200)

    /// `space-y-8` down the step body.
    static let bodySpacing: CGFloat = Spacing.xxLarge

    let viewModel: LoginWizardViewModel

    @FocusState.Binding var focus: WizardFocus?

    init(viewModel: LoginWizardViewModel, focus: FocusState<WizardFocus?>.Binding) {
        self.viewModel = viewModel
        self._focus = focus
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.bodySpacing) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text(Self.title)
                    .zebraTextStyle(ZebraTypography.title)
                    .foregroundStyle(ZebraColors.textPrimary)

                Text(Self.subtitle)
                    .zebraTextStyle(ZebraTypography.control)
                    .foregroundStyle(ZebraColors.textTertiary)
            }

            field

            buttons
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            try? await Task.sleep(for: Self.entryFocusDelay)
            guard !Task.isCancelled else { return }
            focus = .emailField
        }
    }

    /// Focus-playbook rule 9: `ZebraTextField` is used as-is and is **not** wrapped in anything that
    /// changes with focus or with the text. The error line is a sibling below it, never a modifier
    /// on it — wrapping the field is what tore down the tvOS keyboard in T1.5a.
    private var field: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            ZebraTextField(
                Self.placeholder,
                text: Binding(
                    get: { viewModel.email },
                    set: { viewModel.setEmail($0) }
                ),
                size: WizardButtonLayout.fieldSize
            )
            .focused($focus, equals: .emailField)

            if let error = viewModel.emailError {
                Text(error)
                    .zebraTextStyle(errorStyle)
                    .foregroundStyle(ZebraColors.red500)
            }
        }
    }

    /// `controlLarge` is semibold; the error line is bold, so the weight is re-bound — the same move
    /// `ZebraToastAppearance.standard` makes.
    private var errorStyle: ZebraTextStyle {
        ZebraTextStyle(
            font: .system(size: 20, weight: ZebraTypography.Weight.bold),
            lineHeight: 28,
            size: 20
        )
    }

    /// Both buttons span the card's content width (`WizardButtonLayout` — React's `w-[98%] mx-auto`),
    /// which is a *layout* decision and so is passed in explicitly rather than baked into
    /// `FocusableButton`. They are also the same **height** as the field above them —
    /// `ZebraLayout.controlHeight`, 66 pt — which is the component's business, not this view's: no
    /// step overrides a height, and none should.
    ///
    /// `Send Link` carries the loading state React gives it (`isLoading={isDisabled}`,
    /// `EnterEmailStep.tsx:93`): a spinner replaces the title and the button stops responding until
    /// the socket reports `.connected`. `submitBusyTitle` survives as the label a spinner-less
    /// fallback would use — React's own `'Sending...'` is likewise unreachable, because its `Loader`
    /// replaces `children` outright.
    private var buttons: some View {
        VStack(spacing: Spacing.medium) {
            FocusableButton(
                viewModel.isBusy ? Self.submitBusyTitle : Self.submitTitle,
                size: WizardButtonLayout.buttonSize,
                isLoading: viewModel.isBusy,
                isFullWidth: true
            ) {
                Task { await viewModel.submitEmail() }
            }
            .focused($focus, equals: .sendLink)

            FocusableButton(
                Self.cancelTitle,
                variant: .ghost,
                size: WizardButtonLayout.buttonSize,
                isFullWidth: true
            ) {
                viewModel.cancel()
            }
            .focused($focus, equals: .cancel)
        }
        .padding(.horizontal, WizardButtonLayout.horizontalInset)
        .focusSection()
    }
}
