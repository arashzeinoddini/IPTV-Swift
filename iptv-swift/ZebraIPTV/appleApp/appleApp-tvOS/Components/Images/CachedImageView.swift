import SwiftUI
import Kingfisher



struct CachedImageView: View {
    let imageURL: URL?
    let placeholder: Image?
    let failureImage: Image?
    let contentMode: SwiftUI.ContentMode
    var onLoadFailure: (() -> Void)?
    
    init(
        imageURL: URL?,
        placeholder: Image? = nil,
        failureImage: Image? = Image(systemName: "photo"),
        contentMode: SwiftUI.ContentMode = .fill,
        onLoadFailure: (() -> Void)? = nil
    ) {
        self.imageURL = imageURL
        self.placeholder = placeholder
        self.failureImage = failureImage
        self.contentMode = contentMode
        self.onLoadFailure = onLoadFailure
    }
    
    var body: some View {
        Group {
            if let imageURL = imageURL {
                
                KFImage(imageURL)
                    .placeholder {
                        placeholderView
                    }
                    .onFailure { _ in
                        onLoadFailure?()
                    }
                    .cacheMemoryOnly(false) 
                    .fade(duration: 0.25) 
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                noImagePlaceholder
            }
        }
    }
    
    @ViewBuilder
    private var placeholderView: some View {
        if let placeholder = placeholder {
            placeholder
                .resizable()
                .aspectRatio(contentMode: contentMode)
        } 
    }
    
    /// Full-area placeholder when no image URL is provided (e.g. search results without poster).
    @ViewBuilder
    private var noImagePlaceholder: some View {
        ZStack {
            if let failureImage = failureImage {
                RoundedRectangle(cornerRadius: 20)
                    .fill(ZebraIPTVTheme.Colors.surface.opacity(0.4))

                VStack(spacing: 8) {
                    failureImage
                        .resizable()
                        .scaledToFit()
                        .frame(width: 56, height: 56)
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary.opacity(0.8))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    CachedImageView(
        imageURL: URL(string: "https://image.tmdb.org/t/p/w500/your_demo_image.jpg")
    )
    .frame(width: 200, height: 300)
}
