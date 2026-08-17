import SwiftUI



struct DeleteAccountConfirmationModal: View {
    let modalFocusNamespace: Namespace.ID
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private enum ActionFocus: Hashable {
        case cancel
        case confirm
    }

    @FocusState private var focusedAction: ActionFocus?
    @State private var hasRequestedFocus = false

    var body: some View {
        ZStack {
            ZebraIPTVTheme.Colors.background.opacity(0.8)
                .ignoresSafeArea()

            AnimatedModalView {
                GeometryReader { geometry in
                    VStack(spacing: 32) {
                        Text("Delete Your Zebra Account?")
                            .font(.system(size: 38, weight: .bold))
                            .foregroundColor(.white)

                        Text("This will permanently remove your account and all saved playlists.\nYou’ll need to create a new one if you want to use Zebra again.")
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
                                title: "Delete Account",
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
