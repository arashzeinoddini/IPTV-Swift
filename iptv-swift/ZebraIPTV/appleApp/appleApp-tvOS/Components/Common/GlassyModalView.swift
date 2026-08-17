import SwiftUI
import ZebraDesignSystem



struct GlassyModalView: View {
    
    let showProgress: Bool
    let title: String?
    let description: String?
    let buttonTitle: String?
    let buttonAction: (() -> Void)?
    let allowDismissByTapOutside: Bool
    let onDismiss: (() -> Void)?

    
    init(
        showProgress: Bool = false,
        title: String? = nil,
        description: String? = nil,
        buttonTitle: String? = nil,
        buttonAction: (() -> Void)? = nil,
        allowDismissByTapOutside: Bool = false,
        onDismiss: (() -> Void)? = nil
    ) {
        self.showProgress = showProgress
        self.title = title
        self.description = description
        self.buttonTitle = buttonTitle
        self.buttonAction = buttonAction
        self.allowDismissByTapOutside = allowDismissByTapOutside
        self.onDismiss = onDismiss
    }

    
    var body: some View {
        ZStack {
            
            ZebraIPTVTheme.Colors.background.opacity(0.7)
                .ignoresSafeArea()
                .onTapGesture {
                    if allowDismissByTapOutside {
                        onDismiss?()
                    }
                }

            
            VStack(spacing: Spacing.medium) {
                
                if showProgress {
                    ProgressView()
                        .scaleEffect(1.0)
                        .progressViewStyle(CircularProgressViewStyle())
                        .foregroundStyle(ZebraIPTVTheme.Colors.textPrimary)
                        .padding(.bottom, Spacing.small)
                }

                
                if let title = title {
                    Text(title)
                        .zebraiptvTypography(.headlineLarge)
                        .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                        .multilineTextAlignment(.center)
                }

                
                if let description = description {
                    Text(description)
                        .zebraiptvTypography(.bodyMedium)
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                }

                
                if let buttonTitle = buttonTitle, let buttonAction = buttonAction {
                    Button(action: buttonAction) {
                        Text(buttonTitle)
                            .zebraiptvTypography(.labelLarge)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Spacing.medium)
                    }
                    .buttonStyle(GlassyModalButtonStyle())
                    .padding(.top, Spacing.small)
                }
            }
            .padding(Spacing.xLarge)
            .frame(maxWidth: 600) 
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.xLarge)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: CornerRadius.xLarge)
                            .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.3), lineWidth: 2)
                    )
                    .shadow(color: ZebraIPTVTheme.Colors.background.opacity(0.5), radius: 30, x: 0, y: 15)
            )
        }
        .transition(.opacity.combined(with: .scale(scale: 0.8)))
    }
}


struct GlassyModalButtonStyle: ButtonStyle {
    @Environment(\.isFocused) var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isFocused ? ZebraIPTVTheme.Colors.background : ZebraIPTVTheme.Colors.background)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(ZebraIPTVTheme.Colors.white100)
            )
            .scaleEffect(isFocused ? 1.05 : 1.0)
            .shadow(
                color: isFocused ? ZebraIPTVTheme.Colors.white60 : ZebraIPTVTheme.Colors.background.opacity(0),
                radius: isFocused ? Spacing.medium : 0,
                x: 0,
                y: isFocused ? Spacing.small / 2 : 0
            )
            .animation(.easeInOut(duration: 0.15), value: isFocused)
    }
}


#Preview("Loading State") {
    GlassyModalView(
        showProgress: true,
        title: "Loading...",
        description: "Please wait while we prepare your content"
    )
}

#Preview("Alert with Button") {
    GlassyModalView(
        showProgress: false,
        title: "Error",
        description: "Failed to load the video. Please try again.",
        buttonTitle: "Retry",
        buttonAction: {
            
        }
    )
}

#Preview("Simple Message") {
    GlassyModalView(
        showProgress: false,
        title: "Success",
        description: "Your video has been saved successfully"
    )
}





struct ToastView: View {
    let message: String
    let autoDismissAfter: TimeInterval
    let onDismiss: (() -> Void)?

    @State private var isVisible = false

    init(
        message: String,
        autoDismissAfter: TimeInterval = 5.0,
        onDismiss: (() -> Void)? = nil
    ) {
        self.message = message
        self.autoDismissAfter = autoDismissAfter
        self.onDismiss = onDismiss
    }

    var body: some View {
        VStack {
            Spacer()

            if isVisible {
                HStack {
                    Text(message)
                        .zebraiptvTypography(.bodyMedium)
                        .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.medium)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.3), lineWidth: 1.5)
                        )
                        .shadow(color: ZebraIPTVTheme.Colors.background.opacity(0.5), radius: 20, x: 0, y: 10)
                )
                .padding(.bottom, Spacing.xLarge)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false) 
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                isVisible = true
            }

            
            DispatchQueue.main.asyncAfter(deadline: .now() + autoDismissAfter) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    isVisible = false
                }

                
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    onDismiss?()
                }
            }
        }
    }
}

#Preview("RAM-Only Mode Toast") {
    ToastView(
        message: "RAM-only cache mode: 1536MB (~20 min buffer)",
        autoDismissAfter: 5.0
    )
}
