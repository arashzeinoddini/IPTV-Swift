import Foundation

/// One network buffer segment, in milliseconds.
///
/// Was `SharedBufferedRange`, a Kotlin type. The progress bar draws these as the darker fill behind the
/// played portion, so a stream that buffered in pieces shows the pieces.
struct BufferedRange: Equatable {
    let startMs: Int64
    let endMs: Int64

    init(startMs: Int64, endMs: Int64) {
        self.startMs = startMs
        self.endMs = endMs
    }
}

/// What the player is doing, as these controls need it.
///
/// Was `Shared.PlaybackState`. Every field here has a reader in this component group; the Kotlin type's
/// remaining fields did not, and are gone with it.
struct PlaybackState: Equatable {
    var state: String = "idle"
    var position: Int64 = 0
    var duration: Int64 = 0
    var bufferedPosition: Int64 = 0
    var bufferedRanges: [BufferedRange] = []
    var isPlaying: Bool = false
    var playbackSpeed: Double = 1.0
    var error: String?

    init(
        state: String = "idle",
        position: Int64 = 0,
        duration: Int64 = 0,
        bufferedPosition: Int64 = 0,
        bufferedRanges: [BufferedRange] = [],
        isPlaying: Bool = false,
        playbackSpeed: Double = 1.0,
        error: String? = nil
    ) {
        self.state = state
        self.position = position
        self.duration = duration
        self.bufferedPosition = bufferedPosition
        self.bufferedRanges = bufferedRanges
        self.isPlaying = isPlaying
        self.playbackSpeed = playbackSpeed
        self.error = error
    }
}

/// The state these controls render, plus the three commands they issue.
///
/// **The commands are closures the host supplies, not player calls.** This group is a component set —
/// `PlayerControlsView` and its parts were ported from Flutter alongside the tvOS ones (`65c50b5`) and are
/// driven by `#Preview`; the iOS target has no player and no screen to put one in. Whoever adds one wires
/// these three, and until then the previews still work.
///
/// `PlayerControlsView` has always called `progress`, `formattedCurrentTime`, `formattedTotalTime`,
/// `seekTo`, `pause` and `resume` on this type, and this type has never had them — the iOS target has not
/// compiled since that commit, for this reason and because `iOSApp.swift` names a `ContentView` that does
/// not exist. Declaring them here is not a fix for the target; it is what removing Kotlin from these files
/// requires, since the members had to land somewhere.
@MainActor
final class PlaybackStateWrapper: ObservableObject {
    @Published var playbackState = PlaybackState()

    var onSeek: (Int64) -> Void = { _ in }
    var onPause: () -> Void = {}
    var onResume: () -> Void = {}

    /// 0…1. Zero while the duration is unknown, which is also what it is for a live stream.
    var progress: Double {
        guard playbackState.duration > 0 else { return 0 }
        let raw = Double(playbackState.position) / Double(playbackState.duration)
        return min(max(raw, 0), 1)
    }

    var formattedCurrentTime: String { Self.timestamp(playbackState.position) }
    var formattedTotalTime: String { Self.timestamp(playbackState.duration) }

    func seekTo(positionMs: Int64) { onSeek(positionMs) }
    func pause() { onPause() }
    func resume() { onResume() }

    /// `m:ss`, or `h:mm:ss` past the hour — the shape the tvOS player prints.
    private static func timestamp(_ milliseconds: Int64) -> String {
        let total = max(milliseconds, 0) / 1000
        let seconds = total % 60
        let minutes = (total / 60) % 60
        let hours = total / 3600
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
