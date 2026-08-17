import Foundation

/// The persisted session — exactly the seven fields the web client writes to disk, no more.
///
/// `isAuthenticated`, `isGuest` and `isLoading` are deliberately **absent**: all three are derived on
/// load (T1.3 §3.2), and persisting them would let a stale flag outlive the data it describes.
public struct SessionSnapshot: Codable, Equatable, Sendable {
    public let user: SessionUser?
    public let token: String?
    public let selectedPlaylist: UserSelectedPlaylist?
    public let isFirstTimeLogin: Bool
    public let subscriptionPlan: SubscriptionData?
    public let isOnFreeTrial: Bool
    public let hasUsedFreeTrial: Bool

    public init(
        user: SessionUser? = nil,
        token: String? = nil,
        selectedPlaylist: UserSelectedPlaylist? = nil,
        isFirstTimeLogin: Bool = false,
        subscriptionPlan: SubscriptionData? = nil,
        isOnFreeTrial: Bool = false,
        hasUsedFreeTrial: Bool = false
    ) {
        self.user = user
        self.token = token
        self.selectedPlaylist = selectedPlaylist
        self.isFirstTimeLogin = isFirstTimeLogin
        self.subscriptionPlan = subscriptionPlan
        self.isOnFreeTrial = isOnFreeTrial
        self.hasUsedFreeTrial = hasUsedFreeTrial
    }
}

/// The identity half of the session.
///
/// Intentionally narrower than the web client's `User`: `avatar`, `preferences`, `createdAt` and
/// `updatedAt` exist in the TypeScript type but no call site ever sets them, so they are dropped
/// (T1.3 §3.2 / §8).
public struct SessionUser: Codable, Equatable, Sendable {
    public let email: String
    public let firstName: String
    public let lastName: String

    public init(email: String, firstName: String = "", lastName: String = "") {
        self.email = email
        self.firstName = firstName
        self.lastName = lastName
    }
}

// MARK: - T1.3 support for the T1.2 wire models
//
// `SessionSnapshot` has to be `Codable` + `Equatable`, which its members were not: T1.2 shipped
// `SubscriptionData`, `PaymentPlan` and `UserSelectedPlaylist` as `Decodable` only. Spec §3.2 allows
// adding the missing conformances "without changing any field or its decoding".
//
// `PaymentPlan` and `UserSelectedPlaylist` got a one-word conformance change at their declarations
// (synthesis handles the rest). `SubscriptionData` could not: its `CodingKeys` carries snake_case
// alias cases with no matching stored property, which blocks `Encodable` synthesis outright, so its
// `encode(to:)` and `==` are written by hand here rather than reshaping the T1.2 decoder. The
// encoder emits the camelCase spelling of every aliased key, which is the spelling
// `SubscriptionData.init(from:)` tries first — so the blob round-trips exactly.

extension SubscriptionData: Encodable {
    // Only the camelCase half of `SubscriptionData.CodingKeys`; the snake_case aliases are an
    // inbound-only concern.
    private enum EncodingKeys: String, CodingKey {
        case tier, status, provider, plan
        case currentPeriodStart, currentPeriodEnd, cancelAtPeriodEnd, canceledAt
        case isOnFreeTrial, hasUsedFreeTrial, hasActiveSubscription
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: EncodingKeys.self)
        try container.encode(tier, forKey: .tier)
        try container.encode(status, forKey: .status)
        try container.encode(provider, forKey: .provider)
        try container.encodeIfPresent(plan, forKey: .plan)
        try container.encodeIfPresent(currentPeriodStart, forKey: .currentPeriodStart)
        try container.encodeIfPresent(currentPeriodEnd, forKey: .currentPeriodEnd)
        try container.encode(cancelAtPeriodEnd, forKey: .cancelAtPeriodEnd)
        try container.encodeIfPresent(canceledAt, forKey: .canceledAt)
        try container.encode(isOnFreeTrial, forKey: .isOnFreeTrial)
        try container.encode(hasUsedFreeTrial, forKey: .hasUsedFreeTrial)
        try container.encode(hasActiveSubscription, forKey: .hasActiveSubscription)
    }
}

extension SubscriptionData: Equatable {
    /// Hand-written because synthesis is only available in the file that declares the type. Keep in
    /// step with the stored properties above if T1.2's model ever grows a field.
    public static func == (lhs: SubscriptionData, rhs: SubscriptionData) -> Bool {
        lhs.tier == rhs.tier
            && lhs.status == rhs.status
            && lhs.provider == rhs.provider
            && lhs.plan == rhs.plan
            && lhs.currentPeriodStart == rhs.currentPeriodStart
            && lhs.currentPeriodEnd == rhs.currentPeriodEnd
            && lhs.cancelAtPeriodEnd == rhs.cancelAtPeriodEnd
            && lhs.canceledAt == rhs.canceledAt
            && lhs.isOnFreeTrial == rhs.isOnFreeTrial
            && lhs.hasUsedFreeTrial == rhs.hasUsedFreeTrial
            && lhs.hasActiveSubscription == rhs.hasActiveSubscription
    }
}

extension UserSelectedPlaylist {
    /// Field-by-field construction, which the type otherwise lacks: every stored property is a `let`
    /// and declaring `init(from:)` suppresses the memberwise initializer, so a `UserSelectedPlaylist`
    /// could only ever be produced by decoding JSON.
    ///
    /// `SessionStore.updateSelectedPlaylist(expireAt:status:)` (spec §3.3) needs to patch two fields
    /// of an existing playlist, which is impossible without this. Defaults mirror the decoder's own
    /// empty-value fallbacks so a caller only has to name what it cares about.
    public init(
        id: String,
        userId: String = "",
        providerUrl: String = "",
        title: String = "",
        isSelected: Bool = false,
        status: String = "",
        expireAt: String = "",
        vodCount: Int = 0,
        seriesCount: Int = 0,
        liveCount: Int = 0,
        sameGroupId: String = "",
        errorMessage: String? = nil,
        lastSyncAt: String = "",
        createdAt: String = "",
        updatedAt: String = "",
        timezone: String = "",
        rtmp_port: String = "",
        https_port: String = "",
        timestamp_now: Int = 0,
        server_protocol: String = "",
        exp_date: String = "",
        is_trial: Bool = false,
        password: String = "",
        username: String = "",
        created_at: String = "",
        active_cons: String = "",
        max_connections: String = "",
        allowed_output_formats: [String] = []
    ) {
        self.id = id
        self.userId = userId
        self.providerUrl = providerUrl
        self.title = title
        self.isSelected = isSelected
        self.status = status
        self.expireAt = expireAt
        self.vodCount = vodCount
        self.seriesCount = seriesCount
        self.liveCount = liveCount
        self.sameGroupId = sameGroupId
        self.errorMessage = errorMessage
        self.lastSyncAt = lastSyncAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.timezone = timezone
        self.rtmp_port = rtmp_port
        self.https_port = https_port
        self.timestamp_now = timestamp_now
        self.server_protocol = server_protocol
        self.exp_date = exp_date
        self.is_trial = is_trial
        self.password = password
        self.username = username
        self.created_at = created_at
        self.active_cons = active_cons
        self.max_connections = max_connections
        self.allowed_output_formats = allowed_output_formats
    }

    /// A copy with `expireAt` and/or `status` replaced; `nil` arguments leave the current value.
    ///
    /// Exactly the patch the hourly Xtream status refresh applies — the only two fields the web
    /// client's single caller of `updateSelectedPlaylist` touches.
    public func patched(expireAt newExpireAt: String? = nil, status newStatus: String? = nil) -> UserSelectedPlaylist {
        UserSelectedPlaylist(
            id: id,
            userId: userId,
            providerUrl: providerUrl,
            title: title,
            isSelected: isSelected,
            status: newStatus ?? status,
            expireAt: newExpireAt ?? expireAt,
            vodCount: vodCount,
            seriesCount: seriesCount,
            liveCount: liveCount,
            sameGroupId: sameGroupId,
            errorMessage: errorMessage,
            lastSyncAt: lastSyncAt,
            createdAt: createdAt,
            updatedAt: updatedAt,
            timezone: timezone,
            rtmp_port: rtmp_port,
            https_port: https_port,
            timestamp_now: timestamp_now,
            server_protocol: server_protocol,
            exp_date: exp_date,
            is_trial: is_trial,
            password: password,
            username: username,
            created_at: created_at,
            active_cons: active_cons,
            max_connections: max_connections,
            allowed_output_formats: allowed_output_formats
        )
    }
}
