import SwiftUI
import ZebraDesignSystem



struct VLCTrackSelectionModal: View {
    let popupType: MetaPopupType
    let audioTracks: [AudioTrack]
    let subtitleTracks: [SubtitleTrack]
    let deviceWidth: CGFloat

    @FocusState.Binding var focusedTrackIndex: Int?
    @Namespace private var focusScopeNamespace
    @State private var hasPerformedInitialFocus = false

    let onAudioTrackSelect: (Int) -> Void
    let onSubtitleTrackSelect: (Int?) -> Void
    let onDismiss: () -> Void
    let onNavigateLeft: () -> Void
    let onNavigateRight: () -> Void

    
    private var popupWidth: CGFloat {
        deviceWidth * 0.2
    }

    private var popupMaxHeight: CGFloat {
        deviceWidth * 0.25
    }

    private var popupCornerRadius: CGFloat {
        Spacing.xxLarge
    }

    private var title: String {
        popupType == .audio ? "AUDIO ADJUSTMENTS" : "SUBTITLE"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            
            Text(title)
                .font(Font.sfPro(size: 25, weight: .bold))
                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)

            
            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: Spacing.small) {
                        if popupType == .audio {
                            audioTracksList
                        } else {
                            subtitleTracksList
                        }
                    }
                    .padding(.horizontal, Spacing.small)
                    .padding(.vertical, Spacing.small)
                }
                .frame(maxHeight: popupMaxHeight)
                .padding(.vertical, Spacing.xLarge)
                .scrollClipDisabled(true)
                .focusScope(focusScopeNamespace)
                .onAppear {
                    
                    autoFocusAndScrollToSelectedItem(scrollProxy: scrollProxy)
                }
            }
            .onDisappear {
                
            }
            .onChange(of: focusedTrackIndex) { oldValue, newValue in
                
                if newValue == nil {
                    
                    if let oldValue = oldValue {
                        DispatchQueue.main.async {
                            focusedTrackIndex = oldValue
                        }
                    }
                }
            }
        }
        .frame(width: popupWidth)
        .fixedSize(horizontal: false, vertical: true)
        .padding(Spacing.medium)
        .background(
            RoundedRectangle(cornerRadius: popupCornerRadius)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: popupCornerRadius)
                        .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.4), lineWidth: 2)
                )
                .shadow(color: ZebraIPTVTheme.Colors.background.opacity(0.5), radius: 20, x: 0, y: 10)
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onExitCommand {
            onDismiss()
        }
    }

    
    private var audioTracksList: some View {
        ForEach(Array(audioTracks.enumerated()), id: \.element.id) { index, track in
            trackButton(
                title: track.displayName,
                isSelected: track.isSelected,
                index: index,
                itemCount: audioTracks.count,
                action: {
                    
                    onAudioTrackSelect(track.id)
                    onDismiss()
                }
            )
            .id(index)
        }
    }

    
    private var subtitleTracksList: some View {
        Group {
            
            trackButton(
                title: "Off",
                isSelected: subtitleTracks.allSatisfy { !$0.isSelected },
                index: -1,
                itemCount: subtitleTracks.count + 1,
                action: {
                    
                    onSubtitleTrackSelect(nil)
                    onDismiss()
                }
            )
            .id(-1)

            
            ForEach(Array(subtitleTracks.enumerated()), id: \.element.id) { index, track in
                trackButton(
                    title: track.displayName,
                    isSelected: track.isSelected,
                    index: index,
                    itemCount: subtitleTracks.count + 1,
                    action: {
                        
                        onSubtitleTrackSelect(track.id)
                        onDismiss()
                    }
                )
                .id(index)
            }
        }
    }

    
    private func trackButton(
        title: String,
        isSelected: Bool,
        index: Int,
        itemCount: Int,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(Font.sfPro(size: 25, weight: .bold))
                }

                Text(title)
                    .font(Font.sfPro(size: 25, weight: .bold))
                    .lineLimit(1)

                Spacer()
            }
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.small)
        }
        .buttonStyle(VLCMetaPopupItemButtonStyle(isSelected: isSelected))
        .focused($focusedTrackIndex, equals: index)
        .onMoveCommand { direction in
            let isFirstItem = index == (popupType == .subtitle ? -1 : 0)
            let lastIndex = popupType == .subtitle ? subtitleTracks.count - 1 : audioTracks.count - 1
            let isLastItem = index == lastIndex

            

            switch direction {
            case .left:
                
                onNavigateLeft()
            case .right:
                
                onNavigateRight()
            default: break
                
            }
        }
    }

    
    private func autoFocusAndScrollToSelectedItem(scrollProxy: ScrollViewProxy) {
        
        guard !hasPerformedInitialFocus else {
            
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            let targetIndex: Int

            if popupType == .audio {
                if let selectedIndex = audioTracks.firstIndex(where: { $0.isSelected }) {
                    
                    targetIndex = selectedIndex
                } else {
                    
                    targetIndex = 0
                }
            } else {
                
                if subtitleTracks.allSatisfy({ !$0.isSelected }) {
                    
                    targetIndex = -1
                } else if let selectedIndex = subtitleTracks.firstIndex(where: { $0.isSelected }) {
                    
                    targetIndex = selectedIndex
                } else {
                    
                    targetIndex = -1
                }
            }

            

            
            withAnimation {
                scrollProxy.scrollTo(targetIndex, anchor: .center)
            }

            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                
                focusedTrackIndex = targetIndex

                
                hasPerformedInitialFocus = true
            }
        }
    }
}


struct VLCMetaPopupItemButtonStyle: ButtonStyle {
    let isSelected: Bool
    @Environment(\.isFocused) var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isFocused ? .black : ZebraIPTVTheme.Colors.textPrimary)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(isFocused ? ZebraIPTVTheme.Colors.white100 : ZebraIPTVTheme.Colors.background.opacity(0))
            )
            .scaleEffect(isFocused ? 1.2 : 1.0)
            .shadow(
                color: isFocused ? Color.black.opacity(0.3) : ZebraIPTVTheme.Colors.background.opacity(0),
                radius: isFocused ? Spacing.large : 0,
                x: 0,
                y: isFocused ? Spacing.small : 0
            )
            .animation(.easeInOut(duration: 0.15), value: isFocused)
    }
}
