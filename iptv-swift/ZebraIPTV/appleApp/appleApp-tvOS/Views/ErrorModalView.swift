import SwiftUI



struct ErrorModalView: View {
    let title: String
    let message: String
    let primaryButtonTitle: String
    let onPrimary: () -> Void
    var secondaryButtonTitle: String? = nil
    var onSecondary: (() -> Void)? = nil
    /// Fraction of available width for the modal content (0.6 = 60%). Use 1.0 to fill width.
    var contentWidthFraction: CGFloat = 0.6

    private enum ModalFocus { case primary, secondary }
    @FocusState private var focusedButton: ModalFocus?
    @Namespace private var errorModalNamespace

    private var hasSecondary: Bool {
        secondaryButtonTitle != nil && onSecondary != nil
    }

    var body: some View {
        AnimatedModalView {
            GeometryReader { geometry in
                VStack(spacing: 24) {
                    Text(title)
                        .zebraiptvTypography(.headlineLarge)
                        .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                        .multilineTextAlignment(.center)

                    Text(message)
                        .font(Font.sfPro(size: 25, weight: .bold))
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)

                    VStack(spacing: 12) {
                        if let secondaryTitle = secondaryButtonTitle, let onSecondary {
                            CustomButton(
                                style: .noBackground,
                                action: onSecondary,
                                title: secondaryTitle,
                                alignment: .center
                            )
                            .frame(maxWidth: .infinity)
                            .focused($focusedButton, equals: .secondary)
                            .onMoveCommand { direction in
                                
                                
                                if direction == .left || direction == .right || direction == .up {
                                    focusedButton = .secondary
                                }
                            }
                        }

                        CustomButton(
                            style: .normal,
                            action: onPrimary,
                            title: primaryButtonTitle,
                            alignment: .center
                        )
                        .frame(maxWidth: .infinity)
                        .focused($focusedButton, equals: .primary)
                        .prefersDefaultFocus(true, in: errorModalNamespace)
                        .onMoveCommand { direction in
                            
                            
                            if direction == .left || direction == .right || direction == .down {
                                focusedButton = .primary
                            } else if direction == .up && !hasSecondary {
                                focusedButton = .primary
                            }
                        }
                    }
                }
                .padding(60)
                .frame(width: geometry.size.width * contentWidthFraction)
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
                .focusScope(errorModalNamespace)
                .focusSection()
                .prefersDefaultFocus(true, in: errorModalNamespace)
                .onAppear {
                    DispatchQueue.main.async {
                        focusedButton = .primary
                    }
                }
            }
            .focusScope(errorModalNamespace)
            .focusSection()
        }
    }
}
