import Foundation
import XCTest
import ZebraCore
@testable import FeatureAuth

/// Spec §6 — the three cases of KI-36's substitute for `poll-login-status`.
///
/// The dropped feature let the app finish an abandoned login by polling the backend. What it actually
/// saved the user was typing an address on a TV remote; this saves the same typing without the race
/// (research R4) that made the poll dangerous.
@MainActor
final class LastLoginEmailTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var emailStore: LastLoginEmailStore!
    private var secureStore: InMemorySecureStore!
    private var sessionStore: SessionStore!
    private var authService: PrefillAuthService!
    private var bus: PrefillEventBus!

    override func setUp() {
        super.setUp()
        suiteName = "com.zebraiptv.tests.prefill.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        emailStore = LastLoginEmailStore(defaults: defaults)
        secureStore = InMemorySecureStore()
        sessionStore = SessionStore(
            secureStore: secureStore,
            lastLoginEmail: emailStore
        )
        authService = PrefillAuthService()
        bus = PrefillEventBus()
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        bus = nil
        authService = nil
        sessionStore = nil
        secureStore = nil
        emailStore = nil
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    private func makeWizard() -> LoginWizardViewModel {
        let bus = bus
        return LoginWizardViewModel(
            authService: authService,
            sessionStore: sessionStore,
            makeEventSource: { bus?.make() ?? PrefillEventSource() },
            successCompletionDelay: .milliseconds(10),
            lastLoginEmail: emailStore
        )
    }

    // MARK: - 1. Pre-filled after a submit + relaunch

    func testEmailIsPreFilledOnTheNextLaunchAfterASubmit() async {
        let first = makeWizard()
        first.setEmail("ada@example.com")
        await first.submitEmail()

        // "Relaunch": a brand-new view model over the same storage.
        let second = makeWizard()

        XCTAssertEqual(second.email, "ada@example.com")
    }

    func testAnInvalidAddressIsNeverRemembered() async {
        let first = makeWizard()
        first.setEmail("not-an-email")
        await first.submitEmail()

        XCTAssertNil(emailStore.email, "validation runs before the store is written")
        XCTAssertEqual(makeWizard().email, "")
    }

    /// Typing alone must not persist anything — only a submit does.
    func testTypingDoesNotPersistAnything() {
        let wizard = makeWizard()
        wizard.setEmail("half-typed@")

        XCTAssertNil(emailStore.email)
    }

    /// An explicit starting address always wins over the stored one.
    func testExplicitEmailArgumentOverridesTheStoredOne() async {
        emailStore.save("stored@example.com")

        let wizard = LoginWizardViewModel(
            authService: authService,
            sessionStore: sessionStore,
            makeEventSource: { PrefillEventSource() },
            email: "explicit@example.com",
            lastLoginEmail: emailStore
        )

        XCTAssertEqual(wizard.email, "explicit@example.com")
    }

    // MARK: - 2. Cleared after a successful login

    func testSuccessfulLoginClearsTheStoredEmail() async throws {
        let wizard = makeWizard()
        wizard.setEmail("ada@example.com")
        await wizard.submitEmail()
        XCTAssertEqual(emailStore.email, "ada@example.com")

        bus.push(.loginSucceeded(try Self.loginPush()))
        // **`.choosePlan`, not `.verified(.success)`** — this push carries no subscription, and React sends
        // a user without one to the plan chooser rather than into the app. The address must be cleared on
        // that path too: the login itself succeeded, which is all the pre-fill was waiting for.
        try await waitUntil { wizard.step == .choosePlan(.freeTrial) }

        XCTAssertNil(emailStore.email)
        XCTAssertEqual(makeWizard().email, "", "the next launch starts clean")
    }

    // MARK: - 3. Cleared after a logout

    func testLogoutClearsTheStoredEmail() {
        emailStore.save("ada@example.com")
        sessionStore.login(user: SessionUser(email: "ada@example.com"), token: "real_token")

        sessionStore.logout()

        XCTAssertNil(emailStore.email)
    }

    // MARK: - Storage details

    func testBlankSaveClearsRatherThanStoringEmpty() {
        emailStore.save("ada@example.com")

        emailStore.save("   ")

        XCTAssertNil(emailStore.email)
    }

    func testSaveTrimsWhitespace() {
        emailStore.save("  ada@example.com \n")

        XCTAssertEqual(emailStore.email, "ada@example.com")
    }

    func testStorageKeyIsPinned() {
        XCTAssertEqual(LastLoginEmailStore.storageKey, "zebra_last_login_email")
    }

    // MARK: - Fixtures

    /// Polls until the wizard's stream consumer has applied what was just yielded.
    private func waitUntil(timeout: Duration = .seconds(2), _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() {
            if ContinuousClock.now > deadline {
                XCTFail("condition never became true within \(timeout)")
                return
            }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    private static func loginPush() throws -> LoginPushData {
        let json = """
            {
              "push": {
                "channel": "login:test",
                "pub": {
                  "data": {
                    "type": "login",
                    "token": "real_token",
                    "user": {
                      "id": "u_1",
                      "email": "ada@example.com",
                      "firstName": "Ada",
                      "lastName": "Lovelace",
                      "role": "user",
                      "isFirstTimeLogin": false,
                      "hasPlaylist": true
                    }
                  }
                }
              }
            }
            """
        return try JSONDecoder().decode(CentrifugoLoginPush.self, from: Data(json.utf8)).push.pub.data
    }
}

// MARK: - Doubles

/// `login-or-register` that always succeeds with canned Centrifugo credentials.
private final class PrefillAuthService: AuthServiceProtocol, @unchecked Sendable {
    func loginOrRegister(email: String) async throws -> LoginOrRegisterResults {
        let json = """
            {
              "loginRequestId": "lr_1",
              "centrifugoToken": "t",
              "centrifugoChannel": "login:test",
              "centrifugoWsUrl": "wss://test.invalid/connection/websocket"
            }
            """
        return try JSONDecoder().decode(LoginOrRegisterResults.self, from: Data(json.utf8))
    }

    func currentUser() async throws -> CurrentUserData {
        throw AuthServiceError.unsuccessful(message: "not used")
    }

    func deleteAccount() async throws {
        throw AuthServiceError.unsuccessful(message: "not used")
    }
}

private final class PrefillEventSource: LoginEventSource, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<CentrifugoEvent>.Continuation?

    func connect(using credentials: LoginOrRegisterResults) -> AsyncStream<CentrifugoEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: CentrifugoEvent.self)
        lock.lock()
        self.continuation = continuation
        lock.unlock()
        return stream
    }

    func close() {
        lock.lock()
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

/// Holds the most recently opened source so a test can push into the stream the wizard is listening
/// on.
private final class PrefillEventBus: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: PrefillEventSource?

    func make() -> any LoginEventSource {
        let source = PrefillEventSource()
        lock.lock()
        latest = source
        lock.unlock()
        return source
    }

    func push(_ event: CentrifugoEvent) {
        lock.lock()
        let source = latest
        lock.unlock()
        source?.send(event)
    }
}
