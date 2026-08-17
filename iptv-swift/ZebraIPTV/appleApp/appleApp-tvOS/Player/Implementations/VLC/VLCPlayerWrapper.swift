import Foundation
import UIKit
import ZebraCore


@MainActor
public final class VLCPlayerWrapper: NSObject, ObservableObject {
    public static let shared = VLCPlayerWrapper()

    @Published public private(set) var playbackState = PlaybackState()
    @Published public private(set) var isBuffering = false
    @Published public private(set) var error: PlayerError?
    @Published public private(set) var cacheMode: String = "unknown" 
    @Published public private(set) var diskCacheDirectory: String?
    @Published public var showError458Modal = false
    @Published public var showErrorModal = false
    @Published public var errorMessage: String?
    /// Non-nil while the downloader is doing HTTP-error retries. E.g. "Retrying 3/10…"
    @Published public private(set) var retryStatusMessage: String? = nil
    @Published public private(set) var firstFrameRendered = false
    @Published public private(set) var sourceMode: PlaybackSourceMode = .unknown
    @Published public private(set) var resolvedStreamURL: String?
    @Published public private(set) var supportsRangeRequests: Bool = false

    private var detected458Error: Bool = false 
    private var hasStartedPlayback: Bool = false 
    private var lastObservedVLCState: Int32 = -1 
    private var postSeekTargetMs: Int64? = nil   
    private var pendingRetryTask: Task<Void, Never>?
    private var retryCount: Int = 0
    private let maxRetryCount: Int = 10
    /// Retry counter specifically for fatal HTTP-error retries from the downloader (551, 403, etc.)
    /// Read by the buffering spinner, which prints `Retrying... (n/max)` — the one thing that state can
    /// tell the user that they cannot see for themselves.
    @Published public private(set) var downloaderRetryCount: Int = 0
    public let maxDownloaderRetries: Int = 10
    private var lastStartPositionMs: Int? = nil  
    private var lastLoadedURL: String?
    private var lastRawSourceURL: String? 
    private var lastSourceKey: String? 
    private var selectedSubtitleId: Int? 

    
    /// The subtitle this title was last watched with, if any. Set by the view before `prepare` so it can
    /// reach `slang` — see `MPVEngine.preferredSubtitleLanguage` for why that timing matters.
    public var preferredSubtitle: SubtitlePreference?
    /// The audio track this title was last watched with, if any.
    public var preferredAudio: AudioTrackPreference?
    /// One-shot latch for the auto-apply, **per playback**.
    ///
    /// mpv republishes `track-list` on every track change, including the ones this performs, so the latch
    /// is what stops the preference fighting the user's own picks. ⚠️ It has to be *cleared* when a new
    /// file is prepared: this class is a singleton (`VLCPlayerWrapper.shared`), so a latch set on the
    /// first film of a session stayed set for every film after it, and the preference was applied at most
    /// once per app launch. That was the whole of "it does not work".
    private var hasAppliedTrackPreferences = false

    @Published public private(set) var lastRenderedFrame: UIImage? = nil
    /// Always false — kept for API compatibility; seeks no longer cause a segment-loading state.
    @Published public private(set) var isLoadingSegment: Bool = false
    /// Always false — kept for API compatibility.
    public var isWaitingForSegmentRestart: Bool { false }
    /// Always nil — kept for API compatibility.
    public var segmentLoadTargetPositionMs: Int64? { nil }


    private var pendingSubtitleRestoreId: Int? = nil
    private var pendingAudioRestoreIndex: Int32? = nil

    
    private var savedPositions: [String: Int64] = [:] 
    private var hasRestoredPosition = false 

    private var mediaPlayer: MPVEngine?
    private weak var videoSurface: UIView?
    private var needsResetAfterBackground = false
    private var progressTimer: Timer?
    private var currentMedia: MPVMedia? 
    
    
    private var playbackTimeoutTimer: Timer?
    private var lastPositionCheck: Int64 = 0 
    private var stuckPlaybackStartTime: Date? 
    private var seekRecoveryAttempted: Bool = false 

    
    private var cachedCDNURL: String?
    private var cdnURLCachedAt: Date?
    private let cdnURLCacheTTL: TimeInterval = 50 * 60 
    private var restartPendingSeekMs: Int64?
    /// True when the current seek is within buffer (skipBufferingUI); avoid showing loading when VLC briefly reports .buffering.
    private var bufferedSeekInProgress: Bool = false
    /// False from the moment prepare() swaps in new media until that media
    /// reports its first live state (.opening/.buffering/.playing/.paused).
    /// The previous player's stop() queues a STOPPED notification that lands
    /// AFTER prepare() has set lastLoadedURL (elapsed=0.00s); acting on it
    /// schedules a zombie retry that fires 3s later and kills a perfectly
    /// healthy stream (observed as a 2s play/restart loop when playing
    /// through the stream-cache core). handleStoppedStateForRetry ignores
    /// stop events until this is true.
    private var hasSeenStateForCurrentMedia = false

    
    private var openingTimeoutTimer: Timer?
    private var openingStartTime: Date?
    private var bufferingStartTime: Date?
    /// Pending delayed cache-nuke work item. Cancelled when a new playback session starts to prevent
    /// the nuke from deleting the new session's `.tmp` file mid-download.
    private var pendingNukeWorkItem: DispatchWorkItem?
    /// Active proxy session handle. Non-nil when playing through the local HTTP caching proxy.
    private var proxySessionHandle: LocalHTTPCachingProxy.SessionHandle?
    private var lastProxyResumeTime: Date?
    /// When non-nil, we are downloading into a file and will pass it to VLC after 15 MB.
    private var streamFileDownloader: StreamFileDownloader?
    /// Total byte count of the remote resource (from Content-Length). Used to estimate duration when VLC reports duration=0 on a growing file.
    private var lastKnownTotalBytesForEstimate: Int64?
    /// When LocalSegmentServer detects seek-ahead, it calls the resume block; we store it here (main only) until the new download is ready.
    private var pendingSeekAheadResume: ((URL, Int64?, Int64) -> Void)?

    private override init() {
        super.init()
        observeAppLifecycle()
    }

    
    public var bufferAheadWindowMs: Int64 { currentCacheWindowMs }

    /// **The subtitle line showing right now.**
    ///
    /// This is what the whole move to mpv was for. VLCKit decoded subtitles and composited them into the
    /// video frame, exposing neither the text nor the margin, so the subtitle could not be moved,
    /// restyled, or given a background. mpv publishes the current line as `sub-text` and — because
    /// `sub-visibility=no` stops it drawing — leaves the drawing to `MPVSubtitleOverlay`.
    ///
    /// Empty most of the time, which is correct: it is the gap between lines.
    public var subtitleText: String { mediaPlayer?.subtitleText ?? "" }

    /// The byte↔time calibration pair, straight from the engine — see
    /// `VLCPlayerViewModelWrapper.feedByteTimeAnchor`, the only reader.
    public var streamBytePosition: Int64 { mediaPlayer?.streamBytePosition ?? 0 }
    public var demuxerCacheEndSeconds: Double { mediaPlayer?.demuxerCacheEndSeconds ?? 0 }
    
    private var currentCacheWindowMs: Int64 = 600_000 

    
    private func canonicalSourceKey(from urlString: String?) -> String? {
        guard let urlString else { return nil }
        guard let url = URL(string: urlString) else { return urlString }

        var pathComponents = url.pathComponents.filter { $0 != "/" }

        
        if let playIndex = pathComponents.firstIndex(where: { $0.lowercased() == "play" }),
           playIndex + 1 < pathComponents.count {
            pathComponents.remove(at: playIndex + 1)
        }

        
        let hostPort = [url.host, url.port.map(String.init)]
            .compactMap { $0 }
            .joined(separator: ":")
        let streamId = pathComponents.last ?? url.lastPathComponent

        if !hostPort.isEmpty {
            return "\(hostPort)|\(streamId)"
        }

        return "\(url.scheme ?? "http")://\(url.host ?? urlString)|\(streamId)"
    }

    
    private func isTokenizedStreamURL(_ urlString: String?) -> Bool {
        guard let urlString else { return false }
        // /play/ — short-lived CDN token embedded in path
        // token= — query-param token
        // /series/ — IPTV series URLs that redirect to a /play/<token>/ CDN URL
        // /movie/ — same pattern for movie content
        return urlString.contains("/play/")
            || urlString.contains("token=")
            || urlString.contains("/series/")
            || urlString.contains("/movie/")
    }

    
    /// How VLC draws subtitles. **Passed to the player, not to a discarded library.**
    ///
    /// ⚠️ This used to be `let _ = VLCLibrary(options: args)` — a fresh library built, configured and
    /// thrown away, while `VLCMediaPlayer()` below took `+[VLCLibrary sharedLibrary]`. `initWithOptions:`
    /// is documented as *"an individual instance"* (`VLCLibrary.h:65-69`), so none of these four options
    /// has ever reached the player: there has been no subtitle background on screen, and no margin
    /// override either.
    ///
    /// Values are the Flutter player's, which is the reference
    /// (`player_page_platform.dart:2179-2186`): black at 70% — `0.7 × 255 ≈ 178`, not the 220 that was
    /// written here — behind the text, and a 2px outline so a light frame behind a light subtitle still
    /// separates.
    ///
    /// **`sub-margin` is fixed for the life of the player.** TVVLCKit exposes no runtime control over it —
    /// no margin, font or cue-text API appears anywhere in its headers — so the subtitle cannot follow the
    /// controls up and down the way Flutter's does. Flutter renders its own subtitle widget because
    /// `media_kit`/mpv hands it the cue text (`sub-text`); VLC decodes and composites subtitles into the
    /// video output and never gives them up. `280` is Flutter's **controls-visible** inset
    /// (`responsive.dart:32-34`), taken as the resting value so the text clears the transport bar
    /// whenever it appears, rather than being legible half the time.
    private static let subtitleRenderingOptions: [String] = [
        "--sub-margin=280",
        "--freetype-background-opacity=178",
        "--freetype-background-color=0x000000",
        "--freetype-outline-thickness=2"
    ]

    private func observeAppLifecycle() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            
            
            self.teardown()
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            
            self.needsResetAfterBackground = true
        }
    }

    
    public func attach(videoSurface: UIView) {
        self.videoSurface = videoSurface
        let player = ensurePlayer()
        if player.drawable as? UIView !== videoSurface {
            player.drawable = videoSurface
        }
    }

    
    public func teardown() {
        stop()   // calls stopInternal → cancel(removeFile:true) + removeAllPlaybackTempFilesInCache
        nukeEntireCacheDirectory()   // belt-and-suspenders: wipe any remaining files after player dismissal
        resetMediaPlayerInstance()
        videoSurface = nil
        firstFrameRendered = false
        needsResetAfterBackground = false
    }

    /// Deletes every file inside the VLC cache directory. Called on full player dismissal only.
    /// Uses a cancellable DispatchWorkItem so the nuke can be aborted if a new playback session
    /// starts before the delay fires (prevents deleting the new session's .tmp file mid-download).
    private func nukeEntireCacheDirectory() {
        guard let path = diskCacheDirectory else { return }
        let cacheURL = URL(fileURLWithPath: path)
        pendingNukeWorkItem?.cancel()
        let work = DispatchWorkItem {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: cacheURL, includingPropertiesForKeys: nil
            ) else { return }
            for item in contents {
                try? FileManager.default.removeItem(at: item)
            }
            print("🗑️ [VLC] nukeEntireCacheDirectory — deleted \(contents.count) file(s) from \(cacheURL.lastPathComponent)")
        }
        pendingNukeWorkItem = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    
    private func resetMediaPlayerInstance() {
        // mpv has no delegate; the engine is asked to quit and its own pump destroys the handle.
        mediaPlayer?.shutdown()
        mediaPlayer = nil
    }
}



extension VLCPlayerWrapper: PlayerProtocol {
    
    
    
    
    public func prepare(url: String, sourceURL: String? = nil, startPositionMs: Int? = nil) async throws {

        // Cancel any pending cache-directory nuke from a previous teardown. If the user dismisses
        // and immediately re-opens the player, the nuke would otherwise delete the new session's
        // .tmp file mid-download (causing FileHandle to fail → VLC gets 0-byte body → no playback).
        pendingNukeWorkItem?.cancel()
        pendingNukeWorkItem = nil

        let isNewURL = (lastLoadedURL == nil || lastLoadedURL != url)

        stopInternal()

        if isNewURL {
            retryCount = 0
        }

        resolvedStreamURL = nil
        supportsRangeRequests = false

        // Only probe non-tokenized URLs. Tokenized / series / movie URLs use short-lived tokens
        // that are burned by the probe request — the actual download then gets a 403/551/expired error.
        // The file-download path (useFileDownloadForStreaming) doesn't need probe info anyway.
        if let parsedURL = URL(string: url), parsedURL.host == "127.0.0.1" || parsedURL.host == "localhost" {
            // Stream-cache-core local proxy: always supports ranges. Skip the probe —
            // its Range request would register as the "latest" client in the core and
            // steal pump steering from VLC's real playback request.
            supportsRangeRequests = true
        } else if isTokenizedStreamURL(url) {
            // Optimistically assume range support — these CDN servers always support it.
            supportsRangeRequests = true
        } else {
            Task { await self.probeStreamURL(url) }
        }

        let previousRawSourceURL = lastRawSourceURL

        guard let mediaURL = URL(string: url) else {
            throw PlayerError.source("Invalid URL: \(url)")
        }

        let rawSourceURL = sourceURL ?? url
        let sourceKey = canonicalSourceKey(from: rawSourceURL) ?? rawSourceURL
        sourceMode = mediaURL.isFileURL ? .localFile : .streaming

        // "Play from beginning" (startPositionMs == 0 or nil) must clear any saved resume position
        // so the savedPositions restore path in .buffering/.playing never jumps the user forward.
        if (startPositionMs ?? 0) == 0 {
            savedPositions.removeValue(forKey: sourceKey)
        }

        let shouldResetForNewToken = previousRawSourceURL != nil &&
            previousRawSourceURL != rawSourceURL &&
            (isTokenizedStreamURL(previousRawSourceURL) || isTokenizedStreamURL(rawSourceURL))

        stopInternal()

        if shouldResetForNewToken {
            
            resetMediaPlayerInstance()
        }
        if needsResetAfterBackground {
            
            resetMediaPlayerInstance()
            needsResetAfterBackground = false
        }

        pendingRetryTask?.cancel()
        pendingRetryTask = nil
        hasSeenStateForCurrentMedia = false
        // A new file gets a fresh one-shot. Without this the singleton carried the latch from the first
        // film of the session and never applied a remembered track again — see `hasAppliedTrackPreferences`.
        hasAppliedTrackPreferences = false
        error = nil
        showErrorModal = false
        errorMessage = nil
        let player = ensurePlayer()

        
        let diskCachePath = prepareDiskCacheDirectory()
        self.diskCacheDirectory = diskCachePath
        currentCacheWindowMs = computeCacheWindowMs(using: diskCachePath)
        let cacheMs = currentCacheWindowMs
        var playbackURL = mediaURL

        // A URL already served by the native stream-cache core
        // (ZebraProxyCacheCoreSession.localUrl, set up one layer above in
        // VLCPlayerViewModelWrapper.prepare) is ITSELF a local caching
        // proxy — VLC should read it directly, exactly like the Flutter
        // player hands mpv the core's local URL with no extra wrapping.
        // Routing it through the disk-download path below as well would
        // double-cache (download-to-file from a proxy that already caches
        // to disk) for no benefit, so both local-serving paths are skipped
        // for it. Loopback host is a safe/simple heuristic: no real IPTV
        // CDN serves from 127.0.0.1/localhost.
        let isStreamCoreLocalURL = mediaURL.host == "127.0.0.1" || mediaURL.host == "localhost"

        // Bypass local proxy for now: it was causing "connection lost" and no playback with many streams.
        let useLocalProxyForStreaming = false
        if useLocalProxyForStreaming, !mediaURL.isFileURL, !isStreamCoreLocalURL, let diskCachePath {
            let cacheDir = URL(fileURLWithPath: diskCachePath, isDirectory: true)
            do {
                let handle = try LocalHTTPCachingProxy.shared.startSession(for: mediaURL, cacheDirectory: cacheDir)
                proxySessionHandle = handle
                lastProxyResumeTime = nil
                playbackURL = handle.localURL
                print("🌐 [VLC][PROXY] session started → \(handle.localURL)")
            } catch {
                proxySessionHandle = nil
                print("⚠️ [VLC][PROXY] failed to start — \(error.localizedDescription)")
            }
        } else {
            proxySessionHandle = nil
        }

        // Prefer file-download for streaming: download into a file, after 15 MB pass file URL to VLC (works reliably).
        let useFileDownloadForStreaming = true
        if useFileDownloadForStreaming, !mediaURL.isFileURL, !isStreamCoreLocalURL, let diskCachePath {
            let cacheDir = URL(fileURLWithPath: diskCachePath, isDirectory: true)
            // Always download from byte 0 — MP4/MKV/AVI container formats require the moov/header
            // from the start of the file. VLC seeks within the growing file via LocalSegmentServer
            // which polls until bytes arrive, so arbitrary seek positions work without byte-offset downloads.
            let thresholdBytes: Int64 = 15 * 1024 * 1024
            do {
                let downloader = try StreamFileDownloader(
                    remoteURL: mediaURL,
                    cacheDirectory: cacheDir,
                    startByteOffset: 0,
                    playbackThresholdBytes: thresholdBytes,
                    onReachedPlaybackThreshold: { [weak self] firingDownloader in
                        Task { @MainActor in
                            self?.startPlaybackWhenDownloaderReady(firingDownloader: firingDownloader)
                        }
                    },
                    onFatalError: { [weak self] firingDownloader, status in
                        Task { @MainActor in
                            guard let self, firingDownloader === self.streamFileDownloader else { return }
                            self.downloaderRetryCount += 1
                            let attempt = self.downloaderRetryCount
                            let max = self.maxDownloaderRetries
                            print("📥 [VLC][DOWNLOADER] fatal HTTP \(status) — attempt \(attempt)/\(max)")

                            if attempt <= max {
                                // Show retry label in the buffering overlay
                                self.retryStatusMessage = "Retrying \(attempt)/\(max)..."

                                // Clean up current downloader/server before retrying
                                self.streamFileDownloader = nil
                                LocalSegmentServer.shared.stop()

                                // Wait 2 s then re-prepare (re-fetches a fresh URL token)
                                try? await Task.sleep(nanoseconds: 2_000_000_000)
                                guard !Task.isCancelled else { return }

                                // If a newer session started while we were sleeping, bail out
                                guard self.retryStatusMessage != nil else { return }

                                let savedURL = self.lastLoadedURL
                                let savedSource = self.lastRawSourceURL
                                let savedStart = self.lastStartPositionMs
                                if let url = savedURL {
                                    print("📥 [VLC][DOWNLOADER] retry \(attempt)/\(max) — re-preparing url=\(url)")
                                    // prepare() → stopInternal() resets downloaderRetryCount & retryStatusMessage.
                                    // Restore them immediately after so the counter keeps climbing correctly
                                    // and the "Retrying X/10…" label stays visible during the new download attempt.
                                    try? await self.prepare(url: url, sourceURL: savedSource, startPositionMs: savedStart)
                                    self.downloaderRetryCount = attempt
                                    self.retryStatusMessage = "Retrying \(attempt)/\(max)..."
                                }
                            } else {
                                // All retries exhausted — show error modal
                                print("📥 [VLC][DOWNLOADER] all \(max) retries exhausted (HTTP \(status)) — showing error modal")
                                self.streamFileDownloader = nil
                                LocalSegmentServer.shared.stop()
                                self.stopOpeningTimeoutMonitoring()
                                self.retryStatusMessage = nil
                                self.isBuffering = false
                                self.errorMessage = "The stream could not be loaded after \(max) attempts (HTTP \(status)). Please try again later."
                                self.showErrorModal = true
                            }
                        }
                    }
                )
                streamFileDownloader = downloader
                downloader.start()

                lastLoadedURL = url
                lastRawSourceURL = rawSourceURL
                lastSourceKey = sourceKey
                sourceMode = .streaming
                isBuffering = true
                firstFrameRendered = false
                openingStartTime = Date()
                bufferingStartTime = nil
                lastStartPositionMs = startPositionMs
                if (startPositionMs ?? 0) == 0 {
                    selectedSubtitleId = nil
                    pendingSubtitleRestoreId = nil
                    pendingAudioRestoreIndex = nil
                }
                if let startMs = startPositionMs, startMs > 0 { hasRestoredPosition = true } else { hasRestoredPosition = false }

                let player = ensurePlayer()
                player.media = nil
                disableVLCSubtitles(on: player)
                currentMedia = nil
                startOpeningTimeoutMonitoring()
                print("📥 [VLC][DOWNLOADER] started — always from byte 0, will start playback after \(thresholdBytes / (1024 * 1024)) MB")
                return
            } catch {
                streamFileDownloader = nil
                print("⚠️ [VLC][DOWNLOADER] failed to start — \(error.localizedDescription)")
            }
        }

        let media = MPVMedia(url: playbackURL)

        
        
        
        if let startMs = startPositionMs, startMs > 0 {
            hasRestoredPosition = true
            
        } else {
            hasRestoredPosition = false
        }

        
        
        
        
        
        media.addOption("--network-caching=\(cacheMs)")   
        media.addOption("--file-caching=\(cacheMs)")
        media.addOption("--live-caching=\(cacheMs)")

        
        media.addOption("--no-sub-autodetect-file")
        media.addOption("--sub-track=-1")
        if let startMs = startPositionMs, startMs > 0 {
            media.addOption("--start-time=\(Double(startMs) / 1000.0)")
        }

        if let diskPath = diskCachePath {
            media.addOption("--http-caching=\(cacheMs)")
            cacheMode = "disk"
        } else {
            cacheMode = "ram"
        }

        
        disableVLCSubtitles(on: player)
        

        
        currentMedia = media

        
        media.delegate = self
        

        
        checkMediaState(media)

        lastLoadedURL = url
        lastRawSourceURL = rawSourceURL
        lastSourceKey = sourceKey
        isBuffering = true 
        firstFrameRendered = false
        openingStartTime = Date() 
        bufferingStartTime = nil
        lastStartPositionMs = startPositionMs
        selectedSubtitleId = nil
        pendingSubtitleRestoreId = nil
        pendingAudioRestoreIndex = nil

        observeMediaState(media)

        player.media = media
        player.play()
        // Direct path (incl. stream-core local URLs): this VLCKit build never
        // delivers .opening, so arm the 15s watchdog here — it is the recovery
        // net for media that dies without reporting any state (stale STOPPEDs
        // are ignored until the new media reports one).
        startOpeningTimeoutMonitoring()

        if let savedPosition = savedPositions[sourceKey] {
            let timeInSeconds = Double(savedPosition) / 1000.0
        } else {
        }

        startProgressTimer()
    }

    public func play() {
        let player = ensurePlayer()
        let stateStr = String(describing: player.state)
        print("▶️ [VLC] play() called — VLC state=\(stateStr) isPlaying=\(player.isPlaying) position=\(playbackState.position)ms")
        player.play()
        playbackState.isPlaying = true
        playbackState.state = "playing"
        print("▶️ [VLC] play() done")
    }

    public func pause() {
        if let player = mediaPlayer {
            let stateStr = String(describing: player.state)
            print("⏸️ [VLC] pause() called — VLC state=\(stateStr) isPlaying=\(player.isPlaying) position=\(playbackState.position)ms")
            player.pause()
            playbackState.isPlaying = false
            playbackState.state = "paused"
            print("⏸️ [VLC] pause() done")
        } else {
            print("❌ [VLC] pause() — mediaPlayer is nil, cannot pause")
        }
    }

    /// Called when StreamFileDownloader reaches threshold; we pass the local file URL to VLC and start playback.
    /// Only proceeds if firingDownloader === streamFileDownloader so stale callbacks from a cancelled downloader are ignored.
    private func startPlaybackWhenDownloaderReady(firingDownloader: StreamFileDownloader? = nil) {
        guard let downloader = streamFileDownloader else { return }
        if let firing = firingDownloader, firing !== downloader {
            print("⏩ [VLC][DOWNLOADER] ignoring stale threshold callback (different downloader)")
            return
        }
        let fileURL = downloader.localFileURL
        stopOpeningTimeoutMonitoring()
        isLoadingSegment = false

        if let total = downloader.totalSizeBytes { lastKnownTotalBytesForEstimate = total }

        let player = ensurePlayer()
        let cacheMs = currentCacheWindowMs

        // Serve the growing .tmp file via LocalSegmentServer so VLC uses its HTTP demuxer.
        // When VLC seeks to a byte range we haven't downloaded (seek-ahead), the server notifies us
        // and we restart the download from that offset so playback resumes in ~1–2 s (same as a real server).
        let mediaURL: URL
        do {
            let localURL = try LocalSegmentServer.shared.serve(
                fileURL: fileURL,
                totalExpectedBytes: downloader.totalSizeBytes,
                baseOffset: downloader.startOffset,
                onSeekAheadRequested: { [weak self] byteOffset, resume in
                    DispatchQueue.main.async { [weak self] in
                        self?.handleSeekAhead(byteOffset: byteOffset, resume: resume)
                    }
                }
            )
            mediaURL = localURL
            print("📥 [VLC][DOWNLOADER] LocalSegmentServer ready — VLC will open \(localURL) (file=\(fileURL.lastPathComponent))")
        } catch {
            print("📥 [VLC][DOWNLOADER] ⚠️ LocalSegmentServer failed (\(error.localizedDescription)) — falling back to file:// URL")
            mediaURL = fileURL
        }

        let media = MPVMedia(url: mediaURL)
        media.addOption("--network-caching=\(cacheMs)")
        media.addOption("--file-caching=\(cacheMs)")
        media.addOption("--live-caching=\(cacheMs)")
        media.addOption("--no-sub-autodetect-file")
        media.addOption("--sub-track=-1")
        // Only use --start-time when the file contains from the beginning (startOffset 0). For segment files (seek), content already starts at the seek position.
        if downloader.startOffset == 0, let startMs = lastStartPositionMs, startMs > 0 {
            media.addOption("--start-time=\(Double(startMs) / 1000.0)")
        }
        if diskCacheDirectory != nil {
            media.addOption("--http-caching=\(cacheMs)")
            cacheMode = "disk"
        } else {
            cacheMode = "ram"
        }
        disableVLCSubtitles(on: player)

        currentMedia = media
        media.delegate = self
        checkMediaState(media)
        observeMediaState(media)
        if let surface = videoSurface, player.drawable as? UIView !== surface {
            player.drawable = surface
        }
        player.media = media
        player.play()
        startProgressTimer()
        print("📥 [VLC][DOWNLOADER] playback started via LocalSegmentServer (file=\(fileURL.lastPathComponent))")
    }

    /// Called when LocalSegmentServer detects seek-ahead (VLC requested bytes we haven't downloaded).
    /// Restarts the download from the requested byte offset so the server can serve "mid-stream" like a real HTTP server.
    private func handleSeekAhead(byteOffset: Int64, resume: @escaping (URL, Int64?, Int64) -> Void) {
        guard streamFileDownloader != nil else { return }
        // Always use the original URL from prepare() — not any CDN-redirected URL stored in the
        // downloader chain. CDN redirect targets may use short-lived tokens or not accept Range
        // requests. The original IPTV server URL always supports Range requests.
        guard let originalURLString = lastLoadedURL, let remoteURL = URL(string: originalURLString) else { return }
        guard let cachePath = diskCacheDirectory else { return }
        let cacheDir = URL(fileURLWithPath: cachePath, isDirectory: true)

        pendingSeekAheadResume = resume
        streamFileDownloader?.cancel(removeFile: true)  // discard old segment file — new download replaces it
        streamFileDownloader = nil

        let seekAheadByteOffset = byteOffset
        let thresholdBytes: Int64 = 1 * 1024 * 1024  // 1 MB — enough to start streaming from the new position
        do {
            let newDownloader = try StreamFileDownloader(
                remoteURL: remoteURL,
                cacheDirectory: cacheDir,
                startByteOffset: seekAheadByteOffset,
                playbackThresholdBytes: thresholdBytes,
                onReachedPlaybackThreshold: { [weak self] firingDownloader in
                    Task { @MainActor in
                        self?.deliverSeekAheadResume(downloader: firingDownloader)
                    }
                }
            )
            streamFileDownloader = newDownloader
            newDownloader.start()
            print("📥 [VLC][DOWNLOADER] seek-ahead — restarted download from byte \(seekAheadByteOffset / (1024*1024)) MB using original URL")
        } catch {
            pendingSeekAheadResume = nil
            print("📥 [VLC][DOWNLOADER] ⚠️ seek-ahead restart failed — \(error.localizedDescription)")
        }
    }

    private func deliverSeekAheadResume(downloader: StreamFileDownloader) {
        guard let resume = pendingSeekAheadResume else { return }
        pendingSeekAheadResume = nil
        // Prefer the new downloader's totalSizeBytes; fall back to the cached value from the
        // initial download response. Without a known total, LocalSegmentServer can't set
        // Content-Length and VLC may close the connection immediately thinking it's empty.
        let totalBytes = downloader.totalSizeBytes ?? lastKnownTotalBytesForEstimate
        if let total = totalBytes { lastKnownTotalBytesForEstimate = total }
        // Use actualStartOffset: if the server honored the Range request (206), this equals
        // the requested seek byte. If the server returned 200 (ignored Range), this is 0
        // meaning data starts from the beginning of the file.
        let actualBase = downloader.actualStartOffset
        resume(downloader.localFileURL, totalBytes, actualBase)
        print("📥 [VLC][DOWNLOADER] seek-ahead — new file ready, baseOffset=\(actualBase / (1024*1024))MB totalBytes=\(totalBytes.map { "\($0 / (1024*1024))MB" } ?? "unknown")")
    }

    
    public func notify458Error() {
        
        detected458Error = true
    }

    public func stop() {
        stopInternal()
    }

    private func stopInternal() {

        if let sourceKey = lastSourceKey, playbackState.position > 0 {
            savedPositions[sourceKey] = playbackState.position
        }

        pendingSeekAheadResume = nil
        streamFileDownloader?.cancel(removeFile: true)   // closes FileHandle then deletes the .tmp file
        streamFileDownloader = nil
        LocalSegmentServer.shared.stop()
        LocalHTTPCachingProxy.shared.stopSession(id: proxySessionHandle?.id)
        proxySessionHandle = nil
        removeAllPlaybackTempFilesInCache()   // belt-and-suspenders: catches any orphaned seek-ahead files
        pendingRetryTask?.cancel()
        pendingRetryTask = nil
        stopPlaybackTimeoutMonitoring()
        stopOpeningTimeoutMonitoring()
        bufferingStartTime = nil
        lastObservedVLCState = -1
        postSeekTargetMs = nil
        bufferedSeekInProgress = false

        lastStartPositionMs = nil
        mediaPlayer?.stop()
        isBuffering = false
        firstFrameRendered = false
        playbackState = PlaybackState()
        error = nil
        lastLoadedURL = nil
        lastRawSourceURL = nil
        lastSourceKey = nil
        selectedSubtitleId = nil
        lastRenderedFrame = nil
        pendingSubtitleRestoreId = nil
        pendingAudioRestoreIndex = nil
        detected458Error = false
        hasStartedPlayback = false
        sourceMode = .unknown
        showErrorModal = false
        showError458Modal = false
        errorMessage = nil
        retryStatusMessage = nil
        downloaderRetryCount = 0
        currentMedia = nil
        resolvedStreamURL = nil
        supportsRangeRequests = false
        cachedCDNURL = nil
        cdnURLCachedAt = nil
        restartPendingSeekMs = nil
        isLoadingSegment = false
        lastKnownTotalBytesForEstimate = nil
        progressTimer?.invalidate()
        progressTimer = nil
    }

    

    
    
    
    private func probeStreamURL(_ urlString: String) async {
        guard let url = URL(string: urlString), !url.isFileURL else { return }

        var request = URLRequest(url: url)
        
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        request.timeoutInterval = 6.0
        
        request.setValue("VLC/3.0 LibVLC/3.0", forHTTPHeaderField: "User-Agent")

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return }

            let finalURL = http.url?.absoluteString ?? urlString
            let status = http.statusCode
            let acceptRanges = http.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased()
            let contentRange = http.value(forHTTPHeaderField: "Content-Range")

            
            
            
            let rangeSupported = status == 206
                || acceptRanges == "bytes"
                || contentRange != nil

            let wasRedirected = finalURL != urlString
            await MainActor.run {
                self.resolvedStreamURL = finalURL
                self.supportsRangeRequests = rangeSupported
                
                if wasRedirected {
                    self.cachedCDNURL = finalURL
                    self.cdnURLCachedAt = Date()
                }
            }

            print("🌐 [VLC] URL probe — status=\(status) rangeRequests=\(rangeSupported) redirected=\(wasRedirected)")
            if wasRedirected {
                print("🌐 [VLC] redirect: \(urlString)")
                print("🌐 [VLC]       → \(finalURL)")
            }
        } catch {
            print("🌐 [VLC] URL probe failed — \(error.localizedDescription)")
        }
    }

    
    public func notifySeekCompleted() {
        guard playbackTimeoutTimer != nil else { return }
        lastPositionCheck = playbackState.position
        stuckPlaybackStartTime = Date()
        print("⏱️ [VLC][STUCK] watchdog RESET after seek — new baseline pos=\(lastPositionCheck)ms")
    }

    
    
    
    
    
    
    
    
    public func seekByRestart(positionMs: Int64) {
        guard let originalURL = lastLoadedURL,
              let mediaURL = URL(string: originalURL),
              !mediaURL.isFileURL else {
            print("⏩ [VLC] seekByRestart — no original URL, falling back to seekTo")
            seekTo(positionMs: positionMs)
            return
        }

        let durationMs = playbackState.duration
        let clampedMs = durationMs > 0 ? max(0, min(positionMs, durationMs)) : max(0, positionMs)

        
        
        
        
        
        
        
        
        
        
        
        print("⏩ [VLC] seekByRestart — target=\(clampedMs)ms, reopening original URL for fresh redirect token")
        
        captureCurrentFrame()
        
        pendingSubtitleRestoreId = selectedSubtitleId
        if let player = mediaPlayer, player.currentAudioTrackIndex >= 0 {
            pendingAudioRestoreIndex = player.currentAudioTrackIndex
        }
        openURLForRestart(url: originalURL, targetPositionMs: clampedMs)
    }

    
    
    
    
    
    
    private func refreshCDNURL(originalURL: String) async -> String {
        
        if let cached = cachedCDNURL, let cachedAt = cdnURLCachedAt,
           Date().timeIntervalSince(cachedAt) < cdnURLCacheTTL {
            let age = Int(Date().timeIntervalSince(cachedAt))
            print("🌐 [VLC] refreshCDNURL — using cached URL (age=\(age)s / ttl=\(Int(cdnURLCacheTTL))s)")
            return cached
        }

        print("🌐 [VLC] refreshCDNURL — cache empty/expired, fetching fresh redirect for \(originalURL)")
        guard let url = URL(string: originalURL) else { return originalURL }

        var request = URLRequest(url: url)
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        request.timeoutInterval = 8.0
        request.setValue("VLC/3.0 LibVLC/3.0", forHTTPHeaderField: "User-Agent")

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return originalURL }
            let finalURL = http.url?.absoluteString ?? originalURL

            if finalURL != originalURL {
                print("🌐 [VLC] refreshCDNURL — fresh CDN URL obtained: \(finalURL)")
                cachedCDNURL = finalURL
                cdnURLCachedAt = Date()
                return finalURL
            }
            print("🌐 [VLC] refreshCDNURL — no redirect detected, using original URL")
            return finalURL
        } catch {
            print("🌐 [VLC] refreshCDNURL failed: \(error.localizedDescription) — falling back to original URL")
            return originalURL
        }
    }

    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    private func openURLForRestart(url: String, targetPositionMs: Int64) {
        guard let mediaURL = URL(string: url) else {
            print("⏩ [VLC] openURLForRestart — invalid URL '\(url)', falling back to seekTo")
            seekTo(positionMs: targetPositionMs)
            return
        }

        // When file-download is active, VLC is already playing from LocalSegmentServer (http://127.0.0.1).
        // The SegmentReader polls/waits for bytes not yet downloaded, so VLC can seek freely.
        // Just seekTo directly — no restart, no new download needed.
        if streamFileDownloader != nil {
            print("⏩ [VLC][openURLForRestart] file-download active — seeking directly to \(targetPositionMs)ms (SegmentReader will wait for bytes)")
            seekTo(positionMs: targetPositionMs, skipBufferingUI: false)
            return
        }

        let media = MPVMedia(url: mediaURL)

        print("⏩ [VLC] openURLForRestart — url=\(url) targetPos=\(targetPositionMs)ms")

        
        let cacheMs = currentCacheWindowMs
        media.addOption("--network-caching=\(cacheMs)")
        media.addOption("--file-caching=\(cacheMs)")
        media.addOption("--live-caching=\(cacheMs)")
        media.addOption("--no-sub-autodetect-file")
        
        
        media.addOption("--sub-track=\(selectedSubtitleId ?? -1)")
        if let audioIdx = pendingAudioRestoreIndex {
            media.addOption("--audio-track=\(audioIdx)")
        }
        if cacheMode == "disk" {
            media.addOption("--http-caching=\(cacheMs)")
        }

        
        
        
        let startTimeSec = Double(targetPositionMs) / 1000.0
        media.addOption("--start-time=\(startTimeSec)")
        print("⏩ [VLC] openURLForRestart — --start-time=\(String(format: "%.3f", startTimeSec))s set")

        let player = ensurePlayer()
        
        
        

        media.delegate = self
        currentMedia = media

        
        
        
        
        restartPendingSeekMs = targetPositionMs

        
        
        hasStartedPlayback = true

        
        lastObservedVLCState = -1

        mediaPlayer?.stop()

        
        isBuffering = true
        firstFrameRendered = false
        hasRestoredPosition = true 
        openingStartTime = Date()
        bufferingStartTime = nil

        player.media = media
        player.play()
        print("⏩ [VLC] openURLForRestart — play() called, VLC will seek to \(targetPositionMs)ms via --start-time")
    }

    public func seekTo(positionMs: Int64) {
        seekTo(positionMs: positionMs, skipBufferingUI: false)
    }

    
    
    public func seekTo(positionMs: Int64, skipBufferingUI: Bool) {
        var durationMs: Int64
        if playbackState.duration > 0 {
            durationMs = playbackState.duration
        } else {
            durationMs = Int64(mediaPlayer?.media?.length.intValue ?? 0)
        }

        // When file-download is active the growing MP4 reports duration=0 until fully written.
        // Use the last known total bytes + bitrate estimate to synthesise a duration so we can seek.
        if durationMs == 0, streamFileDownloader != nil {
            if let totalBytes = lastKnownTotalBytesForEstimate, totalBytes > 0 {
                // Estimate duration from total file size and a 2.5 Mbps average bitrate.
                let bytesPerMs: Double = (2.5 * 1024 * 1024) / (8.0 * 1000.0)
                durationMs = Int64(Double(totalBytes) / bytesPerMs)
                print("⏩ [VLC] seekTo(\(positionMs)ms) — dur=0, estimated from totalBytes=\(totalBytes / (1024*1024))MB → estimatedDur=\(durationMs / 1000)s")
            } else {
                // No size known yet — seek via normalized position directly.
                // VLC will issue a Range request to LocalSegmentServer which triggers seek-ahead.
                let normalized = Float(max(0.0, min(1.0, Double(positionMs) / 3_600_000.0))) // assume ≤1h
                print("⏩ [VLC] seekTo(\(positionMs)ms) — dur=0 and no size, seeking by normalized=\(normalized)")
                captureCurrentFrame()
                isBuffering = true
                mediaPlayer?.position = normalized
                return
            }
        }

        guard durationMs > 0 else {
            print("⏩ [VLC] seekTo(\(positionMs)ms) — SKIPPED: duration=0, cannot seek")
            return
        }

        let clampedDuration = max(Int64(durationMs), 1)
        let position = max(0, min(positionMs, clampedDuration))

        // When using file-download via LocalSegmentServer, VLC seeks freely. The SegmentReader
        // waits for bytes, and for large gaps (seek-ahead) the server triggers a download restart.

        let normalized = Float(Double(position) / Double(clampedDuration))
        let currentState = mediaPlayer.map { String(describing: $0.state) } ?? "nil"
        print("⏩ [VLC] seekTo(\(positionMs)ms) — target=\(position)ms normalized=\(String(format: "%.4f", normalized)) duration=\(durationMs)ms VLC_state=\(currentState) isPlaying=\(playbackState.isPlaying)")
        print("⏩ [VLC] seekTo original URL → \(lastLoadedURL ?? "nil")")
        if let resolved = resolvedStreamURL, resolved != lastLoadedURL {
            print("⏩ [VLC] seekTo resolved CDN URL → \(resolved)")
        } else {
            print("⏩ [VLC] seekTo resolved CDN URL → (same as original / not yet probed)")
        }
        if skipBufferingUI {
            postSeekTargetMs = nil
            bufferedSeekInProgress = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.bufferedSeekInProgress = false
            }
        } else {
            bufferedSeekInProgress = false
            captureCurrentFrame()
            postSeekTargetMs = position
            isBuffering = true
        }

        // For file-download mode, always seek by setting VLC's normalized position.
        // VLC's HTTP access module issues a Range request to LocalSegmentServer.
        // If the target byte is far beyond what's downloaded, LocalSegmentServer fires
        // onSeekAheadRequested → handleSeekAhead → cancels the old download and starts a new
        // one from the target byte. VLC already has the codec/container state from the initial
        // playback, so it can play correctly from the new position without needing a full
        // media restart (which would require MKV/MP4 headers VLC no longer has).
        if streamFileDownloader != nil {
            mediaPlayer?.position = normalized
        } else {
            mediaPlayer?.seek(toMs: Int64(position))
        }
        print("⏩ [VLC] seekTo done — waiting for VLC delegate to confirm new position")
    }

    public func setVolume(_ volume: Float) {
        mediaPlayer?.audio?.volume = Int32(max(0, min(1, volume)) * 100)
        playbackState.volume = Double(volume)
    }

    public func getMediaInfo() -> MediaInfo {
        guard let player = mediaPlayer else {
            return MediaInfo(
                audioTracks: [],
                subtitleTracks: [],
                videoQualities: [],
                duration: nil,
                videoCodec: nil,
                audioCodec: nil
            )
        }

        let durationMs = Int64(player.media?.length.intValue ?? 0)
        let durationSeconds = durationMs > 0 ? Double(durationMs) / 1000.0 : nil

        
        
        
        // **Built from mpv's `track-list`, not from the VLCKit-shaped name/index arrays.**
        //
        // Those arrays are a projection that keeps only `displayName` — so `language` was hardcoded `nil`
        // on every track this returned, and had been since the engine swap. Nothing noticed while the
        // only consumer was the track picker, which shows `displayName` anyway. It stopped being
        // invisible the moment something tried to *match* on language: a remembered subtitle could never
        // find its track by language and fell through to comparing titles, which is why remembering
        // appeared not to work at all.
        //
        // `MPVTrackInfo` has carried `lang` all along. This reads it.
        let audioTracks = player.audioTracks.map { track in
            AudioTrack(
                id: track.id,
                // **mpv's raw title, not its `displayName`.** That property already falls back to the
                // language and then to `"Audio 2"`, so feeding it in here handed `TrackLabel` a language
                // code as if a human had written it — `FA - FA` — and handed `TrackPreferenceMatcher` a
                // title the user never chose.
                title: track.title ?? "",
                language: track.lang,
                codec: track.codec,
                channelCount: nil,
                sampleRate: nil,
                isDefault: track.selected == true,
                isSelected: track.selected == true
            )
        }

        let subtitleTracks = player.subtitleTracks.map { track in
            SubtitleTrack(
                id: track.id,
                // Raw, for the same reason as the audio track above.
                title: track.title ?? "",
                language: track.lang,
                codec: track.codec,
                isForced: false,
                isDefault: track.selected == true,
                isSelected: track.selected == true
            )
        }
        

        return MediaInfo(
            audioTracks: audioTracks,
            subtitleTracks: subtitleTracks,
            videoQualities: [],
            duration: durationSeconds,
            videoCodec: nil,
            audioCodec: nil
        )
    }

    public func selectAudioTrack(_ trackId: Int) {
        
        mediaPlayer?.currentAudioTrackIndex = Int32(trackId)
    }

    /// The remembered language, then the device's own, as `slang` takes it.
    ///
    /// A remembered *off* contributes nothing: `slang` only says which language to prefer if one is
    /// shown, and `sub-visibility=no` already keeps mpv from drawing anything. Leaving the device
    /// languages in place keeps a track demuxed, so the user's first tap on Subtitles is instant rather
    /// than a re-read.
    private func preferredSubtitleSlang() -> String? {
        guard let preferredSubtitle, !preferredSubtitle.off,
              let normalized = SubtitleLanguage.normalized(preferredSubtitle.language)
        else { return nil }

        var codes = SubtitleLanguage.variants(of: normalized)
        for fallback in MPVEngine.preselectedSubtitleLanguages.split(separator: ",").map(String.init)
        where !codes.contains(fallback) {
            codes.append(fallback)
        }
        return codes.joined(separator: ",")
    }

    /// Selects the remembered subtitle once this stream's real tracks are known.
    ///
    /// **One shot, and only before the user has spoken.** mpv publishes `track-list` again after every
    /// track change — including the one made here — so an unlatched version would re-assert the
    /// preference over whatever the user picked a moment ago.
    ///
    /// The three outcomes are Flutter's (`_maybeApplyPreferredSubtitle`,
    /// `player_page_platform.dart:1409-1453`): no preference leaves the stream as `slang` found it, a
    /// remembered *off* hides subtitles, and a preference whose language this stream does not carry shows
    /// **nothing** — a language the user did not choose is worse than none.
    @MainActor
    private func applyTrackPreferencesIfNeeded() {
        guard !hasAppliedTrackPreferences else { return }
        let tracks = getMediaInfo().subtitleTracks
        // mpv lists its pseudo entries from the start; wait for a real one or there is nothing to match.
        guard !tracks.isEmpty else { return }
        hasAppliedTrackPreferences = true

        applyPreferredAudio()

        guard let preferredSubtitle else { return }

        if preferredSubtitle.off {
            print("💬 [VLC] remembered: subtitles off")
            selectSubtitleTrack(nil)
            return
        }

        guard let match = preferredSubtitle.match(in: tracks) else {
            print("💬 [VLC] remembered subtitle absent from this stream — leaving subtitles off")
            selectSubtitleTrack(nil)
            return
        }

        guard !match.isSelected else {
            // `slang` already landed on it as the file opened, which is the whole point of setting it.
            print("💬 [VLC] remembered subtitle already selected by slang: \(match.displayName)")
            return
        }
        print("💬 [VLC] applying remembered subtitle: \(match.displayName)")
        selectSubtitleTrack(match.id)
    }

    /// Selects the remembered audio track, if this stream carries it.
    ///
    /// **No "off" and no fallback.** Audio has no off — a film with no sound is not a preference — and a
    /// stream that does not carry the remembered language keeps whatever mpv chose. That is the opposite
    /// of the subtitle rule above, and deliberately: silence is never the better answer, while no
    /// subtitle often is.
    @MainActor
    private func applyPreferredAudio() {
        guard let preferredAudio else { return }
        let tracks = getMediaInfo().audioTracks
        guard let match = preferredAudio.match(in: tracks) else {
            print("🔊 [VLC] remembered audio absent from this stream — keeping the default")
            return
        }
        guard !match.isSelected else {
            print("🔊 [VLC] remembered audio already selected: \(match.displayName)")
            return
        }
        print("🔊 [VLC] applying remembered audio: \(match.displayName)")
        selectAudioTrack(match.id)
    }

    public func selectSubtitleTrack(_ trackId: Int?) {
        guard let player = mediaPlayer else { return }

        guard let trackId else {
            player.currentVideoSubTitleIndex = -1
            selectedSubtitleId = nil
            return
        }

        
        player.currentVideoSubTitleIndex = Int32(trackId)
        selectedSubtitleId = trackId
    }
}



extension VLCPlayerWrapper {
    
    
    @MainActor
    private func handleVLCStateTransition(_ newState: MPVEngine.State, player: MPVEngine) {
        let elapsed = openingStartTime.map { String(format: "%.2f", Date().timeIntervalSince($0)) } ?? "?"

        // Any live state means the CURRENT media is the one talking — from
        // here on, stop/ended events are real and may schedule retries.
        // (This VLCKit build never delivers .opening/.playing on tvOS; the
        // first live state observed in practice is .buffering.)
        switch newState {
        case .opening, .buffering, .playing, .paused:
            hasSeenStateForCurrentMedia = true
        default:
            break
        }

        switch newState {
        case .opening:
            isBuffering = true
            bufferingStartTime = nil
            print("🔓 [VLC] OPENING — url=\(lastLoadedURL ?? "nil") (elapsed=\(elapsed)s)")
            startOpeningTimeoutMonitoring()

        case .buffering:
            if !bufferedSeekInProgress {
                isBuffering = true
            }
            if bufferingStartTime == nil { bufferingStartTime = Date() }
            print("⏳ [VLC] BUFFERING — pos=\(playbackState.position)ms isPlaying=\(player.isPlaying) (elapsed=\(elapsed)s) bufferedSeek=\(bufferedSeekInProgress)")
            // Actively playing = any previously scheduled retry is stale; if
            // it fired now it would kill a healthy stream (the 2s-loop bug).
            if player.isPlaying, pendingRetryTask != nil {
                print("🔁 [VLC] playback healthy (buffering+playing) — cancelling pending retry")
                pendingRetryTask?.cancel()
                pendingRetryTask = nil
                retryCount = 0
            }
            if player.isPlaying && !hasRestoredPosition,
               let sourceKey = lastSourceKey,
               let savedPosition = savedPositions[sourceKey] {
                hasRestoredPosition = true
                seekTo(positionMs: savedPosition)
            }

        case .playing:
            bufferedSeekInProgress = false
            isBuffering = false
            playbackState.isPlaying = true
            let bufElapsed = bufferingStartTime.map { String(format: "%.2f", Date().timeIntervalSince($0)) } ?? "?"
            print("▶️ [VLC] PLAYING — pos=\(playbackState.position)ms dur=\(playbackState.duration)ms (totalElapsed=\(elapsed)s bufferingPhase=\(bufElapsed)s)")
            stopOpeningTimeoutMonitoring()
            if !hasStartedPlayback { hasStartedPlayback = true }
            if pendingRetryTask != nil {
                print("🔁 [VLC] playback healthy (.playing) — cancelling pending retry")
                pendingRetryTask?.cancel()
                pendingRetryTask = nil
                retryCount = 0
            }
            if let media = currentMedia { checkMediaState(media) }
            startPlaybackTimeoutMonitoring()
            if let surface = videoSurface, let player = mediaPlayer {
                DispatchQueue.main.async { [weak self] in
                    guard let self, let surface = self.videoSurface, let player = self.mediaPlayer else { return }
                    player.drawable = surface
                }
            }
            if !hasRestoredPosition,
               let sourceKey = lastSourceKey,
               let savedPosition = savedPositions[sourceKey] {
                hasRestoredPosition = true
                seekTo(positionMs: savedPosition)
            }
            
            
            
            
            if restartPendingSeekMs != nil, firstFrameRendered {
                print("⏩ [VLC] restart pending seek (.playing fallback) — --start-time handled seek, clearing pending marker at pos=\(playbackState.position)ms")
                restartPendingSeekMs = nil
            }

            
            
            
            
            if pendingSubtitleRestoreId != nil || pendingAudioRestoreIndex != nil {
                let capturedSubId = pendingSubtitleRestoreId
                let capturedAudioIdx = pendingAudioRestoreIndex
                pendingSubtitleRestoreId = nil
                pendingAudioRestoreIndex = nil
                
                if let subtitleId = capturedSubId {
                    print("⏩ [VLC] restoring subtitle track id=\(subtitleId) after seek-restart")
                    selectSubtitleTrack(subtitleId)
                }
                if let audioIndex = capturedAudioIdx {
                    print("⏩ [VLC] restoring audio track index=\(audioIndex) after seek-restart")
                    mediaPlayer?.currentAudioTrackIndex = audioIndex
                }
            }

        case .stopped:
            isBuffering = false
            playbackState.isPlaying = false
            stopPlaybackTimeoutMonitoring()
            stopOpeningTimeoutMonitoring()
            handleStoppedStateForRetry(player: player, elapsed: elapsed)

        case .paused:
            isBuffering = false
            playbackState.isPlaying = false
            stopPlaybackTimeoutMonitoring()
            stopOpeningTimeoutMonitoring()
            print("⏸️ [VLC] PAUSED — pos=\(playbackState.position)ms (elapsed=\(elapsed)s)")

        case .error:
            let message = "VLC error for url=\(lastLoadedURL ?? "nil")"
            print("❌ [VLC] ERROR — \(message) (elapsed=\(elapsed)s)")
            stopPlaybackTimeoutMonitoring()
            stopOpeningTimeoutMonitoring()
            
            // File downloader: don't retry with prepare() — keep download running and try resume on same file.
            if streamFileDownloader != nil {
                pendingRetryTask?.cancel()
                pendingRetryTask = nil
                hasStartedPlayback = true
                let posMs = max(0, min(playbackState.position, Int64(Int32.max)))
                print("🛑 [VLC] ERROR (file-download) — resuming from \(posMs)ms (download continues)")
                player.seek(toMs: Int64(posMs))
                player.play()
                return
            }
            
            player.stop()
            isBuffering = false
            playbackState.isPlaying = false

            
            
            if !hasStartedPlayback, let failingUrl = lastLoadedURL,
               restartPendingSeekMs == nil {
                if retryCount < maxRetryCount {
                    retryCount += 1
                    let delay: Double = 3.0
                    print("🔁 [VLC] Retrying (\(retryCount)/\(maxRetryCount)) in \(delay)s after .error — url=\(failingUrl)")
                    let savedUrl = failingUrl
                    let savedStartMs = lastStartPositionMs
                    let savedSourceURL = lastRawSourceURL
                    pendingRetryTask?.cancel()
                    pendingRetryTask = Task { @MainActor [weak self] in
                        guard let self else { return }
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        guard !Task.isCancelled else { return }
                        print("🔁 [VLC] Retry \(self.retryCount) firing — url=\(savedUrl)")
                        try? await self.prepare(url: savedUrl, sourceURL: savedSourceURL, startPositionMs: savedStartMs)
                    }
                } else {
                    print("❌ [VLC] All \(maxRetryCount) retries exhausted (.error) — showing error for url=\(failingUrl)")
                    pendingRetryTask?.cancel()
                    pendingRetryTask = nil
                    error = .source(message)
                    errorMessage = createUserFriendlyErrorMessage(from: message)
                    showErrorModal = true
                }
            } else {
                
                pendingRetryTask?.cancel()
                pendingRetryTask = nil
                error = .source(message)
                errorMessage = createUserFriendlyErrorMessage(from: message)
                showErrorModal = true
            }

        @unknown default:
            if newState.rawValue == 7 {
                // VLCMediaPlayerStateEnded – stream ended (e.g. proxy closed after one range). Treat like stopped so retry runs.
                isBuffering = false
                playbackState.isPlaying = false
                stopPlaybackTimeoutMonitoring()
                stopOpeningTimeoutMonitoring()
                print("🔄 [VLC] ENDED (state 7) — treating as stopped for retry (elapsed=\(elapsed)s)")
                handleStoppedStateForRetry(player: player, elapsed: elapsed)
            } else if newState.rawValue == 3 {
                // VLCMediaPlayerStatePlaying (some frameworks report as unknown). Treat as playing so UI and monitoring update.
                isBuffering = false
                playbackState.isPlaying = true
                hasSeenStateForCurrentMedia = true
                stopOpeningTimeoutMonitoring()
                if !hasStartedPlayback { hasStartedPlayback = true }
                if pendingRetryTask != nil {
                    print("🔁 [VLC] playback healthy (playing/raw3) — cancelling pending retry")
                    pendingRetryTask?.cancel()
                    pendingRetryTask = nil
                    retryCount = 0
                }
                startPlaybackTimeoutMonitoring()
            } else {
                print("🔄 [VLC] UNKNOWN STATE \(newState.rawValue) (elapsed=\(elapsed)s)")
            }
        }
    }

    private func handleStoppedStateForRetry(player: MPVEngine, elapsed: String) {
        if proxySessionHandle != nil {
            pendingRetryTask?.cancel()
            pendingRetryTask = nil
            let now = Date()
            let minInterval: TimeInterval = 2.0
            if let last = lastProxyResumeTime, now.timeIntervalSince(last) < minInterval {
                return
            }
            lastProxyResumeTime = now
            let posMs = max(0, min(playbackState.position, Int64(Int32.max)))
            print("🛑 [VLC] STOPPED (proxy) — resuming from \(posMs)ms so proxy can fetch from current byte")
            player.seek(toMs: Int64(posMs))
            player.play()
            return
        }

        // File downloader: don't retry with prepare() (that would cancel the download). Keep downloading and try resuming VLC on the same file.
        if streamFileDownloader != nil {
            // currentMedia == nil means we're waiting for the initial 15 MB download threshold.
            // stopInternal() → mediaPlayer.stop() queues a STOPPED notification that arrives after
            // streamFileDownloader is already assigned. Calling play() here would trigger another
            // STOPPED on a media-less player → loop. startPlaybackWhenDownloaderReady() will
            // start VLC when enough data is available.
            if currentMedia == nil {
                print("🛑 [VLC] STOPPED (file-download) — waiting for download threshold, ignoring")
                return
            }
            // Seek-ahead in progress — LocalSegmentServer's GCDWebServer thread is blocked on a
            // semaphore waiting for the new download to reach 1 MB. Calling play() here would
            // reset VLC's position and trigger another bytes=0- request; LocalSegmentServer now
            // has activeBaseOffset=seekByte, so fileStart = 0 - seekByte < 0 → backward-seek
            // callback fires again → cascading cancel/restart loop. Wait for deliverSeekAheadResume
            // to signal the semaphore; the server serves data to VLC's existing Range request.
            if pendingSeekAheadResume != nil {
                print("🛑 [VLC] STOPPED (file-download, seek-ahead in progress) — waiting for new download, ignoring")
                return
            }
            pendingRetryTask?.cancel()
            pendingRetryTask = nil
            let now = Date()
            let minInterval: TimeInterval = 2.0
            if let last = lastProxyResumeTime, now.timeIntervalSince(last) < minInterval {
                return
            }
            lastProxyResumeTime = now
            hasStartedPlayback = true
            // Don't set player.time here — it would send bytes=posMs- to LocalSegmentServer.
            // If activeBaseOffset != 0 (after a seek-ahead), that byte position maps to a
            // different file offset and could trigger a spurious backward-seek restart.
            // VLC resumes from its last known HTTP position when play() is called with no time change.
            print("🛑 [VLC] STOPPED (file-download) — calling play() to resume (download continues)")
            player.play()
            return
        }

        // Stale stop from the PREVIOUS media: prepare() stops the old player,
        // and that queued STOPPED lands after the new session's bookkeeping is
        // in place (elapsed=0.00s). Scheduling a retry from it plants a timer
        // that fires 3s later and kills the new, healthy playback (the
        // "plays 2s then restarts forever" loop). The 15s opening watchdog
        // still covers media that never reports any state at all.
        if !hasSeenStateForCurrentMedia {
            print("🛑 [VLC] STOPPED (stale — new media has not reported a state yet) — ignoring")
            return
        }

        print("🛑 [VLC] STOPPED — hasStartedPlayback=\(hasStartedPlayback) retry=\(retryCount)/\(maxRetryCount) url=\(lastLoadedURL ?? "nil") (elapsed=\(elapsed)s)")

        if detected458Error && !hasStartedPlayback {
            pendingRetryTask?.cancel()
            pendingRetryTask = nil
            showError458Modal = true
            error = .source("Server returned 458 (playlist may be expired or credentials invalid).")
            mediaPlayer?.stop()
        } else if !hasStartedPlayback, error == nil, let failingUrl = lastLoadedURL,
                  restartPendingSeekMs == nil {
            if pendingRetryTask != nil {
                print("🛑 [VLC] STOPPED after .error — retry already scheduled, skipping duplicate")
                return
            }
            if retryCount < maxRetryCount {
                retryCount += 1
                let delay: Double = 3.0
                print("🔁 [VLC] Retrying (\(retryCount)/\(maxRetryCount)) in \(delay)s — url=\(failingUrl)")
                let savedUrl = failingUrl
                let savedStartMs = lastStartPositionMs
                let savedSourceURL = lastRawSourceURL
                pendingRetryTask?.cancel()
                pendingRetryTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    print("🔁 [VLC] Retry \(self.retryCount) firing — url=\(savedUrl)")
                    try? await self.prepare(url: savedUrl, sourceURL: savedSourceURL, startPositionMs: savedStartMs)
                }
            } else {
                print("❌ [VLC] All \(maxRetryCount) retries exhausted — showing error for url=\(failingUrl)")
                pendingRetryTask?.cancel()
                pendingRetryTask = nil
                let message = "Playback failed after \(maxRetryCount) retries for url=\(failingUrl)."
                error = .source(message)
                errorMessage = createUserFriendlyErrorMessage(from: message)
                showErrorModal = true
            }
        }
    }

    nonisolated public func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            guard let self, let player = self.mediaPlayer else { return }
            
            
            
            self.updatePlaybackState(player)
        }
    }

    nonisolated public func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            guard let self, let player = self.mediaPlayer else { return }
            if !self.firstFrameRendered && player.time.intValue > 0 {
                let elapsedSinceOpen = self.openingStartTime.map { Date().timeIntervalSince($0) } ?? 1.0
                if self.restartPendingSeekMs != nil && elapsedSinceOpen < 0.3 {
                    print("🖼️ [VLC] Skipping stale firstFrame callback — pos=\(player.time.intValue)ms elapsed=\(String(format: "%.3f", elapsedSinceOpen))s (restart pending, old stream)")
                    self.updatePlaybackState(player)
                    return
                }

                self.firstFrameRendered = true
                self.isBuffering = false
                self.lastRenderedFrame = nil
                
                
                
                if !self.hasStartedPlayback { self.hasStartedPlayback = true }
                let elapsed = self.openingStartTime.map { String(format: "%.2f", Date().timeIntervalSince($0)) } ?? "?"
                print("🖼️ [VLC] First frame rendered — pos=\(player.time.intValue)ms (elapsed since opening=\(elapsed)s)")

                // A rendered frame is the strongest health signal — kill any
                // scheduled retry so it can't fire and restart a live stream.
                if self.pendingRetryTask != nil {
                    print("🔁 [VLC] playback healthy (first frame) — cancelling pending retry")
                    self.pendingRetryTask?.cancel()
                    self.pendingRetryTask = nil
                    self.retryCount = 0
                }

                
                
                
                
                
                
                if let pendingMs = self.restartPendingSeekMs {
                    self.restartPendingSeekMs = nil
                    let currentPos = Int64(player.time.intValue)
                    
                    
                    let isAtTarget = abs(currentPos - pendingMs) <= 120_000
                    if isAtTarget {
                        
                        print("⏩ [VLC] restart seek (firstFrame) — ✅ --start-time succeeded: pos=\(currentPos)ms ≈ target=\(pendingMs)ms")
                        if !player.isPlaying {
                            player.play()
                            self.playbackState.isPlaying = true
                        }
                    } else {
                        
                        
                        
                        print("⏩ [VLC] restart seek (firstFrame) — ⚠️ --start-time missed: pos=\(currentPos)ms vs target=\(pendingMs)ms, falling back to pause→seekTo→resume")
                        player.pause()
                        self.seekTo(positionMs: pendingMs)
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            try? await Task.sleep(nanoseconds: 800_000_000)
                            print("⏩ [VLC] restart seek (fallback) — resuming play at pos=\(self.playbackState.position)ms")
                            self.mediaPlayer?.play()
                            self.playbackState.isPlaying = true
                        }
                    }
                }
            }
            self.updatePlaybackState(player)
        }
    }

    


    /// The engine, created once and attached to whatever surface the view has by then.
    ///
    /// **`drawable` became a layer.** VLCKit took a `UIView` and drew into it; mpv takes a `CAMetalLayer`
    /// as `wid` before `mpv_initialize`, so the surface is adopted by adding the engine's layer as a
    /// sublayer of the view the representable hands over. Everything else in this file is unchanged: the
    /// caching proxy, the downloader, the seek-ahead restart and the retry ladder never spoke to the
    /// player, only to the bytes.
    @MainActor
    private func ensurePlayer() -> MPVEngine {
        if let player = mediaPlayer {
            attachLayerIfNeeded(player)
            return player
        }

        let player = MPVEngine()
        player.onStateChange = { [weak self] state in
            guard let self, let current = self.mediaPlayer else { return }
            self.handleVLCStateTransition(state, player: current)
        }
        // The shipped first-frame / progress logic lives in what used to be the delegate callback, so
        // the engine's tick is routed straight into it rather than duplicated.
        player.onTimeChange = { [weak self] _ in
            self?.mediaPlayerTimeChanged(Notification(name: .init("mpvTimeChanged")))
        }
        player.onTracksChange = { [weak self] in
            self?.applyTrackPreferencesIfNeeded()
        }
        // Read at `mpv_initialize`, i.e. inside `start()` below — so it has to be set now, not when a
        // file loads.
        player.preferredSubtitleLanguage = preferredSubtitleSlang()
        player.onLog = { [weak self] prefix, text in
            // **Printed as well as classified.** `handleVLCLogMessage` only looks for a handful of VLC
            // phrases (458, "can't be opened") and silently drops everything else — which is why mpv
            // appeared mute for an entire debugging session while it was in fact reporting normally.
            print("[mpv] \(prefix): \(text)")
            self?.handleVLCLogMessage("[\(prefix)] \(text)", level: 0)
        }
        player.start()
        mediaPlayer = player
        attachLayerIfNeeded(player)
        return player
    }

    /// mpv's layer follows the surface the SwiftUI representable owns.
    @MainActor
    private func attachLayerIfNeeded(_ player: MPVEngine) {
        guard let surface = videoSurface else { return }
        let layer = player.videoLayer
        guard layer.superlayer !== surface.layer else {
            layer.frame = surface.bounds
            return
        }
        layer.frame = surface.bounds
        layer.contentsScale = UIScreen.main.nativeScale
        layer.framebufferOnly = true
        layer.backgroundColor = UIColor.black.cgColor
        surface.layer.addSublayer(layer)
    }

    
    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.mediaPlayer else { return }
                self.updatePlaybackState(player)
            }
        }
    }
    
    
    
    private func startPlaybackTimeoutMonitoring() {
        stopPlaybackTimeoutMonitoring()
        lastPositionCheck = playbackState.position
        stuckPlaybackStartTime = Date()
        seekRecoveryAttempted = false

        print("⏱️ [VLC][STUCK] watchdog STARTED — lastPositionCheck=\(lastPositionCheck)ms")
        
        
        playbackTimeoutTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.mediaPlayer else { return }
                self.checkPlaybackProgress(player)
            }
        }
    }
    
    
    private func stopPlaybackTimeoutMonitoring() {
        if playbackTimeoutTimer != nil {
            print("⏱️ [VLC][STUCK] watchdog STOPPED — was at lastPositionCheck=\(lastPositionCheck)ms")
        }
        playbackTimeoutTimer?.invalidate()
        playbackTimeoutTimer = nil
        stuckPlaybackStartTime = nil
        lastPositionCheck = 0
        seekRecoveryAttempted = false
    }

    
    
    private func startOpeningTimeoutMonitoring() {
        stopOpeningTimeoutMonitoring()
        openingStartTime = Date()

        

        
        openingTimeoutTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.checkOpeningTimeout()
            }
        }
    }

    
    private func stopOpeningTimeoutMonitoring() {
        openingTimeoutTimer?.invalidate()
        openingTimeoutTimer = nil
        openingStartTime = nil
    }

    
    @MainActor
    private func checkOpeningTimeout() {
        guard let player = mediaPlayer else { return }
        let state = player.state

        
        if (state == .opening || state == .buffering) && !hasStartedPlayback {
            
            

            
            stopOpeningTimeoutMonitoring()

            
            player.stop()
            isBuffering = false
            playbackState.isPlaying = false

            
            pendingRetryTask?.cancel()
            pendingRetryTask = nil
            let failingUrl = lastLoadedURL ?? "unknown"
            let message = "Failed to open video after 15 seconds. The server may be rejecting the request (HTTP 405/403) or the media cannot be accessed. URL: \(failingUrl)"
            error = .source(message)

            let userMessage = createUserFriendlyErrorMessage(from: message)
            errorMessage = userMessage
            showErrorModal = true
            
        }
    }
    
    
    @MainActor
    private func checkPlaybackProgress(_ player: MPVEngine) {
        let currentPosition: Int64 = playbackState.position
        let isPlaying = player.isPlaying && playbackState.isPlaying
        let vlcState = String(describing: player.state)

        // A seek in flight legitimately freezes the position while VLC buffers
        // (or, for MKV without cues, linearly scans) toward the target — that can
        // take well over 16 s on slow IPTV. Escalating here would either restart
        // the scan from scratch (seekByRestart) or kill a working seek, so keep
        // the watchdog dormant until the seek completes and re-arms it.
        if postSeekTargetMs != nil {
            stuckPlaybackStartTime = Date()
            return
        }

        if isPlaying && currentPosition == lastPositionCheck {
            if let stuckStart = stuckPlaybackStartTime {
                let stuckDuration = Date().timeIntervalSince(stuckStart)

                print("🔎 [VLC][STUCK] pos=\(currentPosition)ms stuck for \(String(format: "%.1f", stuckDuration))s | VLC state=\(vlcState) isBuffering=\(isBuffering)")

                if stuckDuration > 16.0 {

                    print("❌ [VLC][STUCK] KILLING PLAYBACK — pos=\(currentPosition)ms stuck \(Int(stuckDuration))s after recovery attempt | state=\(vlcState)")
                    stopPlaybackTimeoutMonitoring()
                    pendingRetryTask?.cancel()
                    pendingRetryTask = nil
                    player.stop()
                    isBuffering = false
                    playbackState.isPlaying = false
                    let failingUrl = lastLoadedURL ?? "unknown"
                    let message = "Playback failed - the video cannot be played. URL: \(failingUrl)"
                    error = .source(message)
                    let userMessage = createUserFriendlyErrorMessage(from: message)
                    errorMessage = userMessage
                    showErrorModal = true
                    print("❌ [VLC][STUCK] showErrorModal=\(showErrorModal)")
                } else if stuckDuration > 8.0 && !seekRecoveryAttempted {



                    seekRecoveryAttempted = true
                    // Use the timeline position for recovery seek (not the raw segment-file position).
                    let recoveryTarget = playbackState.position
                    print("⚠️ [VLC][STUCK] stuck 8s — triggering CDN URL refresh + restart seek to \(recoveryTarget)ms")
                    seekByRestart(positionMs: recoveryTarget)

                    stuckPlaybackStartTime = Date()
                } else {
                    print("⏱️ [VLC][STUCK] still waiting... \(String(format: "%.1f", stuckDuration))s | state=\(vlcState) recoveryAttempted=\(seekRecoveryAttempted)")
                }
            }
        } else {

            if currentPosition > lastPositionCheck {
                lastPositionCheck = currentPosition
                stuckPlaybackStartTime = Date()
            }
        }
    }

    @MainActor
    private func updatePlaybackState(_ player: MPVEngine) {
        
        
        
        let currentVLCState = player.state.rawValue
        if currentVLCState != lastObservedVLCState {
            lastObservedVLCState = Int32(currentVLCState)
            handleVLCStateTransition(player.state, player: player)
        }

        let positionMs = max(Int64(player.time.intValue), 0)
        let rawDurationMs = Int64(player.media?.length.intValue ?? 0)
        let durationMs = rawDurationMs > 0 ? rawDurationMs : playbackState.duration


        var newState = playbackState
        newState.position = positionMs
        newState.duration = durationMs
        newState.state = String(describing: player.state)
        newState.isPlaying = player.isPlaying

        // Compute buffered range from downloader byte progress.
        if let downloader = streamFileDownloader, durationMs > 0 {
            let totalBytes = downloader.totalSizeBytes ?? lastKnownTotalBytesForEstimate ?? 0
            if totalBytes > 0 {
                let endByte = downloader.startOffset + downloader.downloadedByteCount
                let startMs = Int64((Double(downloader.startOffset) / Double(totalBytes)) * Double(durationMs))
                let endMs   = min(Int64((Double(endByte) / Double(totalBytes)) * Double(durationMs)), durationMs)
                newState.bufferedRanges = endMs > startMs ? [startMs...endMs] : []
            } else {
                newState.bufferedRanges = []
            }
        } else {
            newState.bufferedRanges = []
        }

        playbackState = newState

        if let target = postSeekTargetMs, positionMs > target {
            postSeekTargetMs = nil
            isBuffering = false
            print("✅ [VLC] Post-seek buffering cleared — pos=\(positionMs)ms passed target=\(target)ms")
        }
        
    }

    

    
    
    
    @MainActor
    private func captureCurrentFrame() {
        guard let surface = videoSurface, !surface.bounds.isEmpty,
              surface.bounds.width > 0, surface.bounds.height > 0 else { return }
        let size = surface.bounds.size
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            surface.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
        }
        lastRenderedFrame = image
    }

    @MainActor
    private func disableVLCSubtitles(on player: MPVEngine?) {
        guard let player else { return }
        player.currentVideoSubTitleIndex = -1
    }

    @MainActor
    private func isSubtitleSelected(on player: MPVEngine) -> Bool {
        return (player.currentVideoSubTitleIndex) >= 0
    }

    
    
    
    
    @MainActor
    private func checkMediaState(_ media: MPVMedia) {
        guard let player = mediaPlayer else { return }
        let state = player.state
        let stateString = String(describing: state)
        
        
        
        
        if state == .error {
            let url = media.url.absoluteString
            
            
            
            
            if !showErrorModal {
                pendingRetryTask?.cancel()
                pendingRetryTask = nil
                let message = "Media access failed for url=\(url). The server may be rejecting the request (HTTP 405/403) or the media cannot be opened."
                error = .source(message)

                let userMessage = createUserFriendlyErrorMessage(from: message)
                errorMessage = userMessage
                showErrorModal = true
                
                
                player.stop()
                isBuffering = false
                playbackState.isPlaying = false
                
                
            }
        }
    }
    
    
    @MainActor
    private func observeMediaState(_ media: MPVMedia) {
        
        checkMediaState(media)
        
        
        
    }
    
    
    
    @MainActor
    private func createUserFriendlyErrorMessage(from technicalMessage: String) -> String {
        let lowercased = technicalMessage.lowercased()
        
        
        if lowercased.contains("405") || lowercased.contains("method not allowed") {
            return "The video server returned an error (405 Method Not Allowed). The video may not be available or the server may be rejecting the request. Please try a different server or check your connection."
        }
        
        if lowercased.contains("can't be opened") || lowercased.contains("unable to open") || lowercased.contains("can't open") {
            return "Unable to open the video. The file may be corrupted, unavailable, or the server may be blocking access. Please try a different server or check your connection."
        }
        
        if lowercased.contains("http") && (lowercased.contains("error") || lowercased.contains("failed")) {
            return "The selected source of this movie is not responding.Try switching to another source from the Details page."
        }
        
        if lowercased.contains("blocked") || lowercased.contains("credentials") || lowercased.contains("invalid") {
            return "The video cannot be played. Your credentials may be invalid or the stream may be blocked. Please try a different server."
        }
        
        
        return "The video cannot be played. This may be due to a network issue, server error, or the video may be unavailable. Please try again or select a different server."
    }

    @MainActor
    private func prepareDiskCacheDirectory() -> String? {
        let fileManager = FileManager.default

        
        let candidates: [URL?] = [
            
            fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first,
            
            fileManager.temporaryDirectory as URL?
        ].compactMap { $0?.appendingPathComponent("vlc-cache", isDirectory: true) }

        for candidate in candidates {
            guard let url = candidate else { continue }

            do {
                
                try fileManager.createDirectory(at: url, withIntermediateDirectories: true)

                
                let testFile = url.appendingPathComponent(".test")
                try Data().write(to: testFile)
                try fileManager.removeItem(at: testFile)

                
                return url.path
            } catch {
                
            }
        }

        
        return nil
    }

    private func removeAllPlaybackTempFilesInCache() {
        guard let path = diskCacheDirectory else { return }
        let url = URL(fileURLWithPath: path)
        guard let contents = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else { return }
        for item in contents where item.lastPathComponent.hasPrefix("playback-") && item.lastPathComponent.hasSuffix(".tmp") {
            try? FileManager.default.removeItem(at: item)
        }
    }
    
    private func computeCacheWindowMs(using diskCachePath: String?) -> Int64 {
        let base: Int64 = 30_000
        guard let path = diskCachePath else { return base }
        let url = URL(fileURLWithPath: path)






        return base
    }
    
    
    @MainActor
    func handleVLCLogMessage(_ message: String, level: Int) {
        let lower = message.lowercased()
        if lower.contains("http 458") || lower.contains("http/1.1 458") || lower.contains(" 458 ") {
            self.notify458Error()
            if self.errorMessage == nil {
                self.errorMessage = "The server returned 458 (rate limited / expired token). Try again or switch server."
            }
            return
        }
        if lower.contains("can't be opened") || lower.contains("unable to open") || lower.contains("can't open") {
            let userMessage = self.createUserFriendlyErrorMessage(from: message)
            if self.errorMessage == nil {
                self.errorMessage = userMessage
            }
        }
    }
}

