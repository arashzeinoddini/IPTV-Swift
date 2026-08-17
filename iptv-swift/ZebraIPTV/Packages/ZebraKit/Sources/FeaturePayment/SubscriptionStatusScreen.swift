import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// What the user is paying for, and the two things they can do about it.
///
/// **The board's screen, which React has no equivalent of on this platform.** Boards 2, 5 and 8: the
/// branded square on the left with a caption that states the consequence in plain words, and on the
/// right a `Plan` pill leading to the grid, the `CURRENT PLAN` block, and — only when there is
/// something to cancel — a destructive button.
///
/// Pressing Subscription used to drop the user straight into the plan grid. That is the *change* flow,
/// not the *status* one, and it answered a question nobody had asked yet.
public struct SubscriptionStatusScreen: View {
    @State private var model: SubscriptionStatusViewModel
    @FocusState private var focus: Control?
    @State private var isConfirmingCancel = false
    @State private var isConfirmingResume = false

    private let onOpenPlans: () -> Void
    private let onModalPresented: (Bool) -> Void
    /// The host's `Image("brand-logo")` — see `SettingsPageLayout.logo`.
    private let logo: Image?

    private enum Control: Hashable { case plans, cancel, resume }

    public init(
        model: SubscriptionStatusViewModel,
        logo: Image?,
        onOpenPlans: @escaping () -> Void,
        onModalPresented: @escaping (Bool) -> Void = { _ in }
    ) {
        _model = State(wrappedValue: model)
        self.logo = logo
        self.onOpenPlans = onOpenPlans
        self.onModalPresented = onModalPresented
    }

    private var isAnyModalUp: Bool { isConfirmingCancel || isConfirmingResume }

    public var body: some View {
        ZStack {
            page
                // **`.disabled` is the focus trap**, not `.allowsHitTesting` — a disabled subtree holds no
                // focus candidates, which is the only thing that reliably keeps the remote inside a modal.
                .disabled(isAnyModalUp)
                .allowsHitTesting(!isAnyModalUp)

            if isConfirmingCancel {
                CancelPlanModal(
                    accessUntil: model.accessUntilText,
                    isWorking: model.isCancelling,
                    onConfirm: {
                        Task {
                            await model.cancel()
                            isConfirmingCancel = false
                            onModalPresented(false)
                        }
                    },
                    onKeep: {
                        isConfirmingCancel = false
                        onModalPresented(false)
                    }
                )
            }

            if isConfirmingResume {
                ResumePlanModal(
                    renewsAt: model.accessUntilText,
                    isWorking: model.isResuming,
                    onConfirm: {
                        Task {
                            await model.resume()
                            isConfirmingResume = false
                            onModalPresented(false)
                        }
                    },
                    onDismiss: {
                        isConfirmingResume = false
                        onModalPresented(false)
                    }
                )
            }
        }
        .background(ZebraColors.background)
        // **Focus first, then load.** `entryFocus` waits for its target to exist and then writes once;
        // that is enough on a screen that is already built, and this one is — the Plan row is drawn
        // before the request returns. What it could not survive was arriving *while the rail still had
        // focus*: the shell disables the content then, a disabled subtree holds no focus candidates, and
        // the write is dropped in silence (KI-54). The owner: *"the first time I go into Subscription
        // focus stays on the sidebar; it should go to the Plan button."* Claiming it synchronously here,
        // in the same frame the screen is built, is what Details needed for the same reason.
        .task {
            if focus == nil { focus = .plans }
            await model.load()
        }
        .entryFocus($focus, Control.plans)
    }

    private var page: some View {
        SettingsPageLayout(
            title: PaymentStrings.subscriptionTitle,
            description: model.headerDescription,
            subtitle: model.brandCaption,
            logo: logo
        ) {
            SettingsRow(title: model.plansRowTitle, detail: model.plansRowDetail, action: onOpenPlans)
                .focused($focus, equals: .plans)

            currentPlan

            if model.canCancel {
                FocusableButton(variant: .destructive, size: .large, isFullWidth: true) {
                    isConfirmingCancel = true
                    onModalPresented(true)
                } label: {
                    Text(PaymentStrings.cancelPlan)
                }
                .focused($focus, equals: .cancel)
                // The pill scales on focus and a `scaleEffect` takes no layout space, so without this
                // it would grow past the column's edge — the same reservation the biography modal needs.
                .padding(.horizontal, PaymentMetrics.actionInset)
                .padding(.top, PaymentMetrics.statusRowSpacing)
            }

            // Not `else` — `canCancel` and `canResume` are complements, so exactly one can be true, and
            // writing it as a second `if` keeps that a property of the model rather than of this layout.
            if model.canResume {
                FocusableButton(size: .large, isFullWidth: true) {
                    isConfirmingResume = true
                    onModalPresented(true)
                } label: {
                    Text(PaymentStrings.resumePlan)
                }
                .focused($focus, equals: .resume)
                .padding(.horizontal, PaymentMetrics.actionInset)
                .padding(.top, PaymentMetrics.statusRowSpacing)
            }
        }
    }

    /// The `CURRENT PLAN` block: a small grey label, then a row per fact.
    @ViewBuilder
    private var currentPlan: some View {
        if model.isLoading {
            VStack(alignment: .leading, spacing: PaymentMetrics.statusRowSpacing) {
                ForEach(0..<4, id: \.self) { _ in
                    ShimmerBox(height: ZebraTypography.bodyLarge.size, cornerRadius: CornerRadius.medium)
                }
            }
            .padding(.top, PaymentMetrics.statusBlockTopPadding)
        } else if let rows = model.statusRows {
            VStack(alignment: .leading, spacing: PaymentMetrics.statusRowSpacing) {
                Text(PaymentStrings.currentPlanLabel)
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(ZebraColors.textTertiary)

                ForEach(rows) { row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.label)
                            .zebraTextStyle(ZebraTypography.title)
                            .foregroundStyle(ZebraColors.textPrimary)
                        Spacer(minLength: PaymentMetrics.statusRowSpacing)
                        Text(row.value)
                            .zebraTextStyle(ZebraTypography.title)
                            .foregroundStyle(row.tint.color)
                    }
                }
            }
            .padding(.top, PaymentMetrics.statusBlockTopPadding)
        }
    }
}

/// Cancelling is destructive, so it is confirmed — board 6.
///
/// **Keep Plan is the entry focus**, for the same reason Cancel is on the account sheets: a stray
/// press must never be the one that ends a subscription.
struct CancelPlanModal: View {
    let accessUntil: String?
    let isWorking: Bool
    let onConfirm: () -> Void
    let onKeep: () -> Void

    @State private var isPresented = true
    @FocusState private var focus: Choice?

    private enum Choice: Hashable { case confirm, keep }

    var body: some View {
        ZebraModal(
            isPresented: $isPresented,
            width: .medium,
            onClose: onKeep,
            onAutofocus: { focus = .keep }
        ) {
            VStack(spacing: PaymentMetrics.modalSpacing) {
                Text(PaymentStrings.cancelTitle)
                    .zebraTextStyle(ZebraTypography.titleLarge)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .multilineTextAlignment(.center)

                if let accessUntil {
                    Text(PaymentStrings.cancelBody(accessUntil))
                        .zebraTextStyle(ZebraTypography.bodyLarge)
                        .foregroundStyle(ZebraColors.textSecondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: PaymentMetrics.modalButtonSpacing) {
                    FocusableButton(
                        size: .large,
                        isEnabled: !isWorking,
                        isLoading: isWorking,
                        isFullWidth: true,
                        action: onConfirm
                    ) {
                        Text(PaymentStrings.confirmCancellation)
                    }
                    .focused($focus, equals: .confirm)

                    FocusableButton(variant: .ghost, size: .large, isFullWidth: true, action: onKeep) {
                        Text(PaymentStrings.keepPlan)
                    }
                    .focused($focus, equals: .keep)
                }
                .padding(.horizontal, PaymentMetrics.actionInset)
                .padding(.top, PaymentMetrics.modalSpacing)
            }
        }
    }
}

/// The undo for `CancelPlanModal`.
///
/// **Confirm is the entry focus here, unlike Cancel's** — and for the same reason. A stray press must
/// never end a subscription, so `CancelPlanModal` focuses `Keep Plan`; resuming one is the safe
/// direction, so the affirmative gets the focus. React focuses its confirm too
/// (`CancelPlanConfirmModal.tsx`, the resume variant).
struct ResumePlanModal: View {
    let renewsAt: String?
    let isWorking: Bool
    let onConfirm: () -> Void
    let onDismiss: () -> Void

    @State private var isPresented = true
    @FocusState private var focus: Choice?

    private enum Choice: Hashable { case confirm, dismiss }

    var body: some View {
        ZebraModal(
            isPresented: $isPresented,
            width: .medium,
            onClose: onDismiss,
            onAutofocus: { focus = .confirm }
        ) {
            VStack(spacing: PaymentMetrics.modalSpacing) {
                Text(PaymentStrings.resumeTitle)
                    .zebraTextStyle(ZebraTypography.titleLarge)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .multilineTextAlignment(.center)

                if let renewsAt {
                    Text(PaymentStrings.resumeBody(renewsAt))
                        .zebraTextStyle(ZebraTypography.bodyLarge)
                        .foregroundStyle(ZebraColors.textSecondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: PaymentMetrics.modalButtonSpacing) {
                    FocusableButton(
                        size: .large,
                        isEnabled: !isWorking,
                        isLoading: isWorking,
                        isFullWidth: true,
                        action: onConfirm
                    ) {
                        Text(PaymentStrings.confirmResume)
                    }
                    .focused($focus, equals: .confirm)

                    FocusableButton(variant: .ghost, size: .large, isFullWidth: true, action: onDismiss) {
                        Text(PaymentStrings.keepCancelled)
                    }
                    .focused($focus, equals: .dismiss)
                }
                .padding(.horizontal, PaymentMetrics.actionInset)
                .padding(.top, PaymentMetrics.modalSpacing)
            }
        }
    }
}
