import Foundation



@inline(__always)
private func debugPrettyPrintJSON(_ data: Data, prefix: String = "") {
    #if DEBUG
    if let object = try? JSONSerialization.jsonObject(with: data, options: []),
       let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes, .sortedKeys, .prettyPrinted]),
       let text = String(data: pretty, encoding: .utf8) {
        if prefix.isEmpty {
            debugPrint(text)
        } else {
            debugPrint("\(prefix)\n\(text)")
        }
    } else if let text = String(data: data, encoding: .utf8) {
        if prefix.isEmpty {
            debugPrint(text)
        } else {
            debugPrint("\(prefix)\n\(text)")
        }
    } else {
        debugPrint(prefix.isEmpty ? "<non-utf8 data>" : "\(prefix)\n<non-utf8 data>")
    }
    #endif
}



struct LoginSessionData: Decodable {
    let loginRequestId: String
    let centrifugoToken: String
    let centrifugoChannel: String
    let centrifugoWsUrl: String
}

struct LoginSuccessUser: Decodable {
    let id: String?
    let email: String?
    let role: String?
    let firstName: String?
    let lastName: String?
    let isFirstTimeLogin: Bool?
    let hasPlaylist: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, email, role
        case firstName = "firstName"
        case lastName = "lastName"
        case isFirstTimeLogin
        case hasPlaylist
    }
}

struct LoginSuccessPayload: Decodable {
    let type: String?
    let token: String
    let user: LoginSuccessUser?
    let isFirstTimeLogin: Bool?
    let playlists: [LoginSuccessPlaylist]?
    let selectedPlaylist: SelectedPlaylist?
    let firstName: String?
    let lastName: String?
    let id: String?
    let role: String?

    private enum CodingKeys: String, CodingKey {
        case type, token, user, role, id
        case isFirstTimeLogin
        case playlists = "playLists"
        case playlistsAlt = "playlists"
        case selectedPlaylist
        case firstName = "first_name"
        case lastName = "last_name"
    }

    init(
        type: String?,
        token: String,
        user: LoginSuccessUser?,
        isFirstTimeLogin: Bool?,
        playlists: [LoginSuccessPlaylist]?,
        selectedPlaylist: SelectedPlaylist?,
        firstName: String?,
        lastName: String?,
        id: String?,
        role: String?
    ) {
        self.type = type
        self.token = token
        self.user = user
        self.isFirstTimeLogin = isFirstTimeLogin
        self.playlists = playlists
        self.selectedPlaylist = selectedPlaylist
        self.firstName = firstName
        self.lastName = lastName
        self.id = id
        self.role = role
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decodeIfPresent(String.self, forKey: .type)
        token = try container.decode(String.self, forKey: .token)
        user = try container.decodeIfPresent(LoginSuccessUser.self, forKey: .user)
        isFirstTimeLogin = try container.decodeIfPresent(Bool.self, forKey: .isFirstTimeLogin)
        selectedPlaylist = try container.decodeIfPresent(SelectedPlaylist.self, forKey: .selectedPlaylist)
        firstName = try container.decodeIfPresent(String.self, forKey: .firstName)
        lastName = try container.decodeIfPresent(String.self, forKey: .lastName)
        id = try container.decodeIfPresent(String.self, forKey: .id)
        role = try container.decodeIfPresent(String.self, forKey: .role)

        
        playlists =
            try container.decodeIfPresent([LoginSuccessPlaylist].self, forKey: .playlists) ??
            container.decodeIfPresent([LoginSuccessPlaylist].self, forKey: .playlistsAlt)
    }
}

struct LoginSuccessPlaylist: Decodable {
    let id: String
    let userId: String?
    let providerUrl: String
    let configUsername: String
    let title: String?
    let isSelected: Bool
    let status: String
    let serverInfo: LoginSuccessServerInfo?
    let expireAt: String?
    let vodCount: Int?
    let seriesCount: Int?
    let liveCount: Int?
    let sameGroupId: String?
    let errorMessage: String?
    let lastSyncAt: String?
    let createdAt: String?
    let updatedAt: String?
    let accountInfo: LoginSuccessAccountInfo?
}

struct LoginSuccessServerInfo: Decodable {
    let url: String?
    let port: String?
    let https_port: String?
    let server_protocol: String?
    let timezone: String?
    let rtmp_port: String?
    let process: Bool?
    let time_now: String?
    let timestamp_now: Int?
}

struct LoginSuccessAccountInfo: Decodable {
    let status: String?
    let is_trial: Bool?
    let max_connections: String?
    let active_cons: String?
    let allowed_output_formats: [String]?
    let auth: Int?
    let created_at: String?
    let exp_date: String?
    let message: String?
    let password: String?
    let username: String?
}

struct SelectedPlaylist: Decodable {
    let title: String?
    let url: String
    let username: String
    let password: String
    let expireAt: String?
    let status: String
    let vodCount: Int
    let seriesCount: Int
    let liveCount: Int
    let createdAt: String
    let updatedAt: String
    let lastSyncAt: String?
}




/// **The mid-session login hand-off, and nothing else left.**
///
/// This was a `UserDefaults` session store: `zebraiptv_auth_token`, `zebraiptv_auth_email`,
/// `zebraiptv_auth_login_request_id` and `zebraiptv_auth_base_url`, written here and read directly by
/// Kotlin — `PlatformTokenProvider.kt` authenticated every KMP call from the token key, and
/// `ContentFeedView` built its URLs from the base-URL key. T1.3 moved the session into the Keychain and
/// left these as a write-only mirror for those readers.
///
/// **All four readers were Kotlin, and Kotlin is gone**, so all four keys were write-only: the app wrote
/// them on every login and nothing on either side ever read them back. They are not written any more.
///
/// What survives is the hook, which was never about storage. Two mid-session login flows still live in
/// this target — `Components/LoginFlowModifier.swift` (reached from `GuestLoginView` in Account and Live
/// TV) and `ViewModels/OnboardingViewModelWrapper.swift` (reached from the intro) — and neither has
/// `SessionStore` in scope. Without the forward, a user who signed in from one of those screens would
/// still be gated as a guest by the thirteen `SessionStore` gates, and the next launch would find no
/// Keychain blob and send them back to the login screen.
final class AuthSessionStore {
    static let shared = AuthSessionStore()

    /// Installed by `tvOSApp.installLegacyLoginBridge()`. Forwards the token into the real session.
    var onSave: (@MainActor (_ token: String, _ email: String?) -> Void)?

    private init() {}

    func save(token: String, email: String?) {
        let hook = onSave
        Task { @MainActor in hook?(token, email) }
    }
}



enum CentrifugoLoginError: LocalizedError {
    case invalidBaseURL
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "Invalid server URL"
        case .invalidResponse:
            return "Unable to read server response"
        case .server(let message):
            return message
        }
    }
}
/// ⚠️ **Legacy, kept alive on purpose.** S1c replaced this on the boot path with
/// `ZebraCore.AuthService` + `CentrifugoClient`, but `Components/LoginFlowModifier.swift` and
/// `ViewModels/OnboardingViewModelWrapper.swift` are the *mid-session* login flow (Account, Live TV),
/// which is out of this slice's scope and must keep compiling (spec §5.3).
///
/// S1c did delete the part nothing needs any more: `pollLoginStatus`, its three envelope types, and
/// the ~130-line `parseLoginSuccessPayload` `JSONSerialization` fallback. Their only caller was
/// `ContentFeedView.pollLoginStatusIfNeeded`, which is gone (KI-36).
final class CentrifugoLoginService {
    private let baseURL: URL
    private let session: URLSession
    private let decoder = JSONDecoder()
    var baseUrlString: String {
        baseURL.absoluteString
    }

    init(baseURL: String, session: URLSession = .shared) throws {
        guard let url = URL(string: baseURL) else {
            throw CentrifugoLoginError.invalidBaseURL
        }
        self.baseURL = url
        self.session = session
    }

    func loginOrRegister(email: String) async throws -> LoginSessionData {
        let url = baseURL
            .appendingPathComponent("api")
            .appendingPathComponent("v1")
            .appendingPathComponent("auth")
            .appendingPathComponent("login-or-register")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(["email": email])

        let (data, response) = try await session.data(for: request)
        
        
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw CentrifugoLoginError.invalidResponse
        }
        


        guard (200...299).contains(httpResponse.statusCode) else {
            let message = (try? decoder.decode(LoginRequestEnvelope.self, from: data).message)
                ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            throw CentrifugoLoginError.server(message ?? "Unable to read server response")
        }

        if let envelope = try? decoder.decode(LoginRequestEnvelope.self, from: data),
           envelope.success == true,
           let sessionData = envelope.results?.data {
            return sessionData
        }

        if let fallback = parseLoginSessionData(from: data) {
            return fallback
        }

        throw CentrifugoLoginError.invalidResponse
    }

}

private struct LoginRequestEnvelope: Decodable {
    let status: Int?
    let success: Bool?
    let message: String?
    let results: LoginRequestResults?
}

private struct LoginRequestResults: Decodable {
    let data: LoginSessionData
}

private func parseLoginSessionData(from data: Data) -> LoginSessionData? {
    guard
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let results = json["results"] as? [String: Any],
        let loginRequestId = results["loginRequestId"] as? String,
        let centrifugoToken = results["centrifugoToken"] as? String,
        let centrifugoChannel = results["centrifugoChannel"] as? String,
        let centrifugoWsUrl = results["centrifugoWsUrl"] as? String
    else {
        return nil
    }

    return LoginSessionData(
        loginRequestId: loginRequestId,
        centrifugoToken: centrifugoToken,
        centrifugoChannel: centrifugoChannel,
        centrifugoWsUrl: centrifugoWsUrl
    )
}

final class CentrifugoRealtimeClient: NSObject {
    var onConnected: (() -> Void)?
    var onLoginSuccess: ((LoginSuccessPayload) -> Void)?
    var onError: ((String) -> Void)?

    private var webSocketTask: URLSessionWebSocketTask?
    private let decoder = JSONDecoder()
    private let session: URLSession

    override init() {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = true
        self.session = URLSession(configuration: configuration)
        super.init()
    }

    func connect(with data: LoginSessionData) {
        disconnect()

        guard let url = URL(string: data.centrifugoWsUrl) else {
            onError?("Invalid WebSocket URL")
            return
        }

        let task = session.webSocketTask(with: url)
        webSocketTask = task
        task.resume()

        
        let connectMessage: [String: Any] = [
            "id": 1,
            "connect": [
                "token": data.centrifugoToken
            ]
        ]
        send(json: connectMessage)
        listen()
    }

    func disconnect() {
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
    }

    private func listen() {
        webSocketTask?.receive { [weak self] result in
            guard let self else { return }

            switch result {
            case .failure(let error):
                self.onError?(error.localizedDescription)

            case .success(let message):
                switch message {
                case .string(let text):
                    self.handle(message: text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        self.handle(message: text)
                    }
                @unknown default:
                    break
                }

                
                self.listen()
            }
        }
    }

    private func handle(message: String) {
        
        guard let data = message.data(using: .utf8) else { return }

        
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           object.isEmpty {
            
            sendRawPong()
            return
        }
        debugPrettyPrintJSON(data, prefix: "Centrifugo WS message JSON:")
        guard let envelope = try? decoder.decode(CentrifugoEnvelope.self, from: data) else {
            
            return
        }

        if envelope.connect != nil {
            
            onConnected?()
            return
        }

        if let push = envelope.push,
           let payload = push.pub?.data {
            let eventType = payload.type?.lowercased()
            if eventType == "login_success" || eventType == "login" {
            
            debugPrint("login_success payload: \(payload)")

            onLoginSuccess?(payload)
            return
            }
        }

        if let error = envelope.error {
            
            onError?(error.message ?? "Centrifugo error")
        }
    }

    private func sendRawPong() {
        webSocketTask?.send(.string("{}")) { _ in }
    }

    private func send(json: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(json),
              let data = try? JSONSerialization.data(withJSONObject: json),
              let text = String(data: data, encoding: .utf8) else {
            return
        }

        webSocketTask?.send(.string(text)) { [weak self] error in
            if let error = error {
                self?.onError?(error.localizedDescription)
            }
        }
    }
}

private struct CentrifugoEnvelope: Decodable {
    let connect: ConnectResponse?
    let push: PushEnvelope?
    let error: CentrifugoServerError?
}

private struct ConnectResponse: Decodable {
    let client: String?
    let subs: [String: CentrifugoSubscription]?
}

private struct CentrifugoSubscription: Decodable {}

private struct PushEnvelope: Decodable {
    let channel: String?
    let pub: PubEnvelope?
}

private struct PubEnvelope: Decodable {
    let data: LoginSuccessPayload?
}

private struct CentrifugoServerError: Decodable {
    let code: Int?
    let message: String?
}
