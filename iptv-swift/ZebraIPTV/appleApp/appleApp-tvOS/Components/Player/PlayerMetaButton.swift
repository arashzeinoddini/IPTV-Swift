import SwiftUI










struct PlayerMetaButton: View {
    let icon: String
    let isFocused: Bool
    
    
    let isActive: Bool
    let onTap: () -> Void

    private var isHighlighted: Bool { isFocused || isActive }

    var body: some View {
        Button(action: onTap) {
            ZStack {
                Circle()
                    .fill(
                        isHighlighted
                            ? ZebraIPTVTheme.Colors.white100
                            : ZebraIPTVTheme.Colors.surface.opacity(0.35)
                    )
                    .frame(width: 56, height: 56)

                Image(systemName: icon)
                    .font(Font.sfPro(size: 30, weight: .bold))
                    .foregroundColor(
                        isHighlighted
                            ? ZebraIPTVTheme.Colors.background
                            : ZebraIPTVTheme.Colors.textPrimary
                    )
            }
        }
        .buttonStyle(.circularGlassy)
        .frame(width: 56, height: 56)
        .contentShape(Circle())
    }
}
