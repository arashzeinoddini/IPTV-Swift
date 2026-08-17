import SwiftUI
import ZebraDesignSystem

/// A full-screen guest placeholder shown when the user is not logged in.
/// Displays a message + Login button that opens the magic-link login flow directly.
///
/// Usage:
///   GuestLoginView(
///       title: "Sign in to watch live TV",
///       subtitle: "Log in to access channels and more."
///   )
struct GuestLoginView: View {

    var image: String? = nil
    let title: String
    let subtitle: String
    var onSuccess: (() -> Void)? = nil

    /// Set to `true` internally to trigger the LoginFlowModifier.
    @State private var triggerLogin = false

    @FocusState private var isButtonFocused: Bool
    @Namespace private var focusNamespace

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 8) {
                if let image {
                    Image(image)
                        .resizable()
                        .frame(width: 180, height: 180)
                }

                Text(title)
                    .font(Font.sfPro(size: 31, weight: .bold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 700)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Font.sfPro(size: 23, weight: .regular))
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 700)
                }

                CustomButton(
                    style: .normal,
                    action: { triggerLogin = true },
                    title: "Login",
                    alignment: .center
                )
                .frame(width: geo.size.width * 0.4)
                .focused($isButtonFocused)
                .prefersDefaultFocus(true, in: focusNamespace)
                .padding(.top, 60)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(Spacing.xxxLarge)
        }
        .focusScope(focusNamespace)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isButtonFocused = true
            }
        }
        .loginFlow(isPresented: $triggerLogin, onSuccess: onSuccess, onDismiss: {
            // LoginFlowContainer already suppressed the sidebar and waited 100ms
            // before calling here — just reassign focus directly.
            isButtonFocused = true
        })
    }
}


// MARK: - The other two whole-page gates

/// A refused page: a headline, a line of explanation, and one way forward.
///
/// React has three of these and they differ only in their words and their button — `IsGuestUser`
/// (`IsGuestUser.tsx`), `IsNotHaveSubscribe` (`isNotHaveSubscribe.tsx`) and `IsEmptyPage`
/// (`IsEmptyPage.tsx`). `GuestLoginView` above is the first, and it earns its own type because its button
/// opens the login flow and it has to hand focus back afterwards. The other two just navigate, so they are
/// this.
///
/// Live TV applies all three, in order — guest, then no subscription, then no playlist
/// (`Lives.screen.tsx:56-81`) — and it is worth being explicit about why the order is load-bearing rather
/// than tidy: a lapsed subscriber has nothing to gain from being sent to fix a playlist he cannot watch
/// with, and a guest has neither.
struct PageGateView: View {
    let title: String
    let subtitle: String
    let actionTitle: String
    let action: () -> Void

    @FocusState private var isButtonFocused: Bool
    @Namespace private var focusNamespace

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 8) {
                Text(title)
                    .font(Font.sfPro(size: 31, weight: .bold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 700)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Font.sfPro(size: 23, weight: .regular))
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 700)
                }

                CustomButton(style: .normal, action: action, title: actionTitle, alignment: .center)
                    .frame(width: geo.size.width * 0.4)
                    .focused($isButtonFocused)
                    .prefersDefaultFocus(true, in: focusNamespace)
                    .padding(.top, 60)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(Spacing.xxxLarge)
        }
        .focusScope(focusNamespace)
        // The same hand-off `GuestLoginView` needs, and for the same reason: the rail holds focus when this
        // page is built, and a `@FocusState` write while the content is still disabled is dropped in
        // silence (KI-54).
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isButtonFocused = true
            }
        }
    }
}
