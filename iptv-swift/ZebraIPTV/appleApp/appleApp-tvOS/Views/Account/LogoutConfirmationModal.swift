import SwiftUI

struct LogoutConfirmationModal: View {
    let selectedPlaylistName: String?
    let modalFocusNamespace: Namespace.ID
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private enum ActionFocus: Hashable {
        case cancel
        case confirm
    }

    @FocusState private var focusedAction: ActionFocus?

    var body: some View {
        ZStack {
            
            ZebraIPTVTheme.Colors.background.opacity(0.8)
                .ignoresSafeArea()

            AnimatedModalView {
                GeometryReader { geometry in
                    VStack(spacing: 32) {
                        Text("Log Out from IPTV zebra?")
                            .font(.system(size: 38, weight: .bold))
                            .foregroundColor(.white)

                        if let playlistName = selectedPlaylistName {
                            Text(playlistName)
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundColor(.white.opacity(0.8))
                                .multilineTextAlignment(.center)
                        }

                        Text("You’ll be signed out from your account, but your playlists will stay saved for next time")
                            .font(.system(size: 22, weight: .regular))
                            .foregroundColor(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 640)

                        VStack(spacing: 16) {
                            CustomButton(
                                style: .noBackground,
                                action: onCancel,
                                title: "Cancel",
                                alignment: .center
                            )
                            .frame(maxWidth: .infinity)
                            .focused($focusedAction, equals: .cancel)
                            .prefersDefaultFocus(true, in: modalFocusNamespace)

                            CustomButton(
                                style: .noBackground,
                                action: onConfirm,
                                title: "Confirm & Logout",
                                alignment: .center
                            )
                            .frame(maxWidth: .infinity)
                            .focused($focusedAction, equals: .confirm)
                        }
                    }
                    .padding(60)
                    .frame(width: geometry.size.width * 0.7)
                    .background(
                        RoundedRectangle(cornerRadius: 24)
                            .fill(.ultraThinMaterial)
                            .overlay(
                                RoundedRectangle(cornerRadius: 24)
                                    .stroke(Color.white.opacity(0.3), lineWidth: 2)
                            )
                            .shadow(color: Color.black.opacity(0.5), radius: 30, x: 0, y: 15)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusScope(modalFocusNamespace)
                }
            }
        }
        .onAppear {
            focusedAction = .confirm
        }
    }
}
