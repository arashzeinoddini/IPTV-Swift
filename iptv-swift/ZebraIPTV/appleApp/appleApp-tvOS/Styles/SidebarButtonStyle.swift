import SwiftUI


struct SidebarButtonStyle: ButtonStyle {
    let isSelected: Bool
    @Environment(\.isFocused) var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: CGFloat(12))
                    .fill(isFocused ? ZebraIPTVTheme.Colors.textPrimary : (isSelected ? ZebraIPTVTheme.Colors.textPrimary.opacity(0.25) : Color.clear))
            )
            .animation(.spring(response: 0.35, dampingFraction: 0.65), value: isFocused)
            .animation(.spring(response: 0.35, dampingFraction: 0.65), value: isSelected)
    }
}
