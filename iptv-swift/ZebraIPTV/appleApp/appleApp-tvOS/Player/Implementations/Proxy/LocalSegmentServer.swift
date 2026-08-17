import Foundation
import GCDWebServer

/// A local HTTP server that serves a single growing `.tmp` file to VLC via `http://127.0.0.1:PORT/segment`.
///
/// **Architecture (single-connection):**
/// - `StreamFileDownloader` is the *only* network connection — it downloads remote bytes to disk.
/// - `LocalSegmentServer` reads those already-downloaded bytes from disk and serves them to VLC
///   over localhost HTTP, so VLC uses its HTTP demuxer (which handles `duration=0` / growing files
///   gracefully) instead of the file demuxer.
/// - No additional outbound connections are made. VLC's range requests are satisfied entirely from
///   the local `.tmp` file (or a short blocking wait when VLC asks for bytes not yet downloaded).
///
/// **Seek-ahead (mid-stream):** When VLC requests bytes we haven't downloaded yet (e.g. user seeks
/// to 50%), the server notifies the player via `onSeekAheadRequested`. The player restarts the
/// download from that byte offset (Range: bytes=X-), so the local file becomes "mid-stream" and
/// plays after ~1–2 s — same as a real HTTP server.
///
/// **Usage:**
/// ```swift
/// let localURL = try LocalSegmentServer.shared.serve(
///     fileURL: downloader.localFileURL,
///     totalExpectedBytes: downloader.totalSizeBytes,
///     baseOffset: 0,
///     onSeekAheadRequested: { byteOffset, resume in ... }
/// )
/// let media = VLCMedia(url: localURL)   // http://127.0.0.1:PORT/segment
/// ```
final class LocalSegmentServer {
    static let shared = LocalSegmentServer()

    /// Bytes ahead of current file we still wait for (small gap = buffering). Beyond this we treat as seek-ahead.
    private static let seekAheadThresholdBytes: Int64 = 2 * 1024 * 1024  // 2 MB
    /// Max time to wait for the player to restart the download and call resume (seconds).
    private static let seekAheadResumeTimeout: TimeInterval = 30

    private let server = GCDWebServer()
    // fileprivate so SegmentReader (in the same file) can read currentSessionID under this lock.
    fileprivate let lock = NSLock()
    private var hasRegisteredHandlers = false

    /// Monotonically increasing session ID. Incremented on every `serve()` call.
    /// SegmentReader captures this at request time and exits immediately if it no longer matches,
    /// preventing stale readers from blocking after the player is dismissed and re-opened.
    fileprivate var currentSessionID: UInt64 = 0

    /// The file currently being served. Access guarded by `lock`.
    private var activeFileURL: URL?
    /// Expected total byte count (from Content-Length / totalSizeBytes). Access guarded by `lock`.
    private var activeTotalBytes: Int64?
    /// Remote byte offset that corresponds to file offset 0 (0 = downloaded from start; after seek-ahead restart, base = seek position). Access guarded by `lock`.
    private var activeBaseOffset: Int64 = 0
    /// Content-type string derived from file extension. Access guarded by `lock`.
    private var activeContentType: String = "application/octet-stream"
    /// Called when a range is requested that we don't have and is far ahead (seek-ahead). Pass byteOffset and a block to call with (newFileURL, totalBytes?, baseOffset) when the new download is ready. Access guarded by `lock`.
    private var onSeekAheadRequested: ((_ byteOffset: Int64, _ resume: @escaping (URL, Int64?, Int64) -> Void) -> Void)?

    // MARK: - Public API

    /// Start serving `fileURL` on the local HTTP server.
    ///
    /// - Parameter fileURL:          Path to the growing `.tmp` file written by `StreamFileDownloader`.
    /// - Parameter totalExpectedBytes: Total byte count of the remote resource. Pass `nil` if unknown.
    /// - Parameter baseOffset:       Remote byte that corresponds to file offset 0 (0 when downloading from start; set to seek position after a seek-ahead restart).
    /// - Parameter onSeekAheadRequested: When VLC requests bytes we don't have (far ahead), this is called with the requested byte offset and a `resume(newFileURL, totalBytes?, baseOffset)` block. The player should restart the download from that offset and call `resume` when the new file has enough data; the server then serves that file and the current request continues. Pass `nil` to disable (old behavior: block until bytes arrive or timeout).
    /// - Returns: The `http://127.0.0.1:PORT/segment` URL to hand to `VLCMedia`.
    /// - Throws: If the GCDWebServer fails to start.
    func serve(
        fileURL: URL,
        totalExpectedBytes: Int64?,
        baseOffset: Int64 = 0,
        onSeekAheadRequested: ((_ byteOffset: Int64, _ resume: @escaping (URL, Int64?, Int64) -> Void) -> Void)? = nil
    ) throws -> URL {
        try ensureServerStarted()

        lock.lock()
        currentSessionID &+= 1          // overflow-safe increment — guarantees a new ID every open
        activeFileURL = fileURL
        activeTotalBytes = totalExpectedBytes
        activeBaseOffset = baseOffset
        activeContentType = mimeType(for: fileURL)
        self.onSeekAheadRequested = onSeekAheadRequested
        let sessionID = currentSessionID
        lock.unlock()

        let port = server.port
        let url = URL(string: "http://127.0.0.1:\(port)/segment?s=\(sessionID)")!
        print("🖥️ [LocalSegmentServer] serving file=\(fileURL.lastPathComponent) baseOffset=\(baseOffset) totalBytes=\(totalExpectedBytes.map { "\($0 / (1024*1024)) MB" } ?? "unknown") → \(url)")
        return url
    }

    /// Stop serving the current file. The server process keeps running so the next
    /// `serve()` call starts instantly.
    func stop() {
        lock.lock()
        let prev = activeFileURL?.lastPathComponent ?? "none"
        activeFileURL = nil
        activeTotalBytes = nil
        activeBaseOffset = 0
        activeContentType = "application/octet-stream"
        onSeekAheadRequested = nil
        lock.unlock()
        print("🖥️ [LocalSegmentServer] stopped session (was serving: \(prev))")
    }

    // MARK: - Private

    private func ensureServerStarted() throws {
        if !hasRegisteredHandlers {
            registerHandlers()
            hasRegisteredHandlers = true
        }
        guard !server.isRunning else { return }

        // Start on port 0 so the OS picks a random free port.
        // bonjourName: nil disables Bonjour advertisement (localhost only, no discovery needed).
        guard server.start(withPort: 0, bonjourName: nil) else {
            throw NSError(
                domain: "LocalSegmentServer",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to start local segment HTTP server"]
            )
        }
        print("🖥️ [LocalSegmentServer] HTTP server started on port \(server.port)")
    }

    private func registerHandlers() {
        // ⚠️ **`HEAD`, which VLC never sent and mpv does.**
        //
        // FFmpeg's HTTP client asks for the length before it starts ranging. GCDWebServer answers any
        // method without a handler with **405 Method Not Allowed**, and mpv surfaces that as
        // *"the video server returned an error (405)"* — an error that looks like the provider rejecting
        // the stream when it is really this server rejecting a probe. The Rust core already accepts both
        // methods (`http_server.rs:183`); this one only knew `GET`.
        //
        // The reply carries the same headers as a `GET` and no body, which is all a `HEAD` may return.
        server.addHandler(
            forMethod: "HEAD",
            pathRegex: "/segment",
            request: GCDWebServerRequest.self,
            processBlock: { [weak self] (_: GCDWebServerRequest) -> GCDWebServerResponse? in
                guard let self else { return GCDWebServerResponse(statusCode: 503) }

                self.lock.lock()
                let totalBytes = self.activeTotalBytes
                let contentType = self.activeContentType
                self.lock.unlock()

                let response = GCDWebServerResponse(statusCode: 200)
                response.contentType = contentType
                // Ranged reads are the whole point of this server, so it must say so — without the
                // header FFmpeg falls back to a single sequential read and seeking stops working.
                response.setValue("bytes", forAdditionalHeader: "Accept-Ranges")
                if let totalBytes, totalBytes > 0 {
                    response.setValue(String(totalBytes), forAdditionalHeader: "Content-Length")
                }
                return response
            }
        )

        // IMPORTANT: Use the SYNCHRONOUS handler via the explicit `processBlock:` label.
        // Swift's trailing-closure syntax resolves to the ASYNC variant (asyncProcessBlock:)
        // because both closures have a similar signature — causing GCDWebServer to send only
        // HTTP headers (271 bytes) then close. Using processBlock: explicitly forces the sync
        // variant, which keeps this thread blocked for the full response duration so
        // SegmentReader's polling loop can stream all chunks correctly.
        server.addHandler(
            forMethod: "GET",
            pathRegex: "/segment",
            request: GCDWebServerRequest.self,
            processBlock: { [weak self] (request: GCDWebServerRequest) -> GCDWebServerResponse? in
            guard let self else {
                return GCDWebServerResponse(statusCode: 503)
            }

            self.lock.lock()
            let handlerSessionID = self.currentSessionID  // capture at request time
            var fileURL = self.activeFileURL
            var totalBytes = self.activeTotalBytes
            var baseOffset = self.activeBaseOffset
            let contentType = self.activeContentType
            let seekAheadCallback = self.onSeekAheadRequested
            self.lock.unlock()

            guard let initialFileURL = fileURL else {
                print("🖥️ [LocalSegmentServer] GET /segment — no active file, returning 503")
                return GCDWebServerResponse(statusCode: 503)
            }

            var servingFileURL = initialFileURL
            let range = Self.parseRange(header: request.headers["Range"])
            let requestStart = range?.lowerBound ?? 0
            let requestEnd   = range?.upperBound   // nil = open-ended

            let fileSize = self.currentFileSizeSync(servingFileURL)

            // If VLC is probing past the end of the known total (moov-atom tail probe on a
            // not-yet-complete file), return 416 immediately — this is not a user seek.
            if let total = totalBytes, requestStart >= total {
                print("🖥️ [LocalSegmentServer] GET /segment — requestStart=\(requestStart) >= total=\(total) (past-EOF probe), returning 416")
                return GCDWebServerResponse(statusCode: 416)
            }

            // Guard against MKV/MP4 tail-atom probes while the file is still early in its download.
            // VLC probes the last few bytes of the container (e.g. moov atom for MP4, seekhead for MKV)
            // to determine duration/chapter layout. When the requestStart is in the last 5% of the file
            // but we've only downloaded a small fraction, the gap easily exceeds seekAheadThreshold and
            // the server would (wrongly) restart the download from near-EOF — a 0-byte download that
            // kills playback. Returning 416 tells VLC "not available yet"; it retries later once more
            // of the file is present.
            if let total = totalBytes, total > 0 {
                let tailThreshold = total - max(total / 20, 10 * 1024 * 1024)  // last 5% or last 10 MB
                let downloadedSoFar = baseOffset + fileSize
                if requestStart >= tailThreshold && downloadedSoFar < tailThreshold {
                    print("🖥️ [LocalSegmentServer] GET /segment — tail-atom probe (requestStart=\(requestStart / (1024*1024))MB in last 5% of \(total / (1024*1024))MB, only \(downloadedSoFar / (1024*1024))MB downloaded) → 416")
                    return GCDWebServerResponse(statusCode: 416)
                }
            }

            // Resource byte range → file byte range (file offset 0 = resource baseOffset).
            let fileStart = requestStart - baseOffset

            // Download-restart trigger — fires for both:
            //   • Forward seek-ahead: VLC wants bytes far ahead of what's downloaded (large gap)
            //   • Backward seek: requestStart is before the current file's baseOffset (we have no data there)
            // In both cases we restart the download from requestStart.
            let gap = requestStart - (baseOffset + fileSize)
            let needsRestart = (fileStart < 0)   // backward seek — before current file start
                || (gap > Self.seekAheadThresholdBytes && totalBytes.map({ requestStart < $0 }) ?? true)

            // If restart is needed but no callback is registered, we have no way to get the data — 416.
            if needsRestart && seekAheadCallback == nil {
                print("🖥️ [LocalSegmentServer] GET /segment — restart needed but no callback registered, returning 416")
                return GCDWebServerResponse(statusCode: 416)
            }

            if needsRestart, let callback = seekAheadCallback {
                let reason = fileStart < 0
                    ? "backward seek (requestStart=\(requestStart / (1024*1024))MB < baseOffset=\(baseOffset / (1024*1024))MB)"
                    : "forward seek-ahead (gap=\(gap / (1024*1024))MB)"
                print("🖥️ [LocalSegmentServer] GET /segment — \(reason) → restarting download from byte \(requestStart / (1024*1024))MB")
                let semaphore = DispatchSemaphore(value: 0)
                var resumedFileURL: URL?
                var resumedTotal: Int64?
                var resumedBase: Int64 = 0
                callback(requestStart) { newFileURL, total, base in
                    resumedFileURL = newFileURL
                    resumedTotal = total
                    resumedBase = base
                    semaphore.signal()
                }
                let result = semaphore.wait(timeout: .now() + Self.seekAheadResumeTimeout)
                if result == .timedOut || resumedFileURL == nil {
                    print("🖥️ [LocalSegmentServer] GET /segment — seek-ahead resume timed out or nil, returning 503")
                    return GCDWebServerResponse(statusCode: 503)
                }
                servingFileURL = resumedFileURL!
                totalBytes = resumedTotal
                baseOffset = resumedBase
                self.lock.lock()
                self.activeFileURL = servingFileURL
                self.activeTotalBytes = totalBytes
                self.activeBaseOffset = baseOffset
                self.lock.unlock()
                // After restart, requestStart is now at file offset 0.
                return self.buildStreamResponse(
                    sessionID: handlerSessionID,
                    fileURL: servingFileURL,
                    requestStart: requestStart,
                    requestEnd: requestEnd,
                    totalBytes: totalBytes,
                    contentType: contentType,
                    range: range,
                    fileStartByte: 0,
                    fileEndByte: requestEnd.map { $0 - baseOffset } ?? totalBytes.map { $0 - baseOffset }
                )
            }

            let fileEndByte = requestEnd.map { $0 - baseOffset } ?? totalBytes.map { $0 - baseOffset }
            return self.buildStreamResponse(
                sessionID: handlerSessionID,
                fileURL: servingFileURL,
                requestStart: requestStart,
                requestEnd: requestEnd,
                totalBytes: totalBytes,
                contentType: contentType,
                range: range,
                fileStartByte: fileStart,
                fileEndByte: fileEndByte
            )
        })
    }

    /// Synchronous file size for the given URL (used in request handler).
    private func currentFileSizeSync(_ fileURL: URL) -> Int64 {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let num = attrs[.size] as? NSNumber else { return 0 }
        return num.int64Value
    }

    private func buildStreamResponse(
        sessionID: UInt64,
        fileURL: URL,
        requestStart: Int64,
        requestEnd: Int64?,
        totalBytes: Int64?,
        contentType: String,
        range: (lowerBound: Int64, upperBound: Int64?)?,
        fileStartByte: Int64,
        fileEndByte: Int64?
    ) -> GCDWebServerStreamedResponse {
        let reader = SegmentReader(
            server: self,
            sessionID: sessionID,
            fileURL: fileURL,
            fileStartByte: fileStartByte,
            fileEndByte: fileEndByte,
            totalBytes: totalBytes
        )
        let bytesToSend: UInt
        if let end = requestEnd {
            let count = max(0, end - requestStart + 1)
            bytesToSend = UInt(count)
        } else if let total = totalBytes {
            let count = max(0, total - requestStart)
            bytesToSend = UInt(count)
        } else {
            bytesToSend = 0
        }
        let response = GCDWebServerStreamedResponse(contentType: contentType) { completion in
            reader.nextChunk(completion)
        }
        response.statusCode = (range != nil) ? 206 : 200
        response.setValue("bytes", forAdditionalHeader: "Accept-Ranges")
        if range != nil, let total = totalBytes {
            let endStr = requestEnd.map { "\($0)" } ?? "\(total - 1)"
            response.setValue(
                "bytes \(requestStart)-\(endStr)/\(total)",
                forAdditionalHeader: "Content-Range"
            )
        }
        if bytesToSend > 0 {
            response.contentLength = bytesToSend
        }
        return response
    }

    // MARK: - Range header parsing

    private static func parseRange(header: String?) -> (lowerBound: Int64, upperBound: Int64?)? {
        guard let header else { return nil }
        let trimmed = header.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix("bytes=") else { return nil }
        let raw = trimmed.dropFirst("bytes=".count)
        let parts = raw.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard let lowerStr = parts.first, let lower = Int64(lowerStr) else { return nil }
        let upper: Int64? = parts.count > 1 ? Int64(parts[1]) : nil
        return (lower, upper)
    }

    // MARK: - MIME type

    private func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp4", "m4v":   return "video/mp4"
        case "mkv":           return "video/x-matroska"
        case "avi":           return "video/x-msvideo"
        case "mov":           return "video/quicktime"
        case "ts", "mts":    return "video/MP2T"
        case "wmv":           return "video/x-ms-wmv"
        case "flv":           return "video/x-flv"
        case "webm":          return "video/webm"
        default:              return "application/octet-stream"
        }
    }
}

// MARK: - Segment Reader

/// Reads sequential 256 KB chunks from the local `.tmp` file in *file* byte space, polling (blocking)
/// when requested bytes haven't been downloaded yet. Called on GCDWebServer's background thread — safe to block.
///
/// Holds a weak reference to `LocalSegmentServer` and a `sessionID` captured at request time.
/// On every poll it checks `server.currentSessionID == sessionID`; if they differ (new player session
/// started), the reader exits immediately — no 30-second timeout wait after the player is dismissed.
private final class SegmentReader {
    private weak var server: LocalSegmentServer?
    private let sessionID: UInt64
    private let fileURL: URL
    /// Current read position in the file (file offset).
    private var currentOffset: Int64
    /// Inclusive upper bound in file bytes; nil = read until file is complete / totalBytes.
    private let fileEndByte: Int64?
    private let totalBytes: Int64?
    private var handle: FileHandle?
    private var isDone = false

    private let maxWaitSeconds: TimeInterval = 30
    private let pollInterval: TimeInterval = 0.1
    private let chunkSize: Int = 256 * 1024  // 256 KB

    init(server: LocalSegmentServer, sessionID: UInt64, fileURL: URL, fileStartByte: Int64, fileEndByte: Int64?, totalBytes: Int64?) {
        self.server = server
        self.sessionID = sessionID
        self.fileURL = fileURL
        self.currentOffset = fileStartByte
        self.fileEndByte = fileEndByte
        self.totalBytes = totalBytes
        self.handle = try? FileHandle(forReadingFrom: fileURL)
        if fileStartByte > 0 {
            try? handle?.seek(toOffset: UInt64(fileStartByte))
        }
    }

    /// Returns true if this reader's session is still current (server hasn't started a new playback session).
    private var isSessionValid: Bool {
        guard let srv = server else { return false }
        srv.lock.lock()
        let valid = srv.currentSessionID == sessionID
        srv.lock.unlock()
        return valid
    }

    deinit {
        try? handle?.close()
    }

    /// Called by GCDWebServer repeatedly until we signal done (pass empty/nil Data).
    func nextChunk(_ completion: @escaping GCDWebServerBodyReaderCompletionBlock) {
        guard !isDone, let handle else {
            completion(nil, nil)   // signal done
            return
        }

        // Fast-exit: if a new player session has started, stop immediately (don't wait for timeout).
        guard isSessionValid else {
            isDone = true
            try? handle.close()
            completion(nil, nil)
            return
        }

        let remaining: Int64
        if let end = fileEndByte {
            remaining = max(0, end - currentOffset + 1)
        } else if totalBytes != nil {
            remaining = Int64(chunkSize) // use total for end check below
        } else {
            remaining = Int64(chunkSize)
        }

        if remaining <= 0 {
            isDone = true
            try? handle.close()
            completion(nil, nil)
            return
        }

        let wantBytes = Int(min(Int64(chunkSize), remaining))

        // Poll until the file has grown enough for our read.
        let deadline = Date().addingTimeInterval(maxWaitSeconds)
        while true {
            // If the server has moved on to a new playback session, exit immediately.
            if !isSessionValid {
                print("🖥️ [LocalSegmentServer][SegmentReader] session invalidated (new player session started) — stopping stale reader at offset=\(currentOffset)")
                isDone = true
                try? handle.close()
                completion(nil, nil)
                return
            }

            let fileSize = currentFileSize()
            if fileSize >= currentOffset + Int64(wantBytes) {
                break  // bytes are available
            }

            // File is still growing — are we completely done (no downloader active)?
            // If the file hasn't grown for maxWaitSeconds, bail out.
            if Date() > deadline {
                print("🖥️ [LocalSegmentServer][SegmentReader] ⚠️ timeout waiting for bytes at offset=\(currentOffset) fileSize=\(fileSize)")
                isDone = true
                try? handle.close()
                completion(nil, nil)
                return
            }

            // Sleep a short interval before re-checking.
            Thread.sleep(forTimeInterval: pollInterval)
        }

        // Read the chunk.
        let data = try? handle.read(upToCount: wantBytes)
        let bytesRead = Int64(data?.count ?? 0)

        if bytesRead == 0 {
            // Nothing read even though file size said we should have data — unexpected, bail.
            isDone = true
            try? handle.close()
            completion(nil, nil)
            return
        }

        currentOffset += bytesRead

        let reachedEnd: Bool
        if let end = fileEndByte {
            reachedEnd = currentOffset > end
        } else if let total = totalBytes {
            reachedEnd = currentOffset >= total
        } else {
            reachedEnd = false
        }

        if reachedEnd {
            isDone = true
        }

        completion(data, nil)
    }

    // MARK: - Helpers

    private func currentFileSize() -> Int64 {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let num = attrs[.size] as? NSNumber else { return 0 }
        return num.int64Value
    }
}
