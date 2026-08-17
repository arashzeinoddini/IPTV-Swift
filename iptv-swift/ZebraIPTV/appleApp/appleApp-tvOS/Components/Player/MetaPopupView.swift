import SwiftUI
import ZebraDesignSystem




struct MetaPopupView: View {
    
    let content: String
    let deviceWidth: CGFloat
    let items: [String]
    let selectedItem: String?
    let onSelect: (Int) -> Void

    @Namespace private var focusScopeNamespace
    @FocusState private var focusedIndex: Int?

    
    private var popupWidth: CGFloat {
        deviceWidth * 0.2
    }

    private var popupMaxHeight: CGFloat {
        deviceWidth * 0.25
    }

    private var popupCornerRadius: CGFloat {
        Spacing.xxLarge
    }

    
    var body: some View {
        
        VStack(alignment: .leading, spacing: Spacing.small) {
            
            Text(content)
                .zebraiptvTypography(.headlineSmall)
                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                .padding(.bottom, Spacing.small)

            
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: Spacing.small) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        Button(action: {
                            
                            onSelect(index)
                        }) {
                            HStack {
                                if item == selectedItem {
                                    Image(systemName: "checkmark.circle.fill")
                                        .zebraiptvTypography(.labelMedium)
                                }

                                Text(item)
                                    .zebraiptvTypography(.bodyMedium)
                                    .lineLimit(1)

                                Spacer()

                            }
                            .padding(.horizontal, Spacing.medium)
                            .padding(.vertical, Spacing.small)
                        }
                        .buttonStyle(MetaPopupItemButtonStyle(isSelected: item == selectedItem))
                        .focused($focusedIndex, equals: index)
                        .onMoveCommand { direction in
                            let isFirstItem = index == 0
                            let isLastItem = index == items.count - 1

                            

                            if isLastItem && direction == .down {
                                
                                
                            } else if isFirstItem && direction == .up {
                                
                                
                            } else {
                                
                            }
                        }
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
                
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    if let selectedItem = selectedItem,
                       let selectedIndex = items.firstIndex(of: selectedItem) {
                        
                        focusedIndex = selectedIndex
                    } else {
                        
                        focusedIndex = 0
                    }
                }
            }
            .onDisappear {
                
            }
            .onChange(of: focusedIndex) { oldValue, newValue in
                
                if newValue == nil {
                    
                    if let oldValue = oldValue, oldValue >= 0 && oldValue < items.count {
                        DispatchQueue.main.async {
                            focusedIndex = oldValue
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
    }
}


struct MetaPopupItemButtonStyle: ButtonStyle {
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


#Preview {
    ZStack {
        ZebraIPTVTheme.Colors.background.ignoresSafeArea()

        GeometryReader { geometry in
            MetaPopupView(
                content: "Audio Tracks",
                deviceWidth: geometry.size.width,
                items: ["English", "Spanish", "French", "German"],
                selectedItem: "English",
                onSelect: { index in
                    
                }
            )
        }
    }
}
