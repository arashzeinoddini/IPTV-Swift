import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// One plan, as the boards draw it.
///
/// ## It was a pill, and pills are not cards
///
/// This used `FocusableButton`, whose shape is a **capsule** — so a card-shaped body turned it into a
/// circle with the text spilling out of it, which is what the owner photographed. A capsule's radius
/// is half its height; give one tall content and you get a disc. The card has its own style now: a
/// rounded rectangle, filled white when focused and dark at rest, which is the boards' inversion
/// (3, 4, 7, 9).
///
/// ## What it shows
///
/// Header line — `1 month`, or `12 months . $39.99` for a term plan, with `(Active)` in green on the
/// right when it is the one the user is on. A rule under it. Then the **per-month** price, big, with
/// the unit small beside it. Then a footnote row: the saving on the left, `x days left` on the right.
/// Finally the action, which is the whole point of the card and is three different things —
/// `Subscribe`, `Renew`, or a `✓ Current Plan` that does nothing because there is nothing to do.
struct PlanCard: View {
    let plan: PaymentPlan
    /// Set only on the free-trial card, and it decides most of what that card says. `nil` on a paid
    /// plan.
    let trial: PaymentFlowViewModel.TrialState?
    /// The user is on this plan right now.
    let isCurrent: Bool
    /// Their subscription has lapsed, so the action reads `Renew` rather than `Subscribe`.
    let isExpired: Bool
    let daysLeft: Int?
    let isBusy: Bool
    let isEnabled: Bool
    let action: () -> Void

    @Environment(\.isFocused) private var isFocusedFromEnvironment

    var body: some View {
        Button(action: action) { content }
            .buttonStyle(PlanCardButtonStyle(isEnabled: isEnabled))
            // Unpressable when it is already the user's plan, or when the trial is spent or running.
            .disabled(!isEnabled || isCurrent || trial == .using || trial == .spent)
            // The badge floats **above** the card's top edge (boards 3, 4, 7, 9), so it is an overlay
            // rather than a row: inside the card it would push the header down and the two cards would
            // stop lining up.
            .overlay(alignment: .top) {
                if plan.isBestValue {
                    BestValueBadge()
                        .alignmentGuide(.top) { $0[VerticalAlignment.center] }
                }
            }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: PaymentMetrics.cardLineSpacing) {
            header
            Divider().overlay(PlanCardPalette.rule)
            price
            footnote
            Spacer(minLength: PaymentMetrics.cardActionTopPadding)
            action(for: plan)
        }
        .frame(width: PaymentMetrics.cardWidth, alignment: .leading)
        .frame(minHeight: PaymentMetrics.cardHeight, alignment: .top)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(PlanCopy.headline(plan))
                .zebraTextStyle(ZebraTypography.title)
            Spacer(minLength: PaymentMetrics.cardLineSpacing)
            if let status {
                Text(status.text)
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(status.tone)
            }
        }
    }

    private var price: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(PaymentPrice.display(cents: plan.monthlyCents, currency: plan.currency))
                .zebraTextStyle(ZebraTypography.heroTitle)
            Text(PaymentStrings.perMonthSuffix)
                .zebraTextStyle(ZebraTypography.bodyLarge)
            if trial != nil {
                Spacer(minLength: PaymentMetrics.cardLineSpacing)
                // `priceRowRight` — only the trial card has one (`:133`).
                Text(PaymentStrings.freeForSevenDays)
                    .zebraTextStyle(ZebraTypography.field)
                    .opacity(PaymentMetrics.footnoteOpacity)
            }
        }
    }

    /// `(Active)` in green, `(Expired)` in red, or nothing — `SubscriptionSelectionStep.tsx:130, 145`.
    private var status: (text: String, tone: Color)? {
        switch trial {
        case .using: return (PaymentStrings.activeParenthetical, ZebraColors.green500)
        case .spent: return (PaymentStrings.expiredParenthetical, ZebraColors.destructiveFill)
        case .available: return nil
        case nil: return isCurrent ? (PaymentStrings.activeParenthetical, ZebraColors.green500) : nil
        }
    }

    private var footnote: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(trial == nil ? PlanCopy.footnote(plan) : PaymentStrings.activatedAutomatically)
            Spacer(minLength: PaymentMetrics.cardLineSpacing)
            if let daysLeft, isCurrent {
                Text(PaymentStrings.daysLeft(daysLeft))
            }
        }
        .zebraTextStyle(ZebraTypography.field)
        .opacity(PaymentMetrics.footnoteOpacity)
    }

    /// `✓ Current Plan` is deliberately **not** a button — the card is already disabled when it is the
    /// current one, so this is a statement, not an affordance you can press and have nothing happen.
    @ViewBuilder
    private func action(for plan: PaymentPlan) -> some View {
        if let trial {
            switch trial {
            case .using:
                statement(PaymentStrings.usingNow, showsCheck: true)
            case .spent:
                // Greyed and unpressable — the card is disabled, so this states a fact.
                statement(PaymentStrings.freeTrialEnded, showsCheck: false)
            case .available:
                PlanCardAction(title: PaymentStrings.startFreeTrial, isBusy: isBusy)
            }
        } else if isCurrent {
            statement(PaymentStrings.currentPlan, showsCheck: true)
        } else {
            PlanCardAction(
                title: isExpired ? PaymentStrings.renew : PaymentStrings.subscribe,
                isBusy: isBusy
            )
        }
    }
}

extension PlanCard {
    /// A footer that says something rather than offering something. The card is disabled in every case
    /// that reaches here, so drawing a pill would be an affordance that does nothing when pressed.
    @ViewBuilder
    func statement(_ text: String, showsCheck: Bool) -> some View {
        HStack(spacing: PaymentMetrics.cardLineSpacing) {
            if showsCheck { Image(systemName: "checkmark") }
            Text(text)
        }
        .zebraTextStyle(ZebraTypography.title)
        .opacity(showsCheck ? 1 : PaymentMetrics.footnoteOpacity)
        .frame(maxWidth: .infinity)
        .padding(.vertical, PaymentMetrics.cardActionPadding)
    }
}

/// The card's own pill, drawn rather than a `FocusableButton`: the whole card is the button, so a
/// second real button inside it would be a second focus target for one action.
struct PlanCardAction: View {
    let title: String
    let isBusy: Bool

    @Environment(\.isFocused) private var isFocused

    var body: some View {
        ZStack {
            Capsule().fill(PlanCardPalette.actionFill(focused: isFocused))
            if isBusy {
                ProgressView().tint(PlanCardPalette.actionLabel(focused: isFocused))
            } else {
                Text(title)
                    .zebraTextStyle(ZebraTypography.title)
                    .foregroundStyle(PlanCardPalette.actionLabel(focused: isFocused))
            }
        }
        .frame(height: PaymentMetrics.cardActionHeight)
        .frame(maxWidth: .infinity)
    }
}

/// `⚡ Best Value`, riding the card's top edge.
struct BestValueBadge: View {
    var body: some View {
        HStack(spacing: PaymentMetrics.badgeIconSpacing) {
            Image(systemName: "bolt.fill")
            Text(PaymentStrings.bestValue)
        }
        .zebraTextStyle(ZebraTypography.bodyLarge)
        .foregroundStyle(ZebraColors.textPrimary)
        .padding(.horizontal, PaymentMetrics.badgeHorizontalPadding)
        .padding(.vertical, PaymentMetrics.badgeVerticalPadding)
        .background(Capsule().fill(ZebraColors.background))
        .overlay(
            Capsule().strokeBorder(
                ZebraColors.textPrimary.opacity(PaymentMetrics.badgeStrokeOpacity),
                lineWidth: PaymentMetrics.badgeStrokeWidth
            )
        )
    }
}

/// **White when focused, dark at rest** — the boards' inversion, and the reason every label inside the
/// card reads its colour from the environment rather than naming one.
struct PlanCardButtonStyle: ButtonStyle {
    let isEnabled: Bool

    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(PlanCardPalette.label(focused: isFocused))
            .padding(PaymentMetrics.cardPadding)
            .background(
                RoundedRectangle(cornerRadius: PaymentMetrics.cardCornerRadius, style: .continuous)
                    .fill(PlanCardPalette.fill(focused: isFocused))
            )
            .overlay(
                RoundedRectangle(cornerRadius: PaymentMetrics.cardCornerRadius, style: .continuous)
                    .strokeBorder(
                        PlanCardPalette.stroke(focused: isFocused),
                        lineWidth: PaymentMetrics.cardStrokeWidth
                    )
            )
            .opacity(isEnabled ? 1 : PaymentMetrics.disabledOpacity)
            .animation(ZebraMotion.control, value: isFocused)
    }
}

/// One place for the inversion, so no label can get it half right.
enum PlanCardPalette {
    static func fill(focused: Bool) -> Color {
        focused ? ZebraColors.textPrimary : ZebraColors.surface
    }

    static func label(focused: Bool) -> Color {
        focused ? ZebraColors.background : ZebraColors.textPrimary
    }

    static func stroke(focused: Bool) -> Color {
        focused ? .clear : ZebraColors.textPrimary.opacity(PaymentMetrics.cardStrokeOpacity)
    }

    /// The action pill inverts *again* inside a focused card — black on white, white on dark — which is
    /// what the boards show and what keeps it reading as the card's primary action either way.
    static func actionFill(focused: Bool) -> Color {
        focused ? ZebraColors.background : ZebraColors.textPrimary.opacity(0.15)
    }

    static func actionLabel(focused: Bool) -> Color {
        focused ? ZebraColors.textPrimary : ZebraColors.textPrimary
    }

    static let rule = ZebraColors.textSecondary.opacity(0.3)
}

/// The card's words, derived from the plan rather than stored.
enum PlanCopy {
    /// `1 month`, or `12 months . $39.99` — a term plan names its total, because the big number below
    /// is the per-month figure and without the total it looks like the whole price.
    static func headline(_ plan: PaymentPlan) -> String {
        let term = PaymentPrice.term(interval: plan.interval, count: plan.intervalCount)
        guard plan.months > 1 else { return term }
        return "\(term) . \(PaymentPrice.display(cents: plan.amountCents, currency: plan.currency))"
    }

    /// `Save 50%` when there is a struck-through price to compare with, `Monthly access` otherwise.
    static func footnote(_ plan: PaymentPlan) -> String {
        guard let compare = plan.compareAtAmountCents, compare > plan.amountCents else {
            return PaymentStrings.monthlyAccess
        }
        let saved = Int(((Double(compare) - Double(plan.amountCents)) / Double(compare) * 100).rounded())
        return PaymentStrings.savePercent(saved)
    }
}

extension PaymentPlan {
    /// How many months the term covers, for the per-month arithmetic. At least 1, so a weekly or daily
    /// plan divides by one rather than by zero.
    var months: Int {
        switch interval {
        case "year": return max(1, intervalCount * 12)
        case "month": return max(1, intervalCount)
        default: return 1
        }
    }

    /// The big number on the card: the term's price spread over its months, which is how the boards
    /// make a year comparable with a month.
    var monthlyCents: Int { amountCents / months }

    /// The badge goes on the plan that saves the most, and only if it saves anything.
    var isBestValue: Bool {
        guard let compare = compareAtAmountCents else { return false }
        return compare > amountCents
    }
}
