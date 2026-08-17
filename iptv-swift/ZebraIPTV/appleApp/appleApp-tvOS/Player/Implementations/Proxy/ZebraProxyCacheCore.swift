import Foundation
import Darwin

// MARK: - Runtime (dlsym) bridge to the native Rust stream-cache core
//
// Native core: `core/zebra-proxy-cache-core` (C ABI in
// `include/zebra_proxy_cache_core.h`, `ZSC_ABI_VERSION` = 1).
//
// WHY dlsym INSTEAD OF A COMPILE-TIME C MODULE
// ---------------------------------------------
// The app must build and behave identically whether or not
// `ZebraProxyCacheCore.xcframework` is linked into the target yet (see
// `docs/player/ZEBRA_PROXY_CACHE_CORE.md` for the manual Xcode linking
// step). A compile-time `import ZebraProxyCacheCore` / bridging header
// would turn that link step into a hard build requirement — any machine
// or CI lane that hasn't linked the framework would fail to compile.
//
// Instead every `zsc_*` symbol is resolved at RUNTIME with
// `dlsym(dlopen(nil, RTLD_NOW), "zsc_...")` — i.e. looked up in the
// global symbol table of the already-running process:
//   - Linked (xcframework's static archive added with `-force_load`, so
//     the otherwise-unreferenced `zsc_*` symbols survive dead-stripping):
//     every lookup succeeds, `ZebraProxyCacheCore.isAvailable` is `true`,
//     and `VLCPlayerViewModelWrapper` wires up the stream cache.
//   - Not linked: every `dlsym` call returns `nil`, `SymbolTable.shared`
//     is `nil`, `isAvailable` is `false`, and every call site in this
//     file and in the player short-circuits to a no-op — no crash, no
//     missing-symbol link error, no behavior change from today.
//
// This mirrors the Dart FFI wrapper
// (`apps/zebra_flutter/lib/player/platform/zebra_proxy_cache_core_ffi.dart`),
// which dynamically loads the shared library for the exact same reason
// (the desktop app must run with or without the native lib present).
//
// `zsc_session_start`'s `opts`/`cbs` parameters are always passed `nil`
// here (native default tuning, no push callbacks) — like the Dart
// wrapper, this side polls `coverage()` / `stats()` / drains logs once a
// second instead of receiving callbacks, which is simpler to keep
// thread-safe across the dlsym boundary. Because a null pointer's bit
// pattern is the same regardless of pointee type, the two parameters are
// typed as opaque `UnsafeRawPointer?` — the real `zsc_options_t` /
// `zsc_callbacks_t` struct layouts are never needed.

// MARK: - C struct mirrors
//
// These mirror `zsc_coverage_span_t` / `zsc_stats_t` field-for-field (same
// order, same fixed-width integer types). Swift lays out such "trivial"
// structs (only stored fixed-width scalar fields, no indirection) using
// the platform C ABI's alignment/padding rules, so a pointer to one of
// these can be safely handed to the C function expecting the matching C
// struct pointer.

private struct ZscCoverageSpanRaw {
    var byteStart: UInt64
    var byteEnd: UInt64
    var timeStartMs: Int64
    var timeEndMs: Int64
    var exact: UInt8
}

private struct ZscStatsRaw {
    var contentLength: UInt64
    var cachedBytes: UInt64
    var pumpOffset: UInt64
    var pumpActive: UInt8
    var fatal: UInt8
    var indexReady: UInt8
}

// MARK: - C function pointer types (must match zebra_proxy_cache_core.h exactly)

private typealias ZscVersionFn = @convention(c) () -> UInt32

private typealias ZscSessionStartFn = @convention(c) (
    UnsafePointer<CChar>?,  // upstream_url
    UnsafePointer<CChar>?,  // cache_dir
    UnsafeRawPointer?,      // opts (always NULL — see header note above)
    UnsafeRawPointer?       // cbs  (always NULL — see header note above)
) -> UnsafeMutableRawPointer?  // zsc_session_t*

private typealias ZscSessionLocalUrlFn = @convention(c) (
    UnsafeMutableRawPointer?
) -> UnsafeMutablePointer<CChar>?

private typealias ZscFreeStringFn = @convention(c) (
    UnsafeMutablePointer<CChar>?
) -> Void

private typealias ZscSessionStopFn = @convention(c) (
    UnsafeMutableRawPointer?
) -> Void

private typealias ZscSessionSetSeekHintFn = @convention(c) (
    UnsafeMutableRawPointer?, Int64
) -> Void

private typealias ZscSessionNoteSeekFn = @convention(c) (
    UnsafeMutableRawPointer?, Int64
) -> Void

private typealias ZscSessionNoteFrontierFn = @convention(c) (
    UnsafeMutableRawPointer?, UInt64, Int64
) -> Void

private typealias ZscSessionSetDurationFn = @convention(c) (
    UnsafeMutableRawPointer?, Int64
) -> Void

// The out-buffer parameters are typed as raw pointers because
// `@convention(c)` function types only accept C/ObjC-representable
// parameter types, which excludes pointers to Swift-defined structs.
// Call sites allocate properly-typed `Zsc*Raw` buffers and pass them
// as raw pointers, so the memory layout still matches the C structs.
private typealias ZscSessionCoverageFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int
) -> Int

private typealias ZscSessionStatsFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
) -> Void

private typealias ZscLogDrainFn = @convention(c) (
    UnsafeMutablePointer<CChar>?, Int
) -> Int

private typealias ZscClearCacheFn = @convention(c) (
    UnsafePointer<CChar>?
) -> Void

// MARK: - Symbol table

/// Resolves every `zsc_*` symbol once via dlsym. `SymbolTable.shared` is
/// `nil` the moment any single symbol fails to resolve (native core not
/// linked) — every public API in this file treats that as "unavailable"
/// and becomes a no-op.
private final class SymbolTable {
    static let shared: SymbolTable? = SymbolTable()

    let version: ZscVersionFn
    let sessionStart: ZscSessionStartFn
    let sessionLocalUrl: ZscSessionLocalUrlFn
    let freeString: ZscFreeStringFn
    let sessionStop: ZscSessionStopFn
    let sessionSetSeekHint: ZscSessionSetSeekHintFn
    let sessionNoteSeek: ZscSessionNoteSeekFn
    let sessionNoteFrontier: ZscSessionNoteFrontierFn
    let sessionSetDuration: ZscSessionSetDurationFn
    let sessionCoverage: ZscSessionCoverageFn
    let sessionStats: ZscSessionStatsFn
    let logDrain: ZscLogDrainFn
    let clearCache: ZscClearCacheFn

    private init?() {
        // `dlopen(nil, RTLD_NOW)` returns a handle to the running process's
        // own global symbol table — this is where a statically-linked
        // `-force_load`'d archive's symbols live. Never dlclose()'d: it's
        // the main-program handle, not a discrete loaded image.
        guard let handle = dlopen(nil, RTLD_NOW) else { return nil }

        func resolve<T>(_ name: String, as _: T.Type) -> T? {
            guard let ptr = dlsym(handle, name) else { return nil }
            return unsafeBitCast(ptr, to: T.self)
        }

        guard
            let version = resolve("zsc_version", as: ZscVersionFn.self),
            let sessionStart = resolve("zsc_session_start", as: ZscSessionStartFn.self),
            let sessionLocalUrl = resolve("zsc_session_local_url", as: ZscSessionLocalUrlFn.self),
            let freeString = resolve("zsc_free_string", as: ZscFreeStringFn.self),
            let sessionStop = resolve("zsc_session_stop", as: ZscSessionStopFn.self),
            let sessionSetSeekHint = resolve("zsc_session_set_seek_hint", as: ZscSessionSetSeekHintFn.self),
            let sessionNoteSeek = resolve("zsc_session_note_seek", as: ZscSessionNoteSeekFn.self),
            let sessionNoteFrontier = resolve("zsc_session_note_frontier", as: ZscSessionNoteFrontierFn.self),
            let sessionSetDuration = resolve("zsc_session_set_duration", as: ZscSessionSetDurationFn.self),
            let sessionCoverage = resolve("zsc_session_coverage", as: ZscSessionCoverageFn.self),
            let sessionStats = resolve("zsc_session_stats", as: ZscSessionStatsFn.self),
            let logDrain = resolve("zsc_log_drain", as: ZscLogDrainFn.self),
            let clearCache = resolve("zsc_clear_cache", as: ZscClearCacheFn.self)
        else {
            return nil
        }

        self.version = version
        self.sessionStart = sessionStart
        self.sessionLocalUrl = sessionLocalUrl
        self.freeString = freeString
        self.sessionStop = sessionStop
        self.sessionSetSeekHint = sessionSetSeekHint
        self.sessionNoteSeek = sessionNoteSeek
        self.sessionNoteFrontier = sessionNoteFrontier
        self.sessionSetDuration = sessionSetDuration
        self.sessionCoverage = sessionCoverage
        self.sessionStats = sessionStats
        self.logDrain = logDrain
        self.clearCache = clearCache
    }
}

// MARK: - Public value types

/// One cached span: bytes plus the core's byte→time mapping. `exact` is
/// `true` when it comes from a parsed container index, `false` when
/// interpolated from anchors/linear fallback (mirrors `ZscCoverageSpan`
/// in the Dart wrapper).
public struct ZebraProxyCacheCoreCoverageSpan {
    public let byteStart: UInt64
    public let byteEnd: UInt64       // exclusive
    public let timeStartMs: Int64    // -1 when unknown
    public let timeEndMs: Int64      // -1 when unknown
    public let exact: Bool
}

/// Mirrors `ZscStats` in the Dart wrapper.
public struct ZebraProxyCacheCoreStats {
    public let contentLength: UInt64  // 0 while unknown
    public let cachedBytes: UInt64
    public let pumpOffset: UInt64
    public let pumpActive: Bool
    public let fatal: Bool
    public let indexReady: Bool
}

// MARK: - ZebraProxyCacheCore (availability)

/// Entry point for checking whether the native stream-cache core is
/// present and ABI-compatible. See the file header for the full dlsym
/// design rationale.
public enum ZebraProxyCacheCore {
    /// ABI version this Swift wrapper was written against
    /// (`ZSC_ABI_VERSION` in the header). A future breaking bump on
    /// either side must fail safe (native core disabled) rather than
    /// silently miscompile the memory layout, so `isAvailable` requires
    /// an exact match, not just "symbols resolved".
    private static let abiVersion: UInt32 = 1

    /// `true` only when every `zsc_*` symbol resolved via dlsym AND the
    /// linked core reports the ABI version above. Computed once (Swift
    /// initializes top-level/static properties lazily and thread-safely
    /// on first access) and cached for the process lifetime — matches the
    /// Dart wrapper's `_loadAttempted` latch.
    public static var isAvailable: Bool = {
        guard let table = SymbolTable.shared else { return false }
        return table.version() == abiVersion
    }()
}

// MARK: - ZebraProxyCacheCoreSession

/// Swift-side handle to one native `zsc_session_t`. Mirrors
/// `ZebraProxyCacheCoreSession` in the Dart wrapper
/// (`zebra_proxy_cache_core_ffi.dart`): construction blocks for the
/// upstream probe (seconds) so it always runs off the calling thread;
/// every other call is cheap/thread-safe and safe to call directly.
public final class ZebraProxyCacheCoreSession {
    /// "http://127.0.0.1:PORT/stream" — hand this to the player instead
    /// of the upstream URL.
    public let localUrl: String

    private let handle: UnsafeMutableRawPointer
    private let lock = NSLock()
    private var stopped = false

    private init(handle: UnsafeMutableRawPointer, localUrl: String) {
        self.handle = handle
        self.localUrl = localUrl
    }

    /// Probes the upstream and starts the localhost proxy on a
    /// `.utility` background queue (the probe can block for several
    /// seconds — never call this on the main thread and wait
    /// synchronously). `completion` is always invoked on the main queue
    /// with `nil` when the native core isn't linked, the upstream isn't
    /// proxy-compatible, or the probe fails for any reason.
    public static func start(
        upstreamURL: String,
        cacheDir: String,
        completion: @escaping (ZebraProxyCacheCoreSession?) -> Void
    ) {
        guard ZebraProxyCacheCore.isAvailable, let table = SymbolTable.shared else {
            completion(nil)
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let session: ZebraProxyCacheCoreSession? = upstreamURL.withCString { urlPtr in
                cacheDir.withCString { dirPtr in
                    guard let sessionHandle = table.sessionStart(urlPtr, dirPtr, nil, nil) else {
                        return nil
                    }
                    guard let urlRaw = table.sessionLocalUrl(sessionHandle) else {
                        table.sessionStop(sessionHandle)
                        return nil
                    }
                    let localUrl = String(cString: urlRaw)
                    table.freeString(urlRaw)
                    return ZebraProxyCacheCoreSession(handle: sessionHandle, localUrl: localUrl)
                }
            }
            DispatchQueue.main.async {
                completion(session)
            }
        }
    }

    /// Resume-from-continue-watching hint: hold the initial pump on a
    /// short leash until the player's real seek steers it. Unused by the
    /// tvOS integration today (no resume-seek path wired yet) but exposed
    /// for parity with the Dart wrapper / future use.
    public func setSeekHint(timeMs: Int64) {
        withLiveHandle { table, handle in table.sessionSetSeekHint(handle, timeMs) }
    }

    /// Host reports a player-initiated seek (target time, ms).
    public func noteSeek(timeMs: Int64) {
        withLiveHandle { table, handle in table.sessionNoteSeek(handle, timeMs) }
    }

    /// Host feeds a frontier sample: the player currently reads
    /// `bytePos` and has buffered up to `timeMs` on the timeline.
    public func noteFrontier(bytePos: UInt64, timeMs: Int64) {
        withLiveHandle { table, handle in table.sessionNoteFrontier(handle, bytePos, timeMs) }
    }

    /// Host sets the known media duration (ms) once the player resolves it.
    public func setDuration(_ durationMs: Int64) {
        withLiveHandle { table, handle in table.sessionSetDuration(handle, durationMs) }
    }

    /// Current coverage spans (up to `cap`). Cheap; safe to poll at 1 Hz.
    public func coverage(cap: Int = 256) -> [ZebraProxyCacheCoreCoverageSpan] {
        guard let table = liveTable() else { return [] }
        let buffer = UnsafeMutablePointer<ZscCoverageSpanRaw>.allocate(capacity: cap)
        defer { buffer.deallocate() }
        let available = table.sessionCoverage(handle, UnsafeMutableRawPointer(buffer), cap)
        let count = max(0, min(available, cap))
        guard count > 0 else { return [] }
        var spans: [ZebraProxyCacheCoreCoverageSpan] = []
        spans.reserveCapacity(count)
        for i in 0..<count {
            let raw = buffer[i]
            spans.append(ZebraProxyCacheCoreCoverageSpan(
                byteStart: raw.byteStart,
                byteEnd: raw.byteEnd,
                timeStartMs: raw.timeStartMs,
                timeEndMs: raw.timeEndMs,
                exact: raw.exact != 0
            ))
        }
        return spans
    }

    /// Current session stats, including the `fatal` flag the host must
    /// poll (this dlsym wrapper never wires the native `on_fatal`
    /// callback — see the file header note on `opts`/`cbs`).
    public func stats() -> ZebraProxyCacheCoreStats? {
        guard let table = liveTable() else { return nil }
        var raw = ZscStatsRaw(contentLength: 0, cachedBytes: 0, pumpOffset: 0, pumpActive: 0, fatal: 0, indexReady: 0)
        withUnsafeMutablePointer(to: &raw) { ptr in
            table.sessionStats(handle, UnsafeMutableRawPointer(ptr))
        }
        return ZebraProxyCacheCoreStats(
            contentLength: raw.contentLength,
            cachedBytes: raw.cachedBytes,
            pumpOffset: raw.pumpOffset,
            pumpActive: raw.pumpActive != 0,
            fatal: raw.fatal != 0,
            indexReady: raw.indexReady != 0
        )
    }

    /// Idempotent teardown; safe to call more than once or after the
    /// native core disappears mid-session. The native call can block for
    /// up to ~2 s (bounded thread joins), so this always dispatches to a
    /// background queue and returns immediately — never blocks the caller.
    public func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        lock.unlock()

        guard let table = SymbolTable.shared else { return }
        let sessionHandle = handle
        DispatchQueue.global(qos: .utility).async {
            table.sessionStop(sessionHandle)
        }
    }

    /// Deletes all `*.zsc` cache files under `dir`. Only call while no
    /// session is running on that directory.
    public static func clearCache(dir: String) {
        guard let table = SymbolTable.shared else { return }
        DispatchQueue.global(qos: .utility).async {
            dir.withCString { table.clearCache($0) }
        }
    }

    /// Drains and prints the core's buffered log lines, each prefixed
    /// `[StreamCore]`. Cheap; intended to be polled once a second
    /// alongside `coverage()`/`stats()` so the core's activity shows up
    /// next to the player's own console output.
    public static func drainLogs() {
        guard let table = SymbolTable.shared else { return }
        let capacity = 64 * 1024
        var buffer = [CChar](repeating: 0, count: capacity)
        let written = buffer.withUnsafeMutableBufferPointer { ptr -> Int in
            guard let base = ptr.baseAddress else { return 0 }
            return table.logDrain(base, capacity)
        }
        guard written > 0 else { return }
        let text = buffer.withUnsafeBufferPointer { ptr in
            String(cString: ptr.baseAddress!)
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            print("[StreamCore] \(line)")
        }
    }

    /// Safety net in case a caller forgets to `stop()` — never leak the
    /// native session past the Swift wrapper's own lifetime.
    deinit {
        stop()
    }

    private func liveTable() -> SymbolTable? {
        lock.lock()
        let done = stopped
        lock.unlock()
        guard !done else { return nil }
        return SymbolTable.shared
    }

    private func withLiveHandle(_ body: (SymbolTable, UnsafeMutableRawPointer) -> Void) {
        guard let table = liveTable() else { return }
        body(table, handle)
    }
}
