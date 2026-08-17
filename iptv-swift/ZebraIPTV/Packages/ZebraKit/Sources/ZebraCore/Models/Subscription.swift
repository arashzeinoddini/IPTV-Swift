import Foundation

/// Subscription state of the signed-in user.
///
/// `tier`, `status` and `provider` are `String`, not enums — the backend types them as unions *with*
/// `| string` precisely because it sends values outside the documented lists.
///
/// The decoder normalizes the three shapes each field can arrive in (see `init(from:)`):
/// camelCase or snake_case keys, dates as ISO strings / unix seconds / unix milliseconds, and
/// booleans as real booleans or `"true"` / `"false"` strings. None of those variations throw.
public struct SubscriptionData: Decodable, Sendable {
    /// Values seen: `free`, `subscriber`.
    public let tier: String
    /// Values seen: `free`, `active`, `canceled`, `past_due`, `trialing`.
    public let status: String
    /// Values seen: `none`, `stripe`, `revenuecat`.
    public let provider: String
    public let plan: PaymentPlan?
    /// ISO-8601 after decoding: numeric wire values are normalized to an ISO string.
    public let currentPeriodStart: String?
    /// ISO-8601 after decoding: numeric wire values are normalized to an ISO string.
    public let currentPeriodEnd: String?
    public let cancelAtPeriodEnd: Bool
    /// ISO-8601 after decoding: numeric wire values are normalized to an ISO string.
    public let canceledAt: String?
    public let isOnFreeTrial: Bool
    public let hasUsedFreeTrial: Bool
    public let hasActiveSubscription: Bool

    public init(
        tier: String,
        status: String,
        provider: String,
        plan: PaymentPlan? = nil,
        currentPeriodStart: String? = nil,
        currentPeriodEnd: String? = nil,
        cancelAtPeriodEnd: Bool = false,
        canceledAt: String? = nil,
        isOnFreeTrial: Bool = false,
        hasUsedFreeTrial: Bool = false,
        hasActiveSubscription: Bool = false
    ) {
        self.tier = tier
        self.status = status
        self.provider = provider
        self.plan = plan
        self.currentPeriodStart = currentPeriodStart
        self.currentPeriodEnd = currentPeriodEnd
        self.cancelAtPeriodEnd = cancelAtPeriodEnd
        self.canceledAt = canceledAt
        self.isOnFreeTrial = isOnFreeTrial
        self.hasUsedFreeTrial = hasUsedFreeTrial
        self.hasActiveSubscription = hasActiveSubscription
    }

    // Both spellings of every aliased key. camelCase is always tried first.
    private enum CodingKeys: String, CodingKey {
        case tier, status, provider, plan
        case currentPeriodStart, current_period_start
        case currentPeriodEnd, current_period_end
        case cancelAtPeriodEnd, cancel_at_period_end
        case canceledAt, canceled_at
        case isOnFreeTrial, is_on_free_trial
        case hasUsedFreeTrial, has_used_free_trial
        case hasActiveSubscription, has_active_subscription
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // Lenient, and `plan` degrades to nil when present-but-undecodable, so a partial subscription
        // never fails the surrounding user decode (KI-23).
        //
        // The three string defaults mirror the web client's `normalizeSubscriptionData`, which uses
        // `??` — an *absent* key becomes "free"/"free"/"none", while an explicit `""` on the wire is
        // kept as `""`. T1.2b defaulted all three to `""`, which silently changed what
        // `hasActiveSubscriptionAccess` and every plan screen see (T1.3 §3.4).
        tier = container.decodeLenientString(forKey: .tier, default: "free")
        status = container.decodeLenientString(forKey: .status, default: "free")
        provider = container.decodeLenientString(forKey: .provider, default: "none")
        plan = container.decodeLenientNested(PaymentPlan.self, forKey: .plan)

        currentPeriodStart = Self.isoDateString(in: container, forFirstOf: [.currentPeriodStart, .current_period_start])
        currentPeriodEnd = Self.isoDateString(in: container, forFirstOf: [.currentPeriodEnd, .current_period_end])
        canceledAt = Self.isoDateString(in: container, forFirstOf: [.canceledAt, .canceled_at])

        cancelAtPeriodEnd = container.decodeLenientBool(forFirstOf: [.cancelAtPeriodEnd, .cancel_at_period_end])
        isOnFreeTrial = container.decodeLenientBool(forFirstOf: [.isOnFreeTrial, .is_on_free_trial])
        hasUsedFreeTrial = container.decodeLenientBool(forFirstOf: [.hasUsedFreeTrial, .has_used_free_trial])
        hasActiveSubscription = container.decodeLenientBool(
            forFirstOf: [.hasActiveSubscription, .has_active_subscription]
        )
    }

    /// Reads the first of `keys` that carries a usable date and returns it as an ISO-8601 string.
    ///
    /// A string value is kept verbatim (it is already ISO on the wire); a number is unix seconds
    /// below `1e12` and milliseconds at or above, and is converted to ISO exactly like the web
    /// client's `new Date(value).toISOString()`. Missing, null, empty and unusable values → `nil`.
    private static func isoDateString(
        in container: KeyedDecodingContainer<CodingKeys>,
        forFirstOf keys: [CodingKeys]
    ) -> String? {
        for key in keys {
            if let text = try? container.decodeIfPresent(String.self, forKey: key),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
            if let number = try? container.decodeIfPresent(Double.self, forKey: key),
               let date = LenientDate.parse(unix: number) {
                return LenientDate.isoString(from: date)
            }
        }
        return nil
    }
}
