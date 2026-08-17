import SwiftUI
import ZebraDesignSystem









struct PlaylistSuccessModal: View {
    let playlistName: String?
    let vodCount: Int
    let seriesCount: Int
    let liveCount: Int
    let onLetsGo: () -> Void

    private var containerPadding: CGFloat {
        Spacing.xxxLarge
    }

    private var sectionSpacing: CGFloat {
        Spacing.xLarge
    }

    private var statsSpacing: CGFloat {
        Spacing.large
    }

    @Namespace private var focusNamespace
    @FocusState private var focusedButton: Bool?

    var body: some View {
        AnimatedModalView {
            GeometryReader { geometry in
                VStack(spacing: sectionSpacing) {

                    
                    VStack(spacing: Spacing.medium) {
                        HStack(spacing: 5) {
                            Spacer()
                            Text("Your playlist is ready")
                                .font(Font.sfPro(size: 38, weight: .bold))
                                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                                .multilineTextAlignment(.center)
                            Spacer()

                        }
                    }

                    
                    if let name = playlistName, !name.isEmpty {
                        Text(name)
                            .font(Font.sfPro(size: 25, weight: .bold))
                            .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    
                    VStack {
                        statRow(
                            label: "Movies:",
                            detail: "\(vodCount)",
                            color: ZebraIPTVTheme.Colors.textPrimary
                        )

                        statRow(
                            label: "Series:",
                            detail: "\(seriesCount)",
                            color: ZebraIPTVTheme.Colors.textPrimary
                        )

                        statRow(
                            label: "Live Channels:",
                            detail: "\(liveCount)",
                            color: ZebraIPTVTheme.Colors.textPrimary
                        )

                    }
                    .padding(Spacing.large)


                    
                    CustomButton(
                        style: .noBackground,
                        action: onLetsGo,
                        title: "Let's Go",
                        alignment: .center
                    )
                    .focused($focusedButton, equals: true)
                    .prefersDefaultFocus(true, in: focusNamespace)
                }
                .padding(containerPadding)
                .frame(width: geometry.size.width * 0.5)
                .background(glassyBackground)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .focusScope(focusNamespace)
        .focusSection()
        .onAppear {
            
            focusedButton = true
        }
        .onMoveCommand { direction in
            
            focusedButton = true
        }
        .onExitCommand {
            onLetsGo()
        }
    }

    

    private func statRow(icon: String? = nil, label: String, detail: String, color: Color) -> some View {
        HStack(spacing: Spacing.medium) {
            
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 28))
                    .foregroundColor(color)
                    .frame(width: 40, height: 40)
            }
            
            Text(label)
                .font(Font.sfPro(size: 25, weight: .bold))
                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            
            Text(detail)
                .font(Font.sfPro(size: 25, weight: .bold))
                .foregroundColor(color)
            Spacer()
        }
        .padding(.horizontal, Spacing.medium)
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
    PlaylistSuccessModal(
        playlistName: "My Family IPTV",
        vodCount: 1250,
        seriesCount: 340,
        liveCount: 580,
        onLetsGo: {
            
        }
    )
}
