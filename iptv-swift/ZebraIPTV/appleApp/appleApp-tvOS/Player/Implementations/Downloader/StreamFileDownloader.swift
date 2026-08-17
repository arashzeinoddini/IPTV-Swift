import Foundation

/// Downloads a remote URL (optionally from a byte offset) to a local file.
/// The file grows as data arrives. Supports pausing (keeps file for seek-back).
final class StreamFileDownloader: NSObject, URLSessionDataDelegate {
    private let remoteURL: URL
    private let fileURL: URL
    private let startByteOffset: Int64
    private var fileHandle: FileHandle?
    private var task: URLSessionDataTask?
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60 * 60 * 24
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()
    private let queue = DispatchQueue(label: "com.zebraiptv.stream-downloader", qos: .userInitiated)
    private var bytesWritten: Int64 = 0
    private var _totalSizeBytes: Int64?
    /// Actual start offset of the data in the file. Equals `startByteOffset` when the server
    /// honors a Range request (206). Set to 0 when the server ignores Range and returns 200
    /// (full file from byte 0), so callers use the right baseOffset for LocalSegmentServer.
    private var _actualStartOffset: Int64
    private var isPaused = false
    private var lastLoggedMB: Int64 = -1
    private var hasFiredPlaybackThreshold = false
    private let playbackThresholdBytes: Int64
    /// Called with self so the receiver can ignore stale callbacks (e.g. from a cancelled downloader).
    private let onReachedPlaybackThreshold: ((StreamFileDownloader) -> Void)?
    /// Called on main queue when the server returns a fatal (non-retryable) HTTP status (e.g. 403, 404, 551).
    /// Receiver should show an error to the user immediately rather than waiting for a 30-s timeout.
    private let onFatalError: ((StreamFileDownloader, Int) -> Void)?
    private var retryCount = 0
    private let maxRetries = 5
    private let retryDelayBase: TimeInterval = 2.0

    var localFileURL: URL { fileURL }
    /// Remote URL this downloader is fetching from (for seek-ahead restart).
    var remoteSourceURL: URL { remoteURL }
    /// Byte offset in the remote resource where this download started.
    var startOffset: Int64 { startByteOffset }
    /// Total size of the remote resource (from Content-Length), if known.
    var totalSizeBytes: Int64? { queue.sync { _totalSizeBytes } }
    /// Number of bytes written to the file so far. End of this segment = startByteOffset + bytesWritten.
    var downloadedByteCount: Int64 { queue.sync { bytesWritten } }
    /// End byte offset of this segment (startByteOffset + downloadedByteCount).
    var endByteOffset: Int64 { startByteOffset + downloadedByteCount }
    /// The actual stream byte offset that corresponds to file byte 0.
    /// Equals `startByteOffset` when the server honored the Range request (206 response).
    /// Is 0 when the server ignored Range and returned 200 (full file from byte 0).
    var actualStartOffset: Int64 { queue.sync { _actualStartOffset } }

    /// - Parameter startByteOffset: If non-nil, sends Range: bytes=startByteOffset- and writes from that offset in the stream. Use 0 for full download.
    /// - Parameter playbackThresholdBytes: When downloaded bytes reach this, onReachedPlaybackThreshold is called once (e.g. 15MB before starting playback).
    /// - Parameter onReachedPlaybackThreshold: Called on main queue with this downloader when bytesWritten >= playbackThresholdBytes. Call once. Receiver can ignore if downloader !== current.
    init(remoteURL: URL, cacheDirectory: URL, startByteOffset: Int64 = 0, playbackThresholdBytes: Int64 = 15 * 1024 * 1024, onReachedPlaybackThreshold: ((StreamFileDownloader) -> Void)? = nil, onFatalError: ((StreamFileDownloader, Int) -> Void)? = nil) throws {
        self.remoteURL = remoteURL
        self.startByteOffset = startByteOffset
        self._actualStartOffset = startByteOffset  // updated if server ignores Range (returns 200)
        self.playbackThresholdBytes = playbackThresholdBytes
        self.onReachedPlaybackThreshold = onReachedPlaybackThreshold
        self.onFatalError = onFatalError
        let name = "playback-\(UUID().uuidString).tmp"
        self.fileURL = cacheDirectory.appendingPathComponent(name)
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        self.fileHandle = try FileHandle(forWritingTo: fileURL)
        super.init()
    }

    /// Start downloading. If startByteOffset was set, uses Range request. On connection loss, retries with resume (Range from last byte).
    func start() {
        queue.async { [weak self] in
            self?.startTask(resumeFromByteOffset: nil)
        }
    }

    private func startTask(resumeFromByteOffset: Int64?) {
        guard !isPaused else { return }
        let rangeStart = resumeFromByteOffset ?? startByteOffset
        var request = URLRequest(url: remoteURL)
        request.setValue("VLC/3.0 LibVLC/3.0", forHTTPHeaderField: "User-Agent")
        if rangeStart > 0 {
            request.setValue("bytes=\(rangeStart)-", forHTTPHeaderField: "Range")
        }
        let task = session.dataTask(with: request)
        self.task = task
        task.resume()
        if rangeStart > startByteOffset {
            print("📥 [VLC][DOWNLOADER] retry \(retryCount)/\(maxRetries) — resuming from byte \(rangeStart) (\(bytesWritten / (1024 * 1024)) MB already in file)")
        }
    }

    private func isRecoverableNetworkError(_ error: Error?) -> Bool {
        guard let error = error as NSError? else { return false }
        let code = error.code
        return code == NSURLErrorNetworkConnectionLost
            || code == NSURLErrorNotConnectedToInternet
            || code == NSURLErrorTimedOut
            || code == NSURLErrorInternationalRoamingOff
            || code == NSURLErrorDataNotAllowed
            || code == NSURLErrorCannotConnectToHost
            || code == NSURLErrorSecureConnectionFailed
    }

    private func append(data: Data) {
        guard let handle = fileHandle, !isPaused else { return }
        do {
            try handle.write(contentsOf: data)
            bytesWritten += Int64(data.count)
            logProgressIfNeeded()
            firePlaybackThresholdIfReached()
        } catch {
            finish(error: error)
        }
    }

    private func logProgressIfNeeded() {
        let mb = bytesWritten / (1024 * 1024)
        if mb > lastLoggedMB, mb > 0 {
            lastLoggedMB = mb
            let totalStr: String
            if let total = _totalSizeBytes, total > 0 {
                let totalMB = total / (1024 * 1024)
                totalStr = " / \(totalMB) MB"
            } else {
                totalStr = ""
            }
            print("📥 [VLC][DOWNLOADER] progress — \(mb) MB\(totalStr) downloaded")
        }
    }

    private func firePlaybackThresholdIfReached() {
        guard playbackThresholdBytes > 0, bytesWritten >= playbackThresholdBytes, !hasFiredPlaybackThreshold else { return }
        hasFiredPlaybackThreshold = true
        let thresholdMB = playbackThresholdBytes / (1024 * 1024)
        print("📥 [VLC][DOWNLOADER] reached \(thresholdMB) MB — notifying player to start playback")
        if let callback = onReachedPlaybackThreshold {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                callback(self)
            }
        }
    }

    private func finish(error: Error?) {
        task = nil
        try? fileHandle?.close()
        fileHandle = nil
        if let error {
            print("📥 [VLC][DOWNLOADER] finished with error: \(error.localizedDescription)")
        } else if !hasFiredPlaybackThreshold {
            // **A download that ends below the playback threshold is a failure that read like a
            // success**, and it is the one the owner spent an evening on.
            //
            // A `2xx` passes the fatal-status filter above, so the download simply "finished",
            // `firePlaybackThresholdIfReached` never fired, the player was never handed a file, and the
            // screen stayed black with nothing in the log naming it.
            //
            // ⚠️ **The predicate is the threshold, not zero bytes.** The first version of this tested
            // `bytesWritten == 0` and would not have caught the case it was written for. Measured
            // against the owner's own stream:
            //
            //     GET …/series/USER/PASS/275002.mkv
            //       → 302  Location: https://www.cloudflare-terms-of-service-abuse.com/stream.mkv
            //         → 200  video/x-matroska  content-length: 11860
            //
            // The provider redirects the stream to Cloudflare's terms-of-service sink, which serves a
            // real two-second 11.6 KB MKV. So 11 860 bytes arrived, not none — and the log read
            // `total=0 MB` only because `11860 / (1024 * 1024)` is 0 in integer division. Anything
            // short of the threshold is unplayable whether it is 0 bytes or 11 KB.
            let kb = bytesWritten / 1024
            let thresholdMB = playbackThresholdBytes / (1024 * 1024)
            print("📥 [VLC][DOWNLOADER] ⚠️ finished with only \(kb) KB — never reached the \(thresholdMB) MB "
                  + "threshold, so playback was never started. The server answered and sent too little "
                  + "to be a film: expect a redirect to a block page, or a provider refusing the "
                  + "connection.")
            #if DEBUG
            print("🔗 [VLC][DOWNLOADER] upstream was: \(remoteURL.absoluteString)")
            #endif
        } else {
            let mb = bytesWritten / (1024 * 1024)
            print("📥 [VLC][DOWNLOADER] finished — \(mb) MB total")
        }
    }

    private func scheduleRetryAfterError(_ error: Error) {
        task = nil
        guard !isPaused, retryCount < maxRetries else {
            finish(error: error)
            return
        }
        retryCount += 1
        let delay = retryDelayBase * Double(retryCount)
        let resumeFrom = startByteOffset + bytesWritten
        print("📥 [VLC][DOWNLOADER] connection lost / error — retry \(retryCount)/\(maxRetries) in \(String(format: "%.1f", delay))s (resume from \(bytesWritten / (1024 * 1024)) MB)")
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.isPaused else { return }
            self.startTask(resumeFromByteOffset: resumeFrom)
        }
    }

    /// Pause the download and keep the file (for seek-back). Call from main or any thread.
    func pause() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isPaused = true
            self.task?.cancel()
            self.task = nil
            try? self.fileHandle?.close()
            self.fileHandle = nil
        }
    }

    /// Cancel the download and optionally remove the local file.
    func cancel(removeFile: Bool = true) {
        queue.async { [weak self] in
            guard let self else { return }
            self.isPaused = true
            self.task?.cancel()
            self.task = nil
            try? self.fileHandle?.close()
            self.fileHandle = nil
            if removeFile {
                try? FileManager.default.removeItem(at: self.fileURL)
            }
        }
    }

    // MARK: - URLSessionDataDelegate

    nonisolated func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        queue.async { [weak self] in
            guard let self else { completionHandler(.allow); return }
            if let http = response as? HTTPURLResponse {
                let status = http.statusCode

                // Fatal status: anything that is not 2xx or 429 (rate-limit, retryable).
                // This includes provider-specific codes like 551, and standard 4xx/5xx errors.
                // Cancel immediately so LocalSegmentServer doesn't sit in a 30-second timeout.
                let isFatal = status < 200 || (status >= 300 && status != 429 && status != 301 && status != 302 && status != 307 && status != 308)
                if isFatal {
                    self.isPaused = true   // suppress retry logic
                    print("📥 [VLC][DOWNLOADER] fatal HTTP status=\(status) — cancelling immediately")
                    let callback = self.onFatalError
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        callback?(self, status)
                    }
                    completionHandler(.cancel)
                    return
                }

                // Detect Range-ignored response: we sent Range: bytes=X- but server returned 200
                // (full file from byte 0). This happens with some CDN redirect targets that don't
                // support Range. In this case, data starts at byte 0 regardless of startByteOffset.
                if status == 200 && self.startByteOffset > 0 {
                    self._actualStartOffset = 0
                    if let len = http.value(forHTTPHeaderField: "Content-Length"), let total = Int64(len) {
                        self._totalSizeBytes = total  // full file size, no offset adjustment
                        let totalMB = total / (1024 * 1024)
                        print("📥 [VLC][DOWNLOADER] ⚠️ Range request returned 200 (server ignored Range) — data from byte 0, total=\(totalMB) MB")
                    } else {
                        print("📥 [VLC][DOWNLOADER] ⚠️ Range request returned 200 (server ignored Range) — total size unknown")
                    }
                } else {
                    // 206 Partial Content (Range honored) or 200 for a non-Range request (startByteOffset == 0).
                    self._actualStartOffset = self.startByteOffset
                    if let len = http.value(forHTTPHeaderField: "Content-Length"), let total = Int64(len) {
                        self._totalSizeBytes = self.startByteOffset + total
                        let totalMB = (self._totalSizeBytes ?? 0) / (1024 * 1024)
                        print("📥 [VLC][DOWNLOADER] response status=\(status) total=\(totalMB) MB (from Content-Length)")
                    } else if let range = http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last, let total = Int64(range) {
                        self._totalSizeBytes = total
                        let totalMB = total / (1024 * 1024)
                        print("📥 [VLC][DOWNLOADER] response status=\(status) total=\(totalMB) MB (from Content-Range)")
                    } else {
                        print("📥 [VLC][DOWNLOADER] response status=\(status) (total size unknown)")
                    }
                }
            }
            completionHandler(.allow)
        }
    }

    nonisolated func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        queue.async { [weak self] in
            guard let self, !data.isEmpty else { return }
            self.append(data: data)
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        queue.async { [weak self] in
            guard let self else { return }
            if let error, self.isRecoverableNetworkError(error) {
                self.scheduleRetryAfterError(error)
            } else {
                self.finish(error: error)
            }
        }
    }
}
