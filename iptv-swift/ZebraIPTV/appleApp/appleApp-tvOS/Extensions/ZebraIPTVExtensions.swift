import SwiftUI

// MARK: - CollectionContentItem → MovieMinifyDetails

extension Font {
    
    
    
    
    
    static func sfPro(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        return .system(size: size, weight: weight, design: .default)
    }
}


/// The palette these older components read.
///
/// The five base colours came from Kotlin's `ColorPalettes.ZEBRAIPTV_DEFAULT.dark` at runtime; they are
/// the literals that palette holds (`ColorPalette.kt:132-161`). Everything else in this type was already
/// a Swift hex string — the Kotlin lookup was reading constants across a language boundary.
///
/// New work uses `ZebraColors` in `ZebraDesignSystem`. This stays for the components that predate it.
/// The shipped components' palette — **a set of names over `ZebraColors`, and nothing else.**
///
/// It used to hold its own hex literals, and before that it read them out of Kotlin's
/// `ColorPalettes.ZEBRAIPTV_DEFAULT.dark` at runtime. Both were the same mistake in different clothes: a
/// second source of truth for colours the design system already defines. Four of the five base values
/// were byte-identical to `ZebraColors`' — which is exactly how long two palettes can disagree without
/// anyone noticing.
///
/// New work uses `ZebraColors` directly. This stays because ~100 call sites read these names, and a
/// rename of that size is a separate change from removing Kotlin.
struct ZebraIPTVTheme {
    struct Colors {
        static var background: Color { ZebraColors.background }
        static var textPrimary: Color { ZebraColors.textPrimary }
        static var textSecondary: Color { ZebraColors.textSecondary }
        static var surface: Color { ZebraColors.surface }
        static var accent: Color { ZebraColors.brandAccent }
        static var tertiary: Color { ZebraColors.neutralPlate }
        static var vibrant: Color { ZebraColors.gray500 }
        static var warning: Color { ZebraColors.warning }
        static var rate: Color { ZebraColors.ratingTint }

        /// The destructive fill at the alpha the shipped buttons paint it — see
        /// `ZebraColors.destructiveFill`, which records the second alpha the style adds on top.
        static var error90: Color { ZebraColors.destructiveFill.opacity(0.9) }

        static var white60: Color { Color.white.opacity(0.6) }
        static var white100: Color { Color.white }
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}


struct UniversalTVOSWhiteFocusButtonStyle: ButtonStyle {
    @Environment(\.isFocused) var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isFocused ? ZebraIPTVTheme.Colors.white100.opacity(0.95) : ZebraIPTVTheme.Colors.white100.opacity(0.1))
            )
            .foregroundColor(isFocused ? ZebraIPTVTheme.Colors.background : ZebraIPTVTheme.Colors.textPrimary)
            .scaleEffect(isFocused ? 1.08 : 1.0)
            .shadow(
                color: isFocused ? ZebraIPTVTheme.Colors.white60 : ZebraIPTVTheme.Colors.background.opacity(0),
                radius: isFocused ? 20 : 0,
                x: 0,
                y: isFocused ? 8 : 0
            )
            .animation(.easeInOut(duration: 0.15), value: isFocused)
    }
}
struct UniversalTVOSTextFieldWhiteFocusButtonStyle: ButtonStyle {
    @Environment(\.isFocused) var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isFocused ? ZebraIPTVTheme.Colors.white100.opacity(0.95) : ZebraIPTVTheme.Colors.white100.opacity(0.1))
            )
            .foregroundColor(isFocused ? ZebraIPTVTheme.Colors.background : ZebraIPTVTheme.Colors.textPrimary)
            .scaleEffect(isFocused ? 1.02 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: isFocused)
    }
}
extension ButtonStyle where Self == UniversalTVOSWhiteFocusButtonStyle {
    static var universalTVOSWhiteFocus: UniversalTVOSWhiteFocusButtonStyle {
        UniversalTVOSWhiteFocusButtonStyle()
    }
}
extension ButtonStyle where Self == UniversalTVOSTextFieldWhiteFocusButtonStyle {
    static var universalTVOSTextFieldFocus: UniversalTVOSTextFieldWhiteFocusButtonStyle {
        UniversalTVOSTextFieldWhiteFocusButtonStyle()
    }
}


extension View {
}


struct CircularGlassyButtonStyle: ButtonStyle {
    @Environment(\.isFocused) var isFocused

    func makeBody(configuration: Configuration) -> some View {
        let fillStyle = isFocused
        ? AnyShapeStyle(ZebraIPTVTheme.Colors.white100)
        : AnyShapeStyle(.ultraThinMaterial)

        configuration.label
            .frame(width: 60, height: 60)
            .background(
                ZStack {
                    
                    Circle()
                        .fill(fillStyle)
                        .opacity(1.0)

                    
                    Circle()
                        .stroke(
                            isFocused ? ZebraIPTVTheme.Colors.white60 : ZebraIPTVTheme.Colors.white100.opacity(0.3),
                            lineWidth: isFocused ? 2 : 1
                        )
                }
            )
            .foregroundColor(isFocused ? .black : ZebraIPTVTheme.Colors.textPrimary.opacity(0.8))
            .scaleEffect(isFocused ? 1.15 : 1.0)
            .shadow(
                color: isFocused ? .black.opacity(0.3) : ZebraIPTVTheme.Colors.background.opacity(0),
                radius: isFocused ? 20 : 0,
                x: 0,
                y: isFocused ? 20 : 0
            )
            .animation(.easeInOut(duration: 0.15), value: isFocused)
    }
}

extension ButtonStyle where Self == CircularGlassyButtonStyle {
    static var circularGlassy: CircularGlassyButtonStyle {
        CircularGlassyButtonStyle()
    }
}

private struct UniversalTVOSFocusView<Content: View>: View {
    let content: Content
    let cornerRadius: CGFloat
    let scaleEffect: CGFloat
    let shadowRadius: CGFloat

    @Environment(\.isFocused) var isFocused

    var body: some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(isFocused ? ZebraIPTVTheme.Colors.white100.opacity(0.95) : ZebraIPTVTheme.Colors.white100.opacity(0.1))
            )
            .scaleEffect(isFocused ? scaleEffect : 1.0)
            .shadow(
                color: isFocused ? ZebraIPTVTheme.Colors.white60 : ZebraIPTVTheme.Colors.background.opacity(0),
                radius: isFocused ? shadowRadius : 0,
                x: 0,
                y: isFocused ? 8 : 0
            )
            .animation(Animation.easeInOut(duration: 0.15), value: isFocused)
    }
}
import SwiftUI
import ZebraDesignSystem






struct TrackSelectionModal: View {
    
    let title: String
    let items: [SelectableItem]
    let selectedItemId: Int?
    let onSelect: (Int) -> Void
    let onDismiss: () -> Void

    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                
                ModalOverlay(onDismiss: onDismiss)

                
                ModalContent(
                    title: title,
                    items: items,
                    selectedItemId: selectedItemId,
                    onSelect: onSelect,
                    geometry: geometry
                )
            }
        }
    }
}


private struct ModalOverlay: View {
    let onDismiss: () -> Void

    var body: some View {
        ZebraIPTVTheme.Colors.background.opacity(0.6)
            .ignoresSafeArea()
            .onTapGesture {
                onDismiss()
            }
    }
}


private struct ModalContent: View {
    let title: String
    let items: [SelectableItem]
    let selectedItemId: Int?
    let onSelect: (Int) -> Void
    let geometry: GeometryProxy
    private var popupCornerRadius: CGFloat { Spacing.xxLarge }

    var body: some View {
        VStack(spacing: 0) {
            
            ModalHeader(title: title)

            
            ModalList(
                items: items,
                selectedItemId: selectedItemId,
                onSelect: onSelect
            )
        }
        .frame(
            width: min(geometry.size.width * 0.3, 600),
            height: min(geometry.size.height * 0.35, 500)
        )
        .clipShape(RoundedRectangle(cornerRadius: popupCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: popupCornerRadius)
                .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.3), lineWidth: 2)
        )
        .shadow(color: ZebraIPTVTheme.Colors.background.opacity(0.5), radius: 30, x: 0, y: 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


private struct ModalHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .zebraiptvTypography(.headlineLarge)
            .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.large)
            .background(.ultraThinMaterial)
            .overlay(
                Rectangle()
                    .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.2), lineWidth: 1)
                    .frame(height: 1),
                alignment: .bottom
            )
    }
}


private struct ModalList: View {
    let items: [SelectableItem]
    let selectedItemId: Int?
    let onSelect: (Int) -> Void
    @FocusState private var focusedIndex: Int?
    @Namespace private var focusScopeNamespace

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.small) {
                ForEach(items.indices, id: \.self) { index in
                    BoundaryProtectedItem(
                        index: index,
                        isFirstItem: index == 0,
                        isLastItem: index == items.count - 1,
                        content: {
                            SelectableItemRow(
                                item: items[index],
                                isSelected: selectedItemId == items[index].id,
                                onSelect: onSelect,
                                isFirstItem: index == 0,
                                isLastItem: index == items.count - 1
                            )
                        }
                    )
                    .focused($focusedIndex, equals: index)
                }
            }
            .padding(.vertical, Spacing.large)
            .padding(.horizontal, Spacing.medium)
        }
        .background(.regularMaterial)
        .scrollClipDisabled(true)
        .focusScope(focusScopeNamespace)  
        .onAppear {
            
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if let selectedItemId = selectedItemId,
                   let selectedIndex = items.firstIndex(where: { $0.id == selectedItemId }) {
                    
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
            if let newValue = newValue, newValue >= items.count {
                
            }
        }
    }
}


private struct BoundaryProtectedItem<Content: View>: View {
    let index: Int
    let isFirstItem: Bool
    let isLastItem: Bool
    let content: () -> Content

    @Environment(\.isFocused) var isFocused

    var body: some View {
        content()
            .onMoveCommand { direction in
                

                if isLastItem && direction == .down {
                    
                    
                } else if isFirstItem && direction == .up {
                    
                    
                } else {
                    
                }
            }
            .onChange(of: isFocused) { oldValue, newValue in
                
            }
    }
}


private struct SelectableItemRow: View {
    let item: SelectableItem
    let isSelected: Bool
    let onSelect: (Int) -> Void
    var isFirstItem: Bool = false
    var isLastItem: Bool = false
    @Environment(\.isFocused) var isFocused

    var body: some View {
        let isHighlighted = isFocused || isSelected
        let textColor = isHighlighted ? Color.black : ZebraIPTVTheme.Colors.textPrimary
        let indicatorColor = isHighlighted ? Color.black : (isSelected ? ZebraIPTVTheme.Colors.textPrimary : ZebraIPTVTheme.Colors.textSecondary)

        Button(action: {
            
            onSelect(item.id)
        }) {
            HStack(spacing: Spacing.medium) {
                
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .zebraiptvTypography(.labelLarge)
                    .foregroundColor(indicatorColor)
                    .frame(width: 24)

                
                Text(item.name)
                    .zebraiptvTypography(.bodyLarge)
                    .foregroundColor(textColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(1)
            }
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
            .contentShape(Rectangle())
        }
        .buttonStyle(PopupSelectionButtonStyle(isSelected: isSelected))
        .onChange(of: isFocused) { oldValue, newValue in
            
        }
    }
}

private struct PopupSelectionButtonStyle: ButtonStyle {
    let isSelected: Bool
    @Environment(\.isFocused) var isFocused

    func makeBody(configuration: Configuration) -> some View {
        let isHighlighted = isFocused || isSelected
        let cornerRadius = CornerRadius.large

        configuration.label
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(isHighlighted ? ZebraIPTVTheme.Colors.white100 : ZebraIPTVTheme.Colors.background.opacity(0))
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





struct SelectableItem: Identifiable {
    let id: Int
    let name: String

    init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}
