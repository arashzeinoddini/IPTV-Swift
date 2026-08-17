import Foundation

/// The playlist attached to the signed-in user, as returned inside `/v1/me` and the Centrifugo login
/// push.
///
/// Field names are **verbatim from the wire**, including the snake_case group that comes straight
/// from the Xtream provider — the payload carries both `createdAt` and `created_at`, so a global
/// `.convertFromSnakeCase` key strategy would collide on this type. Decoders that handle this model
/// must therefore keep the default key strategy.
///
/// Date fields stay `String`: `expireAt` holds an ISO string on some records and unix seconds on
/// others, and `exp_date` / `rtmp_port` / `https_port` carry `""` in real payloads. Use
/// `LenientDate.parse(_:)` at the point of use.
///
/// Only `id` and `providerUrl` are required; everything else decodes leniently (see `init(from:)`
/// and `LenientDecoding.swift`), because a partial provider payload must behave like JavaScript's
/// `undefined` rather than logging the user out (**KI-23**).
public struct UserSelectedPlaylist: Codable, Equatable, Sendable {
    public let id: String
    public let userId: String
    public let providerUrl: String
    public let title: String
    public let isSelected: Bool
    /// Domain status of the playlist sync (e.g. `"success"`) — unrelated to the envelope's numeric
    /// `status`.
    public let status: String
    /// ISO string **or** unix-seconds string, depending on which writer produced the record.
    public let expireAt: String
    public let vodCount: Int
    public let seriesCount: Int
    public let liveCount: Int
    public let sameGroupId: String
    public let errorMessage: String?
    public let lastSyncAt: String
    public let createdAt: String
    public let updatedAt: String
    public let timezone: String

    // MARK: Provider (Xtream) fields — snake_case on the wire, kept as-is on purpose.

    public let rtmp_port: String
    public let https_port: String
    public let timestamp_now: Int
    public let server_protocol: String
    /// Unix seconds as a string; real payloads include `""`.
    public let exp_date: String
    public let is_trial: Bool
    public let password: String
    public let username: String
    /// Duplicate of `createdAt` — both are on the wire and both are kept (see KI-20).
    public let created_at: String
    public let active_cons: String
    public let max_connections: String
    public let allowed_output_formats: [String]

    // Key names are verbatim wire names, snake_case included — see the type doc.
    private enum CodingKeys: String, CodingKey {
        case id, userId, providerUrl, title, isSelected, status
        case expireAt, vodCount, seriesCount, liveCount, sameGroupId, errorMessage
        case lastSyncAt, createdAt, updatedAt, timezone
        case rtmp_port, https_port, timestamp_now, server_protocol, exp_date, is_trial
        case password, username, created_at, active_cons, max_connections, allowed_output_formats
    }

    /// **Only `id` and `providerUrl` are required.** Every other field falls back to its type's empty
    /// value when the key is absent, `null`, or of the wrong JSON type (**KI-23**).
    ///
    /// ⚠️ `userId`, `title`, `isSelected` and `status` used to be required too, and that was the bug
    /// behind the "I have a playlist and Home shows me *Add Playlist*" report. Staging's `/v1/me`
    /// returns `"title": null` for perfectly usable playlists; `try container.decode(String.self,
    /// forKey: .title)` threw, `CurrentUserData`'s `decodeLenientNested` swallowed the throw, and the
    /// whole playlist became `nil` — so `hasPlaylist` was `false` and `resolveHomeHeaderCard`
    /// correctly answered `.addPlaylist` to a lie.
    ///
    /// React cannot have that failure mode: `UserSelectedPlaylist` is a TypeScript interface, so the
    /// object is always whatever JSON arrived, and **`hasValidSelectedPlaylist` is the only validity
    /// gate** — it checks `id`, `providerUrl` and `username` and nothing else
    /// (`selected-playlist.ts:7-16`). Keeping `id`/`providerUrl` strict is outcome-identical to React
    /// (a record missing either fails `hasValidSelectedPlaylist` anyway) while preserving KI-23's
    /// "a playlist missing its `id` nils out, the user still decodes". No field React does not check
    /// may veto the record.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(String.self, forKey: .id)
        providerUrl = try container.decode(String.self, forKey: .providerUrl)

        userId = container.decodeLenientString(forKey: .userId)
        title = container.decodeLenientString(forKey: .title)
        isSelected = container.decodeLenientBool(forKey: .isSelected)
        status = container.decodeLenientString(forKey: .status)

        expireAt = container.decodeLenientString(forKey: .expireAt)
        vodCount = container.decodeLenientInt(forKey: .vodCount)
        seriesCount = container.decodeLenientInt(forKey: .seriesCount)
        liveCount = container.decodeLenientInt(forKey: .liveCount)
        sameGroupId = container.decodeLenientString(forKey: .sameGroupId)
        errorMessage = container.decodeLenientOptionalString(forKey: .errorMessage)
        lastSyncAt = container.decodeLenientString(forKey: .lastSyncAt)
        createdAt = container.decodeLenientString(forKey: .createdAt)
        updatedAt = container.decodeLenientString(forKey: .updatedAt)
        timezone = container.decodeLenientString(forKey: .timezone)

        rtmp_port = container.decodeLenientString(forKey: .rtmp_port)
        https_port = container.decodeLenientString(forKey: .https_port)
        timestamp_now = container.decodeLenientInt(forKey: .timestamp_now)
        server_protocol = container.decodeLenientString(forKey: .server_protocol)
        exp_date = container.decodeLenientString(forKey: .exp_date)
        is_trial = container.decodeProviderBool(forKey: .is_trial)
        password = container.decodeLenientString(forKey: .password)
        username = container.decodeLenientString(forKey: .username)
        created_at = container.decodeLenientString(forKey: .created_at)
        active_cons = container.decodeLenientString(forKey: .active_cons)
        max_connections = container.decodeLenientString(forKey: .max_connections)
        allowed_output_formats = container.decodeLenientStringArray(forKey: .allowed_output_formats)
    }
}
