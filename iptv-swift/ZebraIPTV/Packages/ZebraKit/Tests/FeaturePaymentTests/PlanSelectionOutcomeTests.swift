import XCTest
@testable import FeaturePayment
@testable import ZebraCore

/// **What pressing a plan card does when one is already active.**
///
/// `isDowngrade(to:from:)` was ported with its rationale — *"which React refuses"* — and then nothing
/// called it. `select(_:)` went straight to checkout, so an active Yearly subscriber could press Monthly
/// and be shown a QR code for a plan React would have refused outright. React's `handleSelect` has three
/// rungs (`SubscriptionSelectionStep.tsx:287-320`) and this covers all three.
///
/// This is also the first test target `FeaturePayment` has had. `entryFocusPlanId`, `isSelectable` and
/// `trialState` were all untested, including the entry-focus rule the owner reported as a bug
/// (*"when we enter that page a plan should be auto-focused, the one with the longer term"*) — so those
/// are covered here too.
@MainActor
final class PlanSelectionOutcomeTests: XCTestCase {

    // MARK: - Fixtures

    /// `PaymentPlan` is decode-only (its `interval` is an open-ended wire string, KI-23), so plans are
    /// built the way the app gets them.
    private func plan(
        id: String,
        name: String,
        cents: Int,
        interval: String,
        count: Int = 1
    ) throws -> PaymentPlan {
        let json = """
        {
          "id": "\(id)",
          "name": "\(name)",
          "amountCents": \(cents),
          "currency": "usd",
          "interval": "\(interval)",
          "intervalCount": \(count),
          "provider": "stripe",
          "providerProductId": "prod_\(id)"
        }
        """
        return try JSONDecoder().decode(PaymentPlan.self, from: Data(json.utf8))
    }

    private func subscription(planId: String, interval: String, count: Int = 1) throws -> SubscriptionData {
        let json = """
        {
          "tier": "premium",
          "status": "active",
          "provider": "stripe",
          "plan": {
            "id": "\(planId)",
            "name": "Active Plan",
            "amountCents": 999,
            "currency": "usd",
            "interval": "\(interval)",
            "intervalCount": \(count),
            "provider": "stripe",
            "providerProductId": "prod_\(planId)"
          },
          "currentPeriodEnd": "2099-01-01T00:00:00Z",
          "cancelAtPeriodEnd": false,
          "isOnFreeTrial": false,
          "hasUsedFreeTrial": false,
          "hasActiveSubscription": true
        }
        """
        return try JSONDecoder().decode(SubscriptionData.self, from: Data(json.utf8))
    }

    private func makeModel(
        plans: [PaymentPlan],
        current: SubscriptionData?,
        hasUsedFreeTrial: Bool = false
    ) -> PaymentFlowViewModel {
        let model = PaymentFlowViewModel(
            service: StubPaymentService(plans: plans, current: current),
            queryClient: QueryClient(cache: QueryCache(), persister: InMemoryQueryPersister()),
            hasUsedFreeTrial: hasUsedFreeTrial,
            syncSession: {}
        )
        return model
    }

    // MARK: - Rung 1: a downgrade is refused

    func testShorterPlanWhileALongerOneIsActiveIsRefused() async throws {
        let monthly = try plan(id: "p_month", name: "Monthly", cents: 999, interval: "month")
        let yearly = try plan(id: "p_year", name: "Yearly", cents: 3999, interval: "year")
        let model = makeModel(plans: [monthly, yearly], current: try subscription(planId: "p_year", interval: "year"))
        await model.load()

        XCTAssertEqual(
            model.outcome(pressing: monthly),
            .refusedDowngrade(current: "Active Plan", selected: "Monthly"),
            "30 days against 365 — React blocks this and shows the reason"
        )
    }

    /// The safe direction of an unknown term: an interval the backend has not named compares as "not a
    /// downgrade", so the change is allowed rather than blocked on a guess.
    func testAnUnknownIntervalIsNotTreatedAsADowngrade() async throws {
        let odd = try plan(id: "p_odd", name: "Lifetime", cents: 9999, interval: "forever")
        let yearly = try plan(id: "p_year", name: "Yearly", cents: 3999, interval: "year")
        let model = makeModel(plans: [odd, yearly], current: try subscription(planId: "p_year", interval: "year"))
        await model.load()

        XCTAssertEqual(model.outcome(pressing: odd), .needsConfirmation(plan: odd))
    }

    // MARK: - Rung 2: a real change is confirmed first

    func testLongerPlanWhileOneIsActiveAsksForConfirmation() async throws {
        let monthly = try plan(id: "p_month", name: "Monthly", cents: 999, interval: "month")
        let yearly = try plan(id: "p_year", name: "Yearly", cents: 3999, interval: "year")
        let model = makeModel(plans: [monthly, yearly], current: try subscription(planId: "p_month", interval: "month"))
        await model.load()

        XCTAssertEqual(
            model.outcome(pressing: yearly),
            .needsConfirmation(plan: yearly),
            "the remaining time carries over, which React says out loud before charging"
        )
    }

    // MARK: - Rung 3: everything else proceeds

    func testWithNoActiveSubscriptionEveryPlanProceeds() async throws {
        let monthly = try plan(id: "p_month", name: "Monthly", cents: 999, interval: "month")
        let model = makeModel(plans: [monthly], current: nil)
        await model.load()

        XCTAssertEqual(model.outcome(pressing: monthly), .proceed(plan: monthly))
    }

    /// React's `:290-293`: the trial and the card the user is already on skip every rung.
    func testTheTrialAndTheActiveCardSkipTheLadder() async throws {
        let trial = try plan(id: "p_trial", name: "Free Trial", cents: 0, interval: "day", count: 7)
        let yearly = try plan(id: "p_year", name: "Yearly", cents: 3999, interval: "year")
        let model = makeModel(plans: [trial, yearly], current: try subscription(planId: "p_year", interval: "year"))
        await model.load()

        XCTAssertEqual(
            model.outcome(pressing: trial),
            .proceed(plan: trial),
            "a trial is not a plan change, even though 7 days is shorter than a year"
        )
        XCTAssertEqual(model.outcome(pressing: yearly), .proceed(plan: yearly), "same plan is not a change")
    }

    // MARK: - Entry focus (the owner's rule, previously untested)

    /// *"When we enter that page a plan should be auto-focused, the one with the longer term; and the rest
    /// in the same order of priority if that plan is disabled."*
    func testEntryFocusLandsOnTheLongestPressablePlan() async throws {
        let monthly = try plan(id: "p_month", name: "Monthly", cents: 999, interval: "month")
        let sixMonth = try plan(id: "p_six", name: "6 Months", cents: 2499, interval: "month", count: 6)
        let yearly = try plan(id: "p_year", name: "Yearly", cents: 3999, interval: "year")
        let model = makeModel(plans: [monthly, sixMonth, yearly], current: nil)
        await model.load()

        XCTAssertEqual(model.entryFocusPlanId, "p_year")
    }

    /// The second half of the same rule: the longest plan is the user's own, so it is not pressable, so
    /// focus falls to the next longest.
    func testEntryFocusSkipsThePlanTheUserIsAlreadyOn() async throws {
        let monthly = try plan(id: "p_month", name: "Monthly", cents: 999, interval: "month")
        let sixMonth = try plan(id: "p_six", name: "6 Months", cents: 2499, interval: "month", count: 6)
        let yearly = try plan(id: "p_year", name: "Yearly", cents: 3999, interval: "year")
        let model = makeModel(
            plans: [monthly, sixMonth, yearly],
            current: try subscription(planId: "p_year", interval: "year")
        )
        await model.load()

        XCTAssertEqual(model.entryFocusPlanId, "p_six")
    }
}

// MARK: - Stub

private final class StubPaymentService: PaymentServiceProtocol, @unchecked Sendable {
    private let plans: [PaymentPlan]
    private let current: SubscriptionData?

    init(plans: [PaymentPlan], current: SubscriptionData?) {
        self.plans = plans
        self.current = current
    }

    func plans() async throws -> [PaymentPlan] { plans }
    func currentSubscription() async throws -> SubscriptionData {
        guard let current else { throw PaymentServiceError.unsuccessful(message: "no subscription") }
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
    func resumeSubscription() async throws {
        throw PaymentServiceError.unsuccessful(message: "not used")
    }
}
