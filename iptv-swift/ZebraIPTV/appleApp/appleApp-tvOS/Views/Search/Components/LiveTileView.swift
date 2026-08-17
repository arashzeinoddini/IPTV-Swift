import SwiftUI
import ZebraCore


struct LiveTileView: View {
    let item: ZebraCore.FeedItem
    let isFocused: Bool
    let isPlayable: Bool
    let onTap: (() -> Void)?

    @State private var imageLoadFailed: Bool = false

    private var width: CGFloat { isFocused ? 420 : 360 }
    private var height: CGFloat { isFocused ? 240 : 210 }
    private var cornerRadius: CGFloat { 20 }
    private var showsLock: Bool { !item.isPlayable }
    private var lockScale: CGFloat { isFocused ? 1.1 : 1.0 }

    init(
        item: ZebraCore.FeedItem,
        isFocused: Bool,
        isPlayable: Bool = true,
        onTap: (() -> Void)? = nil
    ) {
        self.item = item
        self.isFocused = isFocused
        self.isPlayable = isPlayable
        self.onTap = onTap
    }

    private var hasValidPoster: Bool {
        guard let path = item.poster, !path.isEmpty else { return false }
        return URL(string: path) != nil
    }

    private var showChannelNameCentered: Bool {
        !hasValidPoster || imageLoadFailed
    }

    private var imageOverlay: some View {
        ZStack {
            CachedImageView(
                imageURL: item.poster.flatMap { URL(string: $0) },
                placeholder: nil,
                failureImage: nil,
                contentMode: .fit,
                onLoadFailure: { DispatchQueue.main.async { imageLoadFailed = true } }
            )
            if showChannelNameCentered {
                Text(item.name ?? "")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }

    private var focusStrokeOverlay: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .stroke(
                isFocused ? ZebraIPTVTheme.Colors.textPrimary.opacity(0.1) : ZebraIPTVTheme.Colors.textPrimary.opacity(0.1),
                lineWidth: isFocused ? 4 : 1
            )
    }

    private var focusGlowOverlay: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .stroke(isFocused ? ZebraIPTVTheme.Colors.textPrimary : .clear, lineWidth: isFocused ? 12 : 0)
            .blur(radius: isFocused ? 12 : 0)
            .opacity(isFocused ? 0.7 : 0)
    }

    @ViewBuilder
    private var lockOverlay: some View {
        if showsLock {
            ZStack {
                Color.black.opacity(0.4)
                Circle()
                    .fill(Color.white.opacity(0.6))
                    .frame(width: 31, height: 31)
                    .overlay(
                        Image(systemName: "lock.fill")
                            .foregroundColor(Color.black.opacity(0.4))
                            .font(.system(size: 16, weight: .semibold))
                    )
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .scaleEffect(lockScale)
        }
    }

    var body: some View {
        Button {
            onTap?()
        } label: {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.ultraThinMaterial)
                    .overlay(imageOverlay)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                    .overlay(focusStrokeOverlay)
                    .overlay(focusGlowOverlay)
                    .overlay(lockOverlay)
            }
        }
        .frame(width: width, height: height)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)
        .buttonStyle(FocusableCardButtonStyle(contentType: "LIVE_CHANNEL"))
        .padding(.vertical)
        .onChange(of: item.id) { _, _ in imageLoadFailed = false }
    }
}
