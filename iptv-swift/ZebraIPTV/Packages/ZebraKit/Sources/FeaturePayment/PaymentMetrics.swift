import Foundation
import SwiftUI
import ZebraDesignSystem

enum PaymentMetrics {
    static let screenPadding: CGFloat = 64
    static let sectionSpacing: CGFloat = 32
    static let headerSpacing: CGFloat = 16
    static let cardSpacing: CGFloat = 32
    static let cardLineSpacing: CGFloat = 12
    /// The boards put two cards across the content width with a gap; these are that, at 1920.
    static let cardWidth: CGFloat = 700
    static let cardHeight: CGFloat = 300
    static let cardPadding: CGFloat = 40
    /// `rounded-[2rem]` on the boards — larger than the app's card radius, and it reads as a panel
    /// rather than a tile because of it.
    static let cardCornerRadius: CGFloat = 32
    static let cardStrokeWidth: CGFloat = 1
    static let cardStrokeOpacity: Double = 0.12
    static let cardActionHeight: CGFloat = 76
    static let cardActionPadding: CGFloat = 20
    static let cardActionTopPadding: CGFloat = 24
    static let footnoteOpacity: Double = 0.65
    static let disabledOpacity: Double = 0.55

    static let badgeIconSpacing: CGFloat = 8
    static let badgeHorizontalPadding: CGFloat = 20
    static let badgeVerticalPadding: CGFloat = 10
    static let badgeStrokeOpacity: Double = 0.25
    static let badgeStrokeWidth: CGFloat = 1

    /// "The Zebra Experience" — the row of three under the grid.
    static let experienceTopPadding: CGFloat = 72
    static let experienceSpacing: CGFloat = 24
    static let experienceCardWidth: CGFloat = 560
    static let experienceCardPadding: CGFloat = 28
    static let experienceCardCornerRadius: CGFloat = 24
    static let experienceLineSpacing: CGFloat = 8
    static let compareAtOpacity: Double = 0.6
    static let placeholderCount = 3

    /// **380.** `TvPaymentView.tsx:38` sizes it 280 on Android TV and 380 everywhere else; Apple TV is
    /// everywhere else.
    static let qrSize: CGFloat = 380
    /// The white margin a scanner needs to find the code's edges. Four modules is the spec's minimum;
    /// this is that, at this size.
    static let qrQuietZone: CGFloat = 24
    static let qrCornerRadius: CGFloat = CornerRadius.medium
    /// CoreImage emits one pixel per module, so the raw image is ~30 pt across. Ten keeps it sharp at
    /// 380 without making the intermediate bitmap large.
    static let qrScale: CGFloat = 10

    static let outcomeGlyphSize: CGFloat = 120

    // MARK: Status screen — boards 2, 5, 8

    static let statusRowSpacing: CGFloat = 16
    static let statusBlockTopPadding: CGFloat = 24
    /// Room for a full-width pill's focus growth — `ZebraFocus.scaleButton` is a `scaleEffect` and
    /// occupies no layout, so a pill without this grows through its column's edge.
    static let actionInset: CGFloat = 40
    /// The warning glyph inside a modal. Smaller than `outcomeGlyphSize` (120) because that one is the
    /// only thing on a full-screen step, and this one sits above three paragraphs. React's is `h-16` = 64
    /// in web pixels, which on a 1080p board reads as too small to be the thing the eye lands on.
    static let modalGlyphSize: CGFloat = 72
    static let modalSpacing: CGFloat = 24
    static let modalButtonSpacing: CGFloat = 16
}

enum PaymentStrings {
    // Status screen — boards 2, 5, 8
    static let subscriptionTitle = "Subscription"
    static let subscriptionSubtitle = "View your plan and access details"
    static let subscriptionExpiredSubtitle = "Unlimited access with a simple plan."
    static let planRow = "Plan"
    static let plansRow = "Plans"
    static let planFallbackName = "Plan"
    static let currentPlanLabel = "CURRENT PLAN"
    static let autoRenewOff = "Auto-renew is off"
    static let statusLabel = "Status"
    static let active = "Active"
    static let expired = "Expired"
    static let started = "Started"
    static let renews = "Renews"
    static let end = "End"
    static let ended = "Ended"
    /// A date the wire sent in a shape nothing could read. Better than an absent row.
    static let unknownDate = "—"
    static let activeCaption = "Your subscription is active."
    static func accessUntilCaption(_ date: String) -> String { "Access continues until \(date)." }
    static func expiredCaption(_ plan: String) -> String {
        "Your \(plan) subscription has ended. Choose a plan to continue."
    }

    // Cancel — board 6
    static let cancelPlan = "Cancel Plan"
    static let cancelTitle = "Cancel Your Plan?"
    static func cancelBody(_ date: String) -> String { "You'll keep access until \(date)." }
    static let confirmCancellation = "Confirm Cancellation"
    static let keepPlan = "Keep Plan"

    // Resume — React's counterpart to Cancel (`CurrentPlan.screen.tsx:230-233,361-370`). There is no
    // Figma board for it: the boards show "active but not renewing" as a dead end with `autoRenewOff` and
    // no control, so a user who cancelled by mistake could not undo it. React can, and behaviour follows
    // React.
    static let resumePlan = "Resume Plan"
    static let resumeTitle = "Resume Your Plan?"
    static func resumeBody(_ date: String) -> String { "Auto-renew goes back on. Your plan renews \(date)." }
    static let confirmResume = "Resume Plan"
    static let keepCancelled = "Not Now"

    // Plan change — the two rungs above `proceed` in `PaymentFlowViewModel.outcome(pressing:)`.
    // Copy is React's, verbatim (`PlanDowngradeBlockModal.tsx:38-55`, `PlanChangeConfirmModal.tsx:45-76`).
    static let downgradeTitle = "Plan Downgrade Not Allowed"
    static func downgradeBody(current: String, selected: String) -> String {
        "You currently have an active \(current) plan. You cannot switch to a shorter \(selected) plan while it is still active."
    }
    static let downgradeHint = "Wait until your current plan expires, or upgrade to a longer plan."
    static let downgradeDismiss = "Got It"
    static let upgradeTitle = "Upgrade Your Plan?"
    static func upgradeBody(_ plan: String) -> String {
        "Your \(plan.lowercased()) plan will start now. The remaining time from your current plan will be applied."
    }
    static let upgradeConfirm = "Upgrade Now"
    static let upgradeDecline = "Not Now"

    // Plan grid — boards 3, 4, 7, 9. The header says which of two situations the user is in.
    static let planActiveTitle = "Your Plan is Active"
    static let planActiveBody = "You have full access. You can change or upgrade your plan anytime."
    static let planEndedTitle = "Your Subscription Has Ended"
    static let planEndedBody = "Renew your plan to continue watching where you left off."
    static let choosePlanTitle = "Choose your plan"
    static let choosePlanBody = "Pick a plan to keep watching."
    static let bestValue = "Best Value"
    static let activeParenthetical = "(Active)"
    static let perMonthSuffix = "/month"
    static let monthlyAccess = "Monthly access"
    static func savePercent(_ percent: Int) -> String { "Save \(percent)%" }
    static func daysLeft(_ days: Int) -> String { "\(days) days left" }
    static let currentPlan = "Current Plan"
    // The free-trial card's three states — `SubscriptionSelectionStep.tsx:118-161`, verbatim.
    static let expiredParenthetical = "(Expired)"
    static let freeForSevenDays = "Free For 7 Days"
    static let activatedAutomatically = "Activated Automatically"
    static let usingNow = "Using Now"
    static let freeTrialEnded = "Free Trial Ended"
    static let startFreeTrial = "Start Free Trial"
    static let subscribe = "Subscribe"
    static let renew = "Renew"

    static let experienceTitle = "The Zebra Experience"
    static let plansFailed = "We couldn't load the plans. Please try again."
    static let notNow = "Not Now"

    static let scanTitle = "Scan to pay"
    static let scanBody = "Scan this code with your phone to complete the payment.\nThis screen updates on its own."
    static let noQRData = "No QR data"
    static let cancel = "Cancel"

    static let successTitle = "You're all set"
    static let successBody = "Your subscription is active."
    static let continueAction = "Continue"

    /// One screen for expiry, failure and the local countdown alike — React's choice
    /// (`QrPaymentStep.tsx:70-73`), so the copy cannot promise to say which.
    static let expiredTitle = "Payment not completed"
    static let expiredBody = "The payment session ended. You can pick a plan and try again."
    static let goBack = "Go Back"
}

/// Prices, in the currency the plan names.
enum PaymentPrice {
    static func display(cents: Int, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        formatter.locale = Locale(identifier: "en_US")
        let amount = NSNumber(value: Double(cents) / 100)
        return formatter.string(from: amount) ?? "\(currency) \(Double(cents) / 100)"
    }

    /// `1 month`, `12 months` — the card's headline, which counts the term rather than describing a
    /// rhythm. A year is written in months so the two cards are comparable at a glance, which is the
    /// whole reason the boards put `12 months` beside `1 month` rather than "yearly".
    static func term(interval: String, count: Int) -> String {
        let months: Int
        switch interval {
        case "year": months = count * 12
        case "month": months = count
        default: return period(interval: interval, count: count)
        }
        return months == 1 ? "1 month" : "\(months) months"
    }

    /// "per month", "every 3 months" — `intervalCount` of 1 reads as the singular.
    ///
    /// An unrecognised interval is printed as it arrived rather than guessed at: the backend's union
    /// is open (`PaymentPlan`'s doc), so a new value must render as itself instead of as "month".
    static func period(interval: String, count: Int) -> String {
        guard count > 1 else { return "per \(interval)" }
        return "every \(count) \(interval)s"
    }
}

/// The countdown, `m:ss`.
enum PaymentClock {
    static func format(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}
