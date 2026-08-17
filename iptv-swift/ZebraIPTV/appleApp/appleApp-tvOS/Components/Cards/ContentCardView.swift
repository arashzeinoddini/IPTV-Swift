import SwiftUI


struct RoundedCorner: Shape {
    var radius: CGFloat = .infinity
    var corners: UIRectCorner = .allCorners

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}




struct ContentCardView: View {
    let imageURL: URL?
    let contentType: Any?
    let title: String?
    var isPlayable: Bool
    var showsLockForNonPlayable: Bool
    var onTap: (() -> Void)?

    init(
        imageURL: URL?,
        contentType: Any? = nil,
        title: String? = nil,
        isPlayable: Bool = true,
        showsLockForNonPlayable: Bool = true,
        onTap: (() -> Void)? = nil
    ) {
        self.imageURL = imageURL
        self.contentType = contentType
        self.title = title
        self.isPlayable = isPlayable
        self.showsLockForNonPlayable = showsLockForNonPlayable
        self.onTap = onTap
    }

    var body: some View {
        Button {
            onTap?()
        } label: {
            RoundedRectangle(cornerRadius: 20)
                .fill(.ultraThinMaterial)
                .overlay(
                    ZStack(alignment: .bottomLeading) {
                        CachedImageView(
                            imageURL: imageURL,
                            placeholder: nil,
                            failureImage: Image(systemName: "photo"),
                            contentMode: .fill
                        )
                        .blur(radius: isPlayable ? 0 : 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()

                        if !isPlayable {
                            Color.black.opacity(0.4)
                                .clipShape(RoundedRectangle(cornerRadius: 20))

                            if showsLockForNonPlayable {
                                VStack {
                                    Spacer()

                                    HStack {
                                        Spacer()
                                        Circle()
                                            .frame(width: 64, height: 54)
                                            .foregroundColor(Color.white.opacity(0.6))
                                            .overlay {
                                                Image(systemName: "lock")
                                                    .foregroundColor(Color.black.opacity(0.4))
                                                    .frame(width: 31, height: 31)
                                            }
                                        Spacer()
                                    }
                                    Spacer()
                                }
                            }

                            
                            HStack {
                                Spacer()
                                VStack(spacing: 0) {
                                    Text("Unavailable")
                                        .font(Font.sfPro(size: 17, weight: .semibold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(
                                            
                                            RoundedCorner(radius: 12, corners: [.topLeft, .topRight])
                                                .fill(Color.black.opacity(0.35))
                                        )
                                        .overlay(
                                            RoundedCorner(radius: 12, corners: [.topLeft, .topRight])
                                                .stroke(Color.white.opacity(0.9), lineWidth: 1)
                                        )
                                }
                                Spacer()
                            }
                        }

                        
                        if let title = title {
                            Text(title)
                                .font(Font.sfPro(size: 31, weight: .bold))
                                .foregroundColor(.white)
                                .padding(CGFloat(30))
                        }
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(FocusableCardButtonStyle(contentType: contentType))
    }
}

#Preview {
    ContentCardView(
        imageURL: URL(string: "https://image.tmdb.org/t/p/w500/your_demo_image.jpg")
    )
}
