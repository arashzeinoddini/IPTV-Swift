
import SwiftUI

struct EmailVerificationWaitingModal: View {
    let email: String
    let isLoading: Bool
    let errorMessage: String?
    let onChangeEmail: () -> Void
    let onResend: () -> Void

    @Namespace private var modalNamespace
    @FocusState private var changeEmailFocused: Bool
    @FocusState private var resendFocused: Bool

    var body: some View {
        AnimatedModalView {
            GeometryReader { geometry in
                VStack(spacing: 32) {

                    
                    Text("Check your email")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundColor(.white)

                    
                    Text("We've sent a link to \(email)")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundColor(.white.opacity(0.7))
                        .multilineTextAlignment(.center)

                    
                    VStack(spacing: 16) {
                        Image(systemName: "envelope.badge")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 71, height: 57)
                            .foregroundColor(.white)

                        Text("Open your inbox (or spam folder) \nand tap the link to verify your account")
                            .font(.system(size: 24, weight: .regular))

                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                            .padding(.bottom, 16)

                        CustomButton(style: .normal, action: onChangeEmail, title: "change email", alignment: .center)
                            .focused($changeEmailFocused)

                        if isLoading {
                            CustomButton(
                                style: .disabled,
                                action: {},
                                title: "Sending...",
                                alignment: .center
                            )
                            .focused($resendFocused)
                        } else {
                            CustomButton(
                                style: .noBackground,
                                action: onResend,
                                title: "Resend Link",
                                alignment: .center
                            )
                            .focused($resendFocused)
                        }

                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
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
                .onAppear {
                    
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        changeEmailFocused = true
                    }
                }
                .onChange(of: isLoading) { wasLoading, isNowLoading in
                    
                    if wasLoading && !isNowLoading {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            resendFocused = true
                        }
                    }
                }
                .onMoveCommand { direction in
                    
                    if !changeEmailFocused && !resendFocused {
                        changeEmailFocused = true
                    }
                }
            }

        }
        .onExitCommand {
            onChangeEmail()
        }
    }
}
