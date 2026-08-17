import Foundation

/// The payment endpoints the TV path uses.
///
/// ## Where the money is, and is not
///
/// Nowhere near this client. It POSTs a `planId`, receives a `checkoutUrl` from **our** backend,
/// draws that URL as a QR code, and polls our backend for the session's status. The purchase happens
/// on whatever phone scans the code. No card data, no Stripe key, no call to Stripe from here.
///
/// The wire's `publishableKey` is deliberately absent from `CheckoutSession` for the same reason: on
/// the TV path React declares it and never reads it, and a key with no use here should not be in this
/// process's memory.
///
/// ## `/v1`, not `/v2`
///
/// Every other service in this package is on `/v2`. Payment is not — all six paths are `/v1`
/// (`useGetPaymentPlansQuery.ts:44` and siblings). Not a mistake to tidy: it is where the endpoints
/// live.
public protocol PaymentServiceProtocol: Sendable {
    /// `GET /v1/payment/plans`
    func plans() async throws -> [PaymentPlan]

    /// `POST /v1/payment/free-trial/start`. The response carries no payload — not throwing is the
    /// success signal.
    func startFreeTrial(planId: String) async throws

    /// `POST /v1/payment/stripe/checkout-session`
    func createCheckout(planId: String) async throws -> CheckoutSession

    /// `GET /v1/payment/stripe/checkout-session/{id}` — one poll.
    func checkoutStatus(sessionId: String) async throws -> CheckoutSessionStatus

    /// `GET /v1/payment/subscription` — the plan the user is on, and its dates.
    func currentSubscription() async throws -> SubscriptionData

    /// `POST /v1/payment/stripe/subscription/cancel`. Access continues to the period's end; this only
    /// turns auto-renew off.
    func cancelSubscription() async throws

    /// `POST /v1/payment/stripe/subscription/resume` — the undo for the above.
    func resumeSubscription() async throws
}

public struct PaymentService: PaymentServiceProtocol {
    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    public func plans() async throws -> [PaymentPlan] {
        let response: APIResponse<LossyDecodedArray<PaymentPlan>> = try await client.send(
            APIRequest(path: "\(Self.base)/plans")
        )
        guard response.success, let data = response.results?.data else {
            throw PaymentServiceError.unsuccessful(message: response.message)
        }
        return data.elements
    }

    public func startFreeTrial(planId: String) async throws {
        let request = APIRequest(
            path: "\(Self.base)/free-trial/start",
            method: .post,
            body: APIRequestBody(PlanIdBody(planId: planId))
        )
        // No `results` on this one, and its `message` is sometimes a string and sometimes an array
        // (research §2) — so the envelope is decoded only far enough to notice a transport failure,
        // exactly as `AuthService.deleteAccount` does for the same reason.
        do {
            let _: APIStatusResponse = try await client.send(request)
        } catch let error as APIError where error.kind == .decoding {
            return
        }
    }

    public func createCheckout(planId: String) async throws -> CheckoutSession {
        let response: APIResponse<CheckoutSession> = try await client.send(
            APIRequest(
                path: "\(Self.base)/stripe/checkout-session",
                method: .post,
                body: APIRequestBody(PlanIdBody(planId: planId))
            )
        )
        guard response.success, let data = response.results?.data else {
            throw PaymentServiceError.unsuccessful(message: response.message)
        }
        return data
    }

    public func checkoutStatus(sessionId: String) async throws -> CheckoutSessionStatus {
        let escaped = sessionId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sessionId
        let response: APIResponse<CheckoutSessionStatus> = try await client.send(
            APIRequest(path: "\(Self.base)/stripe/checkout-session/\(escaped)")
        )
        guard response.success, let data = response.results?.data else {
            throw PaymentServiceError.unsuccessful(message: response.message)
        }
        return data
    }

    public func currentSubscription() async throws -> SubscriptionData {
        let response: APIResponse<SubscriptionData> = try await client.send(
            APIRequest(path: "\(Self.base)/subscription")
        )
        guard response.success, let data = response.results?.data else {
            throw PaymentServiceError.unsuccessful(message: response.message)
        }
        return data
    }

    public func cancelSubscription() async throws {
        try await post("\(Self.base)/stripe/subscription/cancel")
    }

    public func resumeSubscription() async throws {
        try await post("\(Self.base)/stripe/subscription/resume")
    }

    /// Both take no body and return no payload — not throwing is the success signal, the same shape as
    /// `startFreeTrial`.
    private func post(_ path: String) async throws {
        do {
            let _: APIStatusResponse = try await client.send(APIRequest(path: path, method: .post))
        } catch let error as APIError where error.kind == .decoding {
            return
        }
    }

    private static let base = "/v1/payment"

    private struct PlanIdBody: Encodable, Sendable {
        let planId: String
    }
}

public enum PaymentServiceError: Error, Equatable, Sendable {
    case unsuccessful(message: String?)
}

public enum PaymentDefaults {
    /// `refetchInterval: 4000`, hard-coded in React with no override (`QrPaymentStep.tsx:44-46`).
    public static let pollInterval: Duration = .seconds(4)

    /// `VITE_PAYMENT_DURATION_SECONDS`, default 900 (`PaymentTimer.tsx:5`).
    ///
    /// ⚠️ Purely local. It tells the server nothing, so a session the client has declared expired may
    /// still be payable — and a session the server expires earlier will be caught by the poll first.
    /// Flagged in the research as invented client state; reproduced because the countdown is visible
    /// on screen and its absence would change what the user sees.
    public static let sessionDuration: Duration = .seconds(900)
}
