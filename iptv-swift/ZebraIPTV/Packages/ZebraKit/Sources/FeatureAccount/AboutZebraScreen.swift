import SwiftUI
import ZebraDesignSystem

/// What version this is, and whether it is the newest one.
///
/// **React has no counterpart** — the owner said so, and the boards are the whole specification. Two
/// states: up to date, and an update available with a pill under the rows.
public struct AboutZebraScreen: View {
    @State private var model: AboutZebraViewModel
    /// Optional so `entryFocus` can be told "there is nothing to focus" — see its use below.
    @FocusState private var focus: Bool?

    private let logo: Image?
    /// Take the user to the store listing. The host owns it because the package cannot reach `UIKit`'s
    /// application object on every platform it builds for — see `AccountSectionHost`.
    private let onUpdate: (() -> Void)?

    public init(
        model: AboutZebraViewModel,
        logo: Image?,
        onUpdate: (() -> Void)? = nil
    ) {
        _model = State(wrappedValue: model)
        self.logo = logo
        self.onUpdate = onUpdate
    }

    public var body: some View {
        SettingsPageLayout(
            title: AccountStrings.aboutZebra,
            description: AccountStrings.aboutDescription,
            subtitle: model.caption,
            logo: logo
        ) {
            VStack(alignment: .leading, spacing: AccountMetrics.infoRowSpacing) {
                Text(AccountStrings.infoLabel)
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(ZebraColors.textTertiary)

                InfoRow(label: AccountStrings.versionLabel, value: model.version, tint: ZebraColors.textPrimary)
                InfoRow(
                    label: AccountStrings.updateLabel,
                    value: model.updateValue,
                    tint: model.updateTint
                )
            }

            if model.hasUpdate, let onUpdate {
                FocusableButton(size: .large, isFullWidth: true, action: onUpdate) {
                    Text(AccountStrings.updateInAppStore)
                }
                .focused($focus, equals: true)
                // The pill grows on focus through a `scaleEffect`, which takes no layout space — this
                // reserves it so it does not run through the column's edge.
                .padding(.horizontal, AccountMetrics.actionInset)
                .padding(.top, AccountMetrics.infoRowSpacing)
            }
        }
        .background(ZebraColors.background)
        .task { await model.check() }
        // Only when there is something to focus. With no update the screen is pure information and
        // takes no focus at all, which is correct — there is nothing here to operate.
        .entryFocus($focus, model.hasUpdate ? true : nil)
    }
}

/// A label on the left, a value on the right — the same row the subscription page uses, and worth
/// keeping local rather than shared until a third screen wants it.
struct InfoRow: View {
    let label: String
    let value: String
    let tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textPrimary)
            Spacer(minLength: AccountMetrics.infoRowSpacing)
            Text(value)
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(tint)
        }
    }
}
