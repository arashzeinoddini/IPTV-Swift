import Foundation
@testable import ZebraCore

// Shared, fully deterministic doubles for the T1.7a query tests: an injectable clock, an injectable
// sleep, and a thread-safe call counter. Nothing here ever waits on real time.

/// A hand-cranked clock. Every `QueryCache` / `QueryClient` under test gets its `now` from one of
/// these, so no test depends on the wall clock.
final class MutableClock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant: Date

    init(_ instant: Date = Date(timeIntervalSince1970: 1_770_000_000)) {
        self.instant = instant
    }

    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return instant
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock(); instant = instant.addingTimeInterval(seconds); lock.unlock()
    }

    var provider: @Sendable () -> Date {
        { [self] in now }
    }
}

/// A sleep that returns immediately and records what it was asked to wait for — how retry backoff is
/// asserted without waiting seven seconds.
final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var durations: [TimeInterval] = []

    var recorded: [TimeInterval] {
        lock.lock(); defer { lock.unlock() }
        return durations
    }

    var sleep: @Sendable (TimeInterval) async -> Void {
        { [self] duration in record(duration) }
    }

    /// Synchronous on purpose: `NSLock` may not be taken directly inside an async closure.
    private func record(_ duration: TimeInterval) {
        lock.lock(); durations.append(duration); lock.unlock()
    }
}

/// A sleep that blocks until the test opens it — used to hold the persist debounce window open while
/// several mutations pile up.
actor SleepGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters = []
        for continuation in pending { continuation.resume() }
    }

    nonisolated var sleep: @Sendable (TimeInterval) async -> Void {
        { [self] _ in await wait() }
    }
}

/// Counts fetcher invocations from whatever executor the fetcher happens to run on.
final class QueryCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    @discardableResult
    func increment() -> Int {
        lock.lock(); defer { lock.unlock() }
        value += 1
        return value
    }
}

/// Records the page numbers a paged fetcher was asked for, from any executor.
final class IntRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int] = []

    var recorded: [Int] {
        lock.lock(); defer { lock.unlock() }
        return values
    }

    func record(_ value: Int) {
        lock.lock(); values.append(value); lock.unlock()
    }
}

/// The payload every test caches. Small, `Codable`, `Equatable`.
struct QueryTestPayload: Codable, Equatable, Sendable {
    var id: String
    var title: String

    init(id: String = "1", title: String = "Alpha") {
        self.id = id
        self.title = title
    }
}

extension Pagination {
    /// Convenience for the paging-rule tests.
    static func stub(page: Int, total: Int, hasNext: Bool, perPage: Int = 10, totalItems: Int = 100) -> Pagination {
        Pagination(page: page, perPage: perPage, totalItems: totalItems, total: total, hasNext: hasNext)
    }
}
