import Foundation

// MARK: - Kind

/// What a feed card is.
///
/// ⚠️ **The API sends singular *and* plural spellings for the same thing** (`genre`/`genres`,
/// `person`/`persons`, `live`/`lives`) — React's `FeedCollectionItemType` declares the plural aliases
/// explicitly and branches on both. `init(wireValue:)` normalizes them so nothing downstream ever has
/// to know.
public enum FeedItemKind: String, Codable, Sendable, CaseIterable {
    case movie
    case series
    case genre
    case live
    case person

    /// Normalizes one wire `type` string, or returns `nil` for a value we cannot render.
    ///
    /// A `nil` here is what makes the enclosing item undecodable, which `LossyDecodedArray` then drops
    /// — a card whose kind we do not understand has no silhouette, no destination and no hero
    /// behavior, so rendering it as *something* would be a guess.
    public init?(wireValue: String) {
        switch wireValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "movie", "movies": self = .movie
        case "series", "serie", "tv", "tvshow", "tvshows": self = .series
        case "genre", "genres": self = .genre
        case "live", "lives", "livetv": self = .live
        case "person", "persons", "people": self = .person
        default: return nil
        }
    }

    /// The path segment `/v2/contents/{…}/{tmdbId}/minify` wants. Only movie and series have one —
    /// everything else is `nil`, which is also the reason those kinds never drive the hero
    /// (see `HomeViewModel`).
    public var minifyPathSegment: String? {
        switch self {
        case .movie: return "movies"
        case .series: return "series"
        case .genre, .live, .person: return nil
        }
    }
}

// MARK: - Watch progress

/// How far into an item the user got.
///
/// One type for **two wire shapes**, because both feed the same UI:
///
/// - the feed collection item's `watchProgress` (`CollectionItemDto.WatchProgressDto`) spells the
///   elapsed seconds `watchTime` / `watch_time` / `current` and carries **no** `duration`;
/// - the minify payload's `watchProgress` (`MinifyWatchProgressDto`) spells it `current` and does
///   carry `duration`.
///
/// `current` therefore accepts all three key spellings and `duration` is optional — a progress block
/// with no duration can still say "you were here", it just cannot draw a bar.
public struct WatchProgress: Codable, Equatable, Sendable {
    /// Elapsed. Seconds, except when it isn't — see `HeroPresentation.normalizedProgress`.
    public let current: Double?
    /// Total. Absent on the feed-item shape.
    public let duration: Double?
    public let season: Int?
    public let episode: Int?
    /// Arrives as a number; kept as a `String` because it is only ever an identifier
    /// (the same reason `QueryKey` components are strings).
    public let watchId: String?
    /// Which *version* this progress belongs to. Present only on the per-title `watch-progress`
    /// shape, which the player writes; the feed-item shape carries neither, so both are `nil` for a
    /// title known only from a continue-watching card. `VersionSelection.resolveDefault`'s rung 3
    /// matches on these and simply falls through when they are absent — React behaves the same way,
    /// and for the same reason (S7 §3.5).
    public let streamId: Int?
    public let seriesId: Int?

    public init(
        current: Double? = nil,
        duration: Double? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        watchId: String? = nil,
        streamId: Int? = nil,
        seriesId: Int? = nil
    ) {
        self.current = current
        self.duration = duration
        self.season = season
        self.episode = episode
        self.watchId = watchId
        self.streamId = streamId
        self.seriesId = seriesId
    }

    private enum CodingKeys: String, CodingKey {
        case current, duration, season, episode, watchId
        case streamId, seriesId
        case watchTime
        case watchTimeSnake = "watch_time"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        current = container.decodeLenientOptionalDouble(forKey: .current)
            ?? container.decodeLenientOptionalDouble(forKey: .watchTime)
            ?? container.decodeLenientOptionalDouble(forKey: .watchTimeSnake)
        duration = container.decodeLenientOptionalDouble(forKey: .duration)
        season = container.decodeLenientOptionalInt(forKey: .season)
        episode = container.decodeLenientOptionalInt(forKey: .episode)
        watchId = container.decodeLenientOptionalString(forKey: .watchId)
        streamId = container.decodeLenientOptionalInt(forKey: .streamId)
        seriesId = container.decodeLenientOptionalInt(forKey: .seriesId)
    }

    /// Explicit because `CodingKeys` carries the two `watchTime` aliases, which have no stored
    /// property and therefore block `Encodable` synthesis — the same obstacle `SubscriptionData` hit in
    /// T1.3. Only the canonical keys are written; a round-trip through the cache is lossless.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(current, forKey: .current)
        try container.encodeIfPresent(duration, forKey: .duration)
        try container.encodeIfPresent(season, forKey: .season)
        try container.encodeIfPresent(episode, forKey: .episode)
        try container.encodeIfPresent(watchId, forKey: .watchId)
        try container.encodeIfPresent(streamId, forKey: .streamId)
        try container.encodeIfPresent(seriesId, forKey: .seriesId)
    }

    /// `true` when there is anything at all to show. Used as the "is this in continue-watching"
    /// signal, which is what §4.4 gates the hero's progress bar on.
    public var isMeaningful: Bool {
        (current ?? 0) > 0 || season != nil || episode != nil || watchId != nil
    }
}

// MARK: - Item

/// One card in a feed row.
///
/// Decoded in the T1.2b lenient style: every display field tolerates absence, so a half-populated
/// provider row still renders. Only `type` is load-bearing enough to reject an item (see
/// `FeedItemKind.init(wireValue:)`).
public struct FeedItem: Codable, Equatable, Sendable, Identifiable {
    /// The server's own id, when it sent one. Not used as `id` — see below.
    public let wireID: String?
    public let tmdbId: Int?
    public let name: String?
    public let poster: String?
    public let backdrop: String?
    public let type: FeedItemKind
    public let isPlayable: Bool
    public let watchProgress: WatchProgress?
    public let streamId: Int?
    public let streamLink: String?
    public let originalName: String?
    public let profilePath: String?
    /// Genre rows only. Home has none (owner decision), but Movies/Series will.
    public let description: String?

    /// Stable identity, per S2 §3.1: `"<type>-<tmdbId ?? streamId ?? name>"`.
    ///
    /// Deliberately **not** the server's `id`: the same title arrives with different `id`s from the
    /// continue-watching and favorites endpoints, and the hero cache key has to agree across rows.
    /// `wireID` is the last resort before a constant, so two nameless items in one row still differ
    /// as often as the server lets them.
    public var id: String {
        let discriminator = tmdbId.map(String.init)
            ?? streamId.map(String.init)
            ?? name?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? wireID
            ?? "unknown"
        return "\(type.rawValue)-\(discriminator)"
    }

    public init(
        wireID: String? = nil,
        tmdbId: Int? = nil,
        name: String? = nil,
        poster: String? = nil,
        backdrop: String? = nil,
        type: FeedItemKind,
        isPlayable: Bool = true,
        watchProgress: WatchProgress? = nil,
        streamId: Int? = nil,
        streamLink: String? = nil,
        originalName: String? = nil,
        profilePath: String? = nil,
        description: String? = nil
    ) {
        self.wireID = wireID
        self.tmdbId = tmdbId
        self.name = name
        self.poster = poster
        self.backdrop = backdrop
        self.type = type
        self.isPlayable = isPlayable
        self.watchProgress = watchProgress
        self.streamId = streamId
        self.streamLink = streamLink
        self.originalName = originalName
        self.profilePath = profilePath
        self.description = description
    }

    private enum CodingKeys: String, CodingKey {
        case id, tmdbId, name, title, poster, backdrop, posterPath, backdropPath
        case type, isPlayable, watchProgress, streamId, streamLink
        case originalName, profilePath, description, brief
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        guard let rawType = container.decodeLenientOptionalString(forKey: .type),
              let kind = FeedItemKind(wireValue: rawType) else {
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "unrecognized feed item type"
            )
        }
        type = kind

        wireID = container.decodeLenientOptionalString(forKey: .id)
        tmdbId = container.decodeLenientOptionalInt(forKey: .tmdbId)
        // `title` is the alias the collection-items endpoint uses for a movie's name.
        name = container.decodeLenientOptionalString(forKey: .name)
            ?? container.decodeLenientOptionalString(forKey: .title)
        poster = container.decodeLenientOptionalString(forKey: .poster)
            ?? container.decodeLenientOptionalString(forKey: .posterPath)
        backdrop = container.decodeLenientOptionalString(forKey: .backdrop)
            ?? container.decodeLenientOptionalString(forKey: .backdropPath)
        // Absent `isPlayable` means playable: the field only ever appears to say "no".
        isPlayable = container.decodeProviderBool(forKey: .isPlayable, default: true)
        watchProgress = container.decodeLenientNested(WatchProgress.self, forKey: .watchProgress)
        streamId = container.decodeLenientOptionalInt(forKey: .streamId)
        streamLink = container.decodeLenientOptionalString(forKey: .streamLink)
        originalName = container.decodeLenientOptionalString(forKey: .originalName)
        profilePath = container.decodeLenientOptionalString(forKey: .profilePath)
        description = container.decodeLenientOptionalString(forKey: .description)
            ?? container.decodeLenientOptionalString(forKey: .brief)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(wireID, forKey: .id)
        try container.encodeIfPresent(tmdbId, forKey: .tmdbId)
        try container.encodeIfPresent(name, forKey: .name)
        try container.encodeIfPresent(poster, forKey: .poster)
        try container.encodeIfPresent(backdrop, forKey: .backdrop)
        try container.encode(type.rawValue, forKey: .type)
        try container.encode(isPlayable, forKey: .isPlayable)
        try container.encodeIfPresent(watchProgress, forKey: .watchProgress)
        try container.encodeIfPresent(streamId, forKey: .streamId)
        try container.encodeIfPresent(streamLink, forKey: .streamLink)
        try container.encodeIfPresent(originalName, forKey: .originalName)
        try container.encodeIfPresent(profilePath, forKey: .profilePath)
        try container.encodeIfPresent(description, forKey: .description)
    }

    // MARK: - Derived

    /// The hero's cover, backdrop first (S2 §4.4).
    public var coverPath: String? { backdrop ?? poster }

    /// `true` when this item belongs to continue-watching as far as the UI is concerned — the only
    /// gate on the hero's progress bar.
    public var hasWatchProgress: Bool { watchProgress?.isMeaningful ?? false }

    /// Only movie and series have a minify endpoint, so only they can become the hero's subject.
    /// React agrees by construction: `FeedLiveItem` and `FeedPersonItem` never write the hero store.
    public var drivesHero: Bool { type.minifyPathSegment != nil && tmdbId != nil }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
