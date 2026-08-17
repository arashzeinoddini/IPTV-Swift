import Foundation
import GCDWebServer
/// Minimal HTTP caching proxy that sits in front of VLC.
/// It downloads requested byte ranges to disk and serves VLC from localhost,
/// so already-downloaded data can be read instantly while misses stream through
/// the proxy and are persisted for later seeks.
final class LocalHTTPCachingProxy: NSObject {
    static let shared = LocalHTTPCachingProxy()

    private let server = GCDWebServer()
    private let queue = DispatchQueue(label: "com.zebraiptv.local-proxy", qos: .userInitiated)
    private var hasRegisteredHandlers = false
    private var activeSession: ProxySession?

    struct SessionHandle {
        let id: String
        let localURL: URL
    }

    /// Starts (or reuses) the local HTTP server and prepares a session for the remote URL.
    func startSession(for remoteURL: URL, cacheDirectory: URL) throws -> SessionHandle {
        try ensureServerStarted()

        let session = ProxySession(
            id: UUID().uuidString,
            remoteURL: remoteURL,
            cacheDirectory: cacheDirectory
        )
        queue.sync {
            self.activeSession = session
        }

        let port = server.port
        let localURL = URL(string: "http://127.0.0.1:\(port)/proxy/\(session.id)")!
        return SessionHandle(id: session.id, localURL: localURL)
    }

    /// Returns the known total content length for the active session, if available.
    func contentLength(for sessionId: String) -> Int64? {
        queue.sync {
            guard let active = activeSession, active.id == sessionId else { return nil }
            return active.contentLength
        }
    }

    /// Stops and clears the active session. Keeps the HTTP server running so subsequent
    /// sessions start instantly.
    func stopSession(id: String?) {
        queue.sync {
            guard let active = self.activeSession else { return }
            guard id == nil || active.id == id else { return }
            active.shutdown()
            self.activeSession = nil
        }
    }

    private func ensureServerStarted() throws {
        if !hasRegisteredHandlers {
            registerHandlers()
            hasRegisteredHandlers = true
        }

        guard !server.isRunning else { return }

        let started = server.start(withPort: 0, bonjourName: nil)
        if !started {
            throw NSError(domain: "LocalHTTPCachingProxy", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Failed to start local caching proxy"
            ])
        }
    }

    private func registerHandlers() {
        server.addHandler(
            forMethod: "GET",
            pathRegex: "/proxy/.*",
            request: GCDWebServerRequest.self
        ) { [weak self] request in
            guard let self else { return GCDWebServerResponse(statusCode: 500) }
            guard let session = self.queue.sync(execute: { self.activeSession }) else {
                return GCDWebServerResponse(statusCode: 503)
            }

            return session.handle(request: request)
        }
    }
}

// MARK: - Proxy Session

private final class ProxySession: NSObject, URLSessionDataDelegate {
    let id: String
    let remoteURL: URL
    let cacheDirectory: URL
    private let streamersLock = NSLock()

    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60 * 60
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private var inflightStreamers: [Int64: ProxyStreamer] = [:]
    private var cachedSegments: [CachedSegment] = []
    private var contentType: String = "application/octet-stream"
    private(set) var contentLength: Int64?

    init(id: String, remoteURL: URL, cacheDirectory: URL) {
        self.id = id
        self.remoteURL = remoteURL
        self.cacheDirectory = cacheDirectory
    }

    func handle(request: GCDWebServerRequest) -> GCDWebServerResponse {
        let range = ByteRange.parse(header: request.headers["Range"])

        if let range, let cached = cachedSegment(for: range) {
            return cached.streamResponse(
                for: range,
                contentType: contentType,
                totalLength: contentLength
            )
        }

        let streamer = ProxyStreamer(
            remoteURL: remoteURL,
            range: range,
            cacheDirectory: cacheDirectory,
            session: urlSession
        )
        streamersLock.lock()
        inflightStreamers[streamer.startOffset] = streamer
        streamersLock.unlock()
        return streamer.makeResponse()
    }

    func shutdown() {
        urlSession.invalidateAndCancel()
        streamersLock.lock()
        inflightStreamers.values.forEach { $0.cancel() }
        inflightStreamers.removeAll()
        streamersLock.unlock()
        cachedSegments.forEach { $0.deleteFile() }
        cachedSegments.removeAll()
    }

    private func cachedSegment(for range: ByteRange?) -> CachedSegment? {
        guard let range else { return nil }
        return cachedSegments.first { $0.contains(range) }
    }

    private func persist(segment: CachedSegment) {
        cachedSegments.removeAll { $0.startOffset == segment.startOffset }
        cachedSegments.append(segment)
    }

    // MARK: URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse {
            if let type = http.value(forHTTPHeaderField: "Content-Type") {
                contentType = type
            }
            if let lengthHeader = http.value(forHTTPHeaderField: "Content-Length"),
               let length = Int64(lengthHeader) {
                contentLength = length
            } else if response.expectedContentLength > 0 {
                contentLength = response.expectedContentLength
            }
        }

        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let start = ByteRange.parse(header: dataTask.originalRequest?.value(forHTTPHeaderField: "Range"))?.lowerBound ?? 0
        streamersLock.lock()
        let streamer = inflightStreamers[start]
        streamersLock.unlock()
        streamer?.consume(data: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let start = ByteRange.parse(header: task.originalRequest?.value(forHTTPHeaderField: "Range"))?.lowerBound ?? 0

        streamersLock.lock()
        let streamer = inflightStreamers[start]
        inflightStreamers[start] = nil
        streamersLock.unlock()

        if let streamer {
            let bytesReceived = streamer.segment.length
            if error != nil {
                print("🌐 [VLC][PROXY] stream ended — start=\(start) bytesReceived=\(bytesReceived) error=\(error!.localizedDescription)")
            } else if bytesReceived > 0 {
                print("🌐 [VLC][PROXY] stream ended — start=\(start) bytesReceived=\(bytesReceived) (complete)")
            }
            streamer.finish(error: error)
            if streamer.segment.isComplete {
                persist(segment: streamer.segment)
            }
        }
    }
}

// MARK: - Streamer

private final class ProxyStreamer {
    fileprivate let startOffset: Int64
    fileprivate let segment: CachedSegment
    private let requestedRange: ByteRange?

    private let pipe = StreamPipe()
    private let urlSession: URLSession
    private var task: URLSessionDataTask?

    init(
        remoteURL: URL,
        range: ByteRange?,
        cacheDirectory: URL,
        session: URLSession
    ) {
        let start = range?.lowerBound ?? 0
        self.startOffset = start
        self.requestedRange = range
        self.urlSession = session
        self.segment = CachedSegment(startOffset: start, cacheDirectory: cacheDirectory)

        var request = URLRequest(url: remoteURL)
        // Always send Range so the server streams; many CDNs expect it for video and close quickly without it.
        let rangeToRequest = range ?? ByteRange(lowerBound: 0, upperBound: nil)
        request.setValue(rangeToRequest.httpHeaderValue, forHTTPHeaderField: "Range")
        request.setValue("VLC/3.0 LibVLC/3.0", forHTTPHeaderField: "User-Agent")
        self.task = session.dataTask(with: request)
    }

    func makeResponse() -> GCDWebServerResponse {
        let response = GCDWebServerStreamedResponse(contentType: "application/octet-stream") { [weak self] completion in
            self?.pipe.drain(completion)
        }

        if let task { task.resume() }
        response.statusCode = 206
        response.setValue("bytes", forAdditionalHeader: "Accept-Ranges")

        if let range = requestedRange, let upper = range.upperBound {
            let bytesToSend = upper - range.lowerBound + 1
            response.setValue("bytes \(range.lowerBound)-\(upper)/*", forAdditionalHeader: "Content-Range")
            response.contentLength = UInt(bytesToSend)
        }

        return response
    }

    func consume(data: Data) {
        segment.append(data: data)
        pipe.push(data)
    }

    func finish(error: Error?) {
        if error == nil {
            segment.markComplete()
        }
        pipe.close(error: error)
        task = nil
    }

    func cancel() {
        task?.cancel()
        task = nil
        pipe.close(error: nil)
    }
}

// MARK: - Cached Segment

private final class CachedSegment {
    let startOffset: Int64
    private(set) var length: Int64 = 0
    private(set) var isComplete: Bool = false
    private let fileURL: URL
    private var handle: FileHandle?

    init(startOffset: Int64, cacheDirectory: URL) {
        self.startOffset = startOffset
        self.fileURL = cacheDirectory.appendingPathComponent("segment-\(startOffset).cache")

        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        handle = try? FileHandle(forWritingTo: fileURL)
    }

    func append(data: Data) {
        handle?.write(data)
        length += Int64(data.count)
    }

    func markComplete() {
        isComplete = true
        handle?.closeFile()
        handle = nil
    }

    func deleteFile() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    func contains(_ range: ByteRange) -> Bool {
        guard isComplete else { return false }
        let end = startOffset + length - 1
        let targetEnd = range.upperBound ?? end
        return range.lowerBound >= startOffset && targetEnd <= end
    }

    func streamResponse(
        for range: ByteRange,
        contentType: String,
        totalLength: Int64?
    ) -> GCDWebServerResponse {
        let offsetInsideFile = range.lowerBound - startOffset
        let end = range.upperBound ?? (startOffset + length - 1)
        let bytesToSend = max(0, end - range.lowerBound + 1)
        let handle = try? FileHandle(forReadingFrom: fileURL)
        try? handle?.seek(toOffset: UInt64(offsetInsideFile))
        var remaining = bytesToSend
        var finished = false

        let response = GCDWebServerStreamedResponse(contentType: contentType) { completion in
            guard let handle else {
                completion(nil, NSError(domain: "LocalHTTPCachingProxy", code: -2))
                return
            }

            if finished {
                completion(nil, nil)
                try? handle.close()
                return
            }

            guard remaining > 0 else {
                completion(nil, nil)
                try? handle.close()
                return
            }

            let chunkSize: Int64 = 256 * 1024
            let nextSize = Int(min(chunkSize, remaining))
            let data = try? handle.read(upToCount: nextSize)
            remaining -= Int64(data?.count ?? 0)
            completion(data, nil)

            if remaining <= 0 {
                finished = true
            }
        }

        response.statusCode = 206
        if let total = totalLength {
            response.setValue(
                "bytes \(range.lowerBound)-\(end)/\(total)",
                forAdditionalHeader: "Content-Range"
            )
        }
        response.setValue("bytes", forAdditionalHeader: "Accept-Ranges")
        response.contentLength = UInt(bytesToSend)
        return response
    }
}

// MARK: - Stream Pipe

private final class StreamPipe {
    private var pending: GCDWebServerBodyReaderCompletionBlock?
    private var queue: [Data] = []
    private var isClosed = false
    private var pendingError: Error?
    private let lock = NSLock()

    func push(_ data: Data) {
        lock.lock()
        if let pending = pending {
            self.pending = nil
            lock.unlock()
            pending(data, nil)
        } else {
            queue.append(data)
            lock.unlock()
        }
    }

    func close(error: Error?) {
        lock.lock()
        isClosed = true
        pendingError = error
        if let pending = pending {
            self.pending = nil
            lock.unlock()
            pending(nil, error)
        } else {
            lock.unlock()
        }
    }

    func drain(_ completion: @escaping GCDWebServerBodyReaderCompletionBlock) {
        lock.lock()
        if !queue.isEmpty {
            let data = queue.removeFirst()
            lock.unlock()
            completion(data, nil)
            return
        }

        if isClosed {
            let error = pendingError
            lock.unlock()
            completion(nil, error)
            return
        }

        pending = completion
        lock.unlock()
    }
}

// MARK: - Byte Range helpers

private struct ByteRange {
    let lowerBound: Int64
    let upperBound: Int64?

    var httpHeaderValue: String {
        if let upperBound {
            return "bytes=\(lowerBound)-\(upperBound)"
        } else {
            return "bytes=\(lowerBound)-"
        }
    }

    static func parse(header: String?) -> ByteRange? {
        guard let header else { return nil }
        let trimmed = header.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix("bytes=") else { return nil }
        let raw = trimmed.dropFirst("bytes=".count)
        let parts = raw.split(separator: "-")
        guard let lowerRaw = parts.first, let lower = Int64(lowerRaw) else { return nil }
        let upper = parts.count > 1 ? Int64(parts[1]) : nil
        return ByteRange(lowerBound: lower, upperBound: upper)
    }
}
