import XCTest
@testable import ZebraCore

/// The lenient `SubscriptionData` decoder: key aliases, numeric dates, string booleans
/// (spec T1.2 §6, bullet 10).
final class SubscriptionModelTests: XCTestCase {
    // MARK: - 10. snake_case keys, numeric dates, `"true"` booleans

    func testSnakeCaseSubscriptionIsNormalized() throws {
        let data = try ModelFixture.data("subscription_snake_case", area: "Common")

        let subscription = try JSONDecoder().decode(SubscriptionData.self, from: data)

        XCTAssertEqual(subscription.tier, "subscriber")
        XCTAssertEqual(subscription.status, "trialing")
        XCTAssertEqual(subscription.provider, "revenuecat")
        XCTAssertNil(subscription.plan)
        XCTAssertNil(subscription.canceledAt)

        // Booleans arriving as "true" strings.
        XCTAssertTrue(subscription.cancelAtPeriodEnd)
        XCTAssertTrue(subscription.isOnFreeTrial)
        XCTAssertFalse(subscription.hasUsedFreeTrial)
        XCTAssertTrue(subscription.hasActiveSubscription)

        // unix seconds (1768320714) → ISO string for the same instant.
        let start = try XCTUnwrap(subscription.currentPeriodStart)
        XCTAssertTrue(start.hasSuffix("Z"), start)
        XCTAssertEqual(LenientDate.parse(start), Date(timeIntervalSince1970: 1_768_320_714))

        // unix milliseconds (1799856714000) → ISO string for 1799856714 seconds.
        let end = try XCTUnwrap(subscription.currentPeriodEnd)
        XCTAssertTrue(end.hasSuffix("Z"), end)
        XCTAssertEqual(LenientDate.parse(end), Date(timeIntervalSince1970: 1_799_856_714))
    }

    func testCamelCaseKeysWinOverSnakeCaseAndMissingBooleansDefaultToFalse() throws {
        let body = Data(
            #"""
            {
              "tier": "free",
              "status": "free",
              "provider": "none",
              "currentPeriodEnd": "2026-02-01T00:00:00.000Z",
              "current_period_end": "1999-01-01T00:00:00.000Z"
            }
            """#.utf8
        )

        let subscription = try JSONDecoder().decode(SubscriptionData.self, from: body)

        XCTAssertEqual(subscription.currentPeriodEnd, "2026-02-01T00:00:00.000Z")
        XCTAssertNil(subscription.currentPeriodStart)
        XCTAssertFalse(subscription.cancelAtPeriodEnd)
        XCTAssertFalse(subscription.isOnFreeTrial)
        XCTAssertFalse(subscription.hasUsedFreeTrial)
        XCTAssertFalse(subscription.hasActiveSubscription)
    }

    // MARK: - T1.2b/7. A plan carrying only its `id` decodes with defaults (KI-23)

    func testPartialPaymentPlanUsesDefaultsForMissingFields() throws {
        let data = try ModelFixture.data("plan_partial", area: "Common")

        let plan = try JSONDecoder().decode(PaymentPlan.self, from: data)

        XCTAssertEqual(plan.id, "plan_x")
        XCTAssertEqual(plan.name, "")
        XCTAssertEqual(plan.amountCents, 0)
        XCTAssertNil(plan.compareAtAmountCents)
        XCTAssertEqual(plan.currency, "")
        XCTAssertEqual(plan.interval, "")
        XCTAssertEqual(plan.intervalCount, 0)
        XCTAssertEqual(plan.provider, "")
        XCTAssertEqual(plan.providerProductId, "")
        XCTAssertNil(plan.revenuecatEntitlementId)
        XCTAssertNil(plan.description)
    }

    func testPlanMissingRequiredIdThrows() {
        let body = Data(#"{"name":"No id plan"}"#.utf8)

        XCTAssertThrowsError(try JSONDecoder().decode(PaymentPlan.self, from: body))
    }
}
