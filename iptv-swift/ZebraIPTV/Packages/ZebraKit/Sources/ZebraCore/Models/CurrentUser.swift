import Foundation

/// The signed-in user, as returned by `GET /v1/me` inside `results.data`.
///
/// There is deliberately **no `id`**: `/v1/me` does not return one (the Centrifugo login push does —
/// see `LoginPushData.User`). Do not add one.
///
/// `createdAt` stays a `String`; parse with `LenientDate.parse(_:)` when a `Date` is needed.
public struct CurrentUserData: Decodable, Sendable {
    public let email: String
    public let firstName: String
    /// `null` for accounts created through the login link flow.
    public let lastName: String?
    public let createdAt: String
    public let selectedPlaylist: UserSelectedPlaylist?
    public let subscription: SubscriptionData?
    public let isFirstTimeLogin: Bool
    public let isOnFreeTrial: Bool
    public let hasUsedFreeTrial: Bool

    private enum CodingKeys: String, CodingKey {
        case email, firstName, lastName, createdAt, selectedPlaylist, subscription
        case isFirstTimeLogin, isOnFreeTrial, hasUsedFreeTrial
    }

    /// `email` is the only required key; the remaining scalars tolerate absence so a trimmed-down
    /// `/v1/me` body still yields a usable user.
    ///
    /// Nested models degrade to `nil` when they are present but undecodable (a playlist missing its
    /// `id`, say) instead of failing the user decode: that cascade is exactly the forced logout
    /// **KI-23** removes.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        email = try container.decode(String.self, forKey: .email)
        firstName = container.decodeLenientString(forKey: .firstName)
        lastName = container.decodeLenientOptionalString(forKey: .lastName)
        createdAt = container.decodeLenientString(forKey: .createdAt)

        selectedPlaylist = container.decodeLenientNested(UserSelectedPlaylist.self, forKey: .selectedPlaylist)
        subscription = container.decodeLenientNested(SubscriptionData.self, forKey: .subscription)

        isFirstTimeLogin = container.decodeLenientBool(forKey: .isFirstTimeLogin)
        isOnFreeTrial = container.decodeLenientBool(forKey: .isOnFreeTrial)
        hasUsedFreeTrial = container.decodeLenientBool(forKey: .hasUsedFreeTrial)
    }
}
