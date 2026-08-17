import Foundation

/// What the "building your playlist" screen shows, derived from the socket.
///
/// Every visible thing on that step is a function of **`progress`**, not of `status` — the bar, the comet
/// dots, the percentage, and the four checklist rows, which tick at `> 0`, `> 25`, `> 50`, `> 75`
/// (`BuildingPlaylistStep.tsx:16-21`). `status` only decides when the step is over.
public struct PlaylistBuildState: Equatable, Sendable {
    /// React's initial value, verbatim (`usePlaylistProgress.ts:48-52`). It is what the user sees for as
    /// long as the socket takes to open — and forever, if it never does.
    public static let waiting = PlaylistBuildState(
        status: .pending,
        progress: 0,
        message: "Waiting for sync to start...",
        isConnected: false
    )

    public var status: PlaylistBuildStatus
    /// 0…100, clamped.
    public var progress: Int
    /// The server's own words, printed raw under the percentage (`:55`).
    public var message: String
    /// Whether the socket has answered the connect frame. `false` adds
    /// `Connecting to progress stream...` (`:57-59`).
    public var isConnected: Bool
    /// A connection error. **Not terminal** — the line appears and the step stays, which is React's
    /// behaviour and the reason a dead socket is indistinguishable from a slow one.
    public var connectionError: String?
    public var vodCount: Int?
    public var seriesCount: Int?
    public var liveCount: Int?
    public var errorMessage: String?

    public init(
        status: PlaylistBuildStatus,
        progress: Int,
        message: String,
        isConnected: Bool,
        connectionError: String? = nil,
        vodCount: Int? = nil,
        seriesCount: Int? = nil,
        liveCount: Int? = nil,
        errorMessage: String? = nil
    ) {
        self.status = status
        self.progress = progress
        self.message = message
        self.isConnected = isConnected
        self.connectionError = connectionError
        self.vodCount = vodCount
        self.seriesCount = seriesCount
        self.liveCount = liveCount
        self.errorMessage = errorMessage
    }

    /// The four rows of the checklist, in order. `true` is ticked.
    ///
    /// Thresholds are strict `>`: at exactly 25 % the second row is **not** ticked
    /// (`BuildingPlaylistStep.tsx:16-21`).
    public var checklist: [Bool] {
        [progress > 0, progress > 25, progress > 50, progress > 75]
    }

    /// Apply one push. Returns the state unchanged when the push is for another playlist.
    ///
    /// ⚠️ **The id check is the Kotlin client's, not React's.** React accepts any
    /// `playlist_create_status` on the socket (`usePlaylistProgress.ts:104-107`); Kotlin compares
    /// (`CentrifugoServiceImpl.kt:86`). The two disagreed and this takes the checking side, because the
    /// alternative is a progress bar driven by someone else's build.
    public func applying(_ update: PlaylistProgressUpdate, forPlaylist id: String) -> PlaylistBuildState {
        if let pushed = update.playlistId, pushed != id { return self }

        var next = self
        next.status = PlaylistBuildStatus(update.status)
        if let progress = update.progress { next.progress = min(max(progress, 0), 100) }
        if let message = update.message { next.message = message }
        next.vodCount = update.vodCount ?? next.vodCount
        next.seriesCount = update.seriesCount ?? next.seriesCount
        next.liveCount = update.liveCount ?? next.liveCount
        next.errorMessage = update.errorMessage ?? next.errorMessage
        return next
    }
}

/// What the wizard does once the build stops.
public enum PlaylistBuildOutcome: Equatable, Sendable {
    /// Still going.
    case running
    /// Done. The counts are what the summary step prints.
    case succeeded(vod: Int?, series: Int?, live: Int?)
    /// Stopped. React shows this face with **no button and nothing focusable**
    /// (`PlaylistReadyStep.tsx:86-114`) — a dead end reachable only by Back, and one of the gaps this
    /// port has been told to close rather than reproduce.
    case failed(String)

    public static func resolve(_ state: PlaylistBuildState) -> PlaylistBuildOutcome {
        switch state.status {
        case .success:
            return .succeeded(vod: state.vodCount, series: state.seriesCount, live: state.liveCount)
        case .failed:
            // React's fallback chain: the explicit error, then the progress message
            // (`AddPlaylistWizard.tsx:138-148`). A third fallback is added because both can be absent and
            // a blank failure screen tells the user nothing at all.
            return .failed(state.errorMessage ?? state.message.nilIfBlank ?? PlaylistBuildStrings.genericFailure)
        case .pending, .syncing:
            return .running
        }
    }
}

public enum PlaylistBuildStrings {
    /// `usePlaylistProgress.ts:50`.
    public static let waiting = "Waiting for sync to start..."
    /// `BuildingPlaylistStep.tsx:57-59`, shown until the socket answers.
    public static let connecting = "Connecting to progress stream..."
    /// Ours. React can reach its failure screen with no message at all.
    public static let genericFailure = "The playlist could not be built. Check the URL and credentials."
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
