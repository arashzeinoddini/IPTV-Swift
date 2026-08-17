import SwiftUI
import ZebraCore
import ZebraDesignSystem


struct PlaylistDetailPopupView: View {
    @Binding var isPresented: Bool
    @FocusState.Binding var focusedClose: Bool
    let playlist: PlaylistDetails?
    let isLoading: Bool
    let errorMessage: String?
    let modalFocusNamespace: Namespace.ID
    let onDismiss: () -> Void

    var body: some View {
        if isPresented {
            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { dismiss() }

                content
                    .frame(maxWidth: 760, alignment: .leading)
                    .padding(Spacing.xxxLarge)
                    .background(background)
                    .shadow(color: Color.black.opacity(0.4), radius: 32, x: 0, y: 18)
                    .focusScope(modalFocusNamespace)
                    .focusSection()
                    .prefersDefaultFocus(true, in: modalFocusNamespace)
            }
            .transition(.opacity)
            .onAppear {
                focusedClose = true
            }
            .focusScope(modalFocusNamespace)
            .focusSection()
            .prefersDefaultFocus(true, in: modalFocusNamespace)
            .onMoveCommand { _ in
                focusedClose = true
            }

        }
        
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            header
            detailsSection
                .padding(.top, 50)
            CustomButton(
                style: .noBackground,
                action: {
                    dismiss()
                },
                title: "Cancel",
                alignment: .center
            )
            .frame(maxWidth: .infinity)
            .focused($focusedClose)
            .prefersDefaultFocus(true, in: modalFocusNamespace)

        }
    }

    @ViewBuilder
    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(alignment: .center) {
                Spacer()
                Text("Playlist Details")
                    .font(Font.sfPro(size: 38, weight: .bold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                    .multilineTextAlignment(.center)

                Spacer()
            }
            HStack(alignment: .center) {
                Spacer()
                Text(playlistName)
                    .font(Font.sfPro(size: 25, weight: .bold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary.opacity(0.6))
                    .lineLimit(1)
                    .multilineTextAlignment(.center)

                Spacer()
            }


        }
    }

    @ViewBuilder
    private var detailsSection: some View {
        if isLoading {
            HStack(spacing: Spacing.small) {
                ProgressView()
                Text("Loading playlist details…")
                    .zebraiptvTypography(.bodyMedium)
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
            }
        } else if let errorMessage {
            Text(errorMessage)
                .zebraiptvTypography(.bodyMedium)
                .foregroundColor(ZebraIPTVTheme.Colors.error90)
        } else if let playlist {
            VStack(alignment: .leading, spacing: Spacing.xLarge) {
                detailRow(label: "Type:", value: playlist.serverInfo?.url ?? "")
                detailRow(label: "Movies:", value: "\(playlist.vodCount)")
                detailRow(label: "TV shows:", value: "\(playlist.seriesCount)")
                detailRow(label: "Channels:", value: "\(playlist.liveCount)")
                detailRow(label: "Trial:", value: trialStatusText(from: playlist), labelColor: Color(hex: "D61608"))
                detailRow(label: "Expiration:", value: expirationText(from: playlist))
                detailRow(label: "Status:", value: statusText(from: playlist))
                detailRow(label: "Max devices:", value: maxDevicesText(from: playlist))
                detailRow(label: "Active devices:", value: activeDevicesText(from: playlist))
            }
        }
    }

    private func detailRow(label: String, value: String, labelColor: Color = ZebraIPTVTheme.Colors.textPrimary.opacity(0.6)) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(Font.sfPro(size: 25, weight: .medium))
                .foregroundColor(labelColor)

            Text(value)
                .font(Font.sfPro(size: 25, weight: .medium))
                .foregroundColor(ZebraIPTVTheme.Colors.white100)
            
            Spacer()

        }
    }

    private var actionRow: some View {
        HStack {
            Spacer()
            Button {
                dismiss()
            } label: {
                Text("Close")
                    .frame(maxWidth: 240)
            }
            .buttonStyle(MyButtonStyle())
            .focused($focusedClose, equals: true)
            .prefersDefaultFocus(true, in: modalFocusNamespace)
            Spacer()
        }
        .padding(.top, Spacing.small)
    }

    private var background: some View {
        RoundedRectangle(cornerRadius: CornerRadius.xxxLarge)
            .fill(.ultraThinMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: CornerRadius.xxxLarge)
                    .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.3), lineWidth: 2)
            )
    }

    private var playlistName: String {
        if let name = playlist?.title, !name.isEmpty {
            return name
        }
        return playlist?.providerUrl ?? "Playlist"
    }

    private func trialStatusText(from playlist: PlaylistDetails) -> String {
        // **React's rule, not Swift's.** `is_trial` is a `String` and it is tested for truthiness
        // (`PlaylistDetailsModal.tsx:126`), so `"0"` prints **Yes**. `PlaylistTrial.isOn` is where that
        // decision is written down; `Bool("0")` would quietly disagree with the web app.
        guard let raw = playlist.accountInfo?.isTrial else { return "Unknown" }
        return PlaylistTrial.isOn(raw) ? "Yes" : "No"
    }

    private func expirationText(from playlist: PlaylistDetails) -> String {
        
        if let expDate = playlist.expireAt,
           let timestamp = Double(expDate) {
            let expireDate = Date(timeIntervalSince1970: timestamp)
            let diff = expireDate.timeIntervalSinceNow
            if diff <= 0 { return "Expired" }
            let days = Int(diff / 86_400)
            if days > 0 {
                return "Expires in \(days) day\(days == 1 ? "" : "s")"
            }
            let hours = Int(ceil(diff / 3600))
            return "Expires in \(hours) hour\(hours == 1 ? "" : "s")"
        }

        
        guard
            let expireAt = playlist.expireAt,
            let expireDate = isoFormatter.date(from: expireAt)
        else {
            return "Unknown"
        }

        let diff = expireDate.timeIntervalSinceNow
        if diff <= 0 { return "Expired" }
        let days = Int(diff / 86_400)
        if days > 0 {
            return "Expires in \(days) day\(days == 1 ? "" : "s")"
        }
        let hours = Int(ceil(diff / 3600))
        return "Expires in \(hours) hour\(hours == 1 ? "" : "s")"
    }

    private func statusText(from playlist: PlaylistDetails) -> String {
        return (playlist.status ?? "Unknown").capitalized
    }

    private func maxDevicesText(from playlist: PlaylistDetails) -> String {
        if let maxConnections = playlist.accountInfo?.maxConnections {
            return maxConnections
        }
        return "—"
    }

    private func activeDevicesText(from playlist: PlaylistDetails) -> String {
        if let activeCons = playlist.accountInfo?.activeCons {
            return activeCons
        }
        return "—"
    }

    private var isoFormatter: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    private func dismiss() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isPresented = false
        }
        onDismiss()
    }
}
