import Foundation

// MARK: - Plan, read the way the payment flow reads it

/// The two questions the choose-plan screen asks of a plan. `PaymentPlan` itself already exists
/// (`Models/PaymentPlan.swift`) and is deliberately not touched: its `interval` is a `String` because
/// the backend's union is open-ended, and its decoding is lenient per KI-23.
public extension PaymentPlan {
    /// **The zero-cost plan is the free trial.** That is how React tells them apart
    /// (`SubscriptionSelectionStep.tsx:223-224`) — there is no flag for it.
    var isFreeTrial: Bool { amountCents == 0 }

    /// Used to block a downgrade: an active paid subscriber may not move to a shorter plan
    /// (`SubscriptionSelectionStep.tsx:31-40`).
    ///
    /// An `interval` outside the four known values yields `nil` rather than a guess, and the caller
    /// treats an unknown duration as "not comparable" — which lets the change through. That is the
    /// safe direction: refusing a purchase we cannot reason about would be worse than allowing one.
    var durationDays: Int? {
        switch interval {
        case "day": return intervalCount
        case "week": return intervalCount * 7
        case "month": return intervalCount * 30
        case "year": return intervalCount * 365
        default: return nil
        }
    }
}

/// The response to creating a checkout session (`useCreateCheckoutMutation.ts:13-22`).
///
/// ⚠️ The wire also carries `publishableKey`. It is **deliberately not modelled**: React declares it
/// and never reads it on the TV path, and a key this client has no use for should not be sitting in
/// its memory or its logs.
public struct CheckoutSession: Codable, Equatable, Sendable {
    public let sessionId: String
    /// What the QR encodes, verbatim (`QrCodeBox.tsx:11-17`).
    public let checkoutUrl: String
    public let amount: Int?
    public let currency: String?

    public init(sessionId: String, checkoutUrl: String, amount: Int? = nil, currency: String? = nil) {
        self.sessionId = sessionId
        self.checkoutUrl = checkoutUrl
        self.amount = amount
        self.currency = currency
    }

    private enum CodingKeys: String, CodingKey { case sessionId, checkoutUrl, amount, currency }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = c.decodeLenientString(forKey: .sessionId)
        checkoutUrl = c.decodeLenientString(forKey: .checkoutUrl)
        amount = c.decodeLenientOptionalInt(forKey: .amount)
        currency = c.decodeLenientOptionalString(forKey: .currency)
    }
}

/// One poll of a checkout session (`useGetCheckoutSessionQuery.ts:20-35`).
public struct CheckoutSessionStatus: Codable, Equatable, Sendable {
    public let status: String?
    public let sessionStatus: String?
    public let hasActiveSubscription: Bool

    public init(status: String?, sessionStatus: String?, hasActiveSubscription: Bool) {
        self.status = status
        self.sessionStatus = sessionStatus
        self.hasActiveSubscription = hasActiveSubscription
    }

    private enum CodingKeys: String, CodingKey { case status, sessionStatus, hasActiveSubscription }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.decodeLenientOptionalString(forKey: .status)
        sessionStatus = c.decodeLenientOptionalString(forKey: .sessionStatus)
        hasActiveSubscription = c.decodeLenientBool(forKey: .hasActiveSubscription)
    }

    /// **The three terminal readings, in React's order** (`QrPaymentStep.tsx:59-74`,
    /// `useGetCheckoutSessionQuery.ts:54-66`). Order matters: a session can report both a paid status
    /// and an expired `sessionStatus`, and success must win.
    public var outcome: CheckoutOutcome {
        if hasActiveSubscription || status == "paid" { return .succeeded }
        if status == "expired" || sessionStatus == "expired" { return .expired }
        // ⚠️ **Failure is shown as expiry**, which is React's own choice and not an oversight — its
        // handler routes `failed` to `onExpired` with the other two (`QrPaymentStep.tsx:70-73`). It
        // means a declined card and a timed-out session are indistinguishable to the user. Flagged
        // for the owner in the research; reproduced here so behaviour does not silently diverge.
        if status == "failed" { return .expired }
        return .pending
    }
}

public enum CheckoutOutcome: Equatable, Sendable {
    case pending
    case succeeded
    case expired
}
