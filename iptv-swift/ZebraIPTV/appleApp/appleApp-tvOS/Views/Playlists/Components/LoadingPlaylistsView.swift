import SwiftUI
import ZebraDesignSystem



struct LoadingPlaylistsView: View {
    var body: some View {
        VStack(spacing: Spacing.medium) {
            ProgressView()
            Text("Loading playlists...")
                .zebraiptvTypography(.bodyMedium)
                .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, Spacing.large)
    }
}
