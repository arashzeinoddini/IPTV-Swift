import SwiftUI
import ZebraDesignSystem



struct ShimmerContentCard: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(ZebraIPTVTheme.Colors.surface.opacity(0.3))
            .frame(width: 240, height: 360)
            .shimmer()
    }
}

#Preview {
    HStack(spacing: Spacing.medium) {
        ForEach(0..<3) { _ in
            ShimmerContentCard()
        }
    }
    .padding()
    .background(ZebraIPTVTheme.Colors.background)
}
