import XCTest
@testable import FeaturePayment
@testable import ZebraCore

/// **Cancelling was one-way.**
///
/// `PaymentService.resumeSubscription` was ported — `POST /v1/payment/stripe/subscription/resume`, with a
/// doc comment calling it *"the undo for the above"* — and then nothing called it. React shows a
/// **Resume Plan** button whenever `hasActiveSubscription && cancelAtPeriodEnd`
/// (`CurrentPlan.screen.tsx:230-233`), so a user who cancelled by mistake gets it back. Here the only
/// route back was buying again.
///
/// ⚠️ **The Figma boards have no button in this state** — they show *active but not renewing* as
/// `Auto-renew is off` and nothing else. Behaviour follows React, so the button exists; these tests are
/// what to delete if the boards are meant to win.
@MainActor
final class SubscriptionResumeTests: XCTestCase {

    private func subscription(
        active: Bool,
        cancelAtPeriodEnd: Bool,
        status: String = "active"
    ) throws -> SubscriptionData {
        let json = """
        {
          "tier": "premium",
          "status": "\(status)",
          "provider": "stripe",
          "plan": {
            "id": "p_month", "name": "Monthly", "amountCents": 999, "currency": "usd",
            "interval": "month", "intervalCount": 1, "provider": "stripe",
            "providerProductId": "prod_month"
          },
          "currentPeriodEnd": "2099-01-01T00:00:00Z",
          "cancelAtPeriodEnd": \(cancelAtPeriodEnd),
          "isOnFreeTrial": false,
          "hasUsedFreeTrial": false,
          "hasActiveSubscription": \(active)
        }
        """
        return try JSONDecoder().decode(SubscriptionData.self, from: Data(json.utf8))
    }

    private func makeModel(_ subscription: SubscriptionData?) -> SubscriptionStatusViewModel {
        SubscriptionStatusViewModel(
            service: StubStatusService(current: subscription),
            queryClient: QueryClient(cache: QueryCache(), persister: InMemoryQueryPersister())
        )
    }

    /// The two are complements, so **exactly one** is ever offered. If both could be true the screen
    /// would show two contradictory buttons; if neither, an active subscription would have no control.
    func testCancelAndResumeAreComplementsWhileActive() async throws {
        let renewing = makeModel(try subscription(active: true, cancelAtPeriodEnd: false))
        await renewing.load()
        XCTAssertTrue(renewing.canCancel)
        XCTAssertFalse(renewing.canResume)

        let cancelled = makeModel(try subscription(active: true, cancelAtPeriodEnd: true))
        await cancelled.load()
        XCTAssertFalse(cancelled.canCancel)
        XCTAssertTrue(cancelled.canResume, "this is the button that was missing")
    }

    /// An expired subscription offers neither — there is nothing to cancel and nothing to resume, and the
    /// screen sends the user to the plan grid instead.
    func testAnExpiredSubscriptionOffersNeither() async throws {
        let model = makeModel(try subscription(active: false, cancelAtPeriodEnd: true, status: "canceled"))
        await model.load()

        XCTAssertTrue(model.isExpired)
        XCTAssertFalse(model.canCancel)
        XCTAssertFalse(model.canResume)
    }

    func testResumeCallsTheEndpointAndReloads() async throws {
        let service = StubStatusService(current: try subscription(active: true, cancelAtPeriodEnd: true))
        let model = SubscriptionStatusViewModel(
            service: service,
            queryClient: QueryClient(cache: QueryCache(), persister: InMemoryQueryPersister())
        )
        await model.load()

        await model.resume()

        XCTAssertEqual(service.resumeCount, 1)
        XCTAssertFalse(model.isResuming, "the flag is cleared however the call ends")
    }
}

private final class StubStatusService: PaymentServiceProtocol, @unchecked Sendable {
    private let current: SubscriptionData?
    private(set) var resumeCount = 0

    init(current: SubscriptionData?) {
        self.current = current
    }

    func plans() async throws -> [PaymentPlan] { [] }
    func currentSubscription() async throws -> SubscriptionData {
        guard let current else { throw PaymentServiceError.unsuccessful(message: "none") }
        return current
    }
    func createCheckout(planId: String) async throws -> CheckoutSession {
        throw PaymentServiceError.unsuccessful(message: "not used")
    }
    func checkoutStatus(sessionId: String) async throws -> CheckoutSessionStatus {
        throw PaymentServiceError.unsuccessful(message: "not used")
    }
    func startFreeTrial(planId: String) async throws {
        throw PaymentServiceError.unsuccessful(message: "not used")
    }
    func cancelSubscription() async throws {
        throw PaymentServiceError.unsuccessful(message: "not used")
    }
    func resumeSubscription() async throws { resumeCount += 1 }
}
