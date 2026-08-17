import SwiftUI



private struct ScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}




public struct VerticalFadingList<Content: View>: View {
    var spacing: CGFloat = 0
    let topFadeHeight: CGFloat
    let bottomFadeHeight: CGFloat
    let showsIndicators: Bool
    let isFirstRowFocused: Bool?
    let content: () -> Content

    @State private var scrollOffset: CGFloat = 0

    
    private let topFadeThreshold: CGFloat = 20

    public init(
        spacing: CGFloat = 0,
        topFadeHeight: CGFloat = CGFloat(200),
        bottomFadeHeight: CGFloat = CGFloat(200),
        showsIndicators: Bool = false,
        isFirstRowFocused: Bool? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.spacing = spacing
        self.topFadeHeight = topFadeHeight
        self.bottomFadeHeight = bottomFadeHeight
        self.showsIndicators = showsIndicators
        self.isFirstRowFocused = isFirstRowFocused
        self.content = content
    }

    
    private var showTopFade: Bool {
        
        
        
        let isNotFirstRow = !(isFirstRowFocused ?? false)
        let hasScrolled = scrollOffset < -1 
        return isNotFirstRow || hasScrolled
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: showsIndicators) {
            LazyVStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .scrollTargetLayout()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: ScrollOffsetPreferenceKey.self,
                        value: geometry.frame(in: .named("scrollView")).minY
                    )
                }
            )
        }
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .defaultScrollAnchor(.top)
        .scrollClipDisabled()
        .contentMargins(0)
        .scrollIndicators(.hidden)
        .coordinateSpace(name: "scrollView")
        .onPreferenceChange(ScrollOffsetPreferenceKey.self) { value in
            scrollOffset = value
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.all, edges: [.leading, .trailing, .bottom])
        .mask {
            VStack(spacing: 0) {
                if showTopFade {
                    LinearGradient(
                        colors: [
                            Color.black,
                            Color.clear
                        ],
                        startPoint: .bottom,
                        endPoint: .top
                    )
                    .frame(height: topFadeHeight)
                } else {
                    Rectangle()
                        .fill(Color.black)
                        .frame(height: topFadeHeight)
                }

                Rectangle()
                    .fill(Color.black)

                LinearGradient(
                    colors: [
                        Color.black,
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: bottomFadeHeight)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showTopFade)
    }
}





public struct VerticalFadingListWithReader<Content: View>: View {
    let topFadeHeight: CGFloat
    let bottomFadeHeight: CGFloat
    let showsIndicators: Bool
    let isFirstRowFocused: Bool?
    let content: (ScrollViewProxy) -> Content

    @State private var scrollOffset: CGFloat = 0

    
    private let topFadeThreshold: CGFloat = 20

    public init(
        topFadeHeight: CGFloat = CGFloat(200),
        bottomFadeHeight: CGFloat = CGFloat(200),
        showsIndicators: Bool = false,
        isFirstRowFocused: Bool? = nil,
        @ViewBuilder content: @escaping (ScrollViewProxy) -> Content
    ) {
        self.topFadeHeight = topFadeHeight
        self.bottomFadeHeight = bottomFadeHeight
        self.showsIndicators = showsIndicators
        self.isFirstRowFocused = isFirstRowFocused
        self.content = content
    }

    
    private var showTopFade: Bool {
        
        
        
        let isNotFirstRow = !(isFirstRowFocused ?? false)
        let hasScrolled = scrollOffset < -1 
        return isNotFirstRow || hasScrolled
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: showsIndicators) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    content(proxy)
                }
                .scrollTargetLayout()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: ScrollOffsetPreferenceKey.self,
                            value: geometry.frame(in: .named("scrollViewWithReader")).minY
                        )
                    }
                )
            }
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .defaultScrollAnchor(.top)
            .scrollClipDisabled()
            .contentMargins(0)
            .scrollIndicators(.hidden)
            .coordinateSpace(name: "scrollViewWithReader")
            .onPreferenceChange(ScrollOffsetPreferenceKey.self) { value in
                scrollOffset = value
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(.all, edges: [.leading, .trailing, .bottom])
        }
        .mask {
            VStack(spacing: 0) {
                if showTopFade {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black.opacity(0.7), location: 0.5),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: topFadeHeight)
                } else {
                    Rectangle()
                        .fill(Color.black.opacity(0.7))
                        .frame(height: topFadeHeight)
                }

                Rectangle()
                    .fill(Color.black.opacity(0.7))

                LinearGradient(
                    colors: [
                        Color.black.opacity(0.7),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: bottomFadeHeight)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showTopFade)
    }
}

