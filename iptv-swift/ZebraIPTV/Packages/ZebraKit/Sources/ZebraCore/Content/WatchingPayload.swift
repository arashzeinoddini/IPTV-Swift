import Foundation

/// What the app is watching, as `POST /v1/watching` needs to hear it.
///
/// React's `WatchContentMeta` (`lib/watching/types.ts`), narrowed to the fields the payload builder
/// actually reads.
public struct WatchingMeta: Equatable, Sendable {
    public let kind: FeedItemKind
    public let tmdbId: Int?
    public let streamId: Int?
    public let seriesId: Int?
    public let season: Int?
    public let episode: Int?
    /// The stream being played. Only its **extension** reaches the server.
    public let videoURL: String

    public init(
        kind: FeedItemKind,
        tmdbId: Int? = nil,
        streamId: Int? = nil,
        seriesId: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        videoURL: String
    ) {
        self.kind = kind
        self.tmdbId = tmdbId
        self.streamId = streamId
        self.seriesId = seriesId
        self.season = season
        self.episode = episode
        self.videoURL = videoURL
    }
}

/// The body of `POST /v1/watching`, built the way React builds it.
///
/// ## Why this is its own type
///
/// **Watch progress has not been written at all since S7.** Playing from Home, Movies, Series,
/// Favorites or a genre screen goes through `DetailsScreenHost`, whose `onDismiss` discards the
/// player's three arguments and only calls `model?.reappear()`; no `onProgressUpdate` is passed, and
/// `ZebraCore` had no service to POST to. Only Search- and Person-originated playback still reported,
/// because those still ran on KMP. So the resume position the user sees is whatever the cache last
/// happened to hold.
///
/// `buildWatchingApiPayload` (`lib/watching/watching.api.ts:20-50`) is four early returns and three
/// shapes, and every one of them is a decision about *not* sending something. Pulling it out means the
/// rules are tested rather than trusted:
///
/// - a **live** stream sends its `streamId` and the extension, and **nothing else** — no position, no
///   duration, because there is nothing to resume;
/// - anything else needs a real `duration`; without it the server would be told the title was watched
///   to zero;
/// - and it needs `tmdbId` **or** `streamId`, since one of them is the row's identity;
/// - a negative `current` is omitted rather than clamped, which is React's `currentTime >= 0 ? … :
///   undefined` — a player that reports garbage during a seek must not overwrite a good position.
public struct WatchingPayload: Encodable, Equatable, Sendable {
    public let type: String
    public let tmdbId: Int?
    public let streamId: Int?
    public let duration: Int?
    public let current: Int?
    public let `extension`: String
    public let seriesId: Int?
    public let season: Int?
    public let episode: Int?

    /// `nil` means **do not send**. Each case is one of React's early returns.
    ///
    /// An absent field is an omitted key, not a null: `JSONEncoder` drops `nil` optionals exactly as
    /// `JSON.stringify` drops `undefined`, which is what React relies on for `tmdbId`, `current` and the
    /// three series fields.
    public static func build(
        meta: WatchingMeta,
        current: Double,
        duration: Double
    ) -> WatchingPayload? {
        let ext = extension_(of: meta.videoURL)

        if meta.kind == .live {
            guard let streamId = meta.streamId else { return nil }
            return WatchingPayload(
                type: "live",
                tmdbId: nil,
                streamId: streamId,
                duration: nil,
                current: nil,
                extension: ext,
                seriesId: nil,
                season: nil,
                episode: nil
            )
        }

        guard duration > 0 else { return nil }
        guard meta.tmdbId != nil || meta.streamId != nil else { return nil }

        let isSeries = meta.kind == .series
        return WatchingPayload(
            type: meta.kind.rawValue,
            tmdbId: meta.tmdbId,
            streamId: meta.streamId,
            duration: Int(duration.rounded()),
            current: current >= 0 ? Int(current.rounded()) : nil,
            extension: ext,
            seriesId: isSeries ? meta.seriesId : nil,
            season: isSeries ? meta.season : nil,
            episode: isSeries ? meta.episode : nil
        )
    }

    /// The URL's file extension, lowercased, or `""`.
    ///
    /// React parses the URL and falls back to string surgery when that throws
    /// (`watching.api.ts:5-18`) — the fallback is what handles a provider path that is not a valid URL,
    /// and it strips the query and fragment by hand. Both branches are reproduced because both are
    /// reachable: these are IPTV provider URLs.
    public static func extension_(of url: String) -> String {
        guard !url.isEmpty else { return "" }

        if let path = URL(string: url)?.path, !path.isEmpty {
            return suffix(of: path)
        }

        let cleaned = url.split(separator: "?", maxSplits: 1).first.map(String.init) ?? url
        let withoutFragment = cleaned.split(separator: "#", maxSplits: 1).first.map(String.init) ?? cleaned
        return suffix(of: withoutFragment)
    }

    private static func suffix(of path: String) -> String {
        guard let dot = path.lastIndex(of: ".") else { return "" }
        return String(path[path.index(after: dot)...]).lowercased()
    }
}
