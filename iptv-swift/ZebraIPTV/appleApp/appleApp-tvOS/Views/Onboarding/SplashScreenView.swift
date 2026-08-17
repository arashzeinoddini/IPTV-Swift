import SwiftUI

struct SplashConfig {
    let logoImageName: String
    let backgroundImageName: String?
    let backgroundColor: Color
    let duration: TimeInterval

    static let `default` = SplashConfig(
        logoImageName: "brand-logo",
        backgroundImageName: nil,
        backgroundColor: Color(hex: "202020"),
        duration: 5.0
    )

    init(
        logoImageName: String = "brand-logo",
        backgroundImageName: String? = nil,
        backgroundColor: Color = Color(hex: "202020"),
        duration: TimeInterval = 5.0
    ) {
        self.logoImageName = logoImageName
        self.backgroundImageName = backgroundImageName
        self.backgroundColor = backgroundColor
        self.duration = duration
    }
}

struct SplashScreenView: View {
    let config: SplashConfig
    @Binding var isActive: Bool
    var onFinished: (() -> Void)?
    var isLoading: Bool = false

    @State private var opacity: Double = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let backgroundImageName = config.backgroundImageName {
                    Image(backgroundImageName)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .ignoresSafeArea()
                } else {
                    config.backgroundColor
                        .ignoresSafeArea()
                }

                VStack(spacing: 30) {
                    let logoSize = geometry.size.width / 7

                    Image(config.logoImageName)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: logoSize, height: logoSize)

                    Text("IPTV zebra")
                        .font(.system(size: 48, weight: .heavy))
                        .foregroundColor(.white)
                }
                .opacity(opacity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isLoading {
                    VStack {
                        Spacer()
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.white)
                        Spacer().frame(height: 60)
                    }
                }
            }
        }
        .onAppear {
            withAnimation(.easeIn(duration: 0.5)) {
                opacity = 1.0
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + config.duration) {
                onFinished?()
            }
        }
    }
}

#Preview {
    SplashScreenView(
        config: .default,
        isActive: .constant(true)
    )
}
