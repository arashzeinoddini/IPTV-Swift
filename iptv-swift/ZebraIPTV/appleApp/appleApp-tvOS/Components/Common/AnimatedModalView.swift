import SwiftUI












struct AnimatedModalView<Content: View>: View {
    let content: Content
    @State private var isPresented = false

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {

                
                if isPresented {
                    Rectangle()
                        .fill(.ultraThinMaterial)  
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .opacity(0.7)              
                        .zIndex(0)
                }

                
                if isPresented {
                    content
                        .transition(.move(edge: .bottom))
                        .zIndex(2)
                }

                
                brandingHeader(geometry: geometry)
                    .opacity(isPresented ? 1 : 0)
                    .zIndex(1)
            }
            .onAppear {
                withAnimation(.interpolatingSpring(stiffness: 170, damping: 15)) {
                    isPresented = true
                }
            }
        }
    }

    
    private func brandingHeader(geometry: GeometryProxy) -> some View {
        VStack {
            HStack(spacing: 16) {
                Image("brand-logo")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: geometry.size.width * 0.025)

                Text("IPTV zebra")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(.white)

                Spacer()
            }
            .padding(.horizontal, 60)
            .padding(.top, 60)

            Spacer()
        }
    }
}
