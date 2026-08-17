import Foundation
import Observation
import SwiftUI
import ZebraCore
import ZebraDesignSystem
import os

/// The subscription, read the way the board's status screen displays it.
///
/// Every string on that screen changes with the state — the header, the caption under the branded
/// square, the last row's label, whether there is anything to cancel — so all of it is resolved here
/// rather than in the view. The boards give three shapes: **active and renewing** (board 5, "Renews",
/// with a Cancel button), **active but not renewing** (board 2, "End", "Auto-renew is off"),
/// and **expired** (board 8, "Ended", status in red, and the pill reads "Plans" rather than "Plan").
///
/// ⚠️ **Board 2 has no button, and there is one anyway.** React shows **Resume Plan** in exactly that
/// state (`CurrentPlan.screen.tsx:230-233`), so without it cancelling is one-way in the app and the only
/// route back is buying again — see `canResume`. Behaviour follows React; if the board is meant to win,
/// `canResume`, `resume()`, `ResumePlanModal` and `SubscriptionResumeTests` are the four things to remove.
@MainActor
@Observable
public final class SubscriptionStatusViewModel {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "payment")

    public private(set) var subscription: SubscriptionData?
    public private(set) var isLoading = true
    public private(set) var isCancelling = false
    public private(set) var isResuming = false

    private let service: PaymentServiceProtocol
    private let queryClient: QueryClient
    /// What the session already knows, from `GET /v1/me`.
    ///
    /// **`/v1/payment/subscription` can come back with null period dates**, and React knows it:
    /// `mergeSubscriptionData` exists precisely so "null period dates from a partial API response"
    /// cannot wipe values it already has (`subscription-data.ts:48-68`), and `useGetCurrentSubscriptionQuery`
    /// runs every response through it (`:54-57`).
    ///
    /// I read only the payment endpoint and merged nothing, which is why the owner saw an active
    /// Monthly plan with a Status row and no dates at all: the endpoint sent none, and there was
    /// nothing to fall back on.
    private let sessionSubscription: () -> SubscriptionData?

    /// Short id, so "the model was rebuilt" is unmistakable in the log rather than inferred.
    private let instance = UUID().uuidString.prefix(4)

    public init(
        service: PaymentServiceProtocol,
        queryClient: QueryClient,
        sessionSubscription: @escaping () -> SubscriptionData? = { nil }
    ) {
        self.service = service
        self.queryClient = queryClient
        self.sessionSubscription = sessionSubscription
        PaymentLog.event("status model \(instance) created")
    }

    public func load() async {
        guard isLoading else {
            PaymentLog.event("status \(instance) load skipped — already loaded")
            return
        }
        PaymentLog.event("status \(instance) load start — isLoading=true, 4 shimmer rows")
        defer {
            isLoading = false
            PaymentLog.event("status \(instance) load end — isLoading=false, \(statusRows?.count ?? 0) real rows")
        }
        do {
            let fetched = try await queryClient.fetch(
                QueryKeys.currentSubscription,
                // `staleTime` 5 min — React's (`useGetCurrentSubscriptionQuery.ts:65-67`).
                options: QueryOptions(staleTime: 300)
            ) { [service] in try await service.currentSubscription() }
            // The endpoint's answer wins field by field, except where it has nothing to say — which is
            // exactly what `mergeSubscription` already encodes, quirks and all.
            subscription = mergeSubscription(primary: fetched, fallback: sessionSubscription())
            PaymentLog.event(
                "subscription status=\(subscription?.status ?? "nil") "
                + "active=\(subscription?.hasActiveSubscription ?? false) "
                + "start=\(subscription?.currentPeriodStart ?? "nil") "
                + "end=\(subscription?.currentPeriodEnd ?? "nil") "
                + "plan=\(subscription?.plan?.name ?? "nil")"
            )
        } catch {
            Self.logger.error("subscription failed: \(String(describing: error))")
            PaymentLog.event("subscription FAILED \(error)")
        }
    }

    /// Turns auto-renew off. **Access is not revoked** — that is the whole content of the confirmation
    /// copy, and the reason the button is not called "End Subscription".
    public func cancel() async {
        guard !isCancelling else { return }
        isCancelling = true
        defer { isCancelling = false }
        do {
            try await service.cancelSubscription()
        } catch {
            Self.logger.error("cancel failed: \(String(describing: error))")
            return
        }
        // The screen's own numbers are now stale.
        queryClient.invalidate(prefix: QueryKeys.currentSubscription)
        isLoading = true
        await load()
    }

    /// Turns auto-renew back on. The mirror of `cancel()`, including the reload — the screen's `Renews`
    /// row and its caption both change with it.
    public func resume() async {
        guard !isResuming else { return }
        isResuming = true
        defer { isResuming = false }
        do {
            try await service.resumeSubscription()
        } catch {
            Self.logger.error("resume failed: \(String(describing: error))")
            return
        }
        queryClient.invalidate(prefix: QueryKeys.currentSubscription)
        isLoading = true
        await load()
    }

    // MARK: - What the screen reads

    public var isExpired: Bool {
        guard let subscription else { return false }
        return !subscription.hasActiveSubscription
            && subscription.status != "active"
            && subscription.status != "trialing"
    }

    /// Only an active subscription that is still set to renew has anything to cancel.
    public var canCancel: Bool {
        guard let subscription, !isExpired else { return false }
        return !subscription.cancelAtPeriodEnd
    }

    /// The exact complement: an active subscription that is **not** set to renew has something to resume.
    ///
    /// React's `showResumeButton` is `hasActiveSubscription && cancelAtPeriodEnd`
    /// (`CurrentPlan.screen.tsx:230-233`). `PaymentService.resumeSubscription` was ported and then called
    /// by nothing, and this is the button that was missing — without it, cancelling was one-way in the
    /// app, and the only route back was buying again.
    ///
    /// ⚠️ **There is no Figma board for this state with a button on it.** The boards show *active but not
    /// renewing* as `autoRenewOff` and nothing else, which is what this file's type doc still describes.
    /// Behaviour follows React, so the button is here; if the boards are meant to win, this property and
    /// `resume()` are the two things to delete.
    public var canResume: Bool {
        guard let subscription, !isExpired else { return false }
        return subscription.cancelAtPeriodEnd
    }

    public var headerDescription: String {
        isExpired ? PaymentStrings.subscriptionExpiredSubtitle : PaymentStrings.subscriptionSubtitle
    }

    /// The line under the branded square — the consequence, in words, which is the one thing on this
    /// screen a user actually needs.
    public var brandCaption: String? {
        guard let subscription else { return nil }
        if isExpired {
            return PaymentStrings.expiredCaption(planName)
        }
        if subscription.cancelAtPeriodEnd, let until = accessUntilText {
            return PaymentStrings.accessUntilCaption(until)
        }
        return PaymentStrings.activeCaption
    }

    /// "Plan" while there is one, "Plans" once it has ended (board 8).
    public var plansRowTitle: String {
        isExpired ? PaymentStrings.plansRow : PaymentStrings.planRow
    }

    /// The grey value on the right of that pill — the plan's name, when there is one.
    public var plansRowDetail: String? {
        isExpired ? nil : planName
    }

    public var accessUntilText: String? {
        SubscriptionDate.display(subscription?.currentPeriodEnd)
    }

    public struct StatusRow: Identifiable, Equatable {
        public enum Tint: Equatable {
            case normal
            case active
            case expired

            var color: Color {
                switch self {
                case .normal: return ZebraColors.textPrimary
                case .active: return ZebraColors.green500
                case .expired: return ZebraColors.destructiveFill
                }
            }
        }

        public let id = UUID()
        public let label: String
        public let value: String
        public let tint: Tint
    }

    /// The `CURRENT PLAN` block, as the boards lay it out.
    public var statusRows: [StatusRow]? {
        guard let subscription else { return nil }

        var rows: [StatusRow] = []

        // Board 2 puts "Auto-renew is off" opposite the plan's name; board 5, which renews, leaves the
        // right side of that row empty.
        rows.append(StatusRow(
            label: planName,
            value: subscription.cancelAtPeriodEnd ? PaymentStrings.autoRenewOff : "",
            tint: .normal
        ))

        rows.append(StatusRow(
            label: PaymentStrings.statusLabel,
            value: isExpired ? PaymentStrings.expired : PaymentStrings.active,
            tint: isExpired ? .expired : .active
        ))

        // **A row for the date even when the date is unreadable.** Dropping it is what hid the last
        // failure: the screen looked complete and simply had fewer facts on it. `—` says the value is
        // missing, which is a thing the reader can act on.
        if subscription.currentPeriodStart != nil {
            rows.append(StatusRow(
                label: PaymentStrings.started,
                value: SubscriptionDate.display(subscription.currentPeriodStart) ?? PaymentStrings.unknownDate,
                tint: .normal
            ))
        }

        if subscription.currentPeriodEnd != nil {
            let end = accessUntilText ?? PaymentStrings.unknownDate
            // Three different words for one date, and the difference is the point: "Renews" is a
            // promise, "End" is a deadline, "Ended" is history.
            let label: String
            if isExpired {
                label = PaymentStrings.ended
            } else if subscription.cancelAtPeriodEnd {
                label = PaymentStrings.end
            } else {
                label = PaymentStrings.renews
            }
            rows.append(StatusRow(label: label, value: end, tint: .normal))
        }

        return rows
    }

    private var planName: String {
        let name = subscription?.plan?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? PaymentStrings.planFallbackName : name
    }
}

/// `Feb 12, 2027` — the boards' format.
///
/// **Parsing is `LenientDate`'s job and always was.** I wrote a second, narrower parser here that only
/// understood two ISO shapes, and the owner watched the Started and End rows vanish from a
/// subscription that was plainly active: the row is only emitted when its date parses, so a shape this
/// parser did not know became a missing line rather than a visible problem.
///
/// `LenientDate` handles all three shapes this backend actually sends — ISO with and without
/// fractional seconds, and unix seconds as an all-digit *string* — and it is right there in
/// `ZebraCore` with a doc comment explaining why each one exists. Same mistake as re-inventing
/// `ZebraModal`: the thing was already written.
enum SubscriptionDate {
    static func display(_ iso: String?) -> String? {
        guard let date = date(iso) else { return nil }
        return format(date)
    }

    static func date(_ iso: String?) -> Date? {
        LenientDate.parse(iso)
    }

    private static func format(_ date: Date) -> String {
        // Built per call: `DateFormatter` is not `Sendable`, and this runs a handful of times per
        // screen rather than per frame.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.setLocalizedDateFormatFromTemplate("MMMdyyyy")
        return f.string(from: date)
    }
}
