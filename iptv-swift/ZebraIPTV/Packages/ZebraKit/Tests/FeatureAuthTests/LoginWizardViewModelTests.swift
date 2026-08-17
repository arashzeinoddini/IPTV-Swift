import Foundation
import XCTest
import ZebraCore
@testable import FeatureAuth

/// S1b §7, bullets 1–12. No network, no sockets: the auth service and the event source are both
/// fakes, and every Centrifugo event is yielded straight into the stream the wizard subscribed to —
/// the wire protocol itself is `CentrifugoClientTests`' job (ZebraCoreTests).
@MainActor
final class LoginWizardViewModelTests: XCTestCase {

    private var authService: FakeAuthService!
    private var sources: FakeEventSourceFactory!
    private var secureStore: InMemorySecureStore!
    private var defaultsSuite: String!
    private var defaults: UserDefaults!
    private var sessionStore: SessionStore!

    override func setUp() {
        super.setUp()
        authService = FakeAuthService()
        sources = FakeEventSourceFactory()
        secureStore = InMemorySecureStore()
        defaultsSuite = "com.zebraiptv.tests.featureauth.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuite)
        sessionStore = SessionStore(
            secureStore: secureStore,
            lastLoginEmail: LastLoginEmailStore(defaults: defaults ?? .standard)
        )
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: defaultsSuite)
        sessionStore = nil
        defaults = nil
        defaultsSuite = nil
        secureStore = nil
        sources = nil
        authService = nil
        super.tearDown()
    }

    // MARK: - 1. Validation runs before the service does

    func testInvalidEmailSetsTheValidatorMessageAndNeverCallsTheService() async {
        let viewModel = makeViewModel()
        viewModel.setEmail("not-an-email")

        await viewModel.submitEmail()

        XCTAssertEqual(viewModel.emailError, EmailValidator.invalidMessage)
        XCTAssertEqual(viewModel.emailError, "Please enter a valid email address")
        XCTAssertEqual(authService.loginOrRegisterCalls, [])
        XCTAssertEqual(viewModel.step, .enterEmail)
        XCTAssertFalse(viewModel.isBusy)
    }

    func testEmptyEmailSetsTheEmptyMessage() async {
        let viewModel = makeViewModel()

        await viewModel.submitEmail()

        XCTAssertEqual(viewModel.emailError, EmailValidator.emptyMessage)
        XCTAssertEqual(authService.loginOrRegisterCalls, [])
    }

    /// react-hook-form's default mode: nothing is validated *before* the first submit, and every
    /// change re-validates *after* it.
    func testValidationOnlyStartsAfterTheFirstSubmit() async {
        let viewModel = makeViewModel()

        viewModel.setEmail("nope")
        XCTAssertNil(viewModel.emailError)

        await viewModel.submitEmail()
        XCTAssertEqual(viewModel.emailError, EmailValidator.invalidMessage)

        viewModel.setEmail("user@example.com")
        XCTAssertNil(viewModel.emailError)
    }

    // MARK: - 2. The step does not advance on the HTTP response

    func testValidEmailCallsTheServiceOnceAndStaysOnEnterEmailUntilConnected() async {
        let viewModel = makeViewModel()
        viewModel.setEmail("user@example.com")

        await viewModel.submitEmail()

        XCTAssertEqual(authService.loginOrRegisterCalls, ["user@example.com"])
        XCTAssertEqual(viewModel.step, .enterEmail)
        XCTAssertTrue(viewModel.isBusy)
        XCTAssertEqual(sources.count, 1)
    }

    // MARK: - 3. `.connected` is the only thing that advances the step

    func testConnectedAdvancesToCheckEmail() async throws {
        let viewModel = try await makeConnectedViewModel()

        XCTAssertEqual(viewModel.step, .checkEmail)
        XCTAssertFalse(viewModel.isBusy)
    }

    func testConnectedWhileAlreadyOnCheckEmailDoesNothing() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.connected)
        await settle()

        XCTAssertEqual(viewModel.step, .checkEmail)
    }

    func testConnectedWithAnEmptyEmailDoesNothing() async throws {
        let viewModel = makeViewModel()
        viewModel.setEmail("user@example.com")
        await viewModel.submitEmail()

        // The user cleared the field while the socket was opening.
        viewModel.setEmail("")
        sources.latest?.send(.connected)
        await settle()

        XCTAssertEqual(viewModel.step, .enterEmail)
    }

    // MARK: - 4. The login push writes the session

    func testLoginSucceededWritesTheSessionAndShowsTheSuccessScreen() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(try Fixtures.loginPush()))
        try await waitUntil { viewModel.step == .verified(.success) }

        XCTAssertEqual(sessionStore.token, "jwt_token")
        XCTAssertEqual(sessionStore.user?.email, "test@example.com")
        XCTAssertEqual(sessionStore.user?.firstName, "Test")
        XCTAssertEqual(sessionStore.user?.lastName, "User")
        XCTAssertTrue(sessionStore.isAuthenticated)
        XCTAssertTrue(sessionStore.isFirstTimeLogin)
    }

    // MARK: - 4b. The push's playlist goes through React's two-part gate
    //
    // `WizardLogin.screen.tsx:133-138`: "The WS payload always includes a selectedPlaylist object, so
    // trust the authoritative hasPlaylist flag; otherwise a placeholder object would make the store
    // think a playlist exists."

    func testAPushWithHasPlaylistAndAValidPlaylistStoresIt() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(
            try Fixtures.loginPush(hasPlaylist: true, playlistJSON: Fixtures.validPlaylistJSON)
        ))
        try await waitUntil { viewModel.step == .verified(.success) }

        XCTAssertEqual(sessionStore.selectedPlaylist?.id, "pl_1")
        // A real playlist **and** an active subscription is the one state Home has nothing to ask for.
        XCTAssertEqual(resolveHomeHeaderCard(sessionStore.authSnapshot()), HomeHeaderCard.none)
    }

    /// The flag says no, so the object is a placeholder no matter how complete it looks.
    func testAPushWithoutHasPlaylistIgnoresThePlaylistObject() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(
            try Fixtures.loginPush(hasPlaylist: false, playlistJSON: Fixtures.validPlaylistJSON)
        ))
        try await waitUntil { viewModel.step == .verified(.success) }

        XCTAssertNil(sessionStore.selectedPlaylist)
    }

    /// The flag says yes but the record is a placeholder — the validity check is the other half.
    func testAPushWithHasPlaylistButAPlaceholderRecordStoresNothing() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(
            try Fixtures.loginPush(hasPlaylist: true, playlistJSON: Fixtures.placeholderPlaylistJSON)
        ))
        try await waitUntil { viewModel.step == .verified(.success) }

        XCTAssertNil(sessionStore.selectedPlaylist)
    }

    /// The regression, on the login path too: `"title": null` must not cost the user their playlist.
    func testAPushPlaylistWithANullTitleIsStillStored() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(
            try Fixtures.loginPush(hasPlaylist: true, playlistJSON: Fixtures.nullTitlePlaylistJSON)
        ))
        try await waitUntil { viewModel.step == .verified(.success) }

        XCTAssertEqual(sessionStore.selectedPlaylist?.id, "pl_1")
        XCTAssertEqual(sessionStore.selectedPlaylist?.title, "")
    }

    // MARK: - 5. The processed-push guard

    func testADuplicateLoginPushIsIgnored() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(try Fixtures.loginPush()))
        try await waitUntil { viewModel.step == .verified(.success) }

        // A second push carrying a *different* session must not be applied: React keeps a
        // `processedLoginDataRef` for exactly this.
        sources.latest?.send(.loginSucceeded(try Fixtures.loginPush(token: "second_token")))
        await settle()

        XCTAssertEqual(sessionStore.token, "jwt_token")
        XCTAssertEqual(viewModel.step, .verified(.success))
    }

    // MARK: - 6. An error frame is terminal

    func testFailedGoesToTheVerificationErrorScreen() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.failed("boom"))
        try await waitUntil { viewModel.step == .verified(.failure("boom")) }

        XCTAssertEqual(viewModel.step, .verified(.failure("boom")))
    }

    // MARK: - 7. KI-26 — a silent close changes nothing

    /// ⚠️ **KI-26.** A close with no error message (1006 among them) leaves the wizard exactly where
    /// it was: still `.checkEmail`, still no error, forever. This is the shipping web behavior and
    /// an open owner decision — **do not "fix" it** by adding a timeout, a retry or an error here.
    func testCloseWithNoErrorChangesNothing() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.closed(code: 1006))
        await settle()

        XCTAssertEqual(viewModel.step, .checkEmail)
        XCTAssertNil(viewModel.emailError)
        XCTAssertFalse(viewModel.isBusy)
    }

    // MARK: - 8. Change Email

    func testChangeEmailReturnsToTheFormKeepingTheAddressAndClosesTheSocket() async throws {
        let viewModel = try await makeConnectedViewModel()
        let source = try XCTUnwrap(sources.latest)

        viewModel.changeEmail()

        XCTAssertEqual(viewModel.step, .enterEmail)
        XCTAssertEqual(viewModel.email, "user@example.com")
        XCTAssertEqual(source.closeCount, 1)
    }

    // MARK: - 9. Resend Link

    func testResendLinkCallsTheServiceAgainAndOpensANewSocket() async throws {
        let viewModel = try await makeConnectedViewModel()
        let first = try XCTUnwrap(sources.latest)

        await viewModel.resendLink()

        XCTAssertEqual(authService.loginOrRegisterCalls, ["user@example.com", "user@example.com"])
        XCTAssertEqual(first.closeCount, 1)
        XCTAssertEqual(sources.count, 2)
        XCTAssertEqual(viewModel.step, .checkEmail)
    }

    /// ⚠️ **KI-28.** A failing resend surfaces **nothing**: no error, no cooldown, no counter, no
    /// confirmation — React swallows it in an empty `catch`. Ported deliberately.
    func testAFailingResendLeavesEverythingUntouchedAndSaysNothing() async throws {
        let viewModel = try await makeConnectedViewModel()
        authService.result = .failure(FakeAuthService.Failure.refused)

        await viewModel.resendLink()

        XCTAssertEqual(viewModel.step, .checkEmail)
        XCTAssertNil(viewModel.emailError)
        XCTAssertFalse(viewModel.isBusy)
        XCTAssertNil(viewModel.welcomeBackToast)
        // No new socket was opened, and nothing was retried.
        XCTAssertEqual(sources.count, 1)
    }

    // MARK: - 9b. Resend Link has a loading state (device report, 2026-08-05)

    /// The owner pressed `Resend Link` and nothing visibly happened. `isBusy` was never raised, so
    /// `CheckEmailStep` had nothing to show a spinner from. React passes `isLoading` to this exact
    /// button (`CheckEmailStep.tsx:64`), so the spinner is parity, not an addition.
    func testResendLinkSetsIsBusyWhileInFlightAndClearsItOnSuccess() async throws {
        let viewModel = try await makeConnectedViewModel()
        authService.suspendsNextCall = true

        let resend = Task { await viewModel.resendLink() }
        try await waitUntil { authService.isSuspended }

        XCTAssertTrue(viewModel.isBusy, "the resend must report itself while the request is open")
        XCTAssertEqual(viewModel.step, .checkEmail, "and must not leave the step")

        authService.resumeLoginOrRegister()
        await resend.value

        XCTAssertFalse(viewModel.isBusy)
        XCTAssertEqual(sources.count, 2)
    }

    /// ⚠️ **KI-28 still holds**: a failed resend says nothing. But the spinner must stop, or the
    /// button is dead for the rest of the session — silence is about the *outcome*, not about
    /// pretending the request never happened.
    func testResendLinkClearsIsBusyOnFailureWhileStayingSilent() async throws {
        let viewModel = try await makeConnectedViewModel()
        authService.result = .failure(FakeAuthService.Failure.refused)
        authService.suspendsNextCall = true

        let resend = Task { await viewModel.resendLink() }
        try await waitUntil { authService.isSuspended }
        XCTAssertTrue(viewModel.isBusy)

        authService.resumeLoginOrRegister()
        await resend.value

        XCTAssertFalse(viewModel.isBusy, "a failed resend must not leave the spinner running")
        XCTAssertEqual(viewModel.step, .checkEmail)
        XCTAssertNil(viewModel.emailError)
        XCTAssertNil(viewModel.welcomeBackToast)
    }

    /// `.connected` cannot be what lowers the flag for a resend: the branch bails out unless the step
    /// is `.enterEmail`, and a resend runs from `.checkEmail`. Pins the reason `resendLink()` resets
    /// `isBusy` itself.
    func testConnectedDoesNotClearIsBusyFromCheckEmail() async throws {
        let viewModel = try await makeConnectedViewModel()

        await viewModel.resendLink()
        XCTAssertFalse(viewModel.isBusy)

        sources.latest?.send(.connected)
        await settle()

        XCTAssertEqual(viewModel.step, .checkEmail)
        XCTAssertFalse(viewModel.isBusy)
    }

    // MARK: - 10. An HTTP failure on the first submit

    func testHTTPFailureOnFirstSubmitShowsTheSendLinkFailureMessage() async {
        authService.result = .failure(FakeAuthService.Failure.refused)
        let viewModel = makeViewModel()
        viewModel.setEmail("user@example.com")

        await viewModel.submitEmail()

        XCTAssertEqual(
            viewModel.step,
            .verified(.failure("Failed to send login link. Please try again."))
        )
        XCTAssertEqual(
            LoginWizardViewModel.sendLinkFailureMessage,
            "Failed to send login link. Please try again."
        )
        XCTAssertFalse(viewModel.isBusy)
    }

    // MARK: - 11. KI-26 — nothing moves the wizard forward on its own

    /// Pins the *absence* of a timeout: with the socket open and no events at all, a wait far longer
    /// than any plausible timeout still leaves the wizard on `.checkEmail`.
    func testNoTimerAdvancesTheWizardWithoutAnEvent() async throws {
        let viewModel = try await makeConnectedViewModel()

        try await Task.sleep(for: .milliseconds(300))

        XCTAssertEqual(viewModel.step, .checkEmail)
        XCTAssertNil(viewModel.welcomeBackToast)
    }

    // MARK: - 12. Guest login

    func testGuestLoginUsesTheGuestLiteralsAndPersistsNothing() throws {
        GuestLogin.apply(to: sessionStore)

        XCTAssertEqual(sessionStore.token, "guest_token")
        XCTAssertEqual(sessionStore.token, SessionStore.guestToken)
        XCTAssertEqual(sessionStore.user?.email, "guest@example.com")
        XCTAssertEqual(sessionStore.user?.email, SessionStore.guestEmail)
        XCTAssertTrue(sessionStore.isGuest)
        XCTAssertNil(sessionStore.subscriptionPlan)
        XCTAssertNil(try secureStore.data(forKey: SessionStore.storageKey))
    }

    // MARK: - Debug entry point

    /// The launch argument the owner types into the scheme; pinned so the app-side check and the
    /// documentation cannot drift (the same guard `GalleryTests` puts on `-ZebraGallery`).
    func testAuthPreviewLaunchArgumentIsSpelledExactlyOnce() {
        XCTAssertEqual(AuthPreviewLaunchArgument.flag, "-ZebraAuthPreview")
        XCTAssertTrue(AuthPreviewLaunchArgument.isPresent(in: ["app", "-ZebraAuthPreview"]))
        XCTAssertFalse(AuthPreviewLaunchArgument.isPresent(in: ["app"]))
        XCTAssertFalse(AuthPreviewLaunchArgument.isPresent(in: ["app", "ZebraAuthPreview"]))
    }

    /// The two-second success wait is React's, and it is the only timer in the wizard.
    func testSuccessCompletionDelayMatchesReact() {
        XCTAssertEqual(LoginWizardViewModel.defaultSuccessCompletionDelay, .milliseconds(2000))
    }

    // MARK: - The destination decision (React's step 6)

    /// The rule the port was missing entirely: the wizard used to end on the success screen for
    /// **everyone**, so a user with no subscription walked straight into the app. React resolves the
    /// destination after writing the store and, for `choose-plan`, does not navigate at all — it switches
    /// the step and stays put (`WizardLogin.screen.tsx:156-168`).
    func testALoginWithNoSubscriptionLandsOnThePlanChooserRatherThanSuccess() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(try Fixtures.loginPush(subscriptionJSON: nil)))
        try await waitUntil { viewModel.step == .choosePlan(.freeTrial) }

        XCTAssertEqual(viewModel.step, .choosePlan(.freeTrial))
        XCTAssertNil(viewModel.welcomeBackToast, "nothing to welcome anyone back to yet")
    }

    /// `resolveChoosePlanVariant` splits on `hasUsedFreeTrial`, and the two variants are not cosmetic:
    /// one has no skip and the other lands somewhere else afterwards.
    func testAUserWhoHasAlreadyTrialledGetsTheExpiredVariant() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(
            try Fixtures.loginPush(subscriptionJSON: Fixtures.expiredSubscriptionJSON)
        ))
        try await waitUntil { viewModel.step == .choosePlan(.expired) }

        XCTAssertTrue(viewModel.canSkipPlanSelection, "React only offers Not Now on the expired variant")
        XCTAssertEqual(viewModel.completePlanSelection(), .home)
    }

    func testAFirstEverUserHasNoSkipAndIsSentToThePlaylistWizard() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(try Fixtures.loginPush(subscriptionJSON: nil)))
        try await waitUntil { viewModel.step == .choosePlan(.freeTrial) }

        XCTAssertFalse(viewModel.canSkipPlanSelection)
        XCTAssertEqual(viewModel.completePlanSelection(), .addPlaylist,
                       "the only place the playlist wizard is reached by navigation")
    }

    /// **The reason the variant is captured rather than derived.** Paying makes the subscription active,
    /// so a fresh snapshot after payment reports `expired` for a user who arrived as `free-trial` — and
    /// that would route a first-ever user to Home instead of the playlist wizard. React keeps it in a ref
    /// and says so (`:336-339`).
    func testTheCapturedVariantSurvivesTheSubscriptionGoingActive() async throws {
        let viewModel = try await makeConnectedViewModel()

        sources.latest?.send(.loginSucceeded(try Fixtures.loginPush(subscriptionJSON: nil)))
        try await waitUntil { viewModel.step == .choosePlan(.freeTrial) }

        // What paying does to the store.
        sessionStore.updateSubscriptionPlan(
            try JSONDecoder().decode(
                SubscriptionData.self, from: Data(Fixtures.activeSubscriptionJSON.utf8)
            )
        )

        XCTAssertEqual(viewModel.completePlanSelection(), .addPlaylist,
                       "a fresh snapshot would now say expired, and send him to the wrong place")
    }

    /// A locked user arriving from the splash screen must not be asked for an address he has already
    /// proved. React decides this from a snapshot taken once at mount (`:43-46, 64-74`).
    func testALockedSessionOpensTheWizardStraightOnThePlanChooser() {
        sessionStore.login(
            user: SessionUser(email: "ada@example.com", firstName: "Ada", lastName: "L"),
            token: "jwt_token",
            isFirstTimeLogin: false,
            selectedPlaylist: nil,
            subscriptionPlan: SubscriptionUpdate.set(nil)
        )
        let viewModel = makeViewModel()

        viewModel.startAtChoosePlanIfLocked()

        XCTAssertEqual(viewModel.step, .choosePlan(.freeTrial))
    }

    func testASubscribedSessionOpensOnTheEmailStepAsUsual() throws {
        sessionStore.login(
            user: SessionUser(email: "ada@example.com", firstName: "Ada", lastName: "L"),
            token: "jwt_token",
            isFirstTimeLogin: false,
            selectedPlaylist: nil,
            subscriptionPlan: SubscriptionUpdate.set(
                try JSONDecoder().decode(
                    SubscriptionData.self, from: Data(Fixtures.activeSubscriptionJSON.utf8)
                )
            )
        )
        let viewModel = makeViewModel()

        viewModel.startAtChoosePlanIfLocked()

        XCTAssertEqual(viewModel.step, .enterEmail, "nothing to choose — this session already has access")
    }

    // MARK: - Helpers

    private func makeViewModel(
        successCompletionDelay: Duration = .milliseconds(20)
    ) -> LoginWizardViewModel {
        let factory = sources
        return LoginWizardViewModel(
            authService: authService,
            sessionStore: sessionStore,
            makeEventSource: { factory?.make() ?? FakeLoginEventSource() },
            successCompletionDelay: successCompletionDelay,
            // Scoped to this test's suite: the default is `UserDefaults.standard`, and the KI-36
            // pre-fill would otherwise leak an address into the developer's own machine.
            lastLoginEmail: LastLoginEmailStore(defaults: defaults ?? .standard)
        )
    }

    /// Submits a valid address and waits for `.connected` to land the wizard on `.checkEmail`.
    private func makeConnectedViewModel() async throws -> LoginWizardViewModel {
        let viewModel = makeViewModel()
        viewModel.setEmail("user@example.com")
        await viewModel.submitEmail()
        sources.latest?.send(.connected)
        try await waitUntil { viewModel.step == .checkEmail }
        return viewModel
    }

    /// Waits for the wizard's stream consumer to have applied whatever was just yielded.
    private func waitUntil(
        timeout: Duration = .seconds(2),
        _ condition: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() {
            if ContinuousClock.now > deadline {
                XCTFail("condition never became true within \(timeout)")
                return
            }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    /// For the "nothing happens" assertions: gives the stream consumer ample time to *not* act.
    private func settle() async {
        try? await Task.sleep(for: .milliseconds(60))
    }
}

// MARK: - Fakes

private final class FakeAuthService: AuthServiceProtocol, @unchecked Sendable {
    enum Failure: Error { case refused }

    private let lock = NSLock()
    private var calls: [String] = []
    private var _result: Result<LoginOrRegisterResults, Error>?
    private var _suspendsNextCall = false
    private var waiter: CheckedContinuation<Void, Never>?

    var result: Result<LoginOrRegisterResults, Error>? {
        get { lock.lock(); defer { lock.unlock() }; return _result }
        set { lock.lock(); _result = newValue; lock.unlock() }
    }

    var loginOrRegisterCalls: [String] {
        lock.lock(); defer { lock.unlock() }; return calls
    }

    /// When set, the next `loginOrRegister` parks until `resumeLoginOrRegister()` is called. It is
    /// the only way a test can look at `isBusy` *while* the request is in flight rather than after
    /// it — which is exactly what a spinner is about.
    var suspendsNextCall: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _suspendsNextCall }
        set { lock.lock(); _suspendsNextCall = newValue; lock.unlock() }
    }

    var isSuspended: Bool {
        lock.lock(); defer { lock.unlock() }; return waiter != nil
    }

    func resumeLoginOrRegister() {
        lock.lock()
        let parked = waiter
        waiter = nil
        lock.unlock()
        parked?.resume()
    }

    func loginOrRegister(email: String) async throws -> LoginOrRegisterResults {
        lock.lock()
        calls.append(email)
        let scripted = _result
        let shouldSuspend = _suspendsNextCall
        _suspendsNextCall = false
        lock.unlock()

        if shouldSuspend {
            await withCheckedContinuation { continuation in
                lock.lock()
                waiter = continuation
                lock.unlock()
            }
        }

        switch scripted {
        case .some(.failure(let error)):
            throw error
        case .some(.success(let results)):
            return results
        case .none:
            return try Fixtures.credentials()
        }
    }

    func currentUser() async throws -> CurrentUserData { throw Failure.refused }
    func deleteAccount() async throws { throw Failure.refused }
}

/// A `LoginEventSource` the test writes the server's side of.
private final class FakeLoginEventSource: LoginEventSource, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<CentrifugoEvent>.Continuation?
    private var closes = 0

    var closeCount: Int {
        lock.lock(); defer { lock.unlock() }; return closes
    }

    func connect(using credentials: LoginOrRegisterResults) -> AsyncStream<CentrifugoEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: CentrifugoEvent.self)
        lock.lock()
        self.continuation = continuation
        lock.unlock()
        return stream
    }

    func close() {
        lock.lock()
        closes += 1
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.finish()
    }

    func send(_ event: CentrifugoEvent) {
        lock.lock()
        let continuation = self.continuation
        lock.unlock()
        continuation?.yield(event)
    }
}

/// Records every source the wizard asked for — its `count` is the "one socket per attempt"
/// assertion, and `latest` is the one the wizard is currently listening on.
private final class FakeEventSourceFactory: @unchecked Sendable {
    private let lock = NSLock()
    private var sources: [FakeLoginEventSource] = []

    var count: Int {
        lock.lock(); defer { lock.unlock() }; return sources.count
    }

    var latest: FakeLoginEventSource? {
        lock.lock(); defer { lock.unlock() }; return sources.last
    }

    func make() -> any LoginEventSource {
        let source = FakeLoginEventSource()
        lock.lock()
        sources.append(source)
        lock.unlock()
        return source
    }
}

// MARK: - Wire fixtures
//
// `LoginOrRegisterResults` and `LoginPushData` are `Decodable` only (T1.2 wire models with no
// memberwise init), so the fixtures are the same JSON shapes `ZebraCoreTests/Fixtures/Auth` uses.

private enum Fixtures {
    static let validPlaylistJSON = """
        {
          "id": "pl_1", "userId": "u_1",
          "providerUrl": "https://provider.example.com",
          "title": "Playlist", "isSelected": true, "status": "success",
          "username": "user", "password": "pw",
          "expireAt": "2099-01-01T00:00:00Z"
        }
        """

    /// What the push sends when the account has no playlist: the object is there, the identity is not.
    static let placeholderPlaylistJSON = """
        { "id": "pl_placeholder", "providerUrl": "", "username": "" }
        """

    /// Staging's real shape — see `UserSelectedPlaylist.init(from:)`.
    static let nullTitlePlaylistJSON = """
        {
          "id": "pl_1", "userId": "u_1",
          "providerUrl": "https://provider.example.com",
          "title": null, "isSelected": true, "status": "success",
          "username": "user", "expireAt": "2099-01-01T00:00:00Z"
        }
        """

    static func credentials() throws -> LoginOrRegisterResults {
        let json = """
            {
              "loginRequestId": "lr_abc123",
              "centrifugoToken": "cent_tok",
              "centrifugoChannel": "login:lr_abc123",
              "centrifugoWsUrl": "wss://centrifugo.example.com/connection/websocket"
            }
            """
        return try JSONDecoder().decode(LoginOrRegisterResults.self, from: Data(json.utf8))
    }

    /// - Parameters:
    ///   - hasPlaylist: the server's authoritative flag, which React trusts over the object
    ///     (`WizardLogin.screen.tsx:133-138`).
    ///   - playlistJSON: raw JSON for `selectedPlaylist`, or `nil` to omit the key. The push "always
    ///     includes a selectedPlaylist object", placeholder or not — hence both switches.
    ///   - subscriptionJSON: raw JSON for `subscription`. **Defaults to an active one**, and that default
    ///     is load-bearing: without a subscription the wizard resolves the destination to the plan chooser
    ///     rather than to Home (`resolveAuthDestination`), which is React's behaviour and which every test
    ///     about *landing on the success screen* would otherwise trip over. Pass `nil` for the locked case.
    /// A paying subscriber. `hasActiveSubscription` alone is enough for `hasActiveSubscriptionAccess`
    /// (`subscription-gate.ts:26-35`); the rest is shape.
    static let activeSubscriptionJSON = """
        {
          "tier": "subscriber", "status": "active", "provider": "stripe", "plan": null,
          "currentPeriodStart": null, "currentPeriodEnd": null,
          "cancelAtPeriodEnd": false, "canceledAt": null,
          "isOnFreeTrial": false, "hasUsedFreeTrial": true, "hasActiveSubscription": true
        }
        """

    /// A user whose plan has ended and who **has** used the trial — React's `expired` variant, the one
    /// that may skip into Home with a Renew card.
    static let expiredSubscriptionJSON = """
        {
          "tier": "free", "status": "canceled", "provider": "stripe", "plan": null,
          "currentPeriodStart": null, "currentPeriodEnd": null,
          "cancelAtPeriodEnd": false, "canceledAt": null,
          "isOnFreeTrial": false, "hasUsedFreeTrial": true, "hasActiveSubscription": false
        }
        """

    static func loginPush(
        token: String = "jwt_token",
        hasPlaylist: Bool = false,
        playlistJSON: String? = nil,
        subscriptionJSON: String? = Fixtures.activeSubscriptionJSON
    ) throws -> LoginPushData {
        let playlist = playlistJSON.map { "\"selectedPlaylist\": \($0)," } ?? ""
        let subscription = subscriptionJSON.map { "\"subscription\": \($0)," } ?? ""
        let json = """
            {
              "push": {
                "channel": "login:lr_abc123",
                "pub": {
                  "data": {
                    "type": "login",
                    "token": "\(token)",
                    \(playlist)
                    \(subscription)
                    "user": {
                      "id": "u_1",
                      "email": "test@example.com",
                      "firstName": "Test",
                      "lastName": "User",
                      "role": "user",
                      "isFirstTimeLogin": true,
                      "hasPlaylist": \(hasPlaylist)
                    }
                  }
                }
              }
            }
            """
        let envelope = try JSONDecoder().decode(CentrifugoLoginPush.self, from: Data(json.utf8))
        return envelope.push.pub.data
    }
}
