import SwiftUI
import Combine

struct EmailEntryModal: View {
    @Binding var email: String
    @Binding var errorMessage: String?
    @Binding var isLoading: Bool
    @Binding var isValidEmail: Bool
    @FocusState.Binding var isEmailFieldFocused: Bool

    let onBack: () -> Void
    let onSendMagicLink: () -> Void

    @Namespace private var modalNamespace
    @FocusState private var sendButtonFocused: Bool
    @FocusState private var cancelButtonFocused: Bool
    @State private var focusCheckTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()
    @State private var autoFocusTimerEnabled = true
    /// Briefly block field from taking focus after OK/suggestion so Send button can receive focus; reset so user can tap back in to edit.

    var body: some View {
        AnimatedModalView {
            GeometryReader { geometry in
                VStack(spacing: 32) {

                    
                    Text("Let's get you started")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundColor(.white)

                    
                    Text("Enter your email to continue")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundColor(.white.opacity(0.7))
                        .multilineTextAlignment(.center)

                    
                    CustomTextField(
                        label: "Email",
                        placeholder: "Email address",
                        text: $email,
                        keyboardType: .emailAddress,
                        autocapitalization: .never,
                        autocorrectionDisabled: true
                        
           
                    )
                    .focused($isEmailFieldFocused)
                    .onChange(of: email) { oldValue, newValue in
                        if newValue != oldValue {
                            autoFocusTimerEnabled = true
                        }
                    }

                    
                    VStack(spacing: 16) {
                        
                        if isLoading {
                            CustomButton(style: .disabled, action: {}) {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            }
                            .focused($sendButtonFocused)
                        } else if isValidEmail {
                            CustomButton(
                                style: .normal,
                                action: {
                                    autoFocusTimerEnabled = false
                                    onSendMagicLink()
                                },
                                title: "Send confirmation link",
                                alignment: .center
                            )
                                .focused($sendButtonFocused)
                        } else {
                            CustomButton(style: .disabled, action: {}, title: "Send confirmation link", alignment: .center)
                                .focused($sendButtonFocused)
                        }

                        CustomButton(
                            style: isLoading ? .disabled : .noBackground,
                            action: {
                                autoFocusTimerEnabled = false
                                onBack()
                            },
                            title: "Cancel",
                            alignment: .center
                        )
                        .focused($cancelButtonFocused)

                        
                        if let error = errorMessage {
                            Text(error)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundColor(.red)
                        }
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
                        isEmailFieldFocused = true
                    }
                    autoFocusTimerEnabled = true
                }
                .onMoveCommand { direction in
                    if !isEmailFieldFocused && !sendButtonFocused && !cancelButtonFocused {
                        cancelButtonFocused = true
                    }
                }
            }
        }
        .onExitCommand {
            onBack()
        }
        .onReceive(focusCheckTimer) { _ in
            guard autoFocusTimerEnabled else { return }
            guard !email.isEmpty else { return }
            isEmailFieldFocused = false
            sendButtonFocused = true
            cancelButtonFocused = false
            autoFocusTimerEnabled = false
        }
    }
}

#Preview {
    struct PreviewWrapper: View {
        @State private var email = ""
        @State private var errorMessage: String? = nil
        @State private var isLoading = false
        @State private var isValidEmail = false
        @FocusState private var isEmailFieldFocused: Bool

        var body: some View {
            EmailEntryModal(
                email: $email,
                errorMessage: $errorMessage,
                isLoading: $isLoading,
                isValidEmail: $isValidEmail,
                isEmailFieldFocused: $isEmailFieldFocused,
                onBack: {},
                onSendMagicLink: {}
            )
        }
    }

    return PreviewWrapper()
}
