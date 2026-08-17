import Foundation
import Observation
import OSLog
import Libmpv

/// libmpv, wrapped.
///
/// **Why this exists at all: `subtitleText`.** VLCKit decodes subtitles and composites them into the
/// video output, and its headers expose no way to reach them — no cue text, no margin, no font. So the
/// subtitle could not be moved, restyled, or given a background, which is what the owner asked for
/// (*"when the controls open the subtitle goes up, when they close it comes down, and it has its own
/// translucent black background"*). mpv publishes the current line as the `sub-text` property, so here
/// the subtitle is a `Text` view like any other and the layout decides where it goes.
///
/// The Flutter player is the reference and takes the same route
/// (`mediakit_impl.dart`, `player_page_platform.dart:2166-2205`).
///
/// ## Threads
///
/// libmpv is not thread-safe for its handle and its event loop is a blocking read. `mpv_wait_event` runs
/// on a dedicated queue; every published property is written back on the main actor. Callers only ever
/// touch this from the main actor.
@MainActor
@Observable
public final class MPVPlayer {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvOS", category: "mpv")

    // MARK: - What the screen reads

    /// The subtitle line showing right now, or empty. **The whole point of this class.**
    public private(set) var subtitleText: String = ""
    public private(set) var isPlaying = false
    public private(set) var isBuffering = true
    /// Seconds.
    public private(set) var currentTime: Double = 0
    /// Seconds. Zero until mpv has measured it — and zero for ever on a live stream.
    public private(set) var duration: Double = 0
    public private(set) var errorMessage: String?
    public private(set) var audioTracks: [MPVTrack] = []
    public private(set) var subtitleTracks: [MPVTrack] = []

    public var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    // MARK: - Internals

    @ObservationIgnored private var handle: OpaquePointer?
    @ObservationIgnored private let events = DispatchQueue(label: "com.zebraiptv.mpv.events")
    @ObservationIgnored private var isPumping = false

    /// Whether `start` got as far as a live handle. Read by the tests — the only place this layer can be
    /// exercised without a signed-in session and a live stream.
    public var isRunning: Bool { handle != nil }

    public init() {}

    deinit {
        // Ask, do not destroy — see `shutdown()`. The pump owns the handle's death.
        if let handle { mpv_command_string(handle, "quit") }
    }

    // MARK: - Lifecycle

    /// Creates the handle, applies the options, and starts the event pump. Idempotent.
    ///
    /// - Parameter layer: where mpv will draw. **Set as `wid` before `mpv_initialize`** — mpv reads it
    ///   while bringing the video output up, so handing it over afterwards leaves a black screen.
    ///   `nil` is the audio-only / test path.
    public func start(layer: AnyObject? = nil) {
        guard handle == nil else { return }
        print("[mpv] step 1: create")
        guard let handle = mpv_create() else {
            errorMessage = MPVStrings.createFailed
            return
        }
        self.handle = handle

        // **mpv's own diagnostics, forwarded to the console.** Without this libmpv fails silently: it
        // refuses a video output, tears the context down, and the app ends through its exit handler with
        // no crash report and nothing in the log to say why. `MPV_EVENT_LOG_MESSAGE` below prints it.
        print("[mpv] step 2: created, requesting log")
        mpv_request_log_messages(handle, "warn")

        print("[mpv] step 3: wid")
        if let layer {
            var pointer = Unmanaged.passUnretained(layer).toOpaque()
            // `wid` is an `INT64` holding a pointer, which is how mpv takes a window on every platform.
            mpv_set_option(handle, "wid", MPV_FORMAT_INT64, &pointer)
        }

        print("[mpv] step 4: options")
        // DEBUG escape hatch: `-mpvopt vo=null` on the command line overrides one option, so a build can
        // be probed against several video-output combinations without a rebuild each time.
        var options = Self.options
        #if DEBUG
        for override in MPVPlayerLaunchArgument.optionOverrides() {
            options.removeAll { $0.0 == override.0 }
            options.append(override)
            print("[mpv]   override \(override.0)=\(override.1)")
        }
        #endif
        for (key, value) in options {
            let rc = mpv_set_option_string(handle, key, value)
            if rc < 0 { print("[mpv]   option \(key)=\(value) rejected: \(String(cString: mpv_error_string(rc)))") }
        }

        Self.reportFFmpegBinding()
        print("[mpv] step 5: initialize")
        guard mpv_initialize(handle) >= 0 else {
            errorMessage = MPVStrings.initFailed
            mpv_terminate_destroy(handle)
            self.handle = nil
            return
        }

        print("[mpv] step 6: initialised, pumping")
        observeProperties(handle)
        pumpEvents(handle)
    }

    /// mpv's own options.
    ///
    /// **The first three are not a preference, they are the only combination that works here.** This
    /// libmpv has one video output compiled — `gpu-next` — and reaches the GPU through MoltenVK, so
    /// `vo=libmpv` (the render-API path) fails with `MPV_ERROR_NOT_IMPLEMENTED` and takes the app down
    /// with it. Taken from MPVKit's own tvOS demo, which is the only worked example that exists
    /// (`Demo-tvOS/.../MPVMetalViewController.swift:70-73`).
    ///
    /// **`sub-visibility=no` is not "subtitles off".** mpv still decodes the track and still publishes
    /// `sub-text`; it just stops drawing it into the frame, because this app draws it — which is the
    /// whole reason for being on mpv. `media_kit` does exactly the same when its own `libass` rendering
    /// is off (`media_kit/.../real.dart:2435-2436`). Getting it wrong either double-draws the subtitle
    /// or loses the text entirely.
    private static let options: [(String, String)] = [
        ("vo", "gpu-next"),
        ("gpu-api", "vulkan"),
        ("gpu-context", "moltenvk"),
        ("hwdec", "videotoolbox"),
        // The demo sets this and says why: mpv otherwise honours a rotation tag the TV has already
        // applied, and the picture ends up sideways.
        ("video-rotate", "no"),
        ("keep-open", "yes"),
        ("idle", "yes"),
        // The provider's stream is reached through the app's own local proxy, so no upstream tuning
        // belongs here — see `LocalSegmentServer`.
        ("cache", "yes"),
        ("sub-visibility", "no"),
        ("secondary-sub-visibility", "no")
    ]

    private static let observed: [(String, mpv_format)] = [
        ("sub-text", MPV_FORMAT_STRING),
        ("time-pos", MPV_FORMAT_DOUBLE),
        ("duration", MPV_FORMAT_DOUBLE),
        ("pause", MPV_FORMAT_FLAG),
        ("paused-for-cache", MPV_FORMAT_FLAG),
        ("track-list", MPV_FORMAT_STRING)
    ]

    /// **Which FFmpeg does this process actually call?**
    ///
    /// The app links TVVLCKit, which exports 768 FFmpeg symbols of its own (`Lavc58`), while MPVKit
    /// brings `Lavc62`. Apple's two-level namespace is supposed to keep each library bound to the one it
    /// was built against — this prints whether it really did, because if mpv ends up calling VLC's
    /// FFmpeg four major versions back, nothing else about the failure will make sense.
    private static func reportFFmpegBinding() {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "avcodec_version") else {
            print("[mpv] avcodec_version not found in this process")
            return
        }
        typealias VersionFunction = @convention(c) () -> UInt32
        let version = unsafeBitCast(symbol, to: VersionFunction.self)()
        var info = Dl_info()
        let image = dladdr(symbol, &info) != 0 ? String(cString: info.dli_fname) : "?"
        print("[mpv] avcodec \(version >> 16).\((version >> 8) & 0xff).\(version & 0xff) from \((image as NSString).lastPathComponent)")
    }

    private func observeProperties(_ handle: OpaquePointer) {
        for (index, (name, format)) in Self.observed.enumerated() {
            mpv_observe_property(handle, UInt64(index), name, format)
        }
    }

    // MARK: - Commands

    public func load(url: URL) {
        guard let handle else { return }
        isBuffering = true
        errorMessage = nil
        command(handle, ["loadfile", url.absoluteString])
    }

    public func play() { setFlag("pause", false) }
    public func pause() { setFlag("pause", true) }
    public func togglePlayPause() { isPlaying ? pause() : play() }

    /// Absolute, in seconds. Clamped by mpv itself at the ends.
    public func seek(to seconds: Double) {
        guard let handle else { return }
        command(handle, ["seek", String(seconds), "absolute"])
    }

    public func selectSubtitleTrack(id: Int?) {
        setString("sid", id.map(String.init) ?? "no")
    }

    public func selectAudioTrack(id: Int) {
        setString("aid", String(id))
    }

    public func stop() {
        guard let handle else { return }
        command(handle, ["stop"])
    }

    /// Ends the session. **Call this when the screen goes away.**
    ///
    /// ⚠️ **`mpv_terminate_destroy` must not be called from here**, which is the bug this replaced. It
    /// frees the handle immediately, while the pump thread is blocked inside `mpv_wait_event` on that
    /// same handle — a use-after-free that surfaced as
    /// `Assertion failed: (h->canary == CANARY) … ta.c:291`, mpv's own allocator noticing its memory had
    /// been pulled out from under it. On tvOS that is an app that simply disappears, with no dialog.
    ///
    /// The documented order is the opposite: ask mpv to quit, let it answer `MPV_EVENT_SHUTDOWN`, and
    /// destroy only once the pump has seen it and stopped reading. So the pump does the destroying, and
    /// this only asks.
    public func shutdown() {
        guard let handle else { return }
        // Cleared first: no command may be issued after the quit, and the pump is about to free this.
        self.handle = nil
        mpv_command_string(handle, "quit")
    }

    // MARK: - libmpv plumbing

    private func command(_ handle: OpaquePointer, _ arguments: [String]) {
        // `mpv_command` takes a NULL-terminated array of C strings, and every one of them has to
        // outlive the call — hence the explicit allocate/deallocate rather than a `map` of temporaries.
        let owned: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) }
        defer { for pointer in owned where pointer != nil { free(pointer) } }
        var pointers: [UnsafePointer<CChar>?] = owned.map { $0.map { UnsafePointer($0) } }
        pointers.append(nil)
        pointers.withUnsafeMutableBufferPointer { buffer in
            _ = mpv_command(handle, buffer.baseAddress)
        }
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

    // MARK: - The event pump

    /// One blocking read loop on its own queue. Every result crosses back to the main actor.
    private func pumpEvents(_ handle: OpaquePointer) {
        guard !isPumping else { return }
        isPumping = true

        // `OpaquePointer` is not `Sendable` and libmpv's handle genuinely is thread-safe for
        // `mpv_wait_event` — that is the documented event-loop contract. The box says so out loud
        // rather than leaving a warning for the next reader to wonder about.
        let box = MPVHandleBox(handle)
        events.async { [weak self] in
            // **This loop owns the handle's lifetime.** Nothing else may destroy it: whoever did would be
            // freeing memory this thread is blocked on. `shutdown()` asks with `quit`; mpv answers with
            // `MPV_EVENT_SHUTDOWN`; the loop leaves and destroys on the way out.
            defer { mpv_terminate_destroy(box.handle) }

            while true {
                guard let event = mpv_wait_event(box.handle, -1) else { break }
                let id = event.pointee.event_id
                if id == MPV_EVENT_SHUTDOWN { break }

                switch id {
                case MPV_EVENT_PROPERTY_CHANGE:
                    guard let raw = event.pointee.data else { break }
                    let property = raw.assumingMemoryBound(to: mpv_event_property.self).pointee
                    let update = MPVPropertyUpdate(property)
                    Task { @MainActor in self?.apply(update) }

                case MPV_EVENT_LOG_MESSAGE:
                    guard let raw = event.pointee.data else { break }
                    let message = raw.assumingMemoryBound(to: mpv_event_log_message.self).pointee
                    let prefix = message.prefix.map { String(cString: $0) } ?? "?"
                    let text = message.text.map { String(cString: $0) } ?? ""
                    print("[mpv] \(prefix): \(text.trimmingCharacters(in: .newlines))")

                case MPV_EVENT_FILE_LOADED:
                    Task { @MainActor in self?.isBuffering = false }

                case MPV_EVENT_END_FILE:
                    guard let raw = event.pointee.data else { break }
                    let end = raw.assumingMemoryBound(to: mpv_event_end_file.self).pointee
                    if end.reason == MPV_END_FILE_REASON_ERROR {
                        let message = String(cString: mpv_error_string(end.error))
                        Task { @MainActor in self?.errorMessage = message }
                    }

                default:
                    break
                }
            }
        }
    }

    /// Folds one property change into the published state.
    ///
    /// **`sub-text` is allowed to arrive empty and often does** — that is mpv saying "no line right
    /// now", which is most of a film. Treating empty as "no update" would leave the last line on screen
    /// for ever.
    private func apply(_ update: MPVPropertyUpdate) {
        switch update {
        case let .string(name, value):
            switch name {
            case "sub-text": subtitleText = value ?? ""
            case "track-list": applyTrackList(value)
            default: break
            }
        case let .double(name, value):
            switch name {
            case "time-pos": currentTime = value
            case "duration": duration = value
            default: break
            }
        case let .flag(name, value):
            switch name {
            case "pause": isPlaying = !value
            case "paused-for-cache": isBuffering = value
            default: break
            }
        case .unknown:
            break
        }
    }

    private func applyTrackList(_ json: String?) {
        guard let json, let data = json.data(using: .utf8),
              let tracks = try? JSONDecoder().decode([MPVTrack].self, from: data) else { return }
        audioTracks = tracks.filter { $0.type == "audio" }
        subtitleTracks = tracks.filter { $0.type == "sub" }
    }
}

// MARK: - Supporting types

/// One entry of mpv's `track-list`, which arrives as a JSON string.
public struct MPVTrack: Decodable, Identifiable, Equatable, Sendable {
    public let id: Int
    public let type: String
    public let title: String?
    public let lang: String?
    public let selected: Bool?

    /// What the track-selection list shows. mpv omits both fields often enough that a fallback matters.
    public var displayName: String {
        if let title, !title.isEmpty { return title }
        if let lang, !lang.isEmpty { return lang.uppercased() }
        return "\(type.capitalized) \(id)"
    }
}

/// A decoded `MPV_EVENT_PROPERTY_CHANGE`, made `Sendable` so it can cross to the main actor.
///
/// The decoding happens on the event queue because `mpv_event_property.data` points into memory mpv owns
/// only for the duration of the callback — reading it after the hop would be a use-after-free.
enum MPVPropertyUpdate: Sendable {
    case string(name: String, value: String?)
    case double(name: String, value: Double)
    case flag(name: String, value: Bool)
    case unknown

    init(_ property: mpv_event_property) {
        guard let name = property.name.map({ String(cString: $0) }) else {
            self = .unknown
            return
        }
        switch property.format {
        case MPV_FORMAT_STRING:
            guard let data = property.data else { self = .string(name: name, value: nil); return }
            let pointer = data.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee
            self = .string(name: name, value: pointer.map { String(cString: $0) })
        case MPV_FORMAT_DOUBLE:
            guard let data = property.data else { self = .unknown; return }
            self = .double(name: name, value: data.assumingMemoryBound(to: Double.self).pointee)
        case MPV_FORMAT_FLAG:
            guard let data = property.data else { self = .unknown; return }
            self = .flag(name: name, value: data.assumingMemoryBound(to: Int32.self).pointee != 0)
        default:
            self = .unknown
        }
    }
}

/// libmpv's handle, carried across a queue hop.
///
/// `mpv_wait_event` is explicitly safe to call from one dedicated thread while the rest of the API is
/// used from another — that is how every libmpv client is written. Swift cannot see that, so the
/// promise is made here in one place instead of silenced at each use.
private struct MPVHandleBox: @unchecked Sendable {
    let handle: OpaquePointer
    init(_ handle: OpaquePointer) { self.handle = handle }
}

enum MPVStrings {
    static let createFailed = "Could not start the player."
    static let initFailed = "The player could not be initialised."
}
