import Foundation

/// One of the five credit lists a person can have.
///
/// The wire uses two spellings and both matter: the **detail** response lists the keys a person
/// actually has in camelCase (`collectionKeys: ["actingMovies", …]`,
/// `useGetPersonDetailsQuery.ts:31`), while the **collection** endpoint takes a kebab-case path
/// segment (`getCollectionTypeEndpoint`, `useGetPersonCollectionItemsQuery.ts:22-31`). Three of the
/// five spell the same either way; two do not, and that is the whole reason this is an enum rather
/// than a passed-through string.
public enum PersonCollectionKind: String, Codable, Equatable, Sendable, CaseIterable, Identifiable {
    case actingMovies
    case actingTvShows
    case writer
    case producer
    case director

    public var id: String { rawValue }

    /// The path segment (`useGetPersonCollectionItemsQuery.ts:23-29`).
    public var pathSegment: String {
        switch self {
        case .actingMovies: return "acting-movies"
        case .actingTvShows: return "acting-tv-shows"
        case .writer: return "writer"
        case .producer: return "producer"
        case .director: return "director"
        }
    }

    /// The row heading (`PersonCollections.tsx:13-19`).
    public var title: String {
        switch self {
        case .actingMovies: return "Acting Movies"
        case .actingTvShows: return "Acting TV Shows"
        case .writer: return "Writer"
        case .producer: return "Producer"
        case .director: return "Director"
        }
    }
}

/// A person, as the detail endpoint returns them (`useGetPersonDetailsQuery.ts:23-33`).
public struct PersonDetails: Codable, Equatable, Sendable, Identifiable {
    public var id: Int { tmdbId }
    public let tmdbId: Int
    public let name: String
    public let overview: String?
    public let birthday: String?
    public let profilePath: String?
    public let roles: [String]
    public let imdbId: String?
    /// **Only the lists this person actually has.** React renders rows from this array rather than
    /// from all five kinds (`PersonCollections.tsx:27`), so an actor with no directing credits gets no
    /// Director row — not an empty one.
    public let collectionKeys: [PersonCollectionKind]

    public init(
        tmdbId: Int,
        name: String,
        overview: String? = nil,
        birthday: String? = nil,
        profilePath: String? = nil,
        roles: [String] = [],
        imdbId: String? = nil,
        collectionKeys: [PersonCollectionKind] = []
    ) {
        self.tmdbId = tmdbId
        self.name = name
        self.overview = overview
        self.birthday = birthday
        self.profilePath = profilePath
        self.roles = roles
        self.imdbId = imdbId
        self.collectionKeys = collectionKeys
    }

    private enum CodingKeys: String, CodingKey {
        case tmdbId, name, overview, birthday, profilePath, roles, imdbId, collectionKeys
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tmdbId = c.decodeLenientInt(forKey: .tmdbId)
        name = c.decodeLenientString(forKey: .name)
        overview = c.decodeLenientOptionalString(forKey: .overview)
        birthday = c.decodeLenientOptionalString(forKey: .birthday)
        profilePath = c.decodeLenientOptionalString(forKey: .profilePath)
        roles = (try? c.decodeIfPresent(LossyDecodedArray<String>.self, forKey: .roles))?.elements ?? []
        imdbId = c.decodeLenientOptionalString(forKey: .imdbId)
        // Lossy on purpose: a sixth collection kind added server-side must drop that one row, not the
        // whole person.
        collectionKeys = (try? c.decodeIfPresent(
            LossyDecodedArray<PersonCollectionKind>.self, forKey: .collectionKeys
        ))?.elements ?? []
    }
}

// MARK: - Birthday

/// `"Birthday: June 9, 1963 (62 Years Old)"` — the hero's second line (`PersonHero.tsx:89-93`).
///
/// Pure so the arithmetic is testable without a view: React computes the age by calendar comparison,
/// decrementing when this year's birthday has not happened yet (`:52-62`), which is what
/// `Calendar.dateComponents` already does correctly across leap years and time zones.
public enum PersonBirthday {

    /// The wire format is TMDB's `yyyy-MM-dd`.
    public static func date(from wire: String?) -> Date? {
        guard let wire, !wire.isEmpty else { return nil }
        return wireFormatter.date(from: wire)
    }

    /// `toLocaleDateString('en-US', { month: 'long', day: 'numeric', year: 'numeric' })`
    /// (`PersonHero.tsx:66-70`) — **`en-US` explicitly**, not the device locale, because that is what
    /// React pins.
    public static func formatted(_ wire: String?) -> String? {
        guard let date = date(from: wire) else { return nil }
        return displayFormatter.string(from: date)
    }

    public static func age(_ wire: String?, now: Date = Date()) -> Int? {
        guard let date = date(from: wire) else { return nil }
        let years = Calendar.current.dateComponents([.year], from: date, to: now).year
        guard let years, years >= 0 else { return nil }
        return years
    }

    /// The whole line, or `nil` when there is no birthday — React omits the row entirely (`:89`).
    public static func line(_ wire: String?, now: Date = Date()) -> String? {
        guard let formatted = formatted(wire) else { return nil }
        guard let age = age(wire, now: now) else { return "Birthday: \(formatted)" }
        return "Birthday: \(formatted) (\(age) Years Old)"
    }

    private static let wireFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.setLocalizedDateFormatFromTemplate("MMMMdyyyy")
        return f
    }()
}
