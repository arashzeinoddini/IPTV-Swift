import SwiftUI
import ZebraCore
import ZebraDesignSystem

// MARK: - Focus

/// Every focusable the wizard has, across all three steps.
///
/// One enum and one `@FocusState`, owned by the host (focus-playbook rule 1); the steps receive a
/// `FocusState<WizardFocus?>.Binding` and never declare their own.
public enum WizardFocus: Hashable, Sendable {
    case emailField
    case sendLink
    case cancel
    case changeEmail
    case resendLink
}

// MARK: - Step button layout

/// How the wizard's step buttons are sized. One place, because React uses the *same* two classes on
/// every wizard button and they must not drift apart between steps.
///
/// React: `className="w-[98%] mx-auto …"` with `focusedClassName="scale-[1.05] !w-full"` —
/// `EnterEmailStep.tsx:91-92,106-107`, `CheckEmailStep.tsx:52,65`. So the resting pill spans 98 % of
/// the card's content width, centred, and grows to 100 % **and** 1.05× when focused.
///
/// Ours reproduces the 98 % inset and lets `ButtonStyleVariant.focusedAppearance`'s existing
/// `ZebraFocus.scaleButton` (1.05, T1.5f) carry the focused growth. The extra 98 % → 100 % step is
/// **not** reproduced on top of it: 2 % of the width under a 5 % scale is invisible, and animating
/// both at once makes the pill wobble. Recorded in S1b §8.
enum WizardButtonLayout {
    /// React `w-[98%]`.
    static let widthFraction: CGFloat = 0.98

    /// The size every wizard button is spelled at — **one constant, not a literal per call site**.
    ///
    /// Owner, device report 2026-08-05: the field and the buttons must be the same height. They are,
    /// because both sizes below resolve to `ZebraLayout.controlHeight` (66); but the steps used to
    /// write `size: .large` inline in five places, so nothing stopped one of them drifting. Pinned by
    /// `AuthScreenMetricsTests.testWizardFieldAndButtonsShareTheOneControlHeight`.
    static let buttonSize: ButtonSizeVariant = .large

    /// The size the email field is spelled at. `TextFieldSizeVariant`'s three cases are all the one
    /// shipped field (T1.5f §4.2), so this is a label rather than a choice — but it is the label the
    /// height test reads.
    static let fieldSize: TextFieldSizeVariant = .large

    /// The card's content width — `cardMaxWidth` less its padding on both sides.
    static var cardContentWidth: CGFloat {
        WizardLoginScreen.cardMaxWidth - 2 * WizardLoginScreen.cardPadding
    }

    /// `mx-auto` on a 98 %-wide child leaves half the remainder on each side, i.e. 1 % of the content
    /// width. 12.64 pt at the shipped 1344 / 40 card.
    static var horizontalInset: CGFloat {
        cardContentWidth * (1 - widthFraction) / 2
    }
}

// MARK: - Host

/// React `src/app/login/wizard-login/WizardLogin.screen.tsx` — the chrome and the step switch.
///
/// The state machine is `LoginWizardViewModel`; this file only renders it.
public struct WizardLoginScreen: View {

    public static let title = "Zebra IPTV"
    public static let logoSize: CGFloat = 80
    /// The header's inset from the top and leading edges.
    public static let headerInset: CGFloat = Spacing.giant
    /// React `max-w-6xl`.
    public static let cardMaxWidth: CGFloat = ZebraModalStyle.Width.large.points
    /// Spec §4.4: "title block 40 pt from the card top" — the card's own padding is what provides it.
    public static let cardPadding: CGFloat = Spacing.xxxLarge

    private let viewModel: LoginWizardViewModel
    private let logo: Image?
    private let background: Image?
    private let planChooser: ((ChoosePlanVariant) -> AnyView)?

    @FocusState private var focus: WizardFocus?

    /// - Parameter planChooser: the plan grid, for the fourth step. **Injected, because the wizard cannot
    ///   reach it**: `FeatureAuth` depends on `ZebraCore` and `ZebraDesignSystem` only, and the grid lives
    ///   in `FeaturePayment`. React has no such boundary and renders `PaymentFlowWizard` inline
    ///   (`WizardLogin.screen.tsx:377-393`); this is the same composition through a seam.
    ///
    ///   `nil` is a wizard that cannot show the step — the debug harness. A locked user reaching it would
    ///   see the email step instead, which is why `startAtChoosePlanIfLocked` is the host's call to make.
    public init(
        viewModel: LoginWizardViewModel,
        logo: Image? = nil,
        background: Image? = AuthAssets.introBackground,
        planChooser: ((ChoosePlanVariant) -> AnyView)? = nil
    ) {
        self.viewModel = viewModel
        self.logo = logo
        self.background = background
        self.planChooser = planChooser
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            // Blurred here, unlike `LoginScreen` — `WizardLogin.screen.tsx:401` lays a full-size
            // `backdrop-blur-xl` over the same image.
            AuthBackground(image: background, blurred: true)

            header
                .padding(.top, Self.headerInset)
                .padding(.leading, Self.headerInset)

            // **The plan chooser is not in the card.** React renders `PaymentFlowWizard` as the screen's
            // own content rather than inside the wizard's panel (`:377-393`), and it has to be: the grid
            // is three wide cards and a feature list, which a `max-w-6xl` panel would crush.
            if case let .choosePlan(variant) = viewModel.step, let planChooser {
                planChooser(variant)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                card
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // The **only** way off `.verified` (KI-27 leaves that step with no buttons at all), and the
        // reason this screen is not a focus trap. Focus-playbook rule 7: Back is never swallowed.
        // Declared deviation, spec §8 — React's terminal screen relies on the platform's own Back.
        .onExitCommand { viewModel.cancel() }
        .onDisappear { viewModel.disconnect() }
    }

    private var header: some View {
        HStack(spacing: Spacing.large) {
            logoView
            Text(Self.title)
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textPrimary)
        }
    }

    private var card: some View {
        ZebraCard(maxWidth: Self.cardMaxWidth, padding: Self.cardPadding) {
            step
        }
        // A grouping, not a focusable: the step's own controls are the targets.
        .focusSection()
    }

    @ViewBuilder
    private var step: some View {
        switch viewModel.step {
        case .enterEmail:
            EnterEmailStep(viewModel: viewModel, focus: $focus)
        case .checkEmail:
            CheckEmailStep(viewModel: viewModel, focus: $focus)
        case .verified(let status):
            EmailVerifiedStep(viewModel: viewModel, status: status)
        case .choosePlan:
            // Rendered by `body` outside the card — see there. This branch exists so the switch is
            // exhaustive and so a wizard built without a `planChooser` shows something rather than a gap.
            EmptyView()
        }
    }

    /// Sized the way the native app sizes `brand-logo` everywhere else: aspect-fitted into a frame,
    /// so the mark keeps its own proportions (`IntroView`, `SplashScreenView`).
    @ViewBuilder
    private var logoView: some View {
        if let logo {
            logo
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: Self.logoSize, height: Self.logoSize)
        } else {
            AuthAssetPlaceholder(size: Self.logoSize)
        }
    }
}
