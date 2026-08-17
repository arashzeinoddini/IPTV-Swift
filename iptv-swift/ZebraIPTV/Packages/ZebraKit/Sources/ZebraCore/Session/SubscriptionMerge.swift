import Foundation

/// Folds a freshly fetched subscription over the one already in the store.
///
/// `primary` wins for **every** field — including when its value is `false` — with exactly four
/// nil-coalescing exceptions: `plan`, `currentPeriodStart`, `currentPeriodEnd` and `canceledAt` fall
/// back when `primary` leaves them `nil`.
///
/// - `plan` is a whole-object replace, never a deep merge.
/// - ⚠️ Two faithful quirks follow from those exceptions and are **reproduced on purpose**: a
///   subscription that has just been un-cancelled (`canceledAt: nil`) keeps the stale non-nil
///   `canceledAt`, and an intentional plan clear is ignored — while `cancelAtPeriodEnd: false` *does*
///   overwrite `true`, because it is not one of the four. Do not "fix" this here; parity with the web
///   client is the point (T1.3 §6.1 / §8).
public func mergeSubscription(
    primary: SubscriptionData?,
    fallback: SubscriptionData?
) -> SubscriptionData? {
    guard let primary else { return fallback }
    guard let fallback else { return primary }

    return SubscriptionData(
        tier: primary.tier,
        status: primary.status,
        provider: primary.provider,
        plan: primary.plan ?? fallback.plan,
        currentPeriodStart: primary.currentPeriodStart ?? fallback.currentPeriodStart,
        currentPeriodEnd: primary.currentPeriodEnd ?? fallback.currentPeriodEnd,
        cancelAtPeriodEnd: primary.cancelAtPeriodEnd,
        canceledAt: primary.canceledAt ?? fallback.canceledAt,
        isOnFreeTrial: primary.isOnFreeTrial,
        hasUsedFreeTrial: primary.hasUsedFreeTrial,
        hasActiveSubscription: primary.hasActiveSubscription
    )
}
