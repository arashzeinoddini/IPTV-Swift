import Foundation
import OSLog

/// Where the remembered subtitle choices live.
///
/// One map, one cache entry, keyed `series:{id}` / `movie:{tmdbId}` — the shape of React's
/// `zebra_subtitle_prefs_v1` localStorage map (`subtitle-prefs.ts:17`), and separate from everything else
/// for the reason React writes down at the top of that file: the progress entry it might otherwise have
/// ridden along with is *transient* and cleared after each sync, which would wipe the preference without
/// anyone noticing.
///
/// The query cache is the store because it is the app's persisted data cache — it survives relaunch
/// through the same persister every feed row uses, and there is no second storage mechanism to introduce.
/// It is *not* a query: nothing fetches this key, nothing invalidates it, and `neverCollected` below keeps
/// the ordinary 24-hour garbage collection away from it.
@MainActor
public enum SubtitlePreferenceStore {

    private static let logger = Logger(subsystem: "com.zebraiptv.tvOS", category: "subtitles")

    /// **A preference must outlive the cache's ordinary lifetime.** Every other entry here is a server
    /// answer that goes stale in a day; this one is a user decision that does not. Ten years rather than
    /// `.greatestFiniteMagnitude` so it survives a JSON round-trip through the persister without relying
    /// on how an infinity encodes.
    private static let neverCollected: TimeInterval = 10 * 365 * 24 * 60 * 60

    /// React's `MAX_ENTRIES` (`subtitle-prefs.ts:20`). Oldest first when it overflows.
    static let maximumEntries = 100

    /// What is remembered for one title, with when it was last touched — the only thing eviction can
    /// order by.
    ///
    /// Both tracks in one entry rather than two maps: they are chosen in the same picker, in the same
    /// sitting, about the same title, and a user who picks Persian audio and Persian subtitles has made
    /// one decision. Two maps would also mean two eviction clocks, and one could forget half of it.
    struct Entry: Codable, Equatable, Sendable {
        var subtitle: SubtitlePreference?
        var audio: AudioTrackPreference?
        var updatedAt: Date
    }

    static let cacheKey = QueryKey(["subtitle-preferences"])

    // MARK: - Read

    /// The remembered subtitle for this title, or `nil` if there has never been one.
    public static func preference(
        for key: SubtitlePreferenceKey?,
        in queryClient: QueryClient
    ) -> SubtitlePreference? {
        guard let key else { return nil }
        return load(from: queryClient)[key.rawValue]?.subtitle
    }

    /// The remembered audio track for this title, or `nil`.
    public static func audioPreference(
        for key: SubtitlePreferenceKey?,
        in queryClient: QueryClient
    ) -> AudioTrackPreference? {
        guard let key else { return nil }
        return load(from: queryClient)[key.rawValue]?.audio
    }

    // MARK: - Write

    /// Remembers a choice. A no-op when the title cannot be keyed, and when nothing changed.
    ///
    /// The unchanged check is React's (`:80-87`) and it matters more here than there: the player calls
    /// this from the track picker, and the picker is also how a user confirms the track they already have.
    public static func save(
        _ preference: SubtitlePreference,
        for key: SubtitlePreferenceKey?,
        in queryClient: QueryClient,
        now: Date = Date()
    ) {
        update(key, in: queryClient, now: now) { entry in
            guard entry.subtitle != preference else { return false }
            entry.subtitle = preference
            return true
        }
    }

    /// Remembers an audio track. Same rules as the subtitle above.
    public static func save(
        _ preference: AudioTrackPreference,
        for key: SubtitlePreferenceKey?,
        in queryClient: QueryClient,
        now: Date = Date()
    ) {
        update(key, in: queryClient, now: now) { entry in
            guard entry.audio != preference else { return false }
            entry.audio = preference
            return true
        }
    }

    /// Read-modify-write of one title's entry. `mutate` returns `false` when nothing changed, and then
    /// nothing is written — the picker is also how a user confirms the track they already have, so the
    /// unchanged case is common rather than exotic.
    private static func update(
        _ key: SubtitlePreferenceKey?,
        in queryClient: QueryClient,
        now: Date,
        _ mutate: (inout Entry) -> Bool
    ) {
        guard let key else { return }

        var map = load(from: queryClient)
        var entry = map[key.rawValue] ?? Entry(subtitle: nil, audio: nil, updatedAt: now)
        guard mutate(&entry) else { return }
        entry.updatedAt = now
        map[key.rawValue] = entry

        // Oldest out first. The cap exists so a heavy user's map cannot grow without bound; at 100 titles
        // the thing being forgotten is a choice made a very long time ago.
        if map.count > maximumEntries {
            let doomed = map
                .sorted { $0.value.updatedAt < $1.value.updatedAt }
                .prefix(map.count - maximumEntries)
                .map(\.key)
            for staleKey in doomed { map[staleKey] = nil }
        }

        store(map, in: queryClient)
        logger.debug("remembered subtitle for \(key.rawValue, privacy: .public)")
    }

    // MARK: -

    private static func load(from queryClient: QueryClient) -> [String: Entry] {
        ((try? queryClient.cache.value(forKey: cacheKey, as: [String: Entry].self)) ?? nil) ?? [:]
    }

    private static func store(_ map: [String: Entry], in queryClient: QueryClient) {
        try? queryClient.cache.setValue(
            map,
            forKey: cacheKey,
            updatedAt: Date(),
            gcTime: neverCollected
        )
    }
}
