import SwiftUI

struct EmailVerifiedModal: View {
    let onAppear: () -> Void
    var onCancel: (() -> Void)? = nil

    @Namespace private var modalNamespace

    var body: some View {
        AnimatedModalView {
            GeometryReader { geometry in
                VStack(spacing: 64) {

                    
                    Text("You're all set")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundColor(.white)

                    
                    VStack(spacing: 0) {
                        Image(systemName: "checkmark.circle.fill")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 71, height: 57)
                            .foregroundColor(.white)
                            .padding(.bottom, 64)

                        Text("Your email has been verified successfully \nLet's continue setting up your playlist")
                            .font(.system(size: 24, weight: .regular))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                            .padding(.bottom, 16)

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
                .focusScope(modalNamespace)
                .focusSection()
                .prefersDefaultFocus(true, in: modalNamespace)
                .onMoveCommand { direction in
                    
                }
            }
            .onAppear {
                onAppear()
            }
        }
        .onExitCommand {
            if let onCancel {
                onCancel()
            }
        }
    }
}

#Preview {
    EmailVerifiedModal(onAppear: {})
}