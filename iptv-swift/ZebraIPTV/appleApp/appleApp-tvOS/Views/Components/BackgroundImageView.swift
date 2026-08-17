import SwiftUI


struct BackgroundImageView: View {
    let imageName: String
    let imageURL: URL?

    init(imageName: String = "guestBGimage", imageURL: URL? = nil) {
        self.imageName = imageName
        self.imageURL = imageURL
    }

    var body: some View {
        ZStack {
            
            backgroundImage


            
            bottomToTopBlur
            
            leftToRightBlackGradient
            
            
            topRightImage

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    

    private var backgroundImage: some View {
        GeometryReader { geometry in
            if let imageURL = imageURL {
                
                CachedImageView(
                    imageURL: imageURL,
                    placeholder: Image(imageName),
                    failureImage: Image(imageName),
                    contentMode: .fill
                )
                .frame(width: geometry.size.width, alignment: .topLeading)
                .clipped()
                .transition(.opacity)
                .id(imageURL.absoluteString)
            } else {
                
                Image(imageName)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: geometry.size.width, alignment: .topLeading)
                    .clipped()
            }
        }
        .animation(.easeInOut(duration: 0.4), value: imageURL)
        .ignoresSafeArea()
    }

    private var topRightImage: some View {
        GeometryReader { geometry in
            let imageWidth = geometry.size.width * 0.55
            let imageHeight = imageWidth * (9.0 / 16.0) 

            ZStack {
                if let imageURL = imageURL {
                    CachedImageView(
                        imageURL: imageURL,
                        placeholder: nil,
                        failureImage: nil,
                        contentMode: .fit
                    )
                    .frame(width: imageWidth, height: imageHeight)
                    .mask(
                        LinearGradient(
                            gradient: Gradient(stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.3),
                                .init(color: .black, location: 1.0)
                            ]),
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .mask(
                        LinearGradient(
                            gradient: Gradient(stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.3),
                                .init(color: .black, location: 1.0)
                            ]),
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 1.05)),
                        removal: .opacity
                    ))
                    .id(imageURL.absoluteString)
                } else {
                    
                    Image("guestBGimageTile")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: imageWidth, height: imageHeight)
                        .mask(
                            LinearGradient(
                                gradient: Gradient(stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .black, location: 0.3),
                                    .init(color: .black, location: 1.0)
                                ]),
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .mask(
                            LinearGradient(
                                gradient: Gradient(stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .black, location: 0.3),
                                    .init(color: .black, location: 1.0)
                                ]),
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        )
                        .transition(.opacity)
                }
            }
            .frame(width: imageWidth, height: imageHeight)
            .position(x: geometry.size.width - (imageWidth / 2), y: imageHeight / 2)
            .animation(.easeInOut(duration: 0.4), value: imageURL)
        }
        .ignoresSafeArea()
    }

    private var bottomToTopBlur: some View {
        VisualEffectBlur(blurStyle: .dark)
            .ignoresSafeArea()
    }

    private var leftToRightBlackGradient: some View {
        LinearGradient(
            gradient: Gradient(stops: [
                .init(color: .black, location: 0.0),
                .init(color: .black.opacity(0.6), location: 0.2),
                .init(color: .clear, location: 1.0)
            ]),
            startPoint: .leading,
            endPoint: .trailing
        )
        .ignoresSafeArea()
    }

}

#Preview {
    BackgroundImageView(imageName: "guestBGimage")
}

struct VisualEffectBlur: UIViewRepresentable {
    var blurStyle: UIBlurEffect.Style

    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: UIBlurEffect(style: blurStyle))
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {
        uiView.effect = UIBlurEffect(style: blurStyle)
    }
}
