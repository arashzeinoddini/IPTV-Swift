import SwiftUI


struct PlaylistDeleteConfirmationModal: View {
    let playlistName: String?
    let modalFocusNamespace: Namespace.ID
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @FocusState private var focusedAction: ActionFocus?
    @State private var hasRequestedFocus = false

    private enum ActionFocus: Hashable {
        case cancel
        case confirm
    }

    var body: some View {
        ZStack {
            ZebraIPTVTheme.Colors.background.opacity(0.8)
                .ignoresSafeArea()

            AnimatedModalView {
                GeometryReader { geometry in
                    VStack(spacing: 32) {
                        Text("Remove Playlist")
                            .font(.system(size: 38, weight: .bold))
                            .foregroundColor(.white)

                        if let name = playlistName, !name.isEmpty {
                            Text(name)
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundColor(.white.opacity(0.8))
                                .multilineTextAlignment(.center)
                        }

                        Text("Are you sure you want to remove “\(playlistName ?? "this playlist")” from your playlists?")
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
                                style: .destructive,
                                action: onConfirm,
                                title: "Delete",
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
                    .focusSection()
                }
            }
        }
        .focusScope(modalFocusNamespace)
        .focusSection()
        .prefersDefaultFocus(true, in: modalFocusNamespace)
        .onAppear {
            requestInitialFocus()
        }
        .onMoveCommand { direction in
            switch direction {
            case .left, .up:
                focusedAction = .cancel
            case .right, .down:
                focusedAction = .confirm
            default:
                break
            }
        }
        .onChange(of: focusedAction) { _, newValue in
            if newValue == nil {
                focusedAction = .cancel
            }
        }
    }

    private func requestInitialFocus() {
        guard !hasRequestedFocus else { return }
        hasRequestedFocus = true
        DispatchQueue.main.async {
            focusedAction = .cancel
        }
    }
}
