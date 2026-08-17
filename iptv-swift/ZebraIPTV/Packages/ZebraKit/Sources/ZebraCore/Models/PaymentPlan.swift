import Foundation

/// A purchasable plan attached to a subscription.
///
/// `interval` and `provider` are `String`, not enums: the backend types them as a union *with*
/// `| string`, so unknown values must survive decoding.
///
/// `id` is the only required key; everything else decodes leniently (**KI-23**), so a trimmed-down
/// plan still yields a usable object instead of throwing.
public struct PaymentPlan: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let amountCents: Int
    public let compareAtAmountCents: Int?
    public let currency: String
    /// `month`, `year`, `week`, `day` — or anything else the backend adds.
    public let interval: String
    public let intervalCount: Int
    public let provider: String
    public let providerProductId: String
    public let revenuecatEntitlementId: String?
    public let description: String?

    private enum CodingKeys: String, CodingKey {
        case id, name, amountCents, compareAtAmountCents, currency
        case interval, intervalCount, provider, providerProductId
        case revenuecatEntitlementId, description
    }

    /// `id` is required — a plan without one identifies nothing. Every other field falls back to its
    /// type's empty value when the key is absent, `null`, or of the wrong JSON type.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(String.self, forKey: .id)
        name = container.decodeLenientString(forKey: .name)
        amountCents = container.decodeLenientInt(forKey: .amountCents)
        compareAtAmountCents = container.decodeLenientOptionalInt(forKey: .compareAtAmountCents)
        currency = container.decodeLenientString(forKey: .currency)
        interval = container.decodeLenientString(forKey: .interval)
        intervalCount = container.decodeLenientInt(forKey: .intervalCount)
        provider = container.decodeLenientString(forKey: .provider)
        providerProductId = container.decodeLenientString(forKey: .providerProductId)
        revenuecatEntitlementId = container.decodeLenientOptionalString(forKey: .revenuecatEntitlementId)
        description = container.decodeLenientOptionalString(forKey: .description)
    }
}
