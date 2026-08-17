import SwiftUI
import ZebraCore
import ZebraDesignSystem









struct PlaylistCreationProgressModal: View {
    /// The build, as `PlaylistBuildState` reports it — a Swift value, and the same one the playlists
    /// screen watches. It used to be a Kotlin `PlaylistCreationProgress`.
    let build: PlaylistBuildState

    @Namespace private var modalNamespace

    private var containerPadding: CGFloat {
        Spacing.xxxLarge
    }

    private var sectionSpacing: CGFloat {
        Spacing.xLarge
    }

    private var stepSpacing: CGFloat {
        Spacing.medium
    }

    

    
    
    private var currentStepIndex: Int {
        let value = progressValue
        switch value {
        case 0..<30:
            return 0 
        case 30..<40:
            return 1 
        case 40..<75:
            return 2 
        case 75..<85:
            return 3 
        case 85...100:
            return 4 
        default:
            return 0
        }
    }

    private var progressValue: Int {
        build.progress
    }

    private var steps: [(title: String, isCompleted: Bool)] {
        [
            ("Fetching streams from provider", currentStepIndex > 0),
            ("Synchronizing categories", currentStepIndex > 1),
            ("Synchronizing streams", currentStepIndex > 2),
            ("Creating hybrid structure", currentStepIndex > 3)
        ]
    }

    

    var body: some View {
        AnimatedModalView {
            GeometryReader { geometry in
                VStack(spacing: sectionSpacing) {

                    
                    Text("Building Your Playlist")
                        .font(Font.sfPro(size: 48, weight: .bold))
                        .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                        .multilineTextAlignment(.center)

                    
                    Text("We're syncing your server and loading your content — almost ready")
                        .font(Font.sfPro(size: 25, weight: .medium))
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Spacing.large)

                    
                    VStack(spacing: Spacing.medium) {
                        
                        progressBar

                        
                        Text("\(progressValue)%")
                            .font(Font.sfPro(size: 25, weight: .bold))
                            .foregroundColor(ZebraIPTVTheme.Colors.white60)
                    }
                    .padding(.vertical, Spacing.large)

                    
                    VStack(alignment: .leading, spacing: stepSpacing) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                            stepIndicator(
                                title: step.title,
                                isCompleted: step.isCompleted,
                                isActive: currentStepIndex == index
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)


                    
                    if build.status == .failed, let errorMessage = build.errorMessage {
                        errorView(message: errorMessage)
                    }
                }
                .padding(containerPadding)
                .frame(width: geometry.size.width * 0.5)
                .background(glassyBackground)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focusScope(modalNamespace)
                .focusSection()
                .prefersDefaultFocus(true, in: modalNamespace)
                .onMoveCommand { direction in
                    
                }
            }
        }
        .onAppear {
            

        }
    }

    

    private var progressBar: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                
                RoundedRectangle(cornerRadius: 10)
                    .fill(ZebraIPTVTheme.Colors.surface)
                    .frame(height: 20)

                
                RoundedRectangle(cornerRadius: 10)
                    .fill(ZebraIPTVTheme.Colors.white100)
                    .frame(
                        width: max(0, geometry.size.width * CGFloat(progressValue) / 100),
                        height: 20
                    )
                    .animation(.easeInOut(duration: 0.3), value: progressValue)
            }
        }
        .frame(height: 20)
    }

    private func stepIndicator(title: String, isCompleted: Bool, isActive: Bool) -> some View {
        HStack(spacing: Spacing.medium) {
            
            ZStack {
                if isCompleted {
                    
                    Image(systemName: "checkmark.circle.fill")
                        .font(Font.sfPro(size: 30, weight: .bold))
                        .foregroundColor(ZebraIPTVTheme.Colors.white100)
                } else if isActive {
                    
                    Circle()
                        .fill(ZebraIPTVTheme.Colors.white100)
                        .font(Font.sfPro(size: 30, weight: .bold))
                        .overlay(
                            Circle()
                                .stroke(ZebraIPTVTheme.Colors.white100.opacity(0.3), lineWidth: 6)
                                .scaleEffect(isActive ? 1.5 : 1.0)
                                .opacity(isActive ? 0 : 1)
                                .animation(
                                    .easeInOut(duration: 1.0)
                                    .repeatForever(autoreverses: false),
                                    value: isActive
                                )
                        )
                } else {
                    
                    Circle()
                        .stroke(ZebraIPTVTheme.Colors.textSecondary.opacity(0.3), lineWidth: 2)
                        .frame(width: 20, height: 20)
                }
            }
            .frame(width: 24, height: 24)

            
            Text(title)
                .font(Font.sfPro(size: 30, weight: .medium))
                .foregroundColor(
                    isCompleted || isActive
                        ? ZebraIPTVTheme.Colors.textPrimary
                        : ZebraIPTVTheme.Colors.textSecondary
                )
        }
    }


    private func errorView(message: String) -> some View {
        HStack(spacing: Spacing.small) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(ZebraIPTVTheme.Colors.error90)

            Text(message)
                .zebraiptvTypography(.bodyMedium)
                .foregroundColor(ZebraIPTVTheme.Colors.error90)
                .multilineTextAlignment(.leading)
        }
        .padding(Spacing.medium)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(ZebraIPTVTheme.Colors.error90.opacity(0.1))
        )
    }

    private var glassyBackground: some View {
        RoundedRectangle(cornerRadius: 24)
            .fill(ZebraIPTVTheme.Colors.surface.opacity(0.9))
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.2), lineWidth: 2)
            )
            .shadow(color: Color.black.opacity(0.5), radius: 30, x: 0, y: 15)
    }
}



#Preview {
    struct PreviewWrapper: View {
        @State private var progress = 45

        var body: some View {
            PlaylistCreationProgressModal(
                build: PlaylistBuildState(
                    status: .syncing,
                    progress: progress,
                    message: "Syncing your content...",
                    isConnected: true,
                    vodCount: 1_250,
                    seriesCount: 340,
                    liveCount: 580
                )
            )
        }
    }

    return PreviewWrapper()
}
