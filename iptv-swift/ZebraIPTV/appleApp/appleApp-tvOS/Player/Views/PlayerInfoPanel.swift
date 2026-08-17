import SwiftUI
import ZebraDesignSystem




struct PlayerInfoPanel: View {
    let metadata: PlayerContentMetadata
    @Binding var isAnyButtonFocused: Bool
    let onPlayFromBeginning: () -> Void
    let onNextEpisode: (() -> Void)?
    let onMore: () -> Void
    let onDismiss: () -> Void
    var isSeason: Bool { metadata.seasonNumber != nil }
    @FocusState private var focusedButton: InfoPanelButton?
    @Namespace private var infoPanelFocusScope

    private var spacingSmall: CGFloat { Spacing.small }
    private var spacingMedium: CGFloat { Spacing.medium }
    private var spacingLarge: CGFloat { Spacing.large }
    private var spacingXLarge: CGFloat { Spacing.xLarge }

    enum InfoPanelButton: Hashable {
        case playFromBeginning
        case nextEpisode
        case more
    }

    var body: some View {
        VStack {
            Spacer()

            HStack(spacing: spacingXLarge) {
                AsyncImage(url: metadata.thumbnailUrl.flatMap { URL(string: $0) }) { phase in
                    switch phase {
                    case .empty:
                        thumbnailPlaceholder
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 280, height: 160)
                            .clipShape(RoundedRectangle(cornerRadius: CornerRadius.medium))
                    case .failure:
                        thumbnailPlaceholder
                    @unknown default:
                        thumbnailPlaceholder
                    }
                }
                .frame(width: 280, height: 160)

                VStack(alignment: .leading, spacing: spacingSmall) {
                    Text(metadata.title)
                        .font(Font.sfPro(size: 31, weight: .bold))
                        .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                        .lineLimit(1)

                    if let episodeInfo = metadata.episodeInfo {
                        Text(episodeInfo)
                            .font(Font.sfPro(size: 25, weight: .medium))
                            .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                            .lineLimit(3)
                    }

                    if let description = metadata.description {
                        Text(description)
                            .font(Font.sfPro(size: 25, weight: .medium))
                            .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                            .lineLimit(3)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: spacingMedium) {
                    Button(action: {
                        onPlayFromBeginning()
                    }) {
                        HStack(spacing: spacingSmall) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(Font.sfPro(size: 25, weight: .bold))
                            Text("Play from Beginning")
                                .font(Font.sfPro(size: 25, weight: .bold))
                        }
                        .frame(width: 380)
                        .padding(.vertical, spacingMedium)
                    }
                    .buttonStyle(InfoPanelButtonStyle())
                    .focused($focusedButton, equals: .playFromBeginning)
                    .onMoveCommand { direction in
                        
                        if direction == .down {
                            focusedButton = onNextEpisode != nil ? .nextEpisode : .more
                        } else if direction == .up {
                            
                            
                            onDismiss()
                        }
                    }

                    if let onNextEpisode = onNextEpisode, isSeason {
                        Button(action: {
                            onNextEpisode()
                        }) {
                            HStack(spacing: spacingSmall) {
                                Image(systemName: "forward.end")
                                    .font(Font.sfPro(size: 25, weight: .bold))
                                Text("Next Episode")
                                    .font(Font.sfPro(size: 25, weight: .bold))
                            }
                            .frame(width: 380)
                            .padding(.vertical, spacingMedium)
                        }
                        .buttonStyle(InfoPanelButtonStyle())
                        .focused($focusedButton, equals: .nextEpisode)
                        .onMoveCommand { direction in
                            
                            if direction == .up {
                                focusedButton = .playFromBeginning
                            }
                            
                        }
                    } else {
                        Button(action: {
                            onMore()
                        }) {
                            HStack(spacing: spacingSmall) {
                                Image(systemName: "ellipsis.circle")
                                    .font(Font.sfPro(size: 25, weight: .bold))
                                Text("More")
                                    .font(Font.sfPro(size: 25, weight: .bold))
                            }
                            .frame(width: 380)
                            .padding(.vertical, spacingMedium)
                        }
                        .buttonStyle(InfoPanelButtonStyle())
                        .focused($focusedButton, equals: .more)
                        .onMoveCommand { direction in
                            
                            if direction == .up {
                                focusedButton = .playFromBeginning
                            }
                            
                        }
                    }
                }
                .padding(.trailing, spacingMedium)
                .focusScope(infoPanelFocusScope)
            }
            .padding(spacingXLarge)
            .frame(maxWidth: .infinity)
            .frame(maxHeight: 250)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.xLarge)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: CornerRadius.xLarge)
                            .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.3), lineWidth: 2)
                    )
                    .shadow(color: ZebraIPTVTheme.Colors.background.opacity(0.5), radius: 30, x: 0, y: -15)
            )
            .padding(.horizontal, Spacing.xxLarge * 2)
            .padding(.bottom, Spacing.xLarge * 1.5)
        }
        .onAppear {
            focusedButton = .playFromBeginning
        }
        .onChange(of: focusedButton) { _, newValue in
            isAnyButtonFocused = (newValue != nil)
        }
    }

    private var thumbnailPlaceholder: some View {
        RoundedRectangle(cornerRadius: CornerRadius.medium)
            .fill(ZebraIPTVTheme.Colors.tertiary.opacity(0.3))
            .frame(width: 280, height: 160)
            .overlay(
                Image(systemName: "photo")
                    .zebraiptvTypography(.headlineMedium)
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary.opacity(0.3))
            )
    }
}



private struct InfoPanelButtonStyle: ButtonStyle {
    @Environment(\.isFocused) var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isFocused ? ZebraIPTVTheme.Colors.background : ZebraIPTVTheme.Colors.textPrimary)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(isFocused ? ZebraIPTVTheme.Colors.white100 : ZebraIPTVTheme.Colors.surface.opacity(0.2))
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
