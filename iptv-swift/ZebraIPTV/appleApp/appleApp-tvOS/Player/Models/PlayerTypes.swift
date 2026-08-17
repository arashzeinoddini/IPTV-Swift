import Foundation


public struct PlaybackState {
    public var isPlaying: Bool = false
    public var position: Int64 = 0
    public var duration: Int64 = 0
    public var volume: Double = 1.0
    public var state: String = "idle"
    public var bufferedRanges: [ClosedRange<Int64>] = []

    public init() {}
}

public enum VideoFormat: String {
    case mp4
    case hls
    case mkv
    case avi
    case mov
}

public enum PlayerError: Error {
    case network(String)
    case source(String)
    case unknown(String)
}

extension PlayerError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .network(let message):
            return "Network error: \(message)"
        case .source(let message):
            return "Source error: \(message)"
        case .unknown(let message):
            return "Unknown error: \(message)"
        }
    }
}



/// The round buttons on the controls row, **in drawn order** — see `VLCMetaButtons`.
///
/// ⚠️ There is a second, identical `MetaButton` in `VLCPlayerTypes.swift` that no target compiles. Both
/// are kept in step so the dead one cannot become a trap for whoever revives it.
public enum MetaButton: Hashable {
    /// Only present for a series that has a next episode.
    case nextEpisode
    case subtitle
    case audio

    /// **The row, in drawn order — the one list.**
    ///
    /// There were two, and they disagreed the moment a third button appeared: `VLCMetaButtons` drew
    /// next / subtitle / audio while the wrapper's own copy still said audio / subtitle. Up from the
    /// seek bar therefore aimed at a button that was no longer first, and focus visibly landed on one
    /// button and moved to another. Left and Right walk this list too, so a list ordered differently
    /// from the row moves focus the wrong way by construction.
    static func row(hasNextEpisode: Bool) -> [MetaButton] {
        (hasNextEpisode ? [.nextEpisode] : []) + [.subtitle, .audio]
    }
}

public enum MetaPopupType {
    case audio
    case subtitle
}

public enum PlaybackSourceMode {
    case streaming
    case localFile
    case unknown
}

// MARK: - The mpv engine, wearing VLCKit's shape

import UIKit
import QuartzCore
import Libmpv

/// **Why a shim and not a rewrite.**
///
/// `VLCPlayerWrapper` is ~2,000 lines, and almost none of it is about VLC: it is the caching-proxy
/// orchestration (`ZebraProxyCacheCore`, `StreamFileDownloader`, `LocalSegmentServer`), the seek-ahead
/// restart, the provider-458 handling and the retry ladder. Only about fifteen call sites actually touch
/// VLCKit. Rewriting the file to move engines would have put all of that logic at risk to change the
/// fifteen.
///
/// So the engine changed shape instead: this type answers the same messages `VLCMediaPlayer` answered —
/// `play()`, `pause()`, `state`, `time`, `position`, the track lists — and drives libmpv underneath. The
/// caching layers do not know the difference, because they never spoke to the player at all: they serve
/// bytes over `http://127.0.0.1`, and mpv opens an HTTP URL exactly as VLC did.
///
/// ## Why the engine had to change at all
///
/// VLC composites subtitles into the video frame and TVVLCKit exposes neither the cue text nor the
/// margin, so the subtitle could not be moved or restyled — which is what the owner asked for. mpv
/// publishes the current line as `sub-text`.
///
/// ## Why VLCKit had to *go*, not just step aside
///
/// Both libraries embed FFmpeg — TVVLCKit exports 768 of its symbols. Native linking has one global
/// namespace, so mpv's calls bound to VLC's copy: `avcodec 58.134.100 from TVVLCKit`, four major versions
/// below the `62.28.102` mpv was built against. `mpv_initialize` died there every time, taking the app
/// off screen with no crash report. They cannot share a process.
@MainActor
final class MPVEngine {
    // MARK: State, in VLCKit's vocabulary

    /// `Int`-raw so the existing logging in `VLCPlayerWrapper`, which prints `state.rawValue`, keeps
    /// working. The numbers are VLCKit's own, so old logs and new ones read the same.
    enum State: Int {
        case opening = 2, buffering = 3, playing = 4, paused = 5, stopped = 6, error = 7
    }

    private(set) var state: State = .stopped
    var isPlaying: Bool { state == .playing }

    /// `VLCMediaPlayer.time` — read as `.intValue` milliseconds throughout the shipped file.
    var time: MPVTime { MPVTime(intValue: Int32(clamping: Int64(currentSeconds * 1000))) }

    /// Milliseconds. Settable, like `VLCMediaPlayer.time`, and a write seeks.
    var timeMs: Int64 {
        get { Int64(currentSeconds * 1000) }
        set { seek(toMs: newValue) }
    }

    /// 0…1, like `VLCMediaPlayer.position` — and writable, because that is how the shipped seek path
    /// scrubs.
    var position: Float {
        get {
            guard durationSeconds > 0 else { return 0 }
            return Float(min(max(currentSeconds / durationSeconds, 0), 1))
        }
        set {
            guard durationSeconds > 0 else { return }
            seek(toMs: Int64(Double(min(max(newValue, 0), 1)) * durationSeconds * 1000))
        }
    }

    /// `VLCMediaPlayer.audio`, which the shipped code reaches through to set volume.
    var audio: MPVAudioControl? { MPVAudioControl(engine: self) }

    /// `VLCMediaPlayer.drawable`. Assigning a `UIView` adopts it as the render surface.
    var drawable: Any? {
        get { videoLayer.superlayer?.delegate }
        set {
            guard let view = newValue as? UIView else { return }
            videoLayer.frame = view.bounds
            videoLayer.contentsScale = UIScreen.main.nativeScale
            videoLayer.framebufferOnly = true
            videoLayer.backgroundColor = UIColor.black.cgColor
            if videoLayer.superlayer !== view.layer { view.layer.addSublayer(videoLayer) }
        }
    }

    // MARK: Track lists, in VLCKit's shape
    //
    // VLCKit answered parallel arrays of names and indexes; mpv answers a `track-list`. The arrays are
    // projected from it so the track modal and its selection logic are untouched.

    var audioTrackNames: [Any] { audioTracks.map { $0.displayName } }
    var audioTrackIndexes: [Any] { audioTracks.map { NSNumber(value: $0.id) } }
    var videoSubTitlesNames: [Any] { subtitleTracks.map { $0.displayName } }
    var videoSubTitlesIndexes: [Any] { subtitleTracks.map { NSNumber(value: $0.id) } }

    /// `-1` is VLCKit's "none", and the shipped code compares against it.
    var currentAudioTrackIndex: Int32 {
        get { Int32(audioTracks.first(where: { $0.selected == true })?.id ?? -1) }
        set { if newValue >= 0 { selectAudioTrack(id: Int(newValue)) } }
    }

    var currentVideoSubTitleIndex: Int32 {
        get { Int32(subtitleTracks.first(where: { $0.selected == true })?.id ?? -1) }
        set { selectSubtitleTrack(id: newValue >= 0 ? Int(newValue) : nil) }
    }

    private(set) var currentSeconds: Double = 0
    private(set) var durationSeconds: Double = 0

    /// The current subtitle line. **The reason for all of this** — VLCKit had no equivalent.
    private(set) var subtitleText: String = ""

    private(set) var audioTracks: [MPVTrackInfo] = []
    private(set) var subtitleTracks: [MPVTrackInfo] = []
    /// The byte the demuxer will read next. Half of the calibration pair — see `demuxerCacheEndSeconds`.
    private(set) var streamBytePosition: Int64 = 0
    /// ⚠️ **Absolute timestamp of the last buffered packet, not "seconds buffered ahead".** That is
    /// `demuxer-cache-duration`, and confusing the two puts anchors at roughly twice the real time — the
    /// Flutter player records exactly that mistake and its symptom: a coverage bar that stretches to
    /// near-full within seconds of a mid-film resume, then snaps about on every seek as correct anchors
    /// evict the poisoned ones (`mediakit_impl.dart:568-572`).
    private(set) var demuxerCacheEndSeconds: Double = 0

    private(set) var videoCodec: String?
    private(set) var audioCodec: String?

    /// Called on the main actor whenever `state` changes — the shim's answer to
    /// `mediaPlayerStateChanged(_:)`.
    var onStateChange: ((State) -> Void)?
    /// Answers `mediaPlayerTimeChanged(_:)`.
    var onTimeChange: ((Int64) -> Void)?
    var onLog: ((String, String) -> Void)?
    /// mpv published a new `track-list`. Flutter's `tracksStream`, and the hook the remembered-subtitle
    /// auto-apply hangs off — the track list is not known until the file is open, so there is no earlier
    /// moment at which a preference could be matched against real tracks.
    var onTracksChange: (() -> Void)?

    // MARK: Internals

    /// Comma-separated language codes to put ahead of the device's own in `slang`, or `nil`.
    ///
    /// Must be set before the engine starts — `slang` is read at `mpv_initialize`. Set from
    /// `VLCPlayerWrapper` out of the remembered preference for the title about to play.
    var preferredSubtitleLanguage: String?

    private var handle: OpaquePointer?
    private let events = DispatchQueue(label: "com.zebraiptv.mpv.engine.events")
    private var isPumping = false
    /// True between `loadfile` and `MPV_EVENT_FILE_LOADED` — see `load(url:startPositionMs:)`.
    private var isLoading = false
    /// True only between `MPV_EVENT_FILE_LOADED` and the next load or stop.
    ///
    /// ⚠️ **Every state report is gated on this.** mpv is a running process from `mpv_initialize`
    /// onwards, with `pause=no` and an idle core, and it publishes that — so the engine announced
    /// `.playing` before a single byte had been asked for. The shipped retry ladder reads those
    /// transitions, and a `PLAYING` on an empty core followed by anything else is read as playback dying
    /// on arrival: `STOPPED — hasStartedPlayback=false` → `Retrying (1/10)`, for ever, on a stream the
    /// proxy had opened perfectly. VLCKit had no idle state to leak, so there was nothing to model this
    /// on.
    private var hasFile = false
    private var isPausedByUser = false
    private var isWaitingForCache = false

    /// mpv's own words for the last failure, for the error modal.
    private(set) var lastError: String?

    /// The layer mpv draws into. Handed over as `wid` **before** `mpv_initialize`, which is the one
    /// ordering rule that cannot be relaxed: mpv reads it while bringing the video output up, so setting
    /// it afterwards leaves a permanently black screen.
    let videoLayer = MPVEngineLayer()

    // MARK: Lifecycle

    func start() {
        guard handle == nil else { return }
        guard let handle = mpv_create() else {
            report(.error)
            return
        }
        self.handle = handle

        // **`warn`, and `v` when something needs finding.** Verbose prints every seek, every cached
        // range and the whole Vulkan device dump — hundreds of lines a minute, which is unreadable during
        // normal use but is what found the `loadfile` argument bug in a single run.
        //
        // ⚠️ Whatever the level, this must reach a `print`. Routing it only into `handleVLCLogMessage`
        // made mpv appear mute for an entire debugging session: that function matches a handful of VLC
        // phrases and drops the rest.
        mpv_request_log_messages(handle, "warn")

        var layerPointer = Unmanaged.passUnretained(videoLayer).toOpaque()
        mpv_set_option(handle, "wid", MPV_FORMAT_INT64, &layerPointer)

        for (key, value) in Self.options {
            mpv_set_option_string(handle, key, value)
        }

        // **`slang` before `mpv_initialize`, which is why this is set here and not when the file loads.**
        //
        // A language named in `slang` is selected as the file opens, at no cost. Choosing the same track
        // afterwards by writing `sid` makes mpv flush its demuxer cache and re-read from the playhead (a
        // refresh seek; no option prevents it, mpv#7780/#8422) — the stall that showed as a black frame.
        // So the remembered language is put in front of the device's own, and the switch that follows is
        // usually a no-op that only reconciles bookkeeping. Flutter does exactly this
        // (`_slangForPreferredSubtitle`, `player_page_platform.dart:1386-1405`).
        if let preferred = preferredSubtitleLanguage {
            mpv_set_option_string(handle, "slang", preferred)
        }

        guard mpv_initialize(handle) >= 0 else {
            mpv_terminate_destroy(handle)
            self.handle = nil
            report(.error)
            return
        }

        for (index, (name, format)) in Self.observed.enumerated() {
            mpv_observe_property(handle, UInt64(index), name, format)
        }
        pump(handle)
    }

    /// ⚠️ **The first three are the only combination that works on tvOS**, and finding that out cost a
    /// day. This libmpv compiles one video output — `gpu-next` — and reaches the GPU through MoltenVK, so
    /// `vo=libmpv` (the OpenGL render-API path, which is how libmpv is normally embedded) fails with
    /// `MPV_ERROR_NOT_IMPLEMENTED`. Taken from MPVKit's own tvOS demo, the only worked example there is.
    ///
    /// **`sub-visibility=no` is not "subtitles off".** mpv still decodes the track and still publishes
    /// `sub-text`; it stops *drawing* it, because the app draws it. `media_kit` does the same when its own
    /// `libass` rendering is off. Getting it wrong either double-draws the subtitle or loses it entirely.
    private static let options: [(String, String)] = [
        ("vo", "gpu-next"),
        ("gpu-api", "vulkan"),
        ("gpu-context", "moltenvk"),
        ("hwdec", "videotoolbox"),
        ("video-rotate", "no"),
        ("keep-open", "yes"),
        ("idle", "yes"),
        ("sub-visibility", "no"),
        ("secondary-sub-visibility", "no"),
        // ⚠️ **The flush-free path, and the half that actually matters.**
        //
        // A refresh seek cannot be prevented once a track is enabled cold — but it can be avoided
        // entirely by having the track already in the demuxed set. `slang` is set *before the file
        // opens*, so those languages are demuxed from the first packet and the user's first selection
        // costs nothing. The Flutter player calls this the silent preselect
        // (`player_page_platform.dart:227-231`) and is explicit that it is **not** a user preference:
        // `sub-visibility=no` above keeps it invisible, the menu still opens on Off, and nothing is
        // shown until the user asks for it.
        // Overwritten per playback when a preference exists — see `preferredSubtitleLanguage`.
        ("slang", MPVEngine.preselectedSubtitleLanguages),
        // The bytes already arrive through the app's caching proxy on 127.0.0.1, so mpv's own network
        // tuning would only add a second buffer in front of a local socket.
        ("cache", "yes"),
        // ⚠️ **64 MiB, which is the constrained-device number — not the desktop one.**
        //
        // Changing `sid` or `aid` makes mpv flush its demuxer cache and re-read from the current
        // position (a "refresh seek"; no option prevents it, mpv#7780/#8422). Whatever is buffered ahead
        // at that moment is thrown away, so **the buffer size is the size of the stall**.
        //
        // An earlier attempt set 500 MiB here, copied from the Flutter player — but from the wrong branch
        // of it. That number is inside `if (Platform.isWindows || Platform.isMacOS)`; the constrained
        // devices get `64 * 1024 * 1024` and none of the reinforcement below it
        // (`mediakit_impl.dart:162-167, 312-323`). With half a gigabyte the read-ahead frontier ran ~240 MB
        // past the playhead, and a subtitle switch discarded all of it — a black screen and a long
        // re-buffer, which is exactly what was reported. tvOS is an iOS-class device, so it takes the
        // iOS-class number.
        //
        // `demuxer-max-back-bytes` and `demuxer-readahead-secs` are deliberately left at mpv's defaults,
        // as Flutter leaves them everywhere except desktop.
        ("demuxer-max-bytes", "64MiB")
    ]

    /// The device's own languages first, then English as the near-universal fallback. Deduplicated and
    /// comma-joined, which is the format `slang` takes.
    static let preselectedSubtitleLanguages: String = {
        var codes: [String] = []
        for identifier in Locale.preferredLanguages {
            if let code = Locale(identifier: identifier).language.languageCode?.identifier,
               !codes.contains(code) {
                codes.append(code)
            }
        }
        if !codes.contains("eng") && !codes.contains("en") { codes.append("eng") }
        return codes.joined(separator: ",")
    }()

    private static let observed: [(String, mpv_format)] = [
        ("sub-text", MPV_FORMAT_STRING),
        ("time-pos", MPV_FORMAT_DOUBLE),
        ("duration", MPV_FORMAT_DOUBLE),
        ("pause", MPV_FORMAT_FLAG),
        ("paused-for-cache", MPV_FORMAT_FLAG),
        ("track-list", MPV_FORMAT_STRING),
        ("video-codec", MPV_FORMAT_STRING),
        ("audio-codec", MPV_FORMAT_STRING),
        // **The byte↔time calibration pair.** `stream-pos` is the byte the demuxer will read next;
        // `demuxer-cache-time` is the absolute timestamp of the last buffered packet. Together they are
        // one exact point on the file's real byte↔time curve, VBR included.
        ("stream-pos", MPV_FORMAT_INT64),
        ("demuxer-cache-time", MPV_FORMAT_DOUBLE)
    ]

    // MARK: Commands

    func load(url: URL, startPositionMs: Int64 = 0) {
        guard let handle else { return }
        // ⚠️ **`loadfile` makes mpv close whatever came before**, and closing emits `MPV_EVENT_END_FILE`.
        // Reporting that as `.stopped` told the shipped retry ladder that playback had died before it
        // began — `hasStartedPlayback=false` → `Retrying (1/10)` — on a stream the proxy had opened
        // perfectly. The flag makes the pump ignore the farewell to the *previous* file.
        isLoading = true
        hasFile = false
        report(.opening)
        // ⚠️ **The signature is `loadfile <url> [<flags> [<index> [<options>]]]`** — four positions, and
        // `options` is the *fourth*, not the third. Passing `start=…` where `index` belongs made mpv
        // reject the whole command:
        //
        //     The loadfile option must be an integer: start=9.0
        //     Command loadfile: argument index can't be parsed
        //
        // Nothing was ever loaded, which is why no `MPV_EVENT_FILE_LOADED` arrived and the shell sat at
        // OPENING. The 400 MB the proxy had pulled was its own read-ahead, filling to its cap with
        // `demand=0` — nobody had asked for a single byte.
        //
        // `-1` is the "append at the end" index, which is what a `replace` load wants.
        if startPositionMs > 0 {
            // `start` belongs to the load rather than to a seek afterwards, so the resume lands before
            // the first frame instead of as a visible jump after it.
            command(handle, [
                "loadfile",
                url.absoluteString,
                "replace",
                "-1",
                "start=\(Double(startPositionMs) / 1000)"
            ])
        } else {
            command(handle, ["loadfile", url.absoluteString, "replace"])
        }
    }

    /// Assigning replaces what is playing, exactly as `VLCMediaPlayer.media` did.
    var media: MPVMedia? {
        didSet {
            guard let media else { return }
            load(url: media.url, startPositionMs: media.startPositionMs)
            if let subtitleId = media.subtitleTrackId {
                selectSubtitleTrack(id: subtitleId)
            }
        }
    }

    func play() { setFlag("pause", false) }
    func pause() { setFlag("pause", true) }

    func stop() {
        guard let handle else { return }
        command(handle, ["stop"])
        report(.stopped)
        hasFile = false
    }

    func seek(toMs milliseconds: Int64) {
        guard let handle else { return }
        command(handle, ["seek", String(Double(milliseconds) / 1000), "absolute"])
    }

    func setVolume(_ volume: Float) {
        setString("volume", String(Int(min(max(volume, 0), 1) * 100)))
    }

    func selectAudioTrack(id: Int) { setString("aid", String(id)) }

    /// `nil` turns subtitles off. mpv wants the string `"no"`, not an empty id.
    func selectSubtitleTrack(id: Int?) { setString("sid", id.map(String.init) ?? "no") }

    /// ⚠️ **Asks, never destroys.** `mpv_terminate_destroy` frees the handle while the pump is blocked in
    /// `mpv_wait_event` on it — a use-after-free that mpv's own allocator catches
    /// (`Assertion failed: (h->canary == CANARY) … ta.c:291`) and that ends the app with no crash report.
    /// The documented order is: `quit`, wait for `MPV_EVENT_SHUTDOWN`, then destroy — so the pump owns the
    /// handle's death and this only asks for it.
    func shutdown() {
        guard let handle else { return }
        self.handle = nil
        mpv_command_string(handle, "quit")
    }

    deinit {
        if let handle { mpv_command_string(handle, "quit") }
    }

    // MARK: libmpv plumbing

    private func command(_ handle: OpaquePointer, _ arguments: [String]) {
        // Every string must outlive the call, so they are owned explicitly rather than being temporaries
        // that Swift is free to release the moment the array is built.
        let owned: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) }
        defer { for pointer in owned where pointer != nil { free(pointer) } }
        var pointers: [UnsafePointer<CChar>?] = owned.map { $0.map { UnsafePointer($0) } }
        pointers.append(nil)
        pointers.withUnsafeMutableBufferPointer { _ = mpv_command(handle, $0.baseAddress) }
    }

    private func setFlag(_ name: String, _ value: Bool) {
        guard let handle else { return }
        var flag: Int32 = value ? 1 : 0
        mpv_set_property(handle, name, MPV_FORMAT_FLAG, &flag)
    }

    private func setString(_ name: String, _ value: String) {
        guard let handle else { return }
        mpv_set_property_string(handle, name, value)
    }

    private func report(_ newState: State) {
        // `.opening` and `.error` are the two the shell must always hear: one starts its timeout, the
        // other ends the attempt. The rest describe a file, and mean nothing until there is one.
        guard hasFile || newState == .opening || newState == .error else { return }
        guard state != newState else { return }
        state = newState
        onStateChange?(newState)
    }

    // MARK: The event pump

    private func pump(_ handle: OpaquePointer) {
        guard !isPumping else { return }
        isPumping = true

        let box = MPVEngineHandleBox(handle)
        events.async { [weak self] in
            // This loop owns the handle's lifetime — see `shutdown()`.
            defer { mpv_terminate_destroy(box.handle) }

            while true {
                guard let event = mpv_wait_event(box.handle, -1) else { break }
                let id = event.pointee.event_id
                if id == MPV_EVENT_SHUTDOWN { break }

                switch id {
                case MPV_EVENT_PROPERTY_CHANGE:
                    guard let raw = event.pointee.data else { break }
                    let update = MPVEngineUpdate(raw.assumingMemoryBound(to: mpv_event_property.self).pointee)
                    Task { @MainActor in self?.apply(update) }

                case MPV_EVENT_FILE_LOADED:
                    Task { @MainActor in
                        self?.isLoading = false
                        self?.hasFile = true
                        self?.report(.playing)
                    }

                case MPV_EVENT_LOG_MESSAGE:
                    guard let raw = event.pointee.data else { break }
                    let message = raw.assumingMemoryBound(to: mpv_event_log_message.self).pointee
                    let prefix = message.prefix.map { String(cString: $0) } ?? "?"
                    let text = (message.text.map { String(cString: $0) } ?? "")
                        .trimmingCharacters(in: .newlines)
                    Task { @MainActor in self?.onLog?(prefix, text) }

                case MPV_EVENT_END_FILE:
                    guard let raw = event.pointee.data else { break }
                    let end = raw.assumingMemoryBound(to: mpv_event_end_file.self).pointee
                    let failed = end.reason == MPV_END_FILE_REASON_ERROR
                    let message = failed ? String(cString: mpv_error_string(end.error)) : nil
                    Task { @MainActor in
                        guard let self else { return }
                        // A failure always counts. Anything else while a load is in flight is the
                        // previous file being closed, not this one ending.
                        if failed {
                            self.lastError = message
                            self.isLoading = false
                            self.report(.error)
                        } else if !self.isLoading {
                            self.report(.stopped)
                        }
                    }

                default:
                    break
                }
            }
        }
    }

    private func apply(_ update: MPVEngineUpdate) {
        switch update {
        case let .string(name, value):
            switch name {
            // Empty arrives constantly and means "no line right now", which is most of a film. Treating
            // it as "no update" would leave the last subtitle on screen for ever.
            case "sub-text": subtitleText = value ?? ""
            case "track-list": applyTrackList(value)
            case "video-codec": videoCodec = value
            case "audio-codec": audioCodec = value
            default: break
            }
        case let .double(name, value):
            switch name {
            case "time-pos":
                currentSeconds = value
                onTimeChange?(Int64(value * 1000))
            case "duration":
                durationSeconds = value
                media?.durationMsHint = Int64(value * 1000)
            case "demuxer-cache-time": demuxerCacheEndSeconds = value
            default: break
            }
        case let .flag(name, value):
            switch name {
            case "pause":
                isPausedByUser = value
                // A user pause during a cache stall must not be mistaken for the stall ending.
                if !isWaitingForCache { report(value ? .paused : .playing) }

            // ⚠️ **Both edges matter.** Reporting `.buffering` on the rising edge and nothing on the
            // falling one leaves the state stuck there for ever: the audio keeps playing while the shell
            // shows its loading overlay, which is exactly what selecting a subtitle track produced.
            // Changing `sid` makes mpv flush its demuxer cache and re-read from the current position —
            // the "refresh seek" the caching proxy exists for — so this transition happens on every
            // track change, not only on a slow network.
            case "paused-for-cache":
                isWaitingForCache = value
                report(value ? .buffering : (isPausedByUser ? .paused : .playing))
            default: break
            }
        case let .int(name, value):
            if name == "stream-pos" { streamBytePosition = value }
        case .unknown:
            break
        }
    }

    private func applyTrackList(_ json: String?) {
        guard let json, let data = json.data(using: .utf8),
              let tracks = try? JSONDecoder().decode([MPVTrackInfo].self, from: data) else { return }
        audioTracks = tracks.filter { $0.type == "audio" }
        subtitleTracks = tracks.filter { $0.type == "sub" }
        onTracksChange?()
    }
}

/// `VLCMedia`'s shape, so the three load sites in `VLCPlayerWrapper` keep their option-building logic.
///
/// The options themselves are VLC's spelling (`--start-time`, `--network-caching`, …). Only the ones that
/// change what the user sees are translated; the caching ones are dropped on purpose, because the bytes
/// now arrive from the app's own proxy on `127.0.0.1` and a second buffer in front of a local socket
/// would only add latency to a seek.
final class MPVMedia {
    let url: URL
    private(set) var options: [String] = []
    weak var delegate: AnyObject?

    init(url: URL) {
        self.url = url
    }

    func addOption(_ option: String) {
        options.append(option)
    }

    /// `--start-time=12.5` → 12500 ms. The one option that must survive, because it is the resume
    /// position and getting it wrong restarts the film.
    var startPositionMs: Int64 {
        for option in options where option.hasPrefix("--start-time=") {
            let value = option.dropFirst("--start-time=".count)
            if let seconds = Double(value) { return Int64(seconds * 1000) }
        }
        return 0
    }

    /// What the container reports, once mpv has read it. Zero until then — same as VLCKit, whose
    /// `length` was also unknown before the demuxer had run.
    var length: MPVTime { MPVTime(intValue: Int32(durationMsHint)) }

    /// Written by the engine when `duration` arrives, so `media.length` can answer without a back
    /// reference to the player.
    var durationMsHint: Int64 = 0

    /// `--sub-track=N`; `-1` and absent both mean "no subtitle".
    var subtitleTrackId: Int? {
        for option in options where option.hasPrefix("--sub-track=") {
            if let id = Int(option.dropFirst("--sub-track=".count)), id >= 0 { return id }
        }
        return nil
    }
}

/// `VLCMediaPlayer.audio`'s shape — a thin handle whose only job is volume.
struct MPVAudioControl {
    let engine: MPVEngine

    @MainActor
    var volume: Int32 {
        get { 100 }
        nonmutating set { engine.setVolume(Float(newValue) / 100) }
    }
}

/// `VLCTime`'s shape. The shipped code reads `media.length.intValue` for the duration.
struct MPVTime {
    let intValue: Int32
}

/// One entry of mpv's `track-list`, which arrives as a JSON string rather than a struct.
struct MPVTrackInfo: Decodable, Identifiable, Equatable {
    let id: Int
    let type: String
    let title: String?
    let lang: String?
    let codec: String?
    let selected: Bool?
    let external: Bool?

    /// What the track modal shows. mpv omits both title and language often enough that the fallback
    /// matters — a row reading "Audio 2" beats an empty one.
    var displayName: String {
        if let title, !title.isEmpty { return title }
        if let lang, !lang.isEmpty { return lang.uppercased() }
        return "\(type.capitalized) \(id)"
    }
}

/// A decoded property change, made `Sendable` so it can cross to the main actor.
///
/// Decoded on the event queue on purpose: `mpv_event_property.data` points into memory mpv owns only for
/// the duration of the callback, so reading it after the hop would be a use-after-free.
enum MPVEngineUpdate: Sendable {
    case string(name: String, value: String?)
    case double(name: String, value: Double)
    case int(name: String, value: Int64)
    case flag(name: String, value: Bool)
    case unknown

    init(_ property: mpv_event_property) {
        guard let name = property.name.map({ String(cString: $0) }) else { self = .unknown; return }
        switch property.format {
        case MPV_FORMAT_STRING:
            guard let data = property.data else { self = .string(name: name, value: nil); return }
            let pointer = data.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee
            self = .string(name: name, value: pointer.map { String(cString: $0) })
        case MPV_FORMAT_DOUBLE:
            guard let data = property.data else { self = .unknown; return }
            self = .double(name: name, value: data.assumingMemoryBound(to: Double.self).pointee)
        case MPV_FORMAT_INT64:
            guard let data = property.data else { self = .unknown; return }
            self = .int(name: name, value: data.assumingMemoryBound(to: Int64.self).pointee)
        case MPV_FORMAT_FLAG:
            guard let data = property.data else { self = .unknown; return }
            self = .flag(name: name, value: data.assumingMemoryBound(to: Int32.self).pointee != 0)
        default:
            self = .unknown
        }
    }
}

/// libmpv's handle, carried to the pump thread.
///
/// `mpv_wait_event` is documented as safe to call from one dedicated thread while the rest of the API is
/// used from another — that is how every libmpv client is written. Swift cannot see that, so the promise
/// is made once, here, instead of being silenced at each use.
private struct MPVEngineHandleBox: @unchecked Sendable {
    let handle: OpaquePointer
    init(_ handle: OpaquePointer) { self.handle = handle }
}

/// `CAMetalLayer` with mpv's own workaround.
///
/// MoltenVK forces a presentation through by setting `drawableSize` to 1×1, which flickers and can leave
/// the layer stuck there — one black pixel stretched over the screen (mpv-player/mpv#13651).
final class MPVEngineLayer: CAMetalLayer {
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set {
            guard Int(newValue.width) > 1, Int(newValue.height) > 1 else { return }
            super.drawableSize = newValue
        }
    }
}
