import Foundation
import Observation
import ZebraCore
import os

/// The payment flow: choose a plan, scan a code, and find out whether it worked.
///
/// React holds this as four local states and nothing more (`PaymentFlowWizard.tsx:33`), and so does
/// this — the router is not involved, because none of the four is a place you can come back to.
///
/// ## The poll
///
/// Every 4 s while the QR is up, `GET /v1/payment/stripe/checkout-session/{id}`
/// (`QrPaymentStep.tsx:44-46`). Two things about it are worth stating plainly, both flagged in the
/// research and both **deliberately not reproduced**:
///
/// * React never stops polling. Nothing clears the interval after a terminal state, so it keeps
///   firing every 4 s until the component unmounts (`research §3`). Here the loop is a `Task` that
///   returns on the first terminal outcome, and is cancelled when the step is left.
/// * React's client-side 15-minute countdown is invented state — it tells the server nothing, and a
///   session it declares dead may still be payable. The countdown is kept because it is on screen and
///   its absence would change what the user sees; what is *not* kept is treating it as authoritative
///   ahead of the poll. If the server says paid on the same tick the timer runs out, paid wins.
@MainActor
@Observable
public final class PaymentFlowViewModel {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "payment")

    public enum Step: Equatable {
        case choosingPlan
        case awaitingPayment(CheckoutSession)
        case succeeded
        /// A server expiry, a declined card, or the local countdown — React shows one screen for all
        /// three (`QrPaymentStep.tsx:70-73`).
        case expired
    }

    public private(set) var step: Step = .choosingPlan
    public private(set) var plans: [PaymentPlan] = []
    public private(set) var isLoadingPlans = true
    public private(set) var plansFailed = false
    /// The plan whose checkout is being created. Disables the grid without blanking it.
    public private(set) var busyPlanId: String?
    /// Seconds left on the local countdown, while the QR is up.
    public private(set) var secondsRemaining: Int = 0
    /// The subscription the user already has, so a card can say `(Active)` and `Current Plan` rather
    /// than offering to sell them what they are on. Free from the cache when arriving from the status
    /// page, which has just fetched it under the same key.
    public private(set) var current: SubscriptionData?

    /// Whether the user has already spent their free trial.
    ///
    /// **React contradicts itself here and the board sides against the gate.** `buildFreeTrialCard`
    /// has three states — available, `(Active) / Using Now`, and `(Expired) / Free Trial Ended`
    /// (`SubscriptionSelectionStep.tsx:118-161`) — but the caller only builds the card at all when
    /// `variant === 'free-trial'` (`:197`), and `variant` is `hasUsedFreeTrial ? 'expired' :
    /// 'free-trial'` (`auth-flow.ts:114-116`). So the expired branch **cannot be reached**: by the
    /// time `hasUsedFreeTrial` is true, the outer gate has already dropped the card.
    ///
    /// The board draws that unreachable card — an `(Expired)` trial in red with `Free Trial Ended`
    /// under it, greyed, beside the two paid plans. So the outer gate is the odd one out, and
    /// `buildFreeTrialCard`'s own refusal is kept instead: hide the trial only when it has been used
    /// **and** there is an active paid plan (`:123`), which is the case where it is genuinely spent
    /// history rather than a state the user is in.
    public let hasUsedFreeTrial: Bool

    private let service: PaymentServiceProtocol
    private let queryClient: QueryClient
    /// Refreshes the session from `GET /v1/me` so the store shows the new subscription before the
    /// caller navigates — React's `syncAuthFromCurrentUser()` (`PaymentFlowWizard.tsx:42-52`).
    private let syncSession: @Sendable () async -> Void

    private var pollTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?

    /// Distinguishes one view model from the next in the log. If two ids appear in a run, the screen
    /// was rebuilt from scratch and its state went with it — which is one of the two ways the success
    /// screen could have been skipped.
    private let instance = UUID().uuidString.prefix(4)

    public init(
        service: PaymentServiceProtocol,
        queryClient: QueryClient,
        hasUsedFreeTrial: Bool,
        syncSession: @escaping @Sendable () async -> Void
    ) {
        self.service = service
        self.queryClient = queryClient
        self.hasUsedFreeTrial = hasUsedFreeTrial
        self.syncSession = syncSession
        PaymentLog.event("model \(instance) created")
    }

    // No `deinit` cancellation: `deinit` is nonisolated and these are main-actor state. Both tasks
    // capture `self` weakly and check `Task.isCancelled`, so a deallocated model's poll ends on its
    // next tick without doing anything. Every path that *ends* a step cancels them explicitly.

    // MARK: - Plans

    public func load() async {
        async let plans: Void = loadPlans()
        async let current: Void = loadCurrent()
        _ = await (plans, current)
    }

    public func loadPlans() async {
        guard isLoadingPlans, plans.isEmpty else { return }
        defer { isLoadingPlans = false }
        do {
            let fetched = try await queryClient.fetch(
                QueryKeys.paymentPlans,
                // `staleTime` 10 min — React's (`useGetPaymentPlansQuery.ts:52-54`).
                options: QueryOptions(staleTime: 600)
            ) { [service] in try await service.plans() }
            plans = fetched
        } catch {
            Self.logger.error("plans failed: \(String(describing: error))")
            plansFailed = true
        }
    }

    /// The current subscription, for the two cards' badges. A failure here is not the screen's
    /// failure: the grid still sells plans, it just cannot mark one.
    public func loadCurrent() async {
        current = try? await queryClient.fetch(
            QueryKeys.currentSubscription,
            options: QueryOptions(staleTime: 300)
        ) { [service] in try await service.currentSubscription() }
    }

    /// Whether the header says "Your Plan is Active" or "Your Subscription Has Ended".
    public var hasActivePlan: Bool { currentPlanId != nil }

    /// A paid plan, as opposed to the trial — `activePaid` in React (`:225`).
    public var hasActivePaidPlan: Bool {
        guard let id = currentPlanId else { return false }
        return plans.first(where: { $0.id == id })?.isFreeTrial == false
    }

    /// Whether the user is inside their trial right now.
    public var isOnFreeTrial: Bool { current?.isOnFreeTrial ?? false }

    /// The cards, in the board's order: the trial first when it is shown at all, then the paid plans.
    public var cards: [PaymentPlan] {
        guard let trial = plans.first(where: { $0.isFreeTrial }) else { return plans }
        // `buildFreeTrialCard`'s own first line (`:123`) — the only case it refuses outright.
        let hide = hasUsedFreeTrial && hasActivePaidPlan
        return hide ? plans.filter { !$0.isFreeTrial } : [trial] + plans.filter { !$0.isFreeTrial }
    }

    /// The card entry focus lands on: **the longest plan the user can actually buy**.
    ///
    /// The owner's rule, verbatim — *"when we enter that page a plan should be auto-focused, the one
    /// with the longer term; and the rest in the same order of priority if that plan is disabled."*
    /// So it is a sort by term, descending, and the first card that is pressable wins. A card is not
    /// pressable when it is already the user's plan, or when it is the trial and the trial has been
    /// used or is running — the same three conditions `PlanCard.disabled` applies, kept in step with it
    /// by `isSelectable(_:)`.
    ///
    /// Unknown terms sort last rather than crashing into `0`: `durationDays` is nil for an interval the
    /// backend has not named, and a plan nobody can measure is not the one to press by default.
    ///
    /// Falls back to the first card when nothing is selectable — every card disabled still needs focus
    /// to land somewhere, or the remote is dead on a screen full of content.
    public var entryFocusPlanId: String? {
        let ordered = cards
            .enumerated()
            .sorted { lhs, rhs in
                let l = lhs.element.durationDays ?? -1
                let r = rhs.element.durationDays ?? -1
                // Ties keep the board's order, which is what `enumerated` is for.
                return l == r ? lhs.offset < rhs.offset : l > r
            }
            .map(\.element)

        return ordered.first(where: isSelectable)?.id ?? cards.first?.id
    }

    /// The three conditions `PlanCard` disables on, without the transient `isBusy`.
    public func isSelectable(_ plan: PaymentPlan) -> Bool {
        if currentPlanId == plan.id { return false }
        switch trialState(for: plan) {
        case .using, .spent: return false
        case .available, nil: return true
        }
    }

    /// What the trial card says, which is three different things.
    public func trialState(for plan: PaymentPlan) -> TrialState? {
        guard plan.isFreeTrial else { return nil }
        if isOnFreeTrial { return .using }
        if hasUsedFreeTrial { return .spent }
        return .available
    }

    public enum TrialState: Equatable, Sendable {
        /// `(Active)` green, `Using Now` — the user is inside it.
        case using
        /// `(Expired)` red, `Free Trial Ended`, greyed — the board's third card.
        case spent
        case available
    }

    public var currentPlanId: String? {
        guard let current, current.hasActiveSubscription || current.status == "active" else { return nil }
        return current.plan?.id
    }

    /// The board's `x days left`, on the active card.
    public var daysLeft: Int? {
        guard currentPlanId != nil,
              let end = SubscriptionDate.date(current?.currentPeriodEnd) else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: end).day
        guard let days, days >= 0 else { return nil }
        return days
    }

    /// Whether moving to `plan` would be a downgrade from `current`, which React refuses
    /// (`SubscriptionSelectionStep.tsx:299-310`).
    ///
    /// Unknown durations compare as "not a downgrade" — see `PaymentPlan.durationDays`.
    public func isDowngrade(to plan: PaymentPlan, from current: PaymentPlan?) -> Bool {
        guard let current, !plan.isFreeTrial,
              let target = plan.durationDays, let existing = current.durationDays else { return false }
        return target < existing
    }

    // MARK: - Selecting

    /// What pressing a card does. **Three answers, not one.**
    ///
    /// `isDowngrade` was ported with its rationale — *"which React refuses"* — and then nothing called
    /// it, so a user holding a Yearly plan could press Monthly on this screen and be taken straight to a
    /// QR code. React's `handleSelect` has three rungs and we had only the last
    /// (`SubscriptionSelectionStep.tsx:287-320`).
    public enum SelectOutcome: Equatable, Sendable {
        /// A shorter plan while a longer one is still active. **No purchase**, and an explanation.
        case refusedDowngrade(current: String, selected: String)
        /// A different paid plan of equal or longer term, while one is active. React asks first, because
        /// the remaining time on the old plan is carried over and that is worth saying out loud.
        case needsConfirmation(plan: PaymentPlan)
        /// Nothing in the way.
        case proceed(plan: PaymentPlan)
    }

    /// The ladder, top down. Pure — it decides, it does not act.
    ///
    /// The trial and re-pressing the active card both skip every rung, exactly as React does at
    /// `:290-293`: the first is not a plan change and the second is not a change at all.
    public func outcome(pressing plan: PaymentPlan) -> SelectOutcome {
        if plan.isFreeTrial || plan.id == currentPlanId { return .proceed(plan: plan) }
        guard let activePlan = current?.plan, currentPlanId != nil else { return .proceed(plan: plan) }

        if isDowngrade(to: plan, from: activePlan) {
            // React reaches for the card's own `title` and falls back to the plan's `name`
            // (`:303-304`); the cards here carry no separate title, so `name` is the one string there is.
            return .refusedDowngrade(current: activePlan.name, selected: plan.name)
        }
        return .needsConfirmation(plan: plan)
    }

    /// Acts on an outcome the caller has already resolved — and on nothing else. A view that skipped
    /// `outcome(pressing:)` cannot reach a purchase from here.
    public func select(_ plan: PaymentPlan) async {
        guard busyPlanId == nil else { return }
        busyPlanId = plan.id
        defer { busyPlanId = nil }

        if plan.isFreeTrial {
            await startFreeTrial(plan)
        } else {
            await beginCheckout(plan)
        }
    }

    /// The trial **skips the QR entirely** (`SubscriptionSelectionStep.tsx:257-278`).
    private func startFreeTrial(_ plan: PaymentPlan) async {
        do {
            try await service.startFreeTrial(planId: plan.id)
        } catch {
            Self.logger.error("free trial failed: \(String(describing: error))")
            // React logs and stops, leaving the user on the plan grid to try again.
            return
        }
        await finishSuccessfully()
    }

    private func beginCheckout(_ plan: PaymentPlan) async {
        let session: CheckoutSession
        do {
            session = try await service.createCheckout(planId: plan.id)
        } catch {
            Self.logger.error("checkout create failed: \(String(describing: error))")
            return
        }
        PaymentLog.event("\(instance) checkout \(session.sessionId) → awaiting")
        step = .awaitingPayment(session)
        startPolling(session)
        startCountdown()
    }

    // MARK: - Polling

    private func startPolling(_ session: CheckoutSession) {
        pollTask?.cancel()
        pollTask = Task { [weak self, service] in
            while !Task.isCancelled {
                try? await Task.sleep(for: PaymentDefaults.pollInterval)
                guard !Task.isCancelled else { return }

                let outcome: CheckoutOutcome
                do {
                    outcome = try await service.checkoutStatus(sessionId: session.sessionId).outcome
                } catch {
                    // A dropped tick is not an answer. Keep polling — the session is still live, and
                    // treating a transient failure as expiry would fail a payment that succeeded.
                    continue
                }

                switch outcome {
                case .pending:
                    continue
                case .succeeded:
                    PaymentLog.event("poll says paid")
                    await self?.finishSuccessfully()
                    return
                case .expired:
                    PaymentLog.event("poll says expired")
                    await self?.expire()
                    return
                }
            }
        }
    }

    private func startCountdown() {
        countdownTask?.cancel()
        secondsRemaining = Int(PaymentDefaults.sessionDuration.components.seconds)
        countdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                guard secondsRemaining > 0 else {
                    await expire()
                    return
                }
                secondsRemaining -= 1
            }
        }
    }

    // MARK: - Endings

    private func finishSuccessfully() async {
        stopWork()
        step = .succeeded
        PaymentLog.event("\(instance) → succeeded")
        // Before the caller navigates, so the gates it lands on read the new subscription.
        //
        // ⚠️ This writes to `SessionStore`, which is `@Observable` and which the account host reads —
        // so it rebuilds the tree at exactly the moment the success screen is being shown. That is a
        // candidate for the owner's report that the screen never appeared.
        PaymentLog.event("\(instance) syncSession start")
        await syncSession()
        PaymentLog.event("\(instance) syncSession done — step is \(stepLabel)")
        queryClient.invalidate(prefix: QueryKeys.currentSubscription)
    }

    private var stepLabel: String {
        switch step {
        case .choosingPlan: return "choosingPlan"
        case .awaitingPayment: return "awaitingPayment"
        case .succeeded: return "succeeded"
        case .expired: return "expired"
        }
    }

    private func expire() async {
        stopWork()
        step = .expired
    }

    /// "Go Back" from the expired screen (`PaymentFlowWizard.tsx:99-100`), and Cancel from the QR
    /// (`:83-86`) — both land on the grid.
    public func returnToPlans() {
        stopWork()
        step = .choosingPlan
    }

    public func cancel() {
        returnToPlans()
    }

    private func stopWork() {
        pollTask?.cancel()
        pollTask = nil
        countdownTask?.cancel()
        countdownTask = nil
    }
}

/// Events only — never per rebuild.
public enum PaymentLog {
    public static func event(_ message: @autoclosure () -> String) {
        print("[PAYMENT] \(message())")
    }
}
