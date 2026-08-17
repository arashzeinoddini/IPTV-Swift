import Foundation
import os

/// One persisted cache entry: its key components, the JSON payload, and when it was fetched.
public struct PersistedEntry: Codable, Sendable, Equatable {
    public let keyComponents: [String]
    public let data: Data
    public let updatedAt: Date
    /// Carried so a restored entry keeps its own garbage-collection window. Optional for
    /// forward/backward compatibility with snapshots written without it.
    public let gcTime: TimeInterval?

    public init(keyComponents: [String], data: Data, updatedAt: Date, gcTime: TimeInterval? = nil) {
        self.keyComponents = keyComponents
        self.data = data
        self.updatedAt = updatedAt
        self.gcTime = gcTime
    }
}

/// The on-disk snapshot of the cache.
///
/// Mirrors React's persisted client: a `buster` (`version`), a timestamp for `maxAge`, and the
/// dehydrated successful queries — **plus** a `session`, which React has no equivalent of and which
/// KI-41 showed we cannot do without.
public struct PersistedCache: Codable, Sendable, Equatable {
    /// React's `CACHE_VERSION` / persister `buster`. A mismatch discards the whole snapshot.
    public static let currentVersion = "1.0"
    /// React's persister `maxAge`: 24 hours.
    public static let maxAge: TimeInterval = 86_400

    public let version: String
    /// Whose data this is. See `SessionCacheIdentity` for why it is safe to write here.
    ///
    /// `nil` only for a snapshot written before scoping existed. It matches no identity, so such a
    /// file is discarded on first launch after the upgrade — which is the correct migration: we cannot
    /// know whose feed it holds.
    public let session: SessionCacheIdentity?
    public let savedAt: Date
    public let entries: [PersistedEntry]

    /// `session` has **no default**, on purpose: a caller that has not thought about whose data it is
    /// writing is exactly how KI-41 happened.
    public init(
        version: String = PersistedCache.currentVersion,
        session: SessionCacheIdentity?,
        savedAt: Date,
        entries: [PersistedEntry]
    ) {
        self.version = version
        self.session = session
        self.savedAt = savedAt
        self.entries = entries
    }

    private enum CodingKeys: String, CodingKey {
        case version, session, savedAt, entries
    }

    /// Decoding is lenient in exactly one place: a **single** undecodable entry is skipped instead of
    /// failing the whole snapshot. Everything else (missing `version`, missing `savedAt`) still throws
    /// and is handled by the persister, which turns it into "start empty".
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(String.self, forKey: .version)
        // Absent in pre-KI-41 files; see the property doc.
        session = try container.decodeIfPresent(SessionCacheIdentity.self, forKey: .session)
        savedAt = try container.decode(Date.self, forKey: .savedAt)
        let lenient = try container.decodeIfPresent([LenientEntry].self, forKey: .entries) ?? []
        entries = lenient.compactMap(\.entry)
    }

    /// `nil` when the snapshot must be discarded **entirely**: wrong buster, older than `maxAge`, or
    /// filled by a different session than the one asking for it.
    ///
    /// The session check is the same shape as the buster check on purpose — one mismatched field, the
    /// whole file goes. Partial reuse would mean deciding per entry which queries are session-scoped,
    /// and the feed proves that guess is not safe to make: `feed/collections` looks perfectly public
    /// and is the exact key whose guest copy hid the account's Continue Watching and Favorites rows.
    public func validated(
        now: Date,
        session expectedSession: SessionCacheIdentity,
        maxAge: TimeInterval = PersistedCache.maxAge,
        version expected: String = PersistedCache.currentVersion
    ) -> PersistedCache? {
        guard version == expected else { return nil }
        guard session == expectedSession else { return nil }
        guard now.timeIntervalSince(savedAt) <= maxAge else { return nil }
        return self
    }

    /// The same snapshot with every paged query trimmed to its first `limit` pages.
    ///
    /// ## Why a restored paged query is bounded, and React is not the answer here
    ///
    /// React's persister passes no `dehydrateOptions`, so it writes and restores **every** page an
    /// infinite query ever fetched. Following it verbatim was the second half of KI-41: `Trending` came
    /// back from disk with *100 items across 10 pages* and then went on paging from there, growing on
    /// every launch. (React largely gets away with it because `App.tsx` wipes the whole persisted cache
    /// on each fresh app start — so in practice its cross-launch restore is a no-op, and it has never
    /// had to be correct.)
    ///
    /// We bound it anyway, and to **one page**, because on tvOS every mounted card is a focus target:
    /// a 100-card row is 100 stops for the remote, and unbounded rows are precisely what made
    /// `PosterRowWindow` necessary. One page is also the honest answer to "what should a restored row
    /// hold": it is exactly what a cold load produces (`HomeViewModel.firstPage` only ever asks for
    /// `PageDefaults.initialPageParam`), so a warm launch and a cold one render the same row, and
    /// paging resumes from page 2 in both.
    ///
    /// The trim is done on the JSON rather than on `PagedQuery<Item>` because an entry's payload is
    /// type-erased `Data` by the time it reaches here — and it must stay a trim of the **first** pages:
    /// items render in page order, and `QueryClient.fetchNextPage` derives the next page number from
    /// `pages.last`.
    public func pageBounded(to limit: Int = PageDefaults.maxRestoredPages) -> PersistedCache {
        PersistedCache(
            version: version,
            session: session,
            savedAt: savedAt,
            entries: entries.map { entry in
                let bounded = Self.boundingPages(in: entry.data, to: limit)
                guard bounded != entry.data else { return entry }
                return PersistedEntry(
                    keyComponents: entry.keyComponents,
                    data: bounded,
                    updatedAt: entry.updatedAt,
                    gcTime: entry.gcTime
                )
            }
        )
    }

    /// Trims `{"pages": [...]}` — `PagedQuery`'s encoding, and the only cached shape with a top-level
    /// `pages` array. Anything else is returned byte-for-byte untouched.
    static func boundingPages(in data: Data, to limit: Int) -> Data {
        guard limit > 0,
              let object = try? JSONSerialization.jsonObject(with: data),
              var dictionary = object as? [String: Any],
              let pages = dictionary["pages"] as? [Any],
              pages.count > limit
        else { return data }
        dictionary["pages"] = Array(pages.prefix(limit))
        guard let trimmed = try? JSONSerialization.data(withJSONObject: dictionary) else { return data }
        return trimmed
    }

    /// Element wrapper that swallows a per-entry decoding failure.
    private struct LenientEntry: Decodable {
        let entry: PersistedEntry?

        init(from decoder: Decoder) throws {
            entry = try? PersistedEntry(from: decoder)
        }
    }
}

/// Where a `QueryCache` snapshot is written. Bulk, non-secret data — a file, never the Keychain.
public protocol QueryPersister: Sendable {
    /// Returns the raw stored snapshot, or `nil` when there is nothing usable. Must not throw for a
    /// missing or corrupt store: the app has to start regardless.
    func load() async throws -> PersistedCache?
    func save(_ snapshot: PersistedCache) async throws
    func removeAll() async throws
}

/// The shipping persister: one JSON file under Application Support.
public actor FileQueryPersister: QueryPersister {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "query-persist")

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    /// `.../Application Support/ZebraIPTV/query-cache.json`, falling back to the temporary directory
    /// if Application Support cannot be resolved (never a fatal condition — the cache is disposable).
    public static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("ZebraIPTV", isDirectory: true)
            .appendingPathComponent("query-cache.json", isDirectory: false)
    }

    public init(fileURL: URL = FileQueryPersister.defaultFileURL) {
        self.fileURL = fileURL
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public func load() async throws -> PersistedCache? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        do {
            return try decoder.decode(PersistedCache.self, from: data)
        } catch {
            // Corrupt file: start empty and log. Never throw into the app.
            Self.logger.error("discarding unreadable query cache: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    public func save(_ snapshot: PersistedCache) async throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoder.encode(snapshot).write(to: fileURL, options: .atomic)
    }

    public func removeAll() async throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}

/// In-memory persister for tests and previews.
public actor InMemoryQueryPersister: QueryPersister {
    private var snapshot: PersistedCache?
    public private(set) var saveCount = 0
    public private(set) var removeAllCount = 0

    public init(snapshot: PersistedCache? = nil) {
        self.snapshot = snapshot
    }

    public var stored: PersistedCache? { snapshot }

    public func load() async throws -> PersistedCache? { snapshot }

    public func save(_ snapshot: PersistedCache) async throws {
        self.snapshot = snapshot
        saveCount += 1
    }

    public func removeAll() async throws {
        snapshot = nil
        removeAllCount += 1
    }
}
