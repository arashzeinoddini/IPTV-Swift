import Foundation
import SwiftUI
import ZebraCore
import ZebraDesignSystem

// MARK: - Launch gate

/// The one place the auth preview's launch-argument key is spelled.
///
/// `tvOSApp.swift` reads it inside a `#if DEBUG` branch and the acceptance instructions quote it, so
/// a test pins the literal — otherwise the app-side check and the documentation can drift. Mirrors
/// `GalleryLaunchArgument` exactly.
public enum AuthPreviewLaunchArgument {
    /// Add this to Xcode → Product → Scheme → Edit Scheme → Run → Arguments.
    public static let flag = "-ZebraAuthPreview"

    /// `true` when the flag was passed on the command line.
    ///
    /// `arguments` is injectable so the check itself is testable without a process launch.
    public static func isPresent(in arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(flag)
    }
}

// MARK: - Routes

/// What the harness can show. The wizard is one route with a debug rail beside it.
public enum AuthPreviewRoute: String, CaseIterable, Identifiable, Sendable {
    case splash
    case login
    case wizard

    public var id: String { rawValue }

    /// Debug-lab label. Deliberately **not** localized — the harness is an instrument, never
    /// shipped UI (the same call `ComponentGalleryScreen` makes).
    public var title: String {
        switch self {
        case .splash: return "Splash"
        case .login: return "Login (intro)"
        case .wizard: return "Login wizard"
        }
    }
}

// MARK: - Harness

/// The S1b debug entry point: the three screens, plus buttons that push Centrifugo events into the
/// wizard so every state is reachable without a backend.
///
/// Gated behind `-ZebraAuthPreview` in `tvOSApp.swift`. **Not** part of the app's navigation — S11
/// owns routing and the wiring is not approved yet (spec §1).
public struct AuthPreviewHarness: View {

    @State private var route: AuthPreviewRoute?
    @State private var backend = AuthPreviewBackend()
    @FocusState private var menuFocus: AuthPreviewRoute?

    private let logo: Image?

    /// - Parameter logo: the app catalog's `brand-logo`. The package cannot reach the app's catalog,
    ///   so `tvOSApp.swift` constructs `Image(AuthAssets.appLogoName)` and passes it down. `nil`
    ///   falls back to `AuthAssetPlaceholder`, which is what a package-only SwiftUI preview gets.
    public init(logo: Image? = nil) {
        self.logo = logo
    }

    public var body: some View {
        ZStack {
            switch route {
            case .none:
                menu
            case .splash:
                SplashScreen(logo: logo) { route = nil }
            case .login:
                LoginScreen(
                    logo: logo,
                    onSignIn: { open(.wizard) },
                    onContinueAsGuest: {
                        GuestLogin.apply(to: backend.sessionStore)
                        route = nil
                    }
                )
            case .wizard:
                wizardRoute
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZebraColors.background.ignoresSafeArea())
        .onExitCommand { route = nil }
    }

    // MARK: Menu

    private var menu: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Text("S1b — auth screens")
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textPrimary)

            Text("Back returns here from any screen.")
                .zebraTextStyle(ZebraTypography.control)
                .foregroundStyle(ZebraColors.textTertiary)

            ForEach(AuthPreviewRoute.allCases) { item in
                FocusableButton(item.title, variant: .ghost, size: .large) {
                    open(item)
                }
                .focused($menuFocus, equals: item)
            }

            // So `Explore First` (guest login) has something to show for itself.
            Text(backend.sessionDescription)
                .zebraTextStyle(ZebraTypography.footnote)
                .foregroundStyle(ZebraColors.textTertiary)
                .padding(.top, Spacing.medium)
        }
        .padding(Spacing.giant)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .focusSection()
        .defaultFocus($menuFocus, .splash)
    }

    /// Wiring the wizard's two callbacks is not decoration: `onCancel` is what makes Back work on
    /// the terminal error screen, which has no buttons at all (KI-27). Without it the wizard's own
    /// `.onExitCommand` would consume Back and never act on it — a focus trap.
    private func open(_ item: AuthPreviewRoute) {
        if item == .wizard {
            backend.resetWizard()
            backend.wizard.onCancel = { route = nil }
            // `onFinished` is deliberately left unset: in the real app it navigates away, but here
            // leaving the success screen up is the only way to actually look at the welcome-back
            // toast it fires alongside.
        }
        route = item
    }

    // MARK: Wizard + debug rail

    private var wizardRoute: some View {
        HStack(spacing: 0) {
            WizardLoginScreen(viewModel: backend.wizard, logo: logo)
                .frame(maxWidth: .infinity)

            AuthPreviewEventRail(backend: backend)
        }
    }
}

// MARK: - Event rail

/// The buttons that stand in for the server: they yield `CentrifugoEvent`s straight into whatever
/// stream the wizard is currently listening on.
///
/// Its own `.focusSection()` beside the wizard's, so the remote crosses between them by geometry
/// (focus-playbook rule 3) rather than by interception.
private struct AuthPreviewEventRail: View {
    let backend: AuthPreviewBackend

    @FocusState private var focus: String?

    private static let railWidth: CGFloat = 380

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("Server")
                    .zebraTextStyle(ZebraTypography.control)
                    .foregroundStyle(ZebraColors.textTertiary)

                button("connected") { backend.push(.connected) }
                button("login success") { backend.pushLoginSuccess() }
                button("error frame") { backend.push(.failed("Invalid or expired token")) }
                button("close 1006") { backend.push(.closed(code: 1006)) }

                Divider().overlay(ZebraColors.borderSubtle)

                button(backend.authService.isFailing ? "HTTP: failing" : "HTTP: ok") {
                    backend.authService.isFailing.toggle()
                }
                button("reset wizard") { backend.resetWizard() }

                Text(backend.stateDescription)
                    .zebraTextStyle(ZebraTypography.footnote)
                    .foregroundStyle(ZebraColors.textTertiary)
                    .padding(.top, Spacing.medium)
            }
            .padding(Spacing.xLarge)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: Self.railWidth)
        .focusSection()
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        FocusableButton(title, variant: .ghost, size: .medium, action: action)
            .frame(maxWidth: .infinity)
            .focused($focus, equals: title)
    }
}

// MARK: - Fake backend

/// Everything the harness needs to stand in for the network: an in-memory session, a canned auth
/// service, and a bus that owns whichever event stream the wizard last opened.
@MainActor
@Observable
final class AuthPreviewBackend {
    let sessionStore: SessionStore
    let authService: PreviewAuthService

    private(set) var wizard: LoginWizardViewModel

    @ObservationIgnored private let bus: PreviewEventBus

    init() {
        let bus = PreviewEventBus()
        let authService = PreviewAuthService()
        // Never the Keychain and never the real `UserDefaults`: the harness must not be able to
        // write a fake session that the shipping app then
        // reads back.
        let previewDefaults = UserDefaults(suiteName: Self.previewDefaultsSuite) ?? .standard
        let sessionStore = SessionStore(
            secureStore: InMemorySecureStore(),
            lastLoginEmail: LastLoginEmailStore(defaults: previewDefaults)
        )

        self.bus = bus
        self.authService = authService
        self.sessionStore = sessionStore
        self.wizard = AuthPreviewBackend.makeWizard(
            authService: authService,
            sessionStore: sessionStore,
            bus: bus
        )
    }

    private static let previewDefaultsSuite = "com.zebraiptv.tvos.authpreview"

    private static func makeWizard(
        authService: PreviewAuthService,
        sessionStore: SessionStore,
        bus: PreviewEventBus
    ) -> LoginWizardViewModel {
        LoginWizardViewModel(
            authService: authService,
            sessionStore: sessionStore,
            makeEventSource: { bus.makeSource() },
            email: "preview@zebraiptv.com",
            // Same reason as the session store above: the harness must not write anything the
            // shipping login screen would later read back as a pre-filled address.
            lastLoginEmail: LastLoginEmailStore(
                defaults: UserDefaults(suiteName: Self.previewDefaultsSuite) ?? .standard
            )
        )
    }

    func resetWizard() {
        wizard.disconnect()
        wizard = Self.makeWizard(authService: authService, sessionStore: sessionStore, bus: bus)
    }

    func push(_ event: CentrifugoEvent) {
        bus.push(event)
    }

    /// The login push has no memberwise init (`LoginPushData` is `Decodable` only, T1.2), so the
    /// harness decodes the same wire shape the fixture uses.
    func pushLoginSuccess() {
        guard let data = Self.loginPushJSON.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(CentrifugoLoginPush.self, from: data) else {
            return
        }
        bus.push(.loginSucceeded(envelope.push.pub.data))
    }

    var sessionDescription: String {
        guard let token = sessionStore.token else { return "session: none" }
        return "session: \(sessionStore.user?.email ?? "—")\ntoken: \(token)  guest: \(sessionStore.isGuest)"
    }

    var stateDescription: String {
        switch wizard.step {
        case .enterEmail: return "step: enterEmail\nemail: \(wizard.email)"
        case .checkEmail: return "step: checkEmail\nemail: \(wizard.email)"
        case .verified(.success): return "step: verified(success)"
        case .verified(.failure(let message)): return "step: verified(failure)\n\(message)"
        case .choosePlan(let variant): return "step: choosePlan(\(variant.rawValue))"
        }
    }

    private static let loginPushJSON = """
        {
          "push": {
            "channel": "login:preview",
            "pub": {
              "data": {
                "type": "login",
                "token": "preview_token",
                "user": {
                  "id": "u_preview",
                  "email": "preview@zebraiptv.com",
                  "firstName": "Preview",
                  "lastName": "User",
                  "role": "user",
                  "isFirstTimeLogin": false,
                  "hasPlaylist": true
                }
              }
            }
          }
        }
        """
}

/// A `LoginEventSource` whose stream the harness feeds by hand.
final class PreviewLoginEventSource: LoginEventSource, @unchecked Sendable {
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

/// Keeps hold of the most recently created source, so the rail's buttons always talk to the socket
/// the wizard is actually listening on (a resend builds a new one).
final class PreviewEventBus: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: PreviewLoginEventSource?

    func makeSource() -> any LoginEventSource {
        let source = PreviewLoginEventSource()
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

/// `login-or-register` without a network: canned credentials, or a thrown error when the rail's
/// `HTTP: failing` toggle is on.
final class PreviewAuthService: AuthServiceProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var failing = false

    var isFailing: Bool {
        get { lock.lock(); defer { lock.unlock() }; return failing }
        set { lock.lock(); failing = newValue; lock.unlock() }
    }

    func loginOrRegister(email: String) async throws -> LoginOrRegisterResults {
        if isFailing { throw AuthServiceError.unsuccessful(message: "preview failure") }
        return try Self.credentials()
    }

    func currentUser() async throws -> CurrentUserData {
        throw AuthServiceError.unsuccessful(message: "not implemented in the preview harness")
    }

    func deleteAccount() async throws {
        throw AuthServiceError.unsuccessful(message: "not implemented in the preview harness")
    }

    /// `LoginOrRegisterResults` is `Decodable` only (T1.2), so the canned value is decoded.
    private static func credentials() throws -> LoginOrRegisterResults {
        let json = """
            {
              "loginRequestId": "lr_preview",
              "centrifugoToken": "preview",
              "centrifugoChannel": "login:preview",
              "centrifugoWsUrl": "wss://preview.invalid/connection/websocket"
            }
            """
        return try JSONDecoder().decode(LoginOrRegisterResults.self, from: Data(json.utf8))
    }
}
