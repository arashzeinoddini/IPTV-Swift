import SwiftUI
import ZebraDesignSystem

/// The subtitle, drawn by us.
///
/// This is the thing the whole mpv move was for. The owner: *"when the controls open the subtitle goes
/// up, when they close it comes down, and it has its own translucent black background."* Every number
/// here is the Flutter player's (`player_page_platform.dart:2166-2205`, `responsive.dart:32-34`), which
/// is the reference the owner named.
///
/// It cannot be built on VLCKit at all: VLC composites subtitles into the video frame and its headers
/// expose neither the text nor the margin.
public struct MPVSubtitleOverlay: View {
    /// The current line. Empty hides the whole thing — most of a film is empty.
    private let text: String
    /// Drives the only thing that moves.
    private let areControlsVisible: Bool

    public init(text: String, areControlsVisible: Bool) {
        self.text = text
        self.areControlsVisible = areControlsVisible
    }

    public var body: some View {
        VStack {
            Spacer()

            if !text.isEmpty {
                Text(text)
                    .font(.system(size: Metrics.fontSize, weight: .medium))
                    .lineSpacing(Metrics.fontSize * (Metrics.lineHeight - 1))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Metrics.textInsetX)
                    .padding(.vertical, Metrics.textInsetY)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.cornerRadius, style: .continuous)
                            .fill(Color.black.opacity(Metrics.backgroundOpacity))
                    )
                    .frame(maxWidth: Metrics.maxWidth)
                    .padding(.bottom, MPVSubtitleLayout.bottomInset(controlsVisible: areControlsVisible))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Metrics.screenInsetX)
        // The move itself. `value:` and not a bare `.animation` so a *new line* arriving does not
        // animate — only the inset changing does. Without that every subtitle would slide in.
        .animation(.easeInOut(duration: Metrics.moveDuration), value: areControlsVisible)
        // A subtitle is not a control: it must never take focus, and on tvOS an overlay that swallows
        // presses would eat the remote.
        .allowsHitTesting(false)
    }

    private enum Metrics {
        /// `Responsive.fontSize(30)` at desktop scale.
        static let fontSize: CGFloat = 30
        /// Flutter's `height: 1.22`, which is a multiplier — SwiftUI's `lineSpacing` is the *extra* gap,
        /// hence the `- 1`.
        static let lineHeight: CGFloat = 1.22
        static let textInsetX: CGFloat = 12
        static let textInsetY: CGFloat = 6
        static let cornerRadius: CGFloat = 6
        /// `Colors.black.withValues(alpha: 0.7)`.
        static let backgroundOpacity: Double = 0.7
        static let maxWidth: CGFloat = 960
        static let screenInsetX: CGFloat = 24
        /// Ours. Flutter's inset changes with no animation because a web/Flutter relayout is instant;
        /// on a TV a subtitle that teleports reads as a glitch.
        static let moveDuration: TimeInterval = 0.25
    }
}

/// Where the subtitle sits, as a rule rather than a magic number in a view.
///
/// `Responsive.playerSubtitleBottomInset(controlsVisible)` — *"larger when the transport control bar is
/// visible so text sits above the UI"* (`responsive.dart:30-34`).
public enum MPVSubtitleLayout {
    public static let restingInset: CGFloat = 80
    public static let controlsVisibleInset: CGFloat = 280

    public static func bottomInset(controlsVisible: Bool) -> CGFloat {
        controlsVisible ? controlsVisibleInset : restingInset
    }
}
