import SwiftUI

public enum ZebraConfirmModalStrings {
    public static let cancel = "Cancel"
    /// `SubscriptionEndModal.tsx:70`.
    public static let notNow = "Not Now"
}

/// A yes/no prompt: a headline, a line of explanation, the safe choice above the consequential one.
///
/// Lives here rather than in `FeatureAccount`, where it started, because three screens need it and two
/// of them are not the account section: the logout and delete-account confirmations, and the
/// plan-has-ended prompt React opens app-wide (`App.tsx:205-215`) from Live TV, the home feed's live
/// cards and the playlists screen. A second copy of a modal is how the last one drifted.
///
/// **Built on `ZebraModal`**, which the first version was not: it was a hand-rolled scrim over a flat rounded
/// rectangle filled at `white/10`, and it looked like one. The owner: *"why is the logout modal so ugly —
/// don't we have a shared component for modals?"* We do, and it carries three things this was missing —
/// the glass card the login wizard uses, the `.ultraThinMaterial` scrim rather than a flat black one, and
/// `onAutofocus`.
///
/// It also fixes the second half of that report — *"pressing Back closes the modal **and** goes back a
/// screen"*. Back is caught at the window in this app (`MenuPressInterceptor`), so the shell asks
/// `ZebraDismissStack` what is open before it decides anything; a modal that does not register is invisible
/// to that question, so the press closed this sheet locally *and* went on to be resolved as navigation.
/// `ZebraModal` registers itself.
///
/// **Cancel takes the entry focus, and it is above the action.** Both React modals do this
/// (`LogoutConfirmModal.tsx:26-28`, `DeleteAccountConfirmModal.tsx:53-56`) and it is the right default for
/// a remote: the destructive choice must never be the one a stray press lands on.
public struct ZebraConfirmModal: View {
    private let title: String
    private let message: String
    private let confirmTitle: String
    private let cancelTitle: String
    private let confirmVariant: ButtonStyleVariant
    private let isWorking: Bool
    private let onCancel: () -> Void
    private let onConfirm: () -> Void

    /// - Parameters:
    ///   - confirmVariant: `.destructive` for anything that cannot be undone, `.ghost` otherwise.
    ///   - cancelTitle: the safe choice's words. React's three prompts say `Cancel`, `Cancel` and
    ///     `Not Now` (`SubscriptionEndModal.tsx:56-77`), so it is a parameter rather than a constant.
    public init(
        title: String,
        message: String,
        confirmTitle: String,
        cancelTitle: String = ZebraConfirmModalStrings.cancel,
        confirmVariant: ButtonStyleVariant = .ghost,
        isWorking: Bool = false,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
        self.confirmVariant = confirmVariant
        self.isWorking = isWorking
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    /// `ZebraModal` drives its own presentation, and this view is only ever built while it should be up —
    /// its parent renders it inside an `if`. So this starts `true` and the parent's own state is what
    /// removes it; `onClose` is how the modal reports a dismissal back.
    @State private var isPresented = true
    @FocusState private var focus: Choice?

    private enum Choice: Hashable { case cancel, confirm }

    public var body: some View {
        ZebraModal(
            isPresented: $isPresented,
            width: .medium,
            onClose: onCancel,
            onAutofocus: { focus = .cancel }
        ) {
            VStack(spacing: Spacing.xxLarge) {
                Text(title)
                    .zebraTextStyle(ZebraTypography.titleLarge)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .multilineTextAlignment(.center)

                Text(message)
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(ZebraColors.textSecondary)
                    .multilineTextAlignment(.center)

                VStack(spacing: Spacing.large) {
                    FocusableButton(variant: .ghost, size: .large, isFullWidth: true, action: onCancel) {
                        Text(cancelTitle)
                    }
                    .focused($focus, equals: .cancel)

                    FocusableButton(
                        variant: confirmVariant,
                        size: .large,
                        isEnabled: !isWorking,
                        isLoading: isWorking,
                        isFullWidth: true,
                        action: onConfirm
                    ) {
                        Text(confirmTitle)
                    }
                    .focused($focus, equals: .confirm)
                }
                .padding(.top, Spacing.xxLarge)
            }
        }
    }
}
