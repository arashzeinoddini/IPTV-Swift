import SwiftUI









struct CustomButton<Content: View>: View {
    
    let style: ButtonStyle
    let action: () -> Void
    let content: Content
    let alignment: ButtonContentAlignment
    let isSelected: Bool
    let syncSelectionWithFocus: Bool
    let customFontSize: CGFloat?
    let isLoading: Bool
    let showSelectedBackground: Bool
    let disableFocusHighlight: Bool

    
    enum ButtonStyle {
        case search
        case normal
        case destructive
        case disabled
        case noBackground
        case focused
        case keyboard

        func backgroundColor(isFocused: Bool) -> Color {
            
            if isFocused && self != .disabled && self != .keyboard {
                return ZebraIPTVTheme.Colors.white100
            }

            switch self {
            case .search:
                return Color.white.opacity(0.2)
            case .normal:
                return ZebraIPTVTheme.Colors.tertiary
            case .destructive:
                return ZebraIPTVTheme.Colors.error90.opacity(0.2)
            case .disabled:
                return ZebraIPTVTheme.Colors.white60
            case .noBackground:
                return Color.clear
            case .focused:
                return ZebraIPTVTheme.Colors.tertiary
            case .keyboard:
                return isFocused ? ZebraIPTVTheme.Colors.textPrimary : ZebraIPTVTheme.Colors.surface
            }
        }

        func textColor(isFocused: Bool) -> Color {
            
            if isFocused && self != .disabled && self != .focused && self != .keyboard {
                return .black
            }

            switch self {
            case .search:
                return isFocused ? .black : ZebraIPTVTheme.Colors.textPrimary
            case .normal:
                return ZebraIPTVTheme.Colors.white100
            case .destructive:
                return ZebraIPTVTheme.Colors.white100
            case .disabled:
                return ZebraIPTVTheme.Colors.white100
            case .noBackground:
                return ZebraIPTVTheme.Colors.white100
            case .focused:
                return .black
            case .keyboard:
                return isFocused ? .black : ZebraIPTVTheme.Colors.textPrimary
            }
        }

        func fontWeight(isFocused: Bool) -> Font.Weight {
            
            if isFocused && self != .disabled {
                return .bold
            }

            switch self {
            case .focused:
                return .bold
            case .keyboard:
                return .light
            default:
                return .semibold
            }
        }
        func fontSize(isFocused: Bool) -> CGFloat {
            switch self {
            case .keyboard:
                return 12.0
            default:
                return 28.0
            }
        }

        var isDisabled: Bool {
            return self == .disabled
        }

        var horizontalPadding: CGFloat {
            switch self {
            case .keyboard:
                return 0
            default:
                return 24
            }
        }

        var verticalPadding: CGFloat {
            switch self {
            case .keyboard:
                return 0
            default:
                return 18
            }
        }
    }

    
    init(
        style: ButtonStyle,
        action: @escaping () -> Void,
        alignment: ButtonContentAlignment = .center,
        isSelected: Bool = false,
        isLoading: Bool = false,
        fontSize: CGFloat? = 28,
        syncSelectionWithFocus: Bool = true,
        showSelectedBackground: Bool = false,
        disableFocusHighlight: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.style = style
        self.action = action
        self.alignment = alignment
        self.isSelected = isSelected
        self.syncSelectionWithFocus = syncSelectionWithFocus
        self.isLoading = isLoading
        self.customFontSize = fontSize
        self.showSelectedBackground = showSelectedBackground
        self.disableFocusHighlight = disableFocusHighlight
        self.content = content()
    }

    
    var body: some View {
        ButtonContent(
            content: content,
            style: style,
            action: action,
            alignment: alignment,
            isSelected: isSelected,
            syncSelectionWithFocus: syncSelectionWithFocus,
            isLoading: isLoading,
            customFontSize: customFontSize,
            showSelectedBackground: showSelectedBackground,
            disableFocusHighlight: disableFocusHighlight
        )
    }
}


enum ButtonContentAlignment {
    case center
    case leading
    case trailing
    case leadingTight

    var alignment: Alignment {
        switch self {
        case .center: return .center
        case .leading, .leadingTight: return .leading
        case .trailing: return .trailing
        }
    }

    var horizontalAlignment: HorizontalAlignment {
        switch self {
        case .center: return .center
        case .leading, .leadingTight: return .leading
        case .trailing: return .trailing
        }
    }
}


private struct ButtonContent<Content: View>: View {
    let content: Content
    let style: CustomButton<Content>.ButtonStyle
    let action: () -> Void
    let alignment: ButtonContentAlignment
    let isSelected: Bool
    let syncSelectionWithFocus: Bool
    let isLoading: Bool
    let customFontSize: CGFloat?
    let showSelectedBackground: Bool
    let disableFocusHighlight: Bool

    init(
        content: Content,
        style: CustomButton<Content>.ButtonStyle,
        action: @escaping () -> Void,
        alignment: ButtonContentAlignment = .leading,
        isSelected: Bool,
        syncSelectionWithFocus: Bool,
        isLoading: Bool,
        customFontSize: CGFloat?,
        showSelectedBackground: Bool,
        disableFocusHighlight: Bool = false
    ) {
        self.content = content
        self.style = style
        self.action = action
        self.alignment = alignment
        self.isSelected = isSelected
        self.syncSelectionWithFocus = syncSelectionWithFocus
        self.isLoading = isLoading
        self.customFontSize = customFontSize
        self.showSelectedBackground = showSelectedBackground
        self.disableFocusHighlight = disableFocusHighlight
    }

    var body: some View {
        Button(action: action) {
            HStack {
                if alignment == .trailing || alignment == .center {
                    Spacer()
                }

                if isLoading {
                    
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: progressViewTint))
                        .scaleEffect(0.8)
                } else {
                    content
                        .layoutPriority(1) 
                }

                if alignment == .leading || alignment == .center {
                    Spacer()
                }
            }
            .padding(.vertical, style.verticalPadding)
            .padding(.horizontal, style.horizontalPadding)
        }
        .disabled(style.isDisabled)
        .buttonStyle(CustomFocusButtonStyle(baseStyle: style, isSelected: isSelected, syncSelectionWithFocus: syncSelectionWithFocus, isLoading: isLoading, customFontSize: customFontSize, showSelectedBackground: showSelectedBackground, disableFocusHighlight: disableFocusHighlight))
    }

    @Environment(\.isFocused) var isFocused

    private var progressViewTint: Color {
        
        if isFocused && style != .disabled {
            return .black
        }
        
        return .white
    }
}


private struct CustomFocusButtonStyle<Content: View>: SwiftUI.ButtonStyle {
    let baseStyle: CustomButton<Content>.ButtonStyle
    let isSelected: Bool
    let syncSelectionWithFocus: Bool
    let isLoading: Bool
    let customFontSize: CGFloat?
    let showSelectedBackground: Bool
    let disableFocusHighlight: Bool
    @Environment(\.isFocused) var isFocused

    private var effectiveIsFocused: Bool {
        disableFocusHighlight ? false : isFocused
    }

    private var effectiveIsSelected: Bool {
        if syncSelectionWithFocus {
            return isSelected || effectiveIsFocused
        }
        return isSelected
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(isLoading ? nil : 1)
            .minimumScaleFactor(isLoading ? 1.0 : 0.7)
            .foregroundColor(textColor)
            .font(.system(size: customFontSize ?? baseStyle.fontSize(isFocused: effectiveIsFocused), weight: baseStyle.fontWeight(isFocused: effectiveIsFocused)))
            .background(
                Capsule()
                    .fill(backgroundColor)
            )
            .scaleEffect(effectiveIsFocused && !baseStyle.isDisabled ? 1.05 : 1.0)
            .shadow(
                color: effectiveIsFocused && !baseStyle.isDisabled ? Color.black.opacity(0.3) : Color.clear,
                radius: effectiveIsFocused && !baseStyle.isDisabled ? 15 : 0,
                x: 0,
                y: effectiveIsFocused && !baseStyle.isDisabled ? 5 : 0
            )
            .animation(.easeInOut(duration: 0.2), value: isFocused)
    }

    private var backgroundColor: Color {
        if baseStyle.isDisabled {
            return baseStyle.backgroundColor(isFocused: effectiveIsFocused)
        }

        if effectiveIsFocused {
            if effectiveIsSelected && baseStyle == .noBackground {
                return ZebraIPTVTheme.Colors.textPrimary
            }
            return baseStyle.backgroundColor(isFocused: effectiveIsFocused)
        }

        if effectiveIsSelected {

            if showSelectedBackground {
                return ZebraIPTVTheme.Colors.tertiary
            }
            return Color.clear
        } else {
            return baseStyle.backgroundColor(isFocused: false)
        }
    }

    private var textColor: Color {
        if baseStyle.isDisabled {
            return baseStyle.textColor(isFocused: effectiveIsFocused)
        }

        if effectiveIsFocused && baseStyle != .disabled && baseStyle != .focused {
            return .black
        }

        if effectiveIsSelected {
            return ZebraIPTVTheme.Colors.textPrimary
        }

        return baseStyle.textColor(isFocused: effectiveIsFocused)
    }
}


extension CustomButton where Content == Text {
    init(
        style: ButtonStyle,
        action: @escaping () -> Void,
        title: String,
        alignment: ButtonContentAlignment = .leading,
        isSelected: Bool = false,
        isLoading: Bool = false,
        syncSelectionWithFocus: Bool = true,
        showSelectedBackground: Bool = false,
        disableFocusHighlight: Bool = false,
        fontSize: CGFloat? = 28
    ) {
        self.style = style
        self.action = action
        self.alignment = alignment
        self.isSelected = isSelected
        self.syncSelectionWithFocus = syncSelectionWithFocus
        self.isLoading = isLoading
        self.customFontSize = fontSize
        self.showSelectedBackground = showSelectedBackground
        self.disableFocusHighlight = disableFocusHighlight
        self.content = Text(title)
    }
}


extension CustomButton where Content == AnyView {
    init(
        style: ButtonStyle,
        action: @escaping () -> Void,
        title: String,
        icon: String? = nil,
        iconPosition: IconPosition = .leading,
        alignment: ButtonContentAlignment = .center,
        isSelected: Bool = false,
        isLoading: Bool = false,
        syncSelectionWithFocus: Bool = true,
        showSelectedBackground: Bool = false,
        disableFocusHighlight: Bool = false,
        fontSize: CGFloat? = 28
    ) {
        self.style = style
        self.action = action
        self.alignment = alignment
        self.isSelected = isSelected
        self.syncSelectionWithFocus = syncSelectionWithFocus
        self.isLoading = isLoading
        self.customFontSize = fontSize
        self.showSelectedBackground = showSelectedBackground
        self.disableFocusHighlight = disableFocusHighlight

        if let icon = icon {
            let iconView = Image(systemName: icon)
                .font(.system(size: 24))

            let textView = Text(title)

            let contentView: AnyView
            switch iconPosition {
            case .leading:
                contentView = AnyView(
                    HStack(spacing: 12) {
                        iconView
                        textView
                    }
                )
            case .trailing:
                contentView = AnyView(
                    HStack(spacing: 12) {
                        textView
                        iconView
                    }
                )
            }
            self.content = contentView
        } else {
            self.content = AnyView(Text(title))
        }
    }

    enum IconPosition {
        case leading
        case trailing
    }
}


#Preview {
    VStack(spacing: 40) {
        
        CustomButton(style: .normal, action: {}, title: "Add Playlist & Start")

        
        CustomButton(style: .normal, action: {}, title: "Play", icon: "play.fill")

        
        CustomButton(style: .normal, action: {}, title: "Settings", icon: "gear", iconPosition: .trailing)

        
        CustomButton(style: .normal, action: {}, title: "Back", icon: "chevron.left", alignment: .leading)

        
        CustomButton(style: .normal, action: {}, title: "Next", icon: "chevron.right", iconPosition: .trailing, alignment: .trailing)

        
        CustomButton(style: .destructive, action: {}, title: "Delete", icon: "trash.fill")

        
        CustomButton(style: .noBackground, action: {}, title: "Cancel", alignment: .center)

        
        CustomButton(style: .focused, action: {}, title: "Continue", icon: "arrow.right", iconPosition: .trailing)

        
        CustomButton(style: .destructive, action: {}, alignment: .center) {
            HStack(spacing: 12) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 24))
                Text("Delete Account")
                    .font(.system(size: 28, weight: .semibold))
            }
        }
    }
    .padding(60)
    .background(Color(hex: "202020"))
}

