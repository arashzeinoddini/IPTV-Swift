import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// The payment flow, all four steps.
///
/// React's `PaymentFlowWizard` (`PaymentFlowWizard.tsx:33-100`). The steps are a local enum on the
/// view model, not routes — none of them is a place the user can navigate back into.
public struct PaymentFlowScreen: View {
    @State private var model: PaymentFlowViewModel
    private let onComplete: () -> Void
    private let onSkip: (() -> Void)?

    /// - Parameters:
    ///   - onComplete: the subscription is active. The host routes on.
    ///   - onSkip: dismiss without paying. `nil` when the flow is compulsory — React allows the skip
    ///     only in the `expired` variant (`SubscriptionSelectionStep.tsx:405-412`).
    public init(
        model: PaymentFlowViewModel,
        onComplete: @escaping () -> Void,
        onSkip: (() -> Void)? = nil
    ) {
        _model = State(wrappedValue: model)
        self.onComplete = onComplete
        self.onSkip = onSkip
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ZebraColors.background)
            .task { await model.load() }
            .onAppear { PaymentLog.event("flow screen appeared") }
            .onDisappear { PaymentLog.event("flow screen gone") }
    }

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .choosingPlan:
            PlanSelectionStep(model: model)
        case let .awaitingPayment(session):
            QrPaymentStep(
                session: session,
                secondsRemaining: model.secondsRemaining,
                onCancel: { model.cancel() }
            )
        case .succeeded:
            PaymentOutcomeStep(
                symbol: "checkmark.circle.fill",
                tint: ZebraColors.green500,
                title: PaymentStrings.successTitle,
                message: PaymentStrings.successBody,
                actionTitle: PaymentStrings.continueAction,
                action: onComplete
            )
        case .expired:
            PaymentOutcomeStep(
                symbol: "clock.badge.exclamationmark.fill",
                tint: ZebraColors.destructiveFill,
                title: PaymentStrings.expiredTitle,
                message: PaymentStrings.expiredBody,
                actionTitle: PaymentStrings.goBack,
                action: { model.returnToPlans() }
            )
        }
    }
}

/// Step 1 — the grid, and what is under it.
///
/// Boards 3, 4, 7 and 9: a header that names the situation, two cards side by side, and a row of three
/// feature panels under the fold. The header is the only part that is not obvious — it says *"Your Plan
/// is Active"* to someone who has one and *"Your Subscription Has Ended"* to someone who does not, and
/// those are different screens to be on.
struct PlanSelectionStep: View {
    let model: PaymentFlowViewModel

    @FocusState private var focused: String?

    /// The two rungs above `proceed`. Held as view state rather than on the model because they are
    /// questions being asked of the user, not facts about the subscription.
    @State private var refusal: (current: String, selected: String)?
    @State private var pendingChange: PaymentPlan?

    private var isAskingSomething: Bool { refusal != nil || pendingChange != nil }

    var body: some View {
        ZStack {
            grid_and_chrome
                // A disabled subtree holds no focus candidates, which is the only thing that reliably
                // keeps the remote inside a modal on tvOS.
                .disabled(isAskingSomething)
                .allowsHitTesting(!isAskingSomething)

            if let refusal {
                PlanDowngradeBlockModal(
                    currentPlan: refusal.current,
                    selectedPlan: refusal.selected,
                    onDismiss: { self.refusal = nil }
                )
            }

            if let pendingChange {
                PlanChangeConfirmModal(
                    planName: pendingChange.name,
                    isWorking: model.busyPlanId == pendingChange.id,
                    onConfirm: {
                        Task {
                            await model.select(pendingChange)
                            self.pendingChange = nil
                        }
                    },
                    onDecline: { self.pendingChange = nil }
                )
            }
        }
    }

    private var grid_and_chrome: some View {
        ScrollView(.vertical) {
            VStack(spacing: PaymentMetrics.sectionSpacing) {
                header

                if model.isLoadingPlans {
                    placeholders
                } else if model.plansFailed {
                    Text(PaymentStrings.plansFailed)
                        .zebraTextStyle(ZebraTypography.title)
                        .foregroundStyle(ZebraColors.destructiveFill)
                } else {
                    grid
                }

                experience
            }
            .padding(PaymentMetrics.screenPadding)
            .frame(maxWidth: .infinity)
        }
        // Entry focus lands on the longest plan the user can buy — the owner's rule, resolved by
        // `entryFocusPlanId`. React just takes the first card (`SubscriptionSelectionStep.tsx:240-252`);
        // the board's order puts the trial there, which is the one card a returning subscriber can
        // never press. `nil` while the plans are still coming, so the write is spent on a real card
        // rather than on the placeholder grid.
        .entryFocus($focused, model.entryFocusPlanId)
    }

    private var header: some View {
        VStack(spacing: PaymentMetrics.headerSpacing) {
            Text(model.hasActivePlan ? PaymentStrings.planActiveTitle : PaymentStrings.planEndedTitle)
                .zebraTextStyle(ZebraTypography.heroSubtitle)
                .foregroundStyle(ZebraColors.textPrimary)

            Text(model.hasActivePlan ? PaymentStrings.planActiveBody : PaymentStrings.planEndedBody)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textTertiary)
                .multilineTextAlignment(.center)
        }
    }

    private var grid: some View {
        HStack(alignment: .top, spacing: PaymentMetrics.cardSpacing) {
            ForEach(model.cards, id: \.id) { plan in
                card(plan)
            }
        }
        // The badge sits above the cards' top edge, so the row needs the room or it is clipped by the
        // stack above it.
        .padding(.top, PaymentMetrics.badgeVerticalPadding * 3)
    }

    /// Broken out of `grid` because the compiler could not type-check the two nested closures inside a
    /// `ForEach` inside an `HStack` in reasonable time — a plain builder call costs nothing and it
    /// compiles.
    private func card(_ plan: PaymentPlan) -> some View {
        PlanCard(
            plan: plan,
            trial: model.trialState(for: plan),
            isCurrent: model.currentPlanId == plan.id,
            isExpired: !model.hasActivePlan,
            daysLeft: model.daysLeft,
            isBusy: model.busyPlanId == plan.id,
            isEnabled: model.busyPlanId == nil,
            // **The ladder, not a straight line to checkout.** `model.outcome(pressing:)` is the whole
            // of React's `handleSelect`; pressing a card used to call `select` directly, so a downgrade
            // React refuses outright went through.
            action: {
                switch model.outcome(pressing: plan) {
                case let .refusedDowngrade(current, selected):
                    refusal = (current: current, selected: selected)
                case let .needsConfirmation(plan):
                    pendingChange = plan
                case let .proceed(plan):
                    Task { await model.select(plan) }
                }
            }
        )
        .focused($focused, equals: plan.id)
    }

    private var placeholders: some View {
        HStack(spacing: PaymentMetrics.cardSpacing) {
            ForEach(0..<PaymentMetrics.placeholderCount, id: \.self) { _ in
                ShimmerBox(
                    width: PaymentMetrics.cardWidth,
                    height: PaymentMetrics.cardHeight,
                    cornerRadius: PaymentMetrics.cardCornerRadius
                )
            }
        }
    }

    /// "The Zebra Experience" — three static claims about the product, under the grid. Not focusable:
    /// there is nothing to press, and a focusable panel that answers to nothing is a dead end the user
    /// can walk into.
    private var experience: some View {
        VStack(spacing: PaymentMetrics.experienceSpacing) {
            Text(PaymentStrings.experienceTitle)
                .zebraTextStyle(ZebraTypography.heroSubtitle)
                .foregroundStyle(ZebraColors.textPrimary)

            HStack(spacing: PaymentMetrics.experienceSpacing) {
                ForEach(ZebraExperience.all) { item in
                    ExperienceCard(item: item)
                }
            }
        }
        .padding(.top, PaymentMetrics.experienceTopPadding)
    }

}

/// One of the three panels under the grid.
struct ExperienceCard: View {
    let item: ZebraExperience

    var body: some View {
        VStack(alignment: .leading, spacing: PaymentMetrics.experienceLineSpacing) {
            HStack(spacing: PaymentMetrics.badgeIconSpacing) {
                ZebraLogo().frame(width: ZebraTypography.title.size, height: ZebraTypography.title.size)
                Text(item.title)
                    .zebraTextStyle(ZebraTypography.title)
                    .foregroundStyle(ZebraColors.textPrimary)
            }
            Text(item.subtitle)
                .zebraTextStyle(ZebraTypography.field)
                .foregroundStyle(ZebraColors.textSecondary)
        }
        .frame(width: PaymentMetrics.experienceCardWidth, alignment: .leading)
        .padding(PaymentMetrics.experienceCardPadding)
        .background(
            RoundedRectangle(cornerRadius: PaymentMetrics.experienceCardCornerRadius, style: .continuous)
                .fill(ZebraColors.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: PaymentMetrics.experienceCardCornerRadius, style: .continuous)
                .strokeBorder(
                    ZebraColors.textPrimary.opacity(PaymentMetrics.cardStrokeOpacity),
                    lineWidth: PaymentMetrics.cardStrokeWidth
                )
        )
    }
}

/// The boards' three claims, verbatim.
struct ZebraExperience: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String

    static let all: [ZebraExperience] = [
        ZebraExperience(title: "Unlimited Playlists", subtitle: "Your content, fully organized."),
        ZebraExperience(title: "Multiple Versions", subtitle: "Choose the version that works best."),
        ZebraExperience(title: "4K & HD Quality", subtitle: "Crisp, clear streaming.")
    ]
}

/// Step 2 — the code, the amount, the clock, and one way out.
///
/// React's TV branch shows exactly these four and puts entry focus on Cancel
/// (`QrPaymentStep.tsx:51-55, 80-100`).
struct QrPaymentStep: View {
    let session: CheckoutSession
    let secondsRemaining: Int
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: PaymentMetrics.sectionSpacing) {
            Text(PaymentStrings.scanTitle)
                .zebraTextStyle(ZebraTypography.titleLarge)
                .foregroundStyle(ZebraColors.textPrimary)

            Text(PaymentStrings.scanBody)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textTertiary)
                .multilineTextAlignment(.center)

            QRCodeView(value: session.checkoutUrl)
                .frame(width: PaymentMetrics.qrSize, height: PaymentMetrics.qrSize)

            if let amount = session.amount {
                Text(PaymentPrice.display(cents: amount, currency: session.currency ?? "USD"))
                    .zebraTextStyle(ZebraTypography.heroSubtitle)
                    .foregroundStyle(ZebraColors.textPrimary)
            }

            Text(PaymentClock.format(secondsRemaining))
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textSecondary)
                .monospacedDigit()

            FocusableButton(variant: .ghost, size: .large, action: onCancel) {
                Text(PaymentStrings.cancel)
            }
        }
        .padding(PaymentMetrics.screenPadding)
    }
}

/// Steps 3 and 4 — success and expiry, which differ only in their words and their glyph.
struct PaymentOutcomeStep: View {
    let symbol: String
    let tint: Color
    let title: String
    let message: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: PaymentMetrics.sectionSpacing) {
            Image(systemName: symbol)
                .font(.system(size: PaymentMetrics.outcomeGlyphSize))
                .foregroundStyle(tint)

            Text(title)
                .zebraTextStyle(ZebraTypography.titleLarge)
                .foregroundStyle(ZebraColors.textPrimary)

            Text(message)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textTertiary)
                .multilineTextAlignment(.center)

            FocusableButton(size: .large, action: action) {
                Text(actionTitle)
            }
        }
        .padding(PaymentMetrics.screenPadding)
    }
}

/// **A downgrade is refused, not confirmed** — so there is one button and it does nothing but close.
///
/// React's `PlanDowngradeBlockModal`, copy verbatim (`:38-65`). The reason both plan names are printed is
/// that "shorter" is only meaningful against the plan the user holds.
struct PlanDowngradeBlockModal: View {
    let currentPlan: String
    let selectedPlan: String
    let onDismiss: () -> Void

    @State private var isPresented = true
    @FocusState private var isFocused: Bool

    var body: some View {
        ZebraModal(
            isPresented: $isPresented,
            width: .medium,
            onClose: onDismiss,
            onAutofocus: { isFocused = true }
        ) {
            VStack(spacing: PaymentMetrics.modalSpacing) {
                Text(PaymentStrings.downgradeTitle)
                    .zebraTextStyle(ZebraTypography.titleLarge)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .multilineTextAlignment(.center)

                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: PaymentMetrics.modalGlyphSize))
                    .foregroundStyle(ZebraColors.warning)

                Text(PaymentStrings.downgradeBody(current: currentPlan, selected: selectedPlan))
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(ZebraColors.textSecondary)
                    .multilineTextAlignment(.center)

                Text(PaymentStrings.downgradeHint)
                    .zebraTextStyle(ZebraTypography.body)
                    .foregroundStyle(ZebraColors.textTertiary)
                    .multilineTextAlignment(.center)

                FocusableButton(size: .large, isFullWidth: true, action: onDismiss) {
                    Text(PaymentStrings.downgradeDismiss)
                }
                .focused($isFocused)
                .padding(.horizontal, PaymentMetrics.actionInset)
                .padding(.top, PaymentMetrics.modalSpacing)
            }
        }
    }
}

/// Changing to a longer plan while one is active. React asks first
/// (`PlanChangeConfirmModal.tsx:45-76`), because the remaining time on the old plan carries over and a
/// user who does not know that reads the charge as losing it.
///
/// **`Upgrade Now` takes the entry focus.** The affirmative is the safe direction here — nothing is lost
/// by confirming — which is the opposite of `CancelPlanModal` and for the same reason.
struct PlanChangeConfirmModal: View {
    let planName: String
    let isWorking: Bool
    let onConfirm: () -> Void
    let onDecline: () -> Void

    @State private var isPresented = true
    @FocusState private var focus: Choice?

    private enum Choice: Hashable { case confirm, decline }

    var body: some View {
        ZebraModal(
            isPresented: $isPresented,
            width: .medium,
            onClose: onDecline,
            onAutofocus: { focus = .confirm }
        ) {
            VStack(spacing: PaymentMetrics.modalSpacing) {
                Text(PaymentStrings.upgradeTitle)
                    .zebraTextStyle(ZebraTypography.titleLarge)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .multilineTextAlignment(.center)

                Text(PaymentStrings.upgradeBody(planName))
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(ZebraColors.textSecondary)
                    .multilineTextAlignment(.center)

                VStack(spacing: PaymentMetrics.modalButtonSpacing) {
                    FocusableButton(
                        size: .large,
                        isEnabled: !isWorking,
                        isLoading: isWorking,
                        isFullWidth: true,
                        action: onConfirm
                    ) {
                        Text(PaymentStrings.upgradeConfirm)
                    }
                    .focused($focus, equals: .confirm)

                    FocusableButton(variant: .ghost, size: .large, isFullWidth: true, action: onDecline) {
                        Text(PaymentStrings.upgradeDecline)
                    }
                    .focused($focus, equals: .decline)
                }
                .padding(.horizontal, PaymentMetrics.actionInset)
                .padding(.top, PaymentMetrics.modalSpacing)
            }
        }
    }
}
