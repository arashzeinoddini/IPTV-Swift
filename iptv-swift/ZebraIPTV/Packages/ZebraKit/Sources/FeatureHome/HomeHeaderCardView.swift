import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

/// The copy for each of the five `resolveHomeHeaderCard` cases.
///
/// ## Where this copy comes from
///
/// S2 §4.2 says to take it from React's `PublicHero.tsx:31-69`. **That table is in neither the spec nor
/// the research digest** — the digest records the *conditions* and then cites the file, and the
/// implementer may not open `apps/zebra_webos` (refactor-task-flow: "do not explore … stop and report a
/// spec gap"). So under ground rule 4 the copy below is taken from the **shipped tvOS app**, which has
/// the same five prompts, verbatim:
///
/// | case | source |
/// |---|---|
/// | `.getStarted` | `WelcomePopupView.swift:42, 48, 68, 78` — the guest defaults |
/// | `.addPlaylist` | `ContentFeedView.swift:1355, 1361, 1377` — `postLoginWelcomeMode == "welcomeAdd"` |
/// | `.managePlaylist` | `ContentFeedView.swift:1355, 1365, 1380` — `"welcomeManage"` |
/// | `.renewPlan` | **nothing exists.** See below. |
///
/// ⚠️ **`.renewPlan` is an open spec gap.** Neither app has renew-*plan* copy anywhere — the one
/// "renew" string in the tvOS tree (`ContentFeedView.swift:1365`) is about an expired **playlist**, and
/// `tvOSApp.swift:364-367` explicitly defers `.renewPlan` to S9 ("`.renewPlan` is S9's plan chooser").
/// The strings below are therefore **authored**, marked, and reported: they follow the voice of the other
/// four but no source sanctions them. S9 owns the plan chooser and should overwrite them.
struct HomeHeaderCardCopy: Equatable, Sendable {
    let title: String
    let body: String
    let ctaTitle: String

    static func copy(for card: HomeHeaderCard) -> HomeHeaderCardCopy? {
        switch card {
        case .none:
            return nil

        case .getStarted:
            return HomeHeaderCardCopy(
                title: "Welcome, guest!",
                body: "You can explore for now — add your server to start watching.",
                ctaTitle: "Add play List"
            )

        case .addPlaylist:
            return HomeHeaderCardCopy(
                title: "Welcome back!",
                body: "Add a playlist to start watching movies, series, and live TV.",
                ctaTitle: "Add playlist"
            )

        case .managePlaylist:
            return HomeHeaderCardCopy(
                title: "Welcome back!",
                body: "Your last playlist has expired. Add or renew a playlist to start watching again",
                ctaTitle: "Manage Playlist"
            )

        case .renewPlan:
            // SPEC GAP — authored, not sourced. See the type doc.
            return HomeHeaderCardCopy(
                title: "Welcome back!",
                body: "Your subscription has ended. Renew your plan to keep watching.",
                ctaTitle: "Renew Plan"
            )
        }
    }
}

/// The hero's call-to-action card.
///
/// Occupies the same slot the text column does, at the same insets, so the switch from card to content
/// does not move the rows. It is the **only focusable thing in the hero**: the text column is inert, and
/// per S2 §4.2 this card takes entry focus while it is up and is gone for good the moment focus reaches a
/// feed card.
struct HomeHeaderCardView: View {
    let card: HomeHeaderCard
    let onAction: (HomeHeaderCard) -> Void
    /// Bound to the screen's focus enum so the CTA can take entry focus (focus-playbook rule 1: the
    /// screen owns focus, a component only participates).
    @FocusState.Binding var focus: HomeFocus?

    private let metrics = HeroMetrics.standard

    var body: some View {
        if let copy = HomeHeaderCardCopy.copy(for: card) {
            ZebraCard(maxWidth: Self.cardWidth, padding: Self.cardPadding) {
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    Text(copy.title)
                        .zebraTextStyle(ZebraTypography.heroSubtitle)
                        .foregroundStyle(ZebraColors.textPrimary)

                    Text(copy.body)
                        .zebraTextStyle(ZebraTypography.bodyLarge)
                        .foregroundStyle(ZebraColors.textSecondary)
                        .lineLimit(Self.bodyLineLimit)
                        .fixedSize(horizontal: false, vertical: true)

                    FocusableButton(copy.ctaTitle, variant: .primary) {
                        onAction(card)
                    }
                    .focused($focus, equals: .headerCardCTA)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: metrics.columnHeight, alignment: .topLeading)
        }
    }

    /// `WelcomePopupView.swift:41` — `.frame(maxWidth: 700)`.
    static let cardWidth: CGFloat = 700
    /// `WelcomePopupView.swift:41` — `.padding(40)`.
    static let cardPadding: CGFloat = Spacing.xxxLarge
    /// `WelcomePopupView.swift:52` — the subtitle clamps at 3.
    static let bodyLineLimit = 3
}
