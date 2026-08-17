import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// Signing in **without leaving the screen you were on** — React's `components/shared/LoginModal.tsx`.
///
/// ## Why a second presentation of the same flow
///
/// The wizard is a route in React (`wizard-login`), reached from the login screen, the Home *Get Started*
/// card and Splash. But a guest who presses a call-to-action mid-session — the sign-in prompt on Live TV,
/// Favorites, Playlists, or Account → Profile — is *in the middle of something*, and sending him to a
/// full-screen route loses that. So React shows the same first three steps as an overlay and returns him
/// exactly where he was.
///
/// The split is by **entry point, not by platform.** There is no `isTv` flag anywhere in React
/// (`usePlatform` exposes `isWindows / isMacOS / isLinux / isWebOS / isTizen / isAndroid / isDesktop` and
/// defaults to `isWebOS: true`), so a port that expects one has to invent it. This does not.
///
/// ## One state machine, deliberately
///
/// React's modal is a *second copy* of the login handler and a materially weaker one
/// (`LoginModal.tsx:74-87`): it stores `selectedPlaylist` with no `hasValidSelectedPlaylist` check — the
/// exact placeholder bug `WizardLogin.screen.tsx:133-138` was written to avoid — drops
/// `isOnFreeTrial`/`hasUsedFreeTrial` from the `login()` call, and resolves no destination at all, so an
/// unsubscribed user is dropped onto a content screen and bounced by the router afterwards.
///
/// **This reuses `LoginWizardViewModel` instead.** Copying a handler in order to reproduce three bugs in
/// it would be parity for its own sake; the flow is identical where React's two copies agree, and correct
/// where they do not. The one place that leaves a decision for the host is the fourth step: a modal has no
/// room for the plan grid, so reaching `.choosePlan` reports `.needsPlan` and the host takes over. That is
/// also what React ends up doing, one bounce later and by accident.
public struct LoginModal: View {
    /// How the modal finished.
    public enum Outcome: Equatable, Sendable {
        /// Signed in and ready — the caller may refresh in place.
        case signedIn
        /// Signed in, but the account needs a plan before it can go anywhere. The host presents the
        /// wizard route, which opens straight on the chooser (`startAtChoosePlanIfLocked`).
        case needsPlan
        /// Dismissed without signing in.
        case cancelled
    }

    private let viewModel: LoginWizardViewModel
    private let onFinish: (Outcome) -> Void

    @State private var isPresented = true
    @FocusState private var focus: WizardFocus?

    /// - Parameter onFinish: always called exactly once. The caller removes the modal from its own state
    ///   on receipt; this view does not outlive that.
    public init(viewModel: LoginWizardViewModel, onFinish: @escaping (Outcome) -> Void) {
        self.viewModel = viewModel
        self.onFinish = onFinish
    }

    public var body: some View {
        ZebraModal(
            isPresented: $isPresented,
            width: .large,
            onClose: { finish(.cancelled) },
            onAutofocus: { focus = .emailField }
        ) {
            step
        }
        // The success step has no buttons at all — React's, and deliberate (KI-27) — so the model's own
        // completion is what closes the modal rather than a press.
        .onAppear {
            viewModel.onFinished = { finish(.signedIn) }
            viewModel.onCancel = { finish(.cancelled) }
        }
        // **The fourth step cannot be shown here.** The plan grid is three wide cards and a feature list;
        // a modal is the wrong container for it, and React puts it on the wizard *route* for that reason.
        // Reaching it hands the decision back to the host.
        .onChange(of: viewModel.step) { _, step in
            if case .choosePlan = step { finish(.needsPlan) }
        }
        .onDisappear { viewModel.disconnect() }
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
            // One frame at most: `onChange` above has already reported `.needsPlan`.
            EmailVerifiedStep(viewModel: viewModel, status: .success)
        }
    }

    /// Exactly once. `onFinished` and `onCancel` can both be reachable in the same runloop turn — a Back
    /// press landing while the success delay elapses — and a caller told twice would push a route it has
    /// already left.
    private func finish(_ outcome: Outcome) {
        guard isPresented else { return }
        isPresented = false
        onFinish(outcome)
    }
}
