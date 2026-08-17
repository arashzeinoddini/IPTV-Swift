import SwiftUI
import ZebraCore

// MARK: - View extension (public API — unchanged for callers)

extension View {
    /// Attaches the full magic-link login flow to this view.
    /// Set `isPresented` to `true` from a Login button to open the email modal.
    ///
    /// Usage:
    ///   .loginFlow(isPresented: $showLogin) { /* called on success */ }
    func loginFlow(
        isPresented: Binding<Bool>,
        onSuccess: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        // Directly instantiate the generic container with `self` as the content.
        // This avoids ViewModifier entirely — ViewModifier.Content cannot be proven
        // to conform to View at the AnyView/generic call site, breaking compilation.
        // Inside `extension View`, Self: View is always satisfied.
        LoginFlowContainer(content: self, isPresented: isPresented, onSuccess: onSuccess, onDismiss: onDismiss)
    }
}

// MARK: - Private container View (owns all login-flow state)

/// Wraps any host view and overlays the magic-link login modals on top.
/// Being a concrete `View` (not a `ViewModifier`) allows `@FocusState` and
/// `@Namespace` to work correctly on tvOS.
private struct LoginFlowContainer<C: View>: View {

    let content: C
    @Binding var isPresented: Bool
    var onSuccess: (() -> Void)?
    var onDismiss: (() -> Void)?

    @EnvironmentObject private var navigationViewModel: NavigationViewModel
    @Namespace private var modalFocusNamespace

    // MARK: - Email entry state
    @State private var showEmailEntryModal = false
    @State private var email = ""
    @State private var emailErrorMessage: String?
    @State private var isEmailLoading = false
    @State private var isValidEmail = false
    @FocusState private var isEmailFieldFocused: Bool

    // MARK: - Verification waiting state
    @State private var showEmailVerificationWaiting = false
    @State private var activeLoginRequestId: String?
    @State private var realtimeClient: CentrifugoRealtimeClient?

    private let baseUrl = APIConfiguration.host

    // MARK: - Body

    var body: some View {
        ZStack {
            content
                .disabled(showEmailEntryModal || showEmailVerificationWaiting)
                .allowsHitTesting(!(showEmailEntryModal || showEmailVerificationWaiting))

            if showEmailEntryModal {
                ZStack {
                    ZebraIPTVTheme.Colors.background.opacity(0.8)
                        .ignoresSafeArea()

                    EmailEntryModal(
                        email: $email,
                        errorMessage: $emailErrorMessage,
                        isLoading: $isEmailLoading,
                        isValidEmail: $isValidEmail,
                        isEmailFieldFocused: $isEmailFieldFocused,
                        onBack: { dismissEmailEntry() },
                        onSendMagicLink: {
                            Task { await loginOrRegister() }
                        }
                    )
                }
                .focusScope(modalFocusNamespace)
                .onMoveCommand { _ in }
                .onExitCommand { dismissEmailEntry() }
                .onAppear { navigationViewModel.isModalPresented = true }
            }

            if showEmailVerificationWaiting {
                ZStack {
                    ZebraIPTVTheme.Colors.background.opacity(0.8)
                        .ignoresSafeArea()

                    EmailVerificationWaitingModal(
                        email: email,
                        isLoading: isEmailLoading,
                        errorMessage: emailErrorMessage,
                        onChangeEmail: {
                            stopRealtimeFlow()
                            emailErrorMessage = nil
                            showEmailVerificationWaiting = false
                            showEmailEntryModal = true
                        },
                        onResend: {
                            Task { await loginOrRegister() }
                        }
                    )
                }
                .focusScope(modalFocusNamespace)
                .onMoveCommand { _ in }
                .onExitCommand {
                    stopRealtimeFlow()
                    emailErrorMessage = nil
                    showEmailVerificationWaiting = false
                    showEmailEntryModal = true
                }
                .onAppear { navigationViewModel.isModalPresented = true }
                .onDisappear { stopRealtimeFlow() }
            }
        }
        .onChange(of: isPresented) { _, newValue in
            guard newValue else { return }
            isPresented = false
            showEmailEntryModal = true
            isEmailFieldFocused = true
        }
        .onChange(of: email) { _, newValue in
            isValidEmail = isValidEmailFormat(newValue)
        }
    }

    // MARK: - Helpers

    private func dismissEmailEntry() {
        showEmailEntryModal = false
        navigationViewModel.isModalPresented = false
        // Suppress sidebar from stealing focus (same pattern as AccountContentView.restoreContentFocusAfterModal).
        navigationViewModel.isSidebarFocused = false
        navigationViewModel.collapseSidebar()
        email = ""
        emailErrorMessage = nil
        // Wait for SwiftUI to remove the modal overlay, then let the caller restore focus.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            onDismiss?()
        }
    }

    private func isValidEmailFormat(_ email: String) -> Bool {
        let regex = "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,64}"
        return NSPredicate(format: "SELF MATCHES %@", regex).evaluate(with: email)
    }

    // MARK: - Login network flow

    @MainActor
    private func loginOrRegister() async {
        guard !isEmailLoading else { return }
        isEmailLoading = true
        emailErrorMessage = nil

        do {
            let service = try CentrifugoLoginService(baseURL: baseUrl)

            let sessionData = try await service.loginOrRegister(email: email)
            activeLoginRequestId = sessionData.loginRequestId

            showEmailEntryModal = false
            showEmailVerificationWaiting = true
            startRealtimeFlow(with: sessionData)
        } catch {
            isEmailLoading = false
            emailErrorMessage = (error as? CentrifugoLoginError)?.localizedDescription
                ?? error.localizedDescription
        }
    }

    private func startRealtimeFlow(with sessionData: LoginSessionData) {
        stopRealtimeFlow()
        let client = CentrifugoRealtimeClient()
        realtimeClient = client
        emailErrorMessage = nil

        client.onConnected = {
            Task { @MainActor in isEmailLoading = false }
        }
        client.onLoginSuccess = { payload in
            Task { @MainActor in handleRealtimeLoginSuccess(payload) }
        }
        client.onError = { _ in
            Task { @MainActor in
                emailErrorMessage = "Connection error. Please try again."
                isEmailLoading = false
            }
        }
        client.connect(with: sessionData)
    }

    @MainActor
    private func handleRealtimeLoginSuccess(_ payload: LoginSuccessPayload) {
        stopRealtimeFlow()
        isEmailLoading = false
        emailErrorMessage = nil
        AuthSessionStore.shared.save(token: payload.token, email: payload.user?.email ?? email)

        if let selectedPlaylist = payload.selectedPlaylist {
            PlaylistManager.shared.remember(
                url: selectedPlaylist.url,
                username: selectedPlaylist.username,
                password: selectedPlaylist.password
            )
        }

        navigationViewModel.isModalPresented = false
        showEmailVerificationWaiting = false
        showEmailEntryModal = false
        email = ""
        activeLoginRequestId = nil

        onSuccess?()
    }

    private func stopRealtimeFlow() {
        realtimeClient?.onError = nil
        realtimeClient?.onConnected = nil
        realtimeClient?.onLoginSuccess = nil
        realtimeClient?.disconnect()
        realtimeClient = nil
    }
}
