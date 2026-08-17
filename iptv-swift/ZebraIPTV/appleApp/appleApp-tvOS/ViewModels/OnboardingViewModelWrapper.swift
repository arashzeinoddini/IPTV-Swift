import SwiftUI
import ZebraCore

@MainActor
class OnboardingViewModelWrapper: ObservableObject {
    
    @Published var currentState: OnboardingState = .intro
    @Published var email: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var animateContent: Bool = false
    @Published var isViewModelReady: Bool = false
    @Published var isValidEmail: Bool = false
    @Published var isAuthenticated: Bool = false
    @Published var postLoginAction: PostLoginAction?

    
    private var isInitializing = false
    
    
    private var loginService: CentrifugoLoginService?
    private var realtimeClient: CentrifugoRealtimeClient?
    private var fallbackTask: Task<Void, Never>?
    private var activeLoginRequestId: String?
    private let defaultBaseUrl = APIConfiguration.host

    
    enum OnboardingState {
        case intro
        case enterEmail
        case emailVerificationWaiting
        case emailVerified
        case addingPlaylist
    }

    enum PostLoginAction: Equatable {
        case showAddPlaylist(firstName: String?)
        case welcomeAdd(firstName: String?)
        case welcomeManage(firstName: String?)
        case welcomeBack(firstName: String?)
        case welcomeSelect(firstName: String?)
    }

    
    init() {
        Task { @MainActor in
            await initialize()
        }
    }

    func initialize() async {
        
        if isInitializing {
            return
        }

        isInitializing = true

        loginService = try? CentrifugoLoginService(baseURL: defaultBaseUrl)
        isViewModelReady = true
        isInitializing = false
    }

    

    func updateEmail(_ newEmail: String) {
        let trimmedEmail = newEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        email = trimmedEmail
        isValidEmail = validateEmail(trimmedEmail)
    }

    
    private func validateEmail(_ email: String) -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let emailRegex = "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,64}"
        let emailPredicate = NSPredicate(format: "SELF MATCHES %@", emailRegex)
        return emailPredicate.evaluate(with: trimmedEmail)
    }

    func showEmailEntry() {
        errorMessage = nil
        isLoading = false
        isAuthenticated = false
        currentState = .enterEmail
    }

    func handleBack() {
        stopRealtimeFlow()
        errorMessage = nil
        isLoading = false
        isAuthenticated = false
        activeLoginRequestId = nil

        switch currentState {
        case .enterEmail:
            currentState = .intro
            email = ""
            isValidEmail = false
            animateContent = true
        case .emailVerificationWaiting, .emailVerified:
            currentState = .enterEmail
        case .intro, .addingPlaylist:
            break
        }
    }

    func sendMagicLink() async {
        if isLoading {
            return
        }
        
        guard isValidEmail else {
            errorMessage = "Please enter a valid email address"
            return
        }

        do {
            let service = try getLoginService()
            isLoading = true
            errorMessage = nil

            let sessionData = try await service.loginOrRegister(email: email)
            activeLoginRequestId = sessionData.loginRequestId
            currentState = .emailVerificationWaiting
            startRealtimeFlow(with: sessionData)
        } catch {
            if let loginError = error as? CentrifugoLoginError {
                errorMessage = loginError.localizedDescription
            } else {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    func setAnimateContent(_ animate: Bool) {
        animateContent = animate
    }
    
    func resendMagicLink() async {
        guard !email.isEmpty else {
            errorMessage = "Add an email first"
            return
        }
        await sendMagicLink()
    }
    
    
    
    private func startRealtimeFlow(with sessionData: LoginSessionData) {
        stopRealtimeFlow()
        
        let client = CentrifugoRealtimeClient()
        realtimeClient = client
        errorMessage = nil
        
        client.onConnected = { [weak self] in
            Task { @MainActor in
                self?.isLoading = false
            }
        }
        
        client.onLoginSuccess = { [weak self] payload in
            Task { @MainActor in
                self?.handleLoginSuccess(payload)
            }
        }
        
        client.onError = { [weak self] message in
            Task { @MainActor in
                self?.errorMessage = message
                self?.isLoading = false
            }
        }
        
        client.connect(with: sessionData)
    }
    
    private func stopRealtimeFlow() {
        fallbackTask?.cancel()
        fallbackTask = nil
        realtimeClient?.disconnect()
        realtimeClient = nil
    }
    
    @MainActor
    private func handleLoginSuccess(_ payload: LoginSuccessPayload) {
        guard !isAuthenticated else { return }
        stopRealtimeFlow()

        isAuthenticated = true
        isLoading = false
        errorMessage = nil
        AuthSessionStore.shared.save(token: payload.token, email: payload.user?.email ?? email)

        
        
        handlePlaylistsFromPayload(
            payload.playlists ?? [],
            selectedPlaylist: payload.selectedPlaylist,
            firstName: payload.firstName ?? payload.user?.firstName,
            isFirstTime: payload.isFirstTimeLogin ?? payload.user?.isFirstTimeLogin ?? false
        )

        currentState = .emailVerified
    }

    private func handlePlaylistsFromPayload(
        _ playlists: [LoginSuccessPlaylist],
        selectedPlaylist: SelectedPlaylist?,
        firstName: String?,
        isFirstTime: Bool
    ) {
        let selected = playlists.first(where: { $0.isSelected }) ?? playlists.first

        let name = firstName
        if isFirstTime {
            postLoginAction = .welcomeAdd(firstName: name)
            return
        }

        
        if playlists.isEmpty {
            postLoginAction = .welcomeAdd(firstName: name)
            return
        }

        
        if let selected {
            let password = selectedPlaylist?.password ?? ""
            PlaylistManager.shared.remember(
                url: selected.providerUrl,
                username: selected.configUsername,
                password: password
            )

            if isExpired(status: selected.status, expireAt: selected.expireAt) {
                postLoginAction = .welcomeManage(firstName: name)
            } else {
                
                postLoginAction = .welcomeBack(firstName: name)
            }
            return
        }

        
        let allExpired = playlists.allSatisfy { isExpired(status: $0.status, expireAt: $0.expireAt) }
        let anyValid = playlists.contains { !isExpired(status: $0.status, expireAt: $0.expireAt) }

        if allExpired {
            postLoginAction = .welcomeManage(firstName: name)
        } else if anyValid {
            postLoginAction = .welcomeSelect(firstName: name)
        } else {
            postLoginAction = .welcomeAdd(firstName: name)
        }
    }

    private func getLoginService() throws -> CentrifugoLoginService {
        if let loginService {
            return loginService
        }
        let service = try CentrifugoLoginService(baseURL: defaultBaseUrl)
        loginService = service
        return service
    }

    

    private func isExpired(status: String, expireAt: String?) -> Bool {
        if status.lowercased() == "expired" || status.lowercased() == "error" {
            return true
        }
        guard let expireAt else { return false }
        if let date = ISO8601DateFormatter().date(from: expireAt) {
            return date < Date()
        }
        return false
    }

    
    deinit {
        let capturedFallback = fallbackTask
        let capturedClient = realtimeClient
        Task { @MainActor in
            capturedFallback?.cancel()
            capturedClient?.disconnect()
        }
    }
}
