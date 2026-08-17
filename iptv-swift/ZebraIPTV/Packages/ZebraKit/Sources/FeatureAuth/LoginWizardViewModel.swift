import Foundation
import Observation
import ZebraCore

// MARK: - Steps

/// The states `WizardLogin.screen.tsx` can render.
///
/// React declares five (`components/WizardSteps.tsx:1-9`) but only ever assigns four: `QR_PAYMENT` is
/// handled in the same `case` as `SUBSCRIPTION_SELECTION` (`WizardLogin.screen.tsx:377-378`) because the
/// payment flow owns its own step machine. So four here, and the plan chooser carries the variant it was
/// entered with.
public enum WizardStep: Equatable, Sendable {
    case enterEmail
    case checkEmail
    case verified(VerificationStatus)
    /// The plan chooser, **inside the wizard**. Reaching it is not a navigation: React switches the step
    /// and stays on the same screen (`:161-168`).
    case choosePlan(ChoosePlanVariant)
}

/// The terminal screen's two variants.
public enum VerificationStatus: Equatable, Sendable {
    case success
    case failure(String)
}

// MARK: - The transport seam

/// Everything the wizard needs from a Centrifugo connection: open it, and hang up.
///
/// `CentrifugoClient` (S1a) already has exactly this shape, so the conformance below is empty and
/// the production factory hands one straight back. The protocol exists purely as the injection
/// seam the spec asks for: with it, a test drives the wizard by yielding `CentrifugoEvent`s
/// directly instead of scripting the Centrifugo wire protocol frame by frame — which
/// `CentrifugoClientTests` already covers in `ZebraCoreTests`. Recorded in the spec's §8.
public protocol LoginEventSource: Sendable {
    func connect(using credentials: LoginOrRegisterResults) -> AsyncStream<CentrifugoEvent>
    func close()
}

extension CentrifugoClient: LoginEventSource {}

// MARK: - View model

/// The login wizard's state machine — a faithful port of `WizardLogin.screen.tsx`.
///
/// Three of its behaviors look like omissions and are not: they are the shipping web app's, ported
/// deliberately and logged. **Do not "fix" any of them here** — each is an owner decision:
///
/// - **KI-26**: nothing times out. A socket that dies quietly (or closes with any code other than
///   3012/3500/3501) leaves the user on `.checkEmail` forever.
/// - **KI-27**: `.verified(.failure)` is terminal and offers no retry. Back is the only way out,
///   which is why `WizardLoginScreen` must handle it (§4.6).
/// - **KI-28**: a failed `resendLink()` is silent — no message, no cooldown, no counter.
@MainActor
@Observable
public final class LoginWizardViewModel {

    /// Builds the connection for one login attempt. Called once per submit/resend, because
    /// `CentrifugoClient` is single-use.
    ///
    /// `@MainActor` rather than `@Sendable`: the wizard only ever calls it from the main actor, and
    /// the debug harness's factory captures main-actor state.
    public typealias EventSourceFactory = @MainActor () -> any LoginEventSource

    // MARK: Copy and timing

    // `nonisolated`: immutable `Sendable` constants, read from the type rather than from an
    // instance — including as a default argument below, which is evaluated at the call site.

    /// Shown when `loginOrRegister` fails on the *first* submit. Verbatim from React.
    public nonisolated static let sendLinkFailureMessage = "Failed to send login link. Please try again."

    /// The welcome-back toast (§4.6). The `\n` is a real newline, as in React.
    public nonisolated static let welcomeBackToastMessage = "Welcome back\nYour plan and playlist are ready"

    /// How long `.verified(.success)` stays on screen before the wizard reports completion.
    public nonisolated static let defaultSuccessCompletionDelay: Duration = .milliseconds(2000)

    // MARK: State

    public private(set) var step: WizardStep = .enterEmail

    /// The typed address. Mutate through `setEmail(_:)` so the re-validation rule below applies.
    public private(set) var email: String

    public private(set) var emailError: String?

    /// A `login-or-register` request is in flight.
    ///
    /// Two lifetimes, because the two callers end at different places:
    /// - `submitEmail()` — set until the socket says `.connected` (or the attempt fails). That is
    ///   React's, and it is why `Send Link` stays busy across the *whole* handshake.
    /// - `resendLink()` — set only for the duration of the HTTP call, because a resend starts from
    ///   `.checkEmail` where the `.connected` branch is a no-op. See that method.
    ///
    /// Drives the spinner on whichever button owns the request (`FocusableButton(isLoading:)`).
    public private(set) var isBusy = false

    /// Non-`nil` once the success screen has waited out `successCompletionDelay` **and** the session
    /// qualifies (`qualifiesForWelcomeBackToast`, T1.3). The view renders it; the wizard owns it so
    /// the decision is testable.
    public private(set) var welcomeBackToast: String?

    /// Fired after the success screen's delay. The host decides where to go.
    public var onFinished: (() -> Void)?

    /// Fired by `Cancel` and by Back on the host. Without it the terminal error screen (KI-27) is a
    /// focus trap.
    public var onCancel: (() -> Void)?

    // MARK: Dependencies

    @ObservationIgnored private let authService: any AuthServiceProtocol
    @ObservationIgnored private let sessionStore: SessionStore
    @ObservationIgnored private let makeEventSource: EventSourceFactory
    @ObservationIgnored private let successCompletionDelay: Duration
    @ObservationIgnored private let lastLoginEmail: LastLoginEmailStore

    // MARK: Machinery

    @ObservationIgnored private var eventSource: (any LoginEventSource)?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var completionTask: Task<Void, Never>?

    /// React's `processedLoginDataRef` — the same push must never be applied twice.
    @ObservationIgnored private var didProcessLoginPush = false

    /// react-hook-form's default `onSubmit` mode: the field is validated when the form is
    /// submitted, and only *after* that first submit does it re-validate as the text changes.
    @ObservationIgnored private var didSubmitOnce = false

    /// The variant the plan chooser was **entered** with, kept for the life of the flow.
    ///
    /// React's `choosePlanVariantRef` (`WizardLogin.screen.tsx:51-62`). Not derived on demand: paying
    /// flips `subscriptionActive`, so a snapshot taken after payment reports `expired` for a user who
    /// arrived as `free-trial`, and those two go to different places (`:340-346`).
    @ObservationIgnored private var choosePlanVariant: ChoosePlanVariant?

    /// - Parameters:
    ///   - email: an explicit starting address. When it is empty the field is **pre-filled from
    ///     `lastLoginEmail`** — KI-36's substitute for the dropped `poll-login-status` recovery: a
    ///     returning user needs one click instead of a remote-typed address.
    ///   - lastLoginEmail: where that address lives. Injectable so tests get a throwaway
    ///     `UserDefaults`.
    public init(
        authService: any AuthServiceProtocol,
        sessionStore: SessionStore,
        makeEventSource: @escaping EventSourceFactory,
        email: String = "",
        successCompletionDelay: Duration = LoginWizardViewModel.defaultSuccessCompletionDelay,
        lastLoginEmail: LastLoginEmailStore = LastLoginEmailStore()
    ) {
        self.authService = authService
        self.sessionStore = sessionStore
        self.makeEventSource = makeEventSource
        self.email = email.isEmpty ? (lastLoginEmail.email ?? "") : email
        self.successCompletionDelay = successCompletionDelay
        self.lastLoginEmail = lastLoginEmail
    }

    deinit {
        eventTask?.cancel()
        completionTask?.cancel()
    }

    // MARK: - Intents

    /// The text field's setter. Re-validates only once the form has been submitted at least once.
    public func setEmail(_ value: String) {
        email = value
        guard didSubmitOnce else { return }
        emailError = EmailValidator.validate(email)
    }

    /// `handleEmailSubmit` — validate, ask the backend to mail the link, then open the socket.
    ///
    /// ⚠️ The step does **not** advance here. React moves to `CHECK_EMAIL` from a separate effect
    /// watching the socket's `isConnected` (`WizardLogin.screen.tsx:259-282`), so a user whose
    /// socket never opens keeps looking at the email form rather than at a lie.
    public func submitEmail() async {
        didSubmitOnce = true

        if let message = EmailValidator.validate(email) {
            emailError = message
            return
        }
        emailError = nil
        isBusy = true
        // Remembered as soon as it is known-valid and actually submitted, not on every keystroke, so
        // a half-typed address never comes back on the next launch (KI-36).
        lastLoginEmail.save(email)

        do {
            let credentials = try await authService.loginOrRegister(email: email)
            listen(with: credentials)
        } catch {
            isBusy = false
            step = .verified(.failure(Self.sendLinkFailureMessage))
        }
    }

    /// `handleChangeEmail` — back to the form, socket closed, guard cleared, **email preserved**.
    public func changeEmail() {
        disconnect()
        didProcessLoginPush = false
        isBusy = false
        step = .enterEmail
    }

    /// `handleResendLink` — a fresh `login-or-register` and a fresh socket.
    ///
    /// ⚠️ **KI-28**: the failure path is an empty `catch` in React and an empty `catch` here. No
    /// error, no cooldown, no attempt counter, no "link sent" confirmation. Adding any of them is a
    /// product decision, not a cleanup.
    ///
    /// `isBusy` **is** raised and lowered around the call, and that is not a KI-28 violation: React
    /// passes `isLoading` to this very button (`CheckEmailStep.tsx:64`), so a spinner while the
    /// request is in flight is the ported behavior. KI-28 is about the *outcome* being silent.
    ///
    /// Note where it is lowered: **here, on both paths**, not in `handle(.connected)`. A resend runs
    /// from `.checkEmail`, and the `.connected` branch bails out unless the step is `.enterEmail` —
    /// so leaving the reset to the socket would strand the spinner forever.
    public func resendLink() async {
        disconnect()
        didProcessLoginPush = false
        isBusy = true

        do {
            let credentials = try await authService.loginOrRegister(email: email)
            listen(with: credentials)
        } catch {
            // KI-28 — deliberately silent.
        }

        isBusy = false
    }

    /// `Cancel`, and Back on the host. The only exit from the terminal screens (KI-27).
    public func cancel() {
        disconnect()
        onCancel?()
    }

    /// Tears the socket down without changing any user-visible state. Call from `.onDisappear`.
    public func disconnect() {
        eventTask?.cancel()
        eventTask = nil
        eventSource?.close()
        eventSource = nil
    }

    // MARK: - The socket

    private func listen(with credentials: LoginOrRegisterResults) {
        let source = makeEventSource()
        eventSource = source

        // `connect` runs **here**, not inside the task: the socket must be open (and the stream's
        // continuation live) before this function returns, otherwise an event that arrives between
        // the call and the task's first tick has nowhere to land. `AsyncStream` buffers, so nothing
        // yielded before the loop starts is lost.
        let events = source.connect(using: credentials)

        // Inherits the main actor from the enclosing `@MainActor` class, so `handle` runs where the
        // state lives.
        eventTask = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                handle(event)
            }
        }
    }

    /// The event → state table from the spec's §3. Every branch is load-bearing.
    private func handle(_ event: CentrifugoEvent) {
        switch event {
        case .connected:
            // Both guards are React's (`WizardLogin.screen.tsx:259-282`): a late `.connected` after
            // a resend must not re-enter a step we already left, and a connection with no address
            // behind it has nothing to show.
            guard step == .enterEmail, !email.isEmpty else { return }
            isBusy = false
            step = .checkEmail

        case .loginSucceeded(let data):
            guard !didProcessLoginPush else { return } // React's `processedLoginDataRef`.
            didProcessLoginPush = true
            applyLogin(data)

        case .failed(let message):
            isBusy = false
            step = .verified(.failure(message))

        case .playlistProgress:
            // Not this socket's business. The playlist build reports over the same protocol
            // (`CentrifugoPushType.playlistCreateStatus`) and a stray one here means the server published
            // to a channel this token can hear; dropping it is what the web client does by never looking
            // for it.
            break

        case .closed:
            // KI-26 — a close with no error message changes **nothing**. The user sits on
            // `.checkEmail` until they press Resend Link or Back. Reproduced on purpose; do not
            // add a timeout, a retry or an error here.
            break
        }
    }

    private func applyLogin(_ data: LoginPushData) {
        // React's gate, verbatim (`WizardLogin.screen.tsx:133-138`): "the WS payload always includes a
        // selectedPlaylist object, so trust the authoritative hasPlaylist flag; otherwise a
        // placeholder object would make the store think a playlist exists." Both halves are required —
        // the flag alone would admit a placeholder, the validity check alone would admit a playlist the
        // server has already disowned.
        let pushPlaylist = data.user.hasPlaylist && hasValidSelectedPlaylist(data.selectedPlaylist)
            ? data.selectedPlaylist
            : nil

        sessionStore.login(
            user: SessionUser(
                email: data.user.email,
                firstName: data.user.firstName,
                lastName: data.user.lastName
            ),
            token: data.token,
            isFirstTimeLogin: data.user.isFirstTimeLogin,
            selectedPlaylist: pushPlaylist,
            subscriptionPlan: .set(data.subscription)
        )

        isBusy = false

        // **Before the branch below, not after it.** The pre-fill has done its job the moment a login
        // succeeds, whether the user continues to the plan chooser or straight to Home; keeping it would
        // hand the next signed-out user this account's address (KI-36). Placing it after the branch left
        // it unreached on the choose-plan path — caught by `testSuccessfulLoginClearsTheStoredEmail`.
        lastLoginEmail.clear()

        // **The destination decision, and it is the sixth step of React's routine** (`:156`). Everything
        // above this line was bookkeeping; this is where a login either finishes or turns into a plan
        // chooser. It reads the snapshot *after* the store has been written, so `subscriptionActive`
        // reflects what the push just delivered.
        let destination = resolveAuthDestination(authSnapshot)
        if destination == .choosePlan {
            // The variant is captured **once, here**, and never recomputed. React keeps it in a ref for
            // the reason its own comment gives (`:336-339`): paying makes the subscription active, so a
            // fresh snapshot after payment would say `expired` for a user who arrived as `free-trial` —
            // and the two route to different places afterwards. See `completePlanSelection`.
            let variant = resolveChoosePlanVariant(authSnapshot)
            choosePlanVariant = variant
            step = .choosePlan(variant)
            return
        }

        step = .verified(.success)

        let delay = successCompletionDelay
        completionTask?.cancel()
        completionTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            finishSuccess()
        }
    }

    private func finishSuccess() {
        if qualifiesForWelcomeBackToast(authSnapshot) {
            welcomeBackToast = Self.welcomeBackToastMessage
        }
        onFinished?()
    }

    /// The session as `AuthFlow` reads it. One place, so the three decisions below cannot disagree about
    /// what the session says.
    private var authSnapshot: AuthSnapshot {
        buildAuthSnapshot(
            token: sessionStore.token,
            isGuest: sessionStore.isGuest,
            subscription: sessionStore.subscriptionPlan,
            selectedPlaylist: sessionStore.selectedPlaylist,
            isOnFreeTrial: sessionStore.isOnFreeTrial
        )
    }

    // MARK: - The plan chooser

    /// Open the wizard **straight on the plan chooser**, for a user who is already signed in and locked.
    ///
    /// React's initial-step rule (`WizardLogin.screen.tsx:64-74`): `wasAuth && destination ===
    /// 'choose-plan' ? SUBSCRIPTION_SELECTION : ENTER_EMAIL`, decided from a snapshot taken **once at
    /// mount** (`:43-46`). That is what lets Splash send a locked user here without making him retype an
    /// address he has already proved.
    public func startAtChoosePlanIfLocked() {
        guard case .enterEmail = step else { return }
        let snapshot = authSnapshot
        guard snapshot.isAuthenticated, resolveAuthDestination(snapshot) == .choosePlan else { return }
        let variant = resolveChoosePlanVariant(snapshot)
        choosePlanVariant = variant
        step = .choosePlan(variant)
    }

    /// Where the app goes once the plan flow finishes. React's `navigateAfterPayment` (`:340-346`).
    ///
    /// **Reads the captured variant, not a fresh one** — see `choosePlanVariant`. A first-ever user is
    /// sent to the playlist wizard, which is the only place in the whole app that step is reached by
    /// navigation rather than by a card the user may ignore; anyone else goes to Home.
    public enum PlanCompletion: Equatable, Sendable {
        case addPlaylist
        case home
    }

    public func completePlanSelection() -> PlanCompletion {
        choosePlanVariant == .freeTrial ? .addPlaylist : .home
    }

    /// `Not Now` on the expired-plan modal, which React only offers when the variant is `expired`
    /// (`SubscriptionSelectionStep`, `canSkip = variant === 'expired'`). A first-ever user has no skip:
    /// `isChoosePlanLocked` is what refuses him, and this mirrors it so the view need not re-derive it.
    public var canSkipPlanSelection: Bool {
        choosePlanVariant == .expired
    }
}
