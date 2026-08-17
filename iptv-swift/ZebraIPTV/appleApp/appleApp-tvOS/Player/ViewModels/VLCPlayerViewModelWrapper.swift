import SwiftUI
import Combine
import Foundation

@MainActor
class VLCPlayerViewModelWrapper: ObservableObject {
    
    @Published var seekProgress: Double = 0
    @Published var isScrubbing: Bool = false
    @Published var isSeekInProgress: Bool = false
    @Published var isBufferingAfterSeek: Bool = false
    /// True after a seek beyond buffer (segment load); show last-frame overlay until playback reaches target.
    @Published var soughtBeyondBufferInProgress: Bool = false
    @Published var hasSeekDelta: Bool = false
    /// Direction of the most recent seek adjustment — "right" or "left". Nil when not seeking.
    @Published var seekDirection: String? = nil
    @Published var loadError: String?
    @Published var hasStartedPlayback: Bool = false
    @Published var playbackState: PlaybackState = PlaybackState()

    
    private let playerWrapper: VLCPlayerWrapper
    private var cancellables = Set<AnyCancellable>()

    
    private var seekCommitTimer: Timer?
    private var lastSeekFocusGainedAt: Date?
    private var isTransitioningSeekToMeta: Bool = false

    // Accelerating seek: each consecutive press in the same direction adds 10s more (10, 20, 30 … 90s max).
    // Resets after ~1s of no presses or on direction change.
    private var consecutiveSeekStepIndex: Int = 0   // 0-based: step 0 → 10s, step 8 → 90s
    private var lastSeekDirection: String? = nil
    private var seekAccelResetTimer: Timer?
    
    
    
    
    private var seekMonitorGeneration: Int = 0
    private var expectedStartPositionMs: Int? = nil
    /// ⚠️ **Always zero on mpv, and kept only so the seek maths reads the same.**
    ///
    /// This compensated for VLCKit: a segment restart reopened the stream at a byte offset, so
    /// `position` came back relative to that segment and the UI had to add the offset to get an absolute
    /// time. mpv reports `time-pos` absolute from the start of the file — after `start=139.0` the first
    /// frame is already `pos=139000ms`, and `seekTo(242516)` reports `242701`.
    ///
    /// Leaving it non-zero drew the playhead 139 s along a timeline the cached-coverage bar was drawing
    /// without it: two axes on one bar, which is the misplaced buffer the owner reported. The clearing
    /// branch below never fired either, because it hung off VLCKit's delegate sequence.
    private(set) var uiStartOffsetMs: Int64 = 0
    private var pendingStartSeekMs: Int?
    private var segmentSeekTargetMs: Int64?
    /// The seekProgress value we're waiting for VLC to reach. While set, the playbackState
    /// sink will NOT overwrite seekProgress with VLC's (still-old) position, preventing the
    /// thumb snap-back glitch between commitSeek and VLC actually reaching the target.
    private var pendingSeekTargetProgress: Double? = nil

    // MARK: - Native stream-cache core (Rust)
    //
    // All of this is a no-op when `ZebraProxyCacheCore.isAvailable` is
    // false (native library not linked) — see `ZebraProxyCacheCore.swift`
    // for the dlsym design. When available, VOD http(s) playback is
    // routed through a local proxy session instead of hitting the
    // upstream URL directly (mirrors `mediakit_impl.dart`'s `_rustSession`
    // on the Flutter side).
    private var streamCacheSession: ZebraProxyCacheCoreSession?
    private var streamCacheCoverageTimer: Timer?
    private var streamCacheCachedRanges: [ClosedRange<Double>] = []
    private var streamCacheUpstreamURL: String?
    private var streamCacheUpstreamSourceURL: String?
    private var streamCacheLastNotifiedDurationMs: Int64 = 0
    /// One-shot fallback latch (mirrors Flutter's `_streamCacheDisabledThisSession`):
    /// once a session for this exact upstream URL goes fatal, never retry
    /// the native core for that same URL again this screen — just play it
    /// direct. Keyed by URL (not a plain bool) so a genuinely new item
    /// pushed into the same `@StateObject` view model still gets a fresh
    /// attempt.
    private var streamCacheDisabledForURL: String?

    init(playerWrapper: VLCPlayerWrapper = .shared) {
        self.playerWrapper = playerWrapper
        observePlaybackState()
    }

    
    private func observePlaybackState() {
        
        
        playerWrapper.$firstFrameRendered
            .sink { [weak self] rendered in
                guard let self, rendered else { return }
                self.performInitialSeekIfNeeded()
            }
            .store(in: &cancellables)

        playerWrapper.$playbackState
            .sink { [weak self] state in
                guard let self = self else { return }

                
                let currentPos = Double(state.position) / 1000.0
                let shouldLog = Int(currentPos) % 5 == 0
                if shouldLog {
                    
                }

                
                self.playbackState = state

                if let session = self.streamCacheSession,
                   state.duration > 0,
                   state.duration != self.streamCacheLastNotifiedDurationMs {
                    self.streamCacheLastNotifiedDurationMs = state.duration
                    session.setDuration(state.duration)
                }

                if let targetMs = self.segmentSeekTargetMs, state.position >= targetMs - 5000, state.isPlaying {
                    self.segmentSeekTargetMs = nil
                    self.soughtBeyondBufferInProgress = false
                }
                
                if let expectedStartMs = self.expectedStartPositionMs, state.duration > 0 {
                    let progress = Double(expectedStartMs) / Double(state.duration)
                    self.seekProgress = progress
                    self.uiStartOffsetMs = 0
                }

                guard state.duration > 0 else { return }

                
                
                if let expectedStartMs = self.expectedStartPositionMs {
                    if state.position >= expectedStartMs {
                        
                        
                        self.expectedStartPositionMs = nil
                        self.uiStartOffsetMs = 0
                    } else if shouldLog {
                        
                        self.uiStartOffsetMs = 0
                    }
                }

                
                
                
                if !self.hasSeekDelta && !self.isSeekInProgress {
                    let displayPositionMs = max(0, Double(state.position + self.uiStartOffsetMs))
                    let newProgress = min(1.0, displayPositionMs / Double(state.duration))

                    // If we're still waiting for VLC to reach the seek target, hold the
                    // thumb at the target position instead of snapping back to VLC's
                    // stale position. Clear once VLC is within 3 s of the target.
                    if let target = self.pendingSeekTargetProgress {
                        let targetMs = Int64(target * Double(state.duration))
                        let tolerance: Int64 = 3_000
                        if abs(state.position - targetMs) <= tolerance {
                            self.pendingSeekTargetProgress = nil
                            self.seekProgress = newProgress
                        } else {
                            self.seekProgress = target   // hold thumb at target
                        }
                    } else {
                        self.seekProgress = newProgress
                    }
                } else if shouldLog {

                }

                
                self.performInitialSeekIfNeeded()
            }
            .store(in: &cancellables)
    }

    private func performInitialSeekIfNeeded() {
        guard let targetMs = pendingStartSeekMs else { return }
        
        
        guard playerWrapper.firstFrameRendered else {
            print("⏩ [VLC][INITIAL SEEK] firstFrameRendered=false — waiting")
            return
        }
        let durationMs = playerWrapper.playbackState.duration
        guard durationMs > 0 else {
            print("⏩ [VLC][INITIAL SEEK] duration=0 — waiting")
            return
        }

        
        let clampedTarget = min(max(0, targetMs), Int(durationMs))
        pendingStartSeekMs = nil

        let progress = Double(clampedTarget) / Double(durationMs)
        seekProgress = progress
        uiStartOffsetMs = 0
        print("⏩ [VLC][INITIAL SEEK] performing — target=\(clampedTarget)ms dur=\(durationMs)ms progress=\(String(format: "%.4f", progress))")

        playerWrapper.pause() 
        streamCacheSession?.noteSeek(timeMs: Int64(clampedTarget))
        playerWrapper.seekTo(positionMs: Int64(clampedTarget))

        
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000) 
            print("⏩ [VLC][INITIAL SEEK] 100ms elapsed — calling play() pos=\(self.playerWrapper.playbackState.position)ms")
            playerWrapper.play()
        }
    }

    
    func prepare(url: String, sourceURL: String?, startPositionMs: Int?) async throws {
        do {
            

            if let startMs = startPositionMs, startMs > 0 {
                uiStartOffsetMs = 0
                expectedStartPositionMs = startMs
                pendingStartSeekMs = startMs
                
            } else {
                uiStartOffsetMs = 0
                expectedStartPositionMs = nil
                pendingStartSeekMs = nil
            }

            // Retry / new item: drop any session tied to the previous URL
            // before deciding whether to start a new one (mirrors the
            // re-init teardown in mediakit_impl.dart).
            stopStreamCacheSession()

            var effectiveURL = url
            var effectiveSourceURL = sourceURL
            if ZebraProxyCacheCore.isAvailable,
               streamCacheDisabledForURL != url,
               let parsedURL = URL(string: url),
               !parsedURL.isFileURL,
               let scheme = parsedURL.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                let started = await startStreamCacheSession(upstreamURL: url)
                if started == nil {
                    // **The upstream URL, so it can be checked by hand.**
                    //
                    // Owner, 2026-08-10: *"can you add a log that gives me the film's link so we can
                    // check it manually — is the problem the link or not?"* Which was the right
                    // question and unanswerable from the log: the only URL ever printed was
                    // `http://127.0.0.1:PORT/…`, the local proxy's, and by the time the probe has
                    // refused there is no proxy. The provider URL had never appeared anywhere.
                    //
                    // `#if DEBUG` because an Xtream URL carries the playlist's username and password
                    // in its path. This is a line for a developer's own console, not for a shipped
                    // build's device log.
                    #if DEBUG
                    print("🔗 [StreamCore] upstream was: \(url)")
                    #endif
                    // **The one silent failure in the playback path, and it costs an hour to diagnose.**
                    //
                    // `zsc_session_start` probes the upstream before it returns a handle, and it answers
                    // `nil` for every reason there is — not linked, not proxy-compatible, probe refused,
                    // probe timed out. Without this line a refused probe leaves **no trace at all**: the
                    // player simply falls through to `StreamFileDownloader` on the raw URL, and the only
                    // hint is the *absence* of a `🦀 [StreamCore]` line among a thousand others.
                    //
                    // What it looks like when the provider is the cause (owner's log, 2026-08-09): no
                    // StreamCore line, then `📥 [DOWNLOADER] response status=200 total=0 MB` and
                    // `finished — 0 MB total`. Two independent clients, one empty 200 — an Xtream panel
                    // refusing an account that is over `max_connections`, not a bug on this side.
                    print("🦀 [StreamCore] session NOT started — upstream probe refused or core unavailable "
                          + "(available=\(ZebraProxyCacheCore.isAvailable)) → falling back to direct/downloader")
                }
                if let session = started {
                    streamCacheSession = session
                    streamCacheUpstreamURL = url
                    streamCacheUpstreamSourceURL = sourceURL
                    streamCacheLastNotifiedDurationMs = 0
                    // Always pin sourceURL to the real upstream URL — the
                    // player's own token/resume-key logic (canonicalSourceKey,
                    // isTokenizedStreamURL) must key off the CDN URL, never
                    // the ephemeral local proxy URL.
                    effectiveSourceURL = sourceURL ?? url
                    effectiveURL = session.localUrl
                    startStreamCachePolling()
                    print("🦀 [StreamCore] session active → \(session.localUrl)")
                }
            }

            try await playerWrapper.prepare(url: effectiveURL, sourceURL: effectiveSourceURL, startPositionMs: startPositionMs)
            hasStartedPlayback = true
            // No explicit play() needed here:
            // • Direct path: prepare() calls player.play() before returning.
            // • File-download path: prepare() returns early (downloader running);
            //   startPlaybackWhenDownloaderReady() calls player.play() after 15 MB.
        } catch {
            let detail: String
            if let playerError = error as? PlayerError {
                detail = playerError.localizedDescription
            } else {
                detail = error.localizedDescription
            }
            
            loadError = error.localizedDescription
            throw error
        }
    }

    func stop() {
        playerWrapper.stop()
        stopStreamCacheSession()
        seekProgress = 0
        hasStartedPlayback = false
        expectedStartPositionMs = nil
        uiStartOffsetMs = 0
        pendingStartSeekMs = nil
        pendingSeekTargetProgress = nil
        seekDirection = nil
    }

    func togglePlayPause() {
        let isPlaying = playerWrapper.playbackState.isPlaying
        let pos = playerWrapper.playbackState.position
        print("🎮 [VLC] togglePlayPause — isPlaying=\(isPlaying) pos=\(pos)ms")
        if isPlaying {
            playerWrapper.pause()
        } else {
            playerWrapper.play()
        }
    }

    
    func beginScrubbing() {
        isScrubbing = true
        hasSeekDelta = false
        lastSeekFocusGainedAt = Date()
        consecutiveSeekStepIndex = 0
        lastSeekDirection = nil
        seekAccelResetTimer?.invalidate()
        seekAccelResetTimer = nil
    }

    /// - Parameter isRepeat: false = initial press (single tap → always +10s); true = repeat tick while held (accelerate 20, 30 … 90s).
    func handleSeekAdjustment(delta: Double, reason: String, isRepeat: Bool = false) {
        seekCommitTimer?.invalidate()
        isScrubbing = true
        hasSeekDelta = true

        let durationMs = playerWrapper.playbackState.duration
        let isRight = !reason.lowercased().contains("left")
        let directionKey = isRight ? "right" : "left"
        seekDirection = directionKey

        // Single tap (initial press) always uses 10s. Only repeat ticks while holding accelerate (20, 30 … 90s).
        if isRepeat {
            if lastSeekDirection == directionKey {
                consecutiveSeekStepIndex = min(consecutiveSeekStepIndex + 1, 8)
            } else {
                consecutiveSeekStepIndex = 0
                lastSeekDirection = directionKey
            }
        } else {
            consecutiveSeekStepIndex = 0
            lastSeekDirection = directionKey
        }

        seekAccelResetTimer?.invalidate()
        seekAccelResetTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.consecutiveSeekStepIndex = 0
            self?.lastSeekDirection = nil
        }

        let deltaToApply: Double
        if durationMs > 0 {
            // step 0 = 10s, step 1 = 20s, …, step 8 = 90s
            let seekMs = Double((consecutiveSeekStepIndex + 1) * 10_000)
            deltaToApply = (isRight ? seekMs : -seekMs) / Double(durationMs)
        } else {
            deltaToApply = delta
        }

        let clamped = min(1.0, max(0.0, seekProgress + deltaToApply))
        seekProgress = clamped

        seekCommitTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            self?.commitSeek()
        }
    }

    func checkSeekFocusBounce() -> Bool {
        
        if let gainedAt = lastSeekFocusGainedAt, Date().timeIntervalSince(gainedAt) < 0.6 {
            
            return true
        }
        return false
    }

    func commitSeek() {
        commitSeek(useBufferedJump: false)
    }

    func commitSeek(useBufferedJump: Bool) {
        let dur = playerWrapper.playbackState.duration
        let pos = playerWrapper.playbackState.position
        print("⏩ [VLC][SEEK] commitSeek — seekProgress=\(String(format: "%.4f", seekProgress)) pos=\(pos)ms dur=\(dur)ms uiOffset=\(uiStartOffsetMs)ms")
        guard dur > 0 else {
            print("⏩ [VLC][SEEK] commitSeek SKIPPED — duration=0")
            return
        }
        isScrubbing = false
        hasSeekDelta = false
        isSeekInProgress = true
        seekDirection = nil
        pendingSeekTargetProgress = seekProgress   // hold thumb here until VLC catches up
        seekCommitTimer?.invalidate()
        seekCommitTimer = nil

        seekMonitorGeneration += 1

        Task {
            await handleSeekDownloadIfNeeded(useBufferedJump: useBufferedJump)
            isSeekInProgress = false
            print("⏩ [VLC][SEEK] isSeekInProgress cleared")
        }
    }

    func endScrubbing(isTransitioningToMeta: Bool) {
        
        isTransitioningSeekToMeta = isTransitioningToMeta

        if isTransitioningToMeta {
            
            isScrubbing = false
            hasSeekDelta = false
            isTransitioningSeekToMeta = false
            return
        }

        if isScrubbing && hasSeekDelta {
            commitSeek()
        }
        isScrubbing = false
        hasSeekDelta = false
        seekCommitTimer?.invalidate()
        seekCommitTimer = nil
    }

    func jumpToProgress(_ progress: Double) {
        let clamped = min(max(progress, 0), 1)
        seekCommitTimer?.invalidate()
        seekProgress = clamped
        hasSeekDelta = true
        isScrubbing = false
        commitSeek(useBufferedJump: true)
    }

    private func handleSeekDownloadIfNeeded(useBufferedJump: Bool) async {
        let dur = playerWrapper.playbackState.duration
        guard dur > 0 else {
            print("⏩ [VLC][SEEK] handleSeekDownloadIfNeeded SKIPPED — duration=0")
            return
        }
        let displayTargetMs = Int64(seekProgress * Double(dur))
        let targetMs = max(0, displayTargetMs - uiStartOffsetMs)
        print("⏩ [VLC][SEEK] handleSeekDownloadIfNeeded — seekProgress=\(String(format: "%.4f", seekProgress)) displayTarget=\(displayTargetMs)ms uiOffset=\(uiStartOffsetMs)ms → seekTo(\(targetMs)ms)")

        
        seekMonitorGeneration += 1
        let myGeneration = seekMonitorGeneration

        let ranges = playerWrapper.playbackState.bufferedRanges
        let isBufferedSeek: Bool
        if streamCacheSession != nil {
            // Rust stream-cache core active: its coverage (the same 1 Hz
            // poll that draws the seek bar's cached segments) is the real
            // "is this on disk" truth. VLC's own bufferedRanges are always
            // empty on this path, and the position+window fallback below
            // gets both directions wrong: every backward seek counted as
            // buffered (no spinner even into never-cached areas) and every
            // forward seek beyond the window counted as unbuffered (spinner
            // even for fully cached areas).
            let targetFraction = Double(targetMs) / Double(dur)
            isBufferedSeek = streamCacheCachedRanges.contains { $0.contains(targetFraction) }
        } else if !ranges.isEmpty {
            isBufferedSeek = ranges.contains { $0.contains(targetMs) }
        } else {
            let bufferedEndMs = min(playerWrapper.playbackState.position + playerWrapper.bufferAheadWindowMs, dur)
            isBufferedSeek = targetMs <= bufferedEndMs
        }

        
        if !isBufferedSeek {
            segmentSeekTargetMs = targetMs
            soughtBeyondBufferInProgress = true
        } else {
            segmentSeekTargetMs = nil
            soughtBeyondBufferInProgress = false
        }
        streamCacheSession?.noteSeek(timeMs: targetMs)
        playerWrapper.seekTo(positionMs: targetMs, skipBufferingUI: isBufferedSeek)
        print("⏩ [VLC][SEEK] seekTo done — VLC pos=\(playerWrapper.playbackState.position)ms isPlaying=\(playerWrapper.playbackState.isPlaying) bufferedSeek=\(isBufferedSeek)")

        
        let waitNs: UInt64 = isBufferedSeek ? 200_000_000 : 1_000_000_000
        try? await Task.sleep(nanoseconds: waitNs)

        
        playerWrapper.notifySeekCompleted()

        let isNowPlaying = playerWrapper.playbackState.isPlaying
        let waitingSegment = playerWrapper.isWaitingForSegmentRestart
        let soughtBeyondBuffer = !isBufferedSeek
        let posAfterSeek: Int64 = (waitingSegment || soughtBeyondBuffer) ? (playerWrapper.segmentLoadTargetPositionMs ?? targetMs) : playerWrapper.playbackState.position
        print("⏩ [VLC][SEEK] post-seek check — isPlaying=\(isNowPlaying) pos=\(posAfterSeek)ms waitingSegment=\(waitingSegment) soughtBeyondBuffer=\(soughtBeyondBuffer) wrapperPos=\(playerWrapper.playbackState.position)")
        if !isNowPlaying {
            print("⏩ [VLC][SEEK] VLC not playing after seek — calling play()")
            playerWrapper.play()
        } else {
            print("⏩ [VLC][SEEK] VLC playing after seek — no action needed")
        }

        
        
        
        
        
        
        
        
        Task { @MainActor [weak self] in
            guard let self else { return }
            var lastPos = posAfterSeek
            for check in 1...3 {
                try? await Task.sleep(nanoseconds: 2_000_000_000) 

                
                guard self.seekMonitorGeneration == myGeneration else {
                    print("⏩ [VLC][SEEK] monitor #\(check) — superseded by newer seek/restart (gen \(myGeneration)→\(self.seekMonitorGeneration)), stopping")
                    return
                }
                guard !self.isSeekInProgress else {
                    print("⏩ [VLC][SEEK] monitor #\(check) — new seek in progress, stopping monitor")
                    return
                }
                let waitingSegment = self.playerWrapper.isWaitingForSegmentRestart
                let loadingSegment = self.playerWrapper.isLoadingSegment
                if waitingSegment || loadingSegment || soughtBeyondBuffer {
                    print("⏩ [VLC][SEEK] monitor #\(check) — segment load/wait or beyond-buffer seek (waiting=\(waitingSegment) loading=\(loadingSegment) soughtBeyond=\(soughtBeyondBuffer)), skipping nudge")
                    return
                }

                let currentPos = self.playerWrapper.playbackState.position
                let isPlaying = self.playerWrapper.playbackState.isPlaying
                print("⏩ [VLC][SEEK] monitor #\(check) — isPlaying=\(isPlaying) pos=\(currentPos)ms (was \(lastPos)ms)")

                if currentPos > lastPos {
                    print("⏩ [VLC][SEEK] monitor #\(check) — position advancing, done")
                    return
                }
                if !isPlaying {
                    print("⏩ [VLC][SEEK] monitor #\(check) — not playing, calling play()")
                    self.playerWrapper.play()
                } else {
                    print("⏩ [VLC][SEEK] monitor #\(check) — playing but frozen, pause+play nudge")
                    self.playerWrapper.pause()
                    try? await Task.sleep(nanoseconds: 200_000_000) 
                    self.playerWrapper.play()
                }
                lastPos = currentPos
            }

            
            
            guard self.seekMonitorGeneration == myGeneration, !self.isSeekInProgress else { return }
            if self.playerWrapper.isWaitingForSegmentRestart || self.playerWrapper.isLoadingSegment || soughtBeyondBuffer {
                print("⏩ [VLC][SEEK] monitor — segment or beyond-buffer seek, not falling back to seekByRestart")
                return
            }
            let finalPos = self.playerWrapper.playbackState.position
            if finalPos == posAfterSeek {
                self.seekMonitorGeneration += 1 
                print("⏩ [VLC][SEEK] all nudges failed — falling back to seekByRestart(\(targetMs)ms)")
                self.playerWrapper.seekByRestart(positionMs: targetMs)
            }
        }
    }

    
    var displayedPositionMs: Int64 {
        if isScrubbing {
            return Int64(seekProgress * Double(playerWrapper.playbackState.duration))
        }
        return max(0, playbackState.position + uiStartOffsetMs)
    }

    
    func getMediaInfo() -> MediaInfo {
        playerWrapper.getMediaInfo()
    }

    func selectAudioTrack(_ trackId: Int) {
        playerWrapper.selectAudioTrack(trackId)
    }

    func selectSubtitleTrack(_ trackId: Int?) {
        playerWrapper.selectSubtitleTrack(trackId)
        if trackId == nil {
            
        } else {
            
        }
    }

    
    func bufferProgress(videoURL: String) -> Double {
        let durationMs = playerWrapper.playbackState.duration
        guard durationMs > 0 else { return 0 }

        let ranges = playerWrapper.playbackState.bufferedRanges
        if !ranges.isEmpty {
            let maxBufferedEndMs = ranges.map(\.upperBound).max() ?? 0
            return min(1.0, Double(maxBufferedEndMs) / Double(durationMs))
        }

        let currentSeconds = Double(playerWrapper.playbackState.position) / 1000.0
        let networkCacheSeconds = Double(playerWrapper.bufferAheadWindowMs) / 1000.0
        let bufferedEnd = min(Double(durationMs) / 1000.0, currentSeconds + networkCacheSeconds)
        return min(1.0, bufferedEnd / (Double(durationMs) / 1000.0))
    }

    /// `VLCSeekBar.cachedRanges` data source. While a native stream-cache
    /// core session is active, this is the core's own exact coverage
    /// (polled at 1 Hz in `pollStreamCacheCoverage()`) — the single source
    /// of truth, replacing VLC's own buffer display exactly like the
    /// Flutter player does. Otherwise it reprojects VLC's own multi-segment
    /// network buffer (`PlaybackState.bufferedRanges`, in ms) as fractions
    /// (0...1) of the timeline, so the multi-segment "cached ranges" visual
    /// still works with real data when the native core isn't linked.
    func cachedRangeFractions() -> [ClosedRange<Double>] {
        if streamCacheSession != nil {
            return streamCacheCachedRanges
        }
        let durationMs = playerWrapper.playbackState.duration
        guard durationMs > 0 else { return [] }
        let totalMs = Double(durationMs)
        return playerWrapper.playbackState.bufferedRanges.compactMap { range in
            let start = min(max(Double(range.lowerBound) / totalMs, 0), 1)
            let end = min(max(Double(range.upperBound) / totalMs, 0), 1)
            guard end > start else { return nil }
            return start...end
        }
    }

    // MARK: - Native stream-cache core (Rust) — session lifecycle

    /// Runs the (potentially multi-second) native probe/start off the main
    /// thread and resumes once it completes; `nil` when the core isn't
    /// linked, the upstream isn't proxy-compatible, or the probe fails.
    private func startStreamCacheSession(upstreamURL: String) async -> ZebraProxyCacheCoreSession? {
        guard let cacheDir = Self.streamCacheDirectory() else { return nil }
        return await withCheckedContinuation { continuation in
            ZebraProxyCacheCoreSession.start(upstreamURL: upstreamURL, cacheDir: cacheDir) { session in
                continuation.resume(returning: session)
            }
        }
    }

    /// Where the core keeps its sparse film caches. **Two properties matter, and neither is obvious.**
    ///
    /// *It must be the same path every launch.* The core stores a film's downloaded bytes with a `.zsr`
    /// range map beside them, so reopening the same film resumes from disk instead of pulling it down
    /// again. A per-launch path (`temporaryDirectory`, a UUID) would silently turn every resume back into
    /// a full download, and nothing would look broken. `Caches/` is right: durable, and excluded from
    /// backup, which a directory holding gigabytes of film ought to be.
    ///
    /// *Nothing here should delete from it.* Eviction is the core's, applied when a session starts:
    /// beginning a film drops every other film's cache, keeping the directory to one title. That rule
    /// lives in `retain_only` (`cache.rs`) precisely so tvOS and Flutter cannot drift on it — do not add a
    /// sweep on this side. It is also a different directory from VLC's `vlc-cache`, which
    /// `VLCPlayerWrapper.nukeEntireCacheDirectory()` still wipes wholesale on dismissal.
    ///
    /// The system may trim `Caches/` under disk pressure while the app is not running; the core clamps
    /// its range map to the file's real length on open, so that degrades to "less is cached".
    private static func streamCacheDirectory() -> String? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = caches.appendingPathComponent("zebra_stream_cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.path
    }

    /// 1 Hz poll: drains the core's logs, checks `fatal`, and refreshes
    /// `streamCacheCachedRanges` from `coverage()`. Mirrors
    /// `_pollRustCachedRanges` in `mediakit_impl.dart`.
    private func startStreamCachePolling() {
        stopStreamCachePolling()
        pollStreamCacheCoverage()
        streamCacheCoverageTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollStreamCacheCoverage() }
        }
    }

    /// One byte↔time sample per second, handed to the core.
    ///
    /// **This is what stops the coverage bar sitting in the wrong place.** `zsc_session_note_frontier`
    /// has existed on the Swift bridge since the core landed and nothing ever called it, so the core had
    /// only the anchors a *seek* produces — one point, and everything between it interpolated linearly.
    /// On a variable-bitrate file that is visibly wrong, and it slides every time a seek adds a fresh
    /// anchor. The Flutter player samples continuously for exactly this reason
    /// (`mediakit_impl.dart:559-566`) and its guards are reproduced here:
    ///
    /// - **Skip while buffering.** A seek in flight or a refilling demuxer gives an inconsistent
    ///   position/cache pair.
    /// - **Skip a frontier under a second ahead of the playhead**, which means mpv is mid-transition, or
    ///   one *behind* it, which is a stale property read during a seek.
    /// - **Skip byte 0 and the file tail**, which are the header and index reads, not playback.
    private func feedByteTimeAnchor(session: ZebraProxyCacheCoreSession, contentLength: Int64) {
        guard contentLength > 0 else { return }
        guard !playerWrapper.isBuffering else { return }

        let bytePosition = playerWrapper.streamBytePosition
        guard bytePosition > 0, bytePosition < contentLength else { return }

        let frontierMs = Int64(playerWrapper.demuxerCacheEndSeconds * 1000)
        let positionMs = Int64(playerWrapper.playbackState.position)
        guard frontierMs - positionMs >= 1000 else { return }

        session.noteFrontier(bytePos: UInt64(bytePosition), timeMs: frontierMs)
    }

    private func stopStreamCachePolling() {
        streamCacheCoverageTimer?.invalidate()
        streamCacheCoverageTimer = nil
    }

    private func pollStreamCacheCoverage() {
        guard let session = streamCacheSession else { return }
        ZebraProxyCacheCoreSession.drainLogs()
        guard let stats = session.stats() else { return }
        if stats.fatal {
            print("🦀 [StreamCore] fatal — stopping session, falling back to direct playback")
            handleStreamCacheFatal()
            return
        }
        let durationMs = playerWrapper.playbackState.duration
        guard durationMs > 0 else { return }

        feedByteTimeAnchor(session: session, contentLength: Int64(stats.contentLength))
        let totalMs = Double(durationMs)
        var ranges: [ClosedRange<Double>] = []
        for span in session.coverage() {
            // Only spans with a known time mapping (container index parsed,
            // or an anchor already paired) are displayed — matches the
            // core's own notion of "exact" coverage rather than guessing
            // from byte fractions before any time info exists.
            guard span.timeStartMs >= 0, span.timeEndMs >= 0 else { continue }
            let start = min(max(Double(span.timeStartMs) / totalMs, 0), 1)
            let end = min(max(Double(span.timeEndMs) / totalMs, 0), 1)
            guard end > start else { continue }
            ranges.append(start...end)
        }
        streamCacheCachedRanges = ranges
    }

    /// One-shot fallback (mirrors `_onRustStreamCoreFatal` in
    /// `mediakit_impl.dart`): tear down the session, latch this upstream
    /// URL so it's never retried through the native core again this
    /// screen, and restart playback direct from the current position.
    private func handleStreamCacheFatal() {
        guard streamCacheSession != nil else { return }
        let upstreamURL = streamCacheUpstreamURL
        let sourceURL = streamCacheUpstreamSourceURL
        let resumeMs = Int(max(0, playerWrapper.playbackState.position))
        streamCacheDisabledForURL = upstreamURL
        stopStreamCacheSession()
        guard let upstreamURL else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            try? await self.prepare(url: upstreamURL, sourceURL: sourceURL, startPositionMs: resumeMs)
        }
    }

    /// Stops (if running) and clears the current session. Safe to call
    /// unconditionally — a no-op when no session is active.
    private func stopStreamCacheSession() {
        stopStreamCachePolling()
        streamCacheCachedRanges = []
        streamCacheLastNotifiedDurationMs = 0
        let session = streamCacheSession
        streamCacheSession = nil
        streamCacheUpstreamURL = nil
        streamCacheUpstreamSourceURL = nil
        session?.stop()
    }

    
    var isBuffering: Bool {
        playerWrapper.isBuffering
    }

    
    func cleanup() {
        expectedStartPositionMs = nil
    }

    deinit {
        seekCommitTimer?.invalidate()
        seekAccelResetTimer?.invalidate()
        streamCacheCoverageTimer?.invalidate()
        streamCacheSession?.stop()
    }
}
