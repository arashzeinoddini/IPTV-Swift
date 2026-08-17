import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// Renamed and moved — see `ZebraConfirmModal`. The alias keeps this file's two call sites reading as
/// what they are: the account section's confirmations.
typealias AccountConfirmSheet = ZebraConfirmModal

/// The account menu: three rows, each pushing a page.
///
/// React's (`Account.screen.tsx:31-73`). It is a menu and nothing else — no data, no requests — which
/// is why it takes its destinations as closures rather than knowing what a subscription is.
public struct AccountMenuScreen: View {
    private let onOpen: (AccountMenuRowKind) -> Void
    /// The host's `Image("brand-logo")` — see `SettingsPageLayout.logo`.
    private let logo: Image?

    @FocusState private var focus: AccountMenuRowKind?

    public init(logo: Image?, onOpen: @escaping (AccountMenuRowKind) -> Void) {
        self.logo = logo
        self.onOpen = onOpen
    }

    public var body: some View {
        SettingsPageLayout(
            title: AccountStrings.accountTitle,
            description: AccountStrings.accountDescription,
            // **The caption follows focus.** On the board it reads "View your plan and access details"
            // while Subscription is focused — it is the screen's only explanation of where a row goes,
            // so it tracks rather than sitting still.
            subtitle: (focus ?? .profile).caption,
            logo: logo
        ) {
            ForEach(AccountMenuRowKind.allCases) { row in
                SettingsRow(title: row.title) { onOpen(row) }
                    .focused($focus, equals: row)
            }
        }
        .background(ZebraColors.background)
        // React focuses the first row on mount (`Account.screen.tsx:25-29`).
        .entryFocus($focus, AccountMenuRowKind.profile)
    }
}

/// The menu's rows, in the board's order.
///
/// React has three (`Account.screen.tsx:34-71`); the board adds **Customization** and **About Zebra**.
/// Neither has a page behind it yet — see `AccountSectionHost`, which says so on screen rather than
/// leaving a row that swallows a press.
public enum AccountMenuRowKind: String, CaseIterable, Identifiable, Sendable {
    case profile
    case help
    case subscription
    case customization
    case about

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .profile: return AccountStrings.profile
        case .help: return AccountStrings.helpAndFeatures
        case .subscription: return AccountStrings.subscription
        case .customization: return AccountStrings.customization
        case .about: return AccountStrings.aboutZebra
        }
    }

    /// What the branded square says while this row holds focus.
    public var caption: String {
        switch self {
        case .profile: return AccountStrings.profileCaption
        case .help: return AccountStrings.helpCaption
        case .subscription: return AccountStrings.subscriptionCaption
        case .customization: return AccountStrings.customizationCaption
        case .about: return AccountStrings.aboutCaption
        }
    }

    /// The two the board drew before there was anywhere for them to go.
    public var hasDestination: Bool {
        switch self {
        case .profile, .help, .subscription: return true
        case .customization, .about: return false
        }
    }
}

/// The profile page: who is signed in, and the two ways to stop being them.
///
/// React branches on `isGuest` first and `user?.email` second, and renders **nothing at all** when
/// neither holds (`AccountSetting.screen.tsx:94-204` — the function falls off its end). That third
/// case is a blank screen with no way back, so it is not reproduced: a signed-in account with no email
/// falls to the guest branch, which at least offers a way forward.
public struct AccountProfileScreen: View {
    @State private var model: AccountViewModel
    @FocusState private var focus: Control?
    @State private var confirming: Confirmation?

    private let onSignIn: () -> Void
    private let onSignedOut: () -> Void
    /// The host's brand mark — see `SettingsPageLayout.logo`. **Was missing entirely**, which is why this
    /// page's square drew a system TV glyph.
    private let logo: Image?
    private let onModalPresented: (Bool) -> Void

    private enum Control: Hashable { case signIn, logOut, delete }

    private enum Confirmation: Identifiable {
        case logOut, delete
        var id: Self { self }
    }

    /// - Parameters:
    ///   - onSignIn: a guest pressed Sign In. The host presents the login flow.
    ///   - onSignedOut: the session is gone — by logout or by deletion. The host routes to login.
    ///   - onModalPresented: told when a confirmation opens and closes. **The sidebar is not on this
    ///     screen** — it is the shell's, and nothing here can disable it, so without this Left would walk
    ///     out of an open confirmation and into the rail. `SubscriptionStatusScreen` and `PersonScreen`
    ///     take the same closure for the same reason.
    public init(
        model: AccountViewModel,
        logo: Image?,
        onSignIn: @escaping () -> Void,
        onSignedOut: @escaping () -> Void,
        onModalPresented: @escaping (Bool) -> Void = { _ in }
    ) {
        _model = State(wrappedValue: model)
        self.logo = logo
        self.onSignIn = onSignIn
        self.onSignedOut = onSignedOut
        self.onModalPresented = onModalPresented
    }

    public var body: some View {
        // **A sibling, not an overlay.** `.overlay` content is a child and inherits the environment it
        // decorates — including the `.disabled` below, which is what traps focus inside the confirmation.
        // Attached that way the trap would close on the modal too and nothing would be focusable at all.
        // `PersonScreen` records the same finding.
        ZStack {
            page
                .disabled(confirming != nil)
                .allowsHitTesting(confirming == nil)

            confirmation
        }
        .background(ZebraColors.background)
        .onChange(of: confirming != nil) { _, isPresented in onModalPresented(isPresented) }
        .onDisappear {
            // A screen that vanishes mid-confirmation would otherwise leave the shell's latch set and the
            // sidebar unreachable for the rest of the session.
            if confirming != nil { onModalPresented(false) }
        }
    }

    private var page: some View {
        SettingsPageLayout(
            title: AccountStrings.profileTitle,
            description: AccountStrings.profileDescription,
            logo: logo
        ) {
            if let email = model.email, !model.isGuest {
                signedIn(email: email)
            } else {
                guest
            }
        }
        .entryFocus($focus, model.isGuest ? Control.signIn : Control.logOut)
    }

    private func signedIn(email: String) -> some View {
        VStack(spacing: AccountMetrics.profileSpacing) {
            AccountAvatar()

            Text(email)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textPrimary)

            VStack(spacing: AccountMetrics.modalButtonSpacing) {
                FocusableButton(isFullWidth: true) { confirming = .logOut } label: {
                    Text(AccountStrings.logOut)
                }
                .focused($focus, equals: .logOut)

                FocusableButton(variant: .destructive, isFullWidth: true) { confirming = .delete } label: {
                    Text(AccountStrings.deleteAccount)
                }
                .focused($focus, equals: .delete)
            }
        }
        .frame(maxWidth: AccountMetrics.profileMaxWidth)
    }

    private var guest: some View {
        VStack(spacing: AccountMetrics.profileSpacing) {
            AccountAvatar()

            Text(AccountStrings.guestPrompt)
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textTertiary)
                .multilineTextAlignment(.center)

            FocusableButton(size: .large, isFullWidth: true, action: onSignIn) {
                Text(AccountStrings.signIn)
            }
            .focused($focus, equals: .signIn)
            .padding(.top, AccountMetrics.guestButtonTopPadding)
        }
        .frame(maxWidth: AccountMetrics.profileMaxWidth)
    }

    @ViewBuilder
    private var confirmation: some View {
        switch confirming {
        case .logOut:
            AccountConfirmSheet(
                title: AccountStrings.logoutTitle,
                message: AccountStrings.logoutBody,
                confirmTitle: AccountStrings.confirmLogOut,
                confirmVariant: .ghost,
                isWorking: false,
                onCancel: { confirming = nil },
                onConfirm: {
                    confirming = nil
                    model.logOut()
                    onSignedOut()
                }
            )
        case .delete:
            AccountConfirmSheet(
                title: AccountStrings.deleteTitle,
                // The sheet stays up on failure, so it has to say so — see `deleteFailedBody`.
                message: model.deleteFailed ? AccountStrings.deleteFailedBody : AccountStrings.deleteBody,
                confirmTitle: model.isDeleting ? AccountStrings.deleting : AccountStrings.deleteAccount,
                confirmVariant: .destructive,
                isWorking: model.isDeleting,
                onCancel: { confirming = nil },
                onConfirm: {
                    Task {
                        // **The sheet stays up on failure**, which is React's behaviour and its stated
                        // reason: "Keep modal open on error so user can try again or cancel"
                        // (`DeleteAccountConfirmModal.tsx:48-52`).
                        guard await model.deleteAccount() else { return }
                        confirming = nil
                        onSignedOut()
                    }
                }
            )
        case nil:
            EmptyView()
        }
    }
}

/// The circular avatar. React has no photo to show — it draws a gradient disc with a person glyph
/// (`AccountSetting.screen.tsx:104-107`).
struct AccountAvatar: View {
    var body: some View {
        Circle()
            .fill(
                LinearGradient(
                    colors: [ZebraColors.surface, ZebraColors.surfaceRaised],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(
                Circle().strokeBorder(
                    ZebraColors.textTertiary,
                    lineWidth: AccountMetrics.avatarStrokeWidth
                )
            )
            .overlay {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: AccountMetrics.avatarGlyphSize))
                    .foregroundStyle(ZebraColors.textPrimary)
            }
            .frame(width: AccountMetrics.avatarSize, height: AccountMetrics.avatarSize)
    }
}

