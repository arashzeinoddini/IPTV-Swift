import Foundation

/// `POST /v1/auth/login-or-register` — the payload sits directly in `results`, with no `data`
/// wrapper, so the response decodes as `APIRawResultsResponse<LoginOrRegisterResults>`.
public struct LoginOrRegisterResults: Decodable, Sendable {
    public let loginRequestId: String
    public let centrifugoToken: String
    public let centrifugoChannel: String
    public let centrifugoWsUrl: String
}

/// `GET /v1/auth/poll-login-status?loginRequestId=…` — decodes as
/// `APIResponse<PollLoginStatusData>`; everything below `results` is optional because the endpoint
/// answers with an empty `results` while the login is still pending.
public struct PollLoginStatusData: Decodable, Sendable {
    public struct User: Decodable, Sendable {
        public let id: String
        public let email: String
        public let role: String
    }

    public let token: String?
    public let user: User?
}

/// The login confirmation that arrives over the Centrifugo WebSocket rather than over HTTP.
///
/// Wire shape: `{ push: { channel, pub: { data: LoginPushData } } }`.
///
/// `channel` is **lenient** (default `""`): the client never validates it (S1a §4.5), so a push that
/// omits it must not be the reason a login is lost. `pub` and `data` stay required — without them
/// there is no payload to act on.
public struct CentrifugoLoginPush: Decodable, Sendable {
    public struct Push: Decodable, Sendable {
        public struct Publication: Decodable, Sendable {
            public let data: LoginPushData
        }

        public let channel: String
        public let pub: Publication

        private enum CodingKeys: String, CodingKey {
            case channel, pub
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            channel = container.decodeLenientString(forKey: .channel)
            pub = try container.decode(Publication.self, forKey: .pub)
        }
    }

    public let push: Push
}

/// Payload of the Centrifugo login push.
///
/// Note the shape disagreement with `GET /v1/me`: this payload carries `user.id` and a non-null
/// `lastName`, while `/v1/me` has no `id` and a nullable `lastName`.
///
/// ## Leniency (T1.2b style) — why this matters more here than anywhere else
///
/// This is the **only** message that logs a user in. A strict decode of it is a login that silently
/// never happens (the wizard sits on "Check your email" forever, KI-26), which is exactly the bug
/// the owner hit on a real device. So `token` is the single required key — everything else defaults:
/// strings to `""`, flags to `false`, nested models to `nil`.
///
/// The tolerance is not invented; it matches what the shipped tvOS client did before S1c deleted it
/// (`appleApp-tvOS/Managers/CentrifugoLoginService.swift`, `LoginSuccessPayload` /
/// `LoginSuccessUser` + `parseLoginSuccessPayload`): every field but `token` was `Optional`, and the
/// identity fields were read from **either** `user` **or** the payload root, in **either**
/// camelCase **or** snake_case.
public struct LoginPushData: Decodable, Sendable {
    public struct User: Decodable, Sendable {
        /// Present here even though `/v1/me` has no `id`. `""` when the push omits it.
        public let id: String
        public let email: String
        public let firstName: String
        /// Non-null here, nullable on `/v1/me`. `""` when the push omits it.
        public let lastName: String
        public let role: String
        public let isFirstTimeLogin: Bool
        public let hasPlaylist: Bool

        init(
            id: String,
            email: String,
            firstName: String,
            lastName: String,
            role: String,
            isFirstTimeLogin: Bool,
            hasPlaylist: Bool
        ) {
            self.id = id
            self.email = email
            self.firstName = firstName
            self.lastName = lastName
            self.role = role
            self.isFirstTimeLogin = isFirstTimeLogin
            self.hasPlaylist = hasPlaylist
        }

        fileprivate enum CodingKeys: String, CodingKey {
            case id, email, role
            case firstName
            case firstNameSnake = "first_name"
            case lastName
            case lastNameSnake = "last_name"
            case isFirstTimeLogin
            case isFirstTimeLoginSnake = "is_first_time_login"
            case hasPlaylist
            case hasPlaylistSnake = "has_playlist"
        }

        /// Nothing throws: an absent, null or wrongly-typed field is a default, never a lost login.
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(fromLenient: container)
        }

        /// Shared by `init(from:)` and by `LoginPushData`'s root-level fallback, so both scopes read
        /// the same key spellings.
        fileprivate init(fromLenient container: KeyedDecodingContainer<CodingKeys>) {
            id = container.decodeLenientString(forKey: .id)
            email = container.decodeLenientString(forKey: .email)
            firstName = container.decodeLenientString(forFirstOf: [.firstName, .firstNameSnake])
            lastName = container.decodeLenientString(forFirstOf: [.lastName, .lastNameSnake])
            role = container.decodeLenientString(forKey: .role)
            isFirstTimeLogin = container.decodeLenientBool(
                forFirstOf: [.isFirstTimeLogin, .isFirstTimeLoginSnake]
            )
            hasPlaylist = container.decodeLenientBool(forFirstOf: [.hasPlaylist, .hasPlaylistSnake])
        }

        /// The user a push with no `user` object at all describes: nobody, but a usable value.
        static let empty = User(
            id: "",
            email: "",
            firstName: "",
            lastName: "",
            role: "",
            isFirstTimeLogin: false,
            hasPlaylist: false
        )
    }

    /// `"login"` or `"login_success"` in practice — see `CentrifugoPushType`. `""` when the push
    /// omits it (the client has already decided the frame is a login by then).
    public let type: String
    /// **The one required key.** A push with no usable token cannot produce a session, so this is
    /// the only field whose absence still throws — see `MissingToken`.
    public let token: String
    public let user: User
    /// Optional in Swift although the web client's type declares it required: a partial push must
    /// not break the login flow.
    public let subscription: SubscriptionData?
    /// Optional in Swift although the web client's type declares it required: a partial push must
    /// not break the login flow.
    public let selectedPlaylist: UserSelectedPlaylist?

    /// Thrown when the payload carries no non-empty `token`. Deliberately the *only* failure mode.
    public struct MissingToken: Error, CustomStringConvertible {
        public let description = "the Centrifugo login push carries no token"
    }

    public init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: RootKeys.self)
        // The *same* container read through `User`'s keys, which is how the payload root doubles as a
        // fallback user — the legacy client's `LoginSuccessPayload` declared those keys at the root too.
        let rootAsUser = try decoder.container(keyedBy: User.CodingKeys.self)

        guard let token = root.decodeLenientOptionalString(forKey: .token), !token.isEmpty else {
            throw MissingToken()
        }
        self.token = token
        type = root.decodeLenientString(forKey: .type)

        // `user` first, then the payload root — the legacy client read `firstName`, `lastName`, `id`,
        // `role` and `isFirstTimeLogin` from both scopes, and so does this.
        let nested = root.decodeLenientNested(User.self, forKey: .user) ?? User.empty
        let fallback = User(fromLenient: rootAsUser)
        user = User(
            id: firstNonEmpty(nested.id, fallback.id),
            email: firstNonEmpty(nested.email, fallback.email),
            firstName: firstNonEmpty(nested.firstName, fallback.firstName),
            lastName: firstNonEmpty(nested.lastName, fallback.lastName),
            role: firstNonEmpty(nested.role, fallback.role),
            // Either scope may carry the flag; `true` anywhere wins, because the only cost of a
            // false positive is showing the first-time-login path to a returning user.
            isFirstTimeLogin: nested.isFirstTimeLogin || fallback.isFirstTimeLogin,
            hasPlaylist: nested.hasPlaylist || fallback.hasPlaylist
        )

        // `decodeLenientNested`, not `decodeIfPresent`: a subscription or playlist that is *present*
        // but undecodable must degrade to `nil` rather than cost the user their login (KI-23).
        subscription = root.decodeLenientNested(SubscriptionData.self, forKey: .subscription)
        selectedPlaylist = root.decodeLenientNested(UserSelectedPlaylist.self, forKey: .selectedPlaylist)
    }

    private enum RootKeys: String, CodingKey {
        case type, token, user, subscription, selectedPlaylist
    }
}

// MARK: - Local decoding helpers

private extension KeyedDecodingContainer {
    /// `decodeLenientString(forKey:)` over several key spellings (camelCase first, then snake_case),
    /// mirroring the existing `decodeLenientBool(forFirstOf:default:)`.
    func decodeLenientString(forFirstOf keys: [Key], default defaultValue: String = "") -> String {
        for key in keys {
            if let text = decodeLenientOptionalString(forKey: key) {
                return text
            }
        }
        return defaultValue
    }
}

/// The first non-empty of two candidates. Lets a blank inside `user` fall through to the payload
/// root without treating `""` as a decided value.
private func firstNonEmpty(_ primary: String, _ fallback: String) -> String {
    primary.isEmpty ? fallback : primary
}
