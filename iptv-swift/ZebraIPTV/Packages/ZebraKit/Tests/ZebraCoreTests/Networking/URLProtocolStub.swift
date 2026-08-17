import Foundation

/// `URLProtocol` subclass that answers every request from a canned outcome and records what it saw.
/// Tests use it so no networking code ever reaches the real network.
final class URLProtocolStub: URLProtocol {
    // MARK: - Types

    /// What the stub should do with the next request(s).
    enum Outcome {
        case response(statusCode: Int, data: Data, headers: [String: String]?)
        case failure(Error)

        static func ok(_ data: Data) -> Outcome {
            .response(statusCode: 200, data: data, headers: nil)
        }

        static func status(_ statusCode: Int, data: Data = Data()) -> Outcome {
            .response(statusCode: statusCode, data: data, headers: nil)
        }
    }

    /// Snapshot of a request as the transport layer produced it.
    struct RecordedRequest {
        let url: URL?
        let httpMethod: String?
        let headers: [String: String]
        let body: Data?

        func header(_ field: String) -> String? {
            headers.first { $0.key.caseInsensitiveCompare(field) == .orderedSame }?.value
        }
    }

    // MARK: - Shared state

    private final class State {
        private let lock = NSLock()
        private var outcome: Outcome = .status(200)
        private var requests: [RecordedRequest] = []

        func setOutcome(_ newValue: Outcome) {
            lock.lock(); defer { lock.unlock() }
            outcome = newValue
        }

        func currentOutcome() -> Outcome {
            lock.lock(); defer { lock.unlock() }
            return outcome
        }

        func record(_ request: RecordedRequest) {
            lock.lock(); defer { lock.unlock() }
            requests.append(request)
        }

        func recordedRequests() -> [RecordedRequest] {
            lock.lock(); defer { lock.unlock() }
            return requests
        }

        func reset() {
            lock.lock(); defer { lock.unlock() }
            outcome = .status(200)
            requests = []
        }
    }

    private static let state = State()

    static func stub(_ outcome: Outcome) {
        state.setOutcome(outcome)
    }

    static var recordedRequests: [RecordedRequest] { state.recordedRequests() }

    static var lastRequest: RecordedRequest? { state.recordedRequests().last }

    static func reset() {
        state.reset()
    }

    /// A `URLSessionConfiguration` wired to this stub and nothing else.
    static func makeSessionConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        return configuration
    }

    // MARK: - URLProtocol

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let client else { return }

        URLProtocolStub.state.record(
            RecordedRequest(
                url: request.url,
                httpMethod: request.httpMethod,
                headers: request.allHTTPHeaderFields ?? [:],
                body: URLProtocolStub.body(of: request)
            )
        )

        switch URLProtocolStub.state.currentOutcome() {
        case let .failure(error):
            client.urlProtocol(self, didFailWithError: error)

        case let .response(statusCode, data, headers):
            if let url = request.url,
               let response = HTTPURLResponse(
                   url: url,
                   statusCode: statusCode,
                   httpVersion: "HTTP/1.1",
                   headerFields: headers
               ) {
                client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            if !data.isEmpty {
                client.urlProtocol(self, didLoad: data)
            }
            client.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}

    // MARK: - Body capture

    /// `URLSession` converts `httpBody` into a body stream before the protocol sees the request,
    /// so the stream has to be drained to observe what was sent.
    private static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }

        stream.open()
        defer { stream.close() }

        let bufferSize = 4096
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        var data = Data()
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufferSize)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}
