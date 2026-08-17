import SwiftUI
import ZebraDesignSystem



struct ShimmerWidgetRowH: View {
    var body: some View {
            
            RoundedRectangle(cornerRadius: 8)
                .fill(ZebraIPTVTheme.Colors.surface.opacity(0.3))
                .shimmer()
    }
}

struct ShimmerWidgetRow: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            
            RoundedRectangle(cornerRadius: 8)
                .fill(ZebraIPTVTheme.Colors.surface.opacity(0.3))
                .frame(width: 200, height: 32)
                .shimmer()

            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.medium) {
                    ForEach(0..<10, id: \.self) { _ in
                        ShimmerContentCard()
                    }
                }
            }
        }
    }
}
