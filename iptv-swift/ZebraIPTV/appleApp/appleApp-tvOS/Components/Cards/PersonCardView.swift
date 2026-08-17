import SwiftUI
import ZebraDesignSystem



struct PersonCardView: View {
    let imageURL: URL?
    let name: String
    let role: String?
    var onTap: (() -> Void)?

    init(imageURL: URL?, name: String, role: String? = nil, onTap: (() -> Void)? = nil) {
        self.imageURL = imageURL
        self.name = name
        self.role = role
        self.onTap = onTap
    }

    var body: some View {
        Button {
            onTap?()
        } label: {
            VStack(spacing: Spacing.small) {
                
                Circle()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Group {
                            if let imageURL = imageURL {
                                CachedImageView(
                                    imageURL: imageURL,
                                    placeholder: nil,
                                    failureImage: Image(systemName: "person.circle.fill"),
                                    contentMode: .fill
                                )
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipShape(Circle())
                            } else {
                                Image(systemName: "person.circle.fill")
                                    .resizable()
                                    .scaledToFit()
                                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary.opacity(0.5))
                                    .padding(40)
                            }
                        }
                    )
                    .clipShape(Circle())
                    .aspectRatio(1, contentMode: .fit)

                
                Text(name)
                    .zebraiptvTypography(.bodyMedium)
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                
                if let role = role {
                    Text(role)
                        .zebraiptvTypography(.bodySmall)
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                        .lineLimit(1)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, Spacing.small)
        }
        .buttonStyle(FocusableCardButtonStyle(contentType: "PERSON"))
    }
}

#Preview {
    PersonCardView(
        imageURL: URL(string: "https://image.tmdb.org/t/p/w500/example.jpg"),
        name: "John Doe",
        role: "Director"
    )
}
