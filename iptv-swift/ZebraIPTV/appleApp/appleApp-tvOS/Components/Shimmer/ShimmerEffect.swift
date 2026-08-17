import SwiftUI


@available(tvOS 15.0, *)
struct ShimmerEffect: ViewModifier {
    @State private var startPoint = UnitPoint(x: -1.8, y: -1.2)
    @State private var endPoint = UnitPoint(x: 0, y: -0.2)

    let isActive: Bool
    let duration: Double
    let colors: [Color]
    let cornerRadius: CGFloat

    init(
        isActive: Bool = true,
        duration: Double = 1.0,
        colors: [Color] = [
            Color(white: 0.82),
            Color(white: 0.9),
            Color(white: 0.82)
        ],
        cornerRadius: CGFloat = 5
    ) {
        self.isActive = isActive
        self.duration = duration
        self.cornerRadius = cornerRadius
        self.colors = colors.isEmpty ? [
            Color(white: 0.82),
            Color(white: 0.9),
            Color(white: 0.82)
        ] : colors
    }

    func body(content: Content) -> some View {
        Group {
            if isActive {
                content
                    .overlay(
                        LinearGradient(
                            colors: colors,
                            startPoint: startPoint,
                            endPoint: endPoint
                        )
                        .mask(content)
                        .cornerRadius(cornerRadius)
                    )
                    .onAppear(perform: loopAnimation)
            } else {
                content
            }
        }
    }

    private func loopAnimation() {
        withAnimation(
            .easeInOut(duration: duration)
                .repeatForever(autoreverses: false)
        ) {
            startPoint = .init(x: 1, y: 1)
            endPoint = .init(x: 2.2, y: 2.2)
        }
    }
}



extension View {
    
    func shimmerEffect(
        isActive: Bool = true,
        duration: Double = 1.0,
        colors: [Color] = [],
        cornerRadius: CGFloat = 5
    ) -> some View {
        modifier(ShimmerEffect(
            isActive: isActive,
            duration: duration,
            colors: colors,
            cornerRadius: cornerRadius
        ))
    }

    
    func shimmer(duration: Double = 1.0, bounce: Bool = false, delay: Double = 0) -> some View {
        shimmerEffect(isActive: true, duration: duration)
    }
}




struct ShimmerPlaceholder: View {
    var cornerRadius: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(ZebraIPTVTheme.Colors.surface.opacity(0.3))
            .shimmerEffect(cornerRadius: cornerRadius)
    }
}
