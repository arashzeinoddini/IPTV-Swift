import Foundation

/// The subtitle the user last chose, remembered per title.
///
/// The other two clients already do this and exchange it over the bridge: React persists it
/// (`lib/watching/subtitle-prefs.ts`), Flutter receives it as `preferredSubtitle` on `player.play` and
/// sends the user's manual pick back as `selectedSubtitle` on `player.progress`
/// (`platform_bridge/models/subtitle_preference.dart`). tvOS has no bridge and no webOS to keep the map
/// for it, so it keeps its own — same shape, same key scheme, same matching rules, so the day this does
/// move to the server all three agree on what is being stored.
///
/// **No track ids, ever.** mpv's `sid` and ExoPlayer's indices are positional: they change between
/// episodes of the same series, between two versions of the same film, and between players. A remembered
/// id would silently select the wrong language. Both other clients say this in their own comments, and
/// matching is by language and title everywhere.
public struct SubtitlePreference: Codable, Equatable, Sendable {
    /// `true` means the user explicitly turned subtitles **off** — which is a remembered choice, not the
    /// absence of one. "No preference" is `nil` where this type is optional.
    public let off: Bool
    public let language: String?
    public let title: String?

    public init(off: Bool, language: String? = nil, title: String? = nil) {
        self.off = off
        self.language = language?.isEmpty == true ? nil : language
        self.title = title?.isEmpty == true ? nil : title
    }
}

// MARK: - Which title a preference belongs to

/// What a preference is keyed by.
///
/// One preference per **series**, inherited by every episode — picking Persian on episode 1 should not
/// have to be repeated on episode 2 — and one per film. React's `buildSubtitlePrefKey`
/// (`subtitle-prefs.ts:38-47`) and its fallback: a series prefers the provider's `seriesId` and falls back
/// to `tmdbId`, so an episode launched without a `seriesId` still shares the series' preference rather
/// than starting its own.
public struct SubtitlePreferenceKey: Hashable, Sendable {
    public let rawValue: String

    /// `nil` for anything that cannot be keyed: live has no per-title subtitle choice worth keeping, and
    /// a title with no ids has nothing to key on.
    public init?(kind: FeedItemKind, tmdbId: Int?, seriesId: Int? = nil) {
        switch kind {
        case .live, .genre, .person:
            return nil
        case .series:
            guard let id = seriesId ?? tmdbId else { return nil }
            rawValue = "series:\(id)"
        case .movie:
            guard let id = tmdbId else { return nil }
            rawValue = "movie:\(id)"
        }
    }
}

// MARK: - Language codes

/// Turning the many spellings of a language into one.
///
/// A stream may label Persian `fa`, `fas`, `per` or `fa-IR`, and the track the user picked last week may
/// have been labelled differently from the one in front of them now. The alias table is React's
/// (`subtitle-prefs.ts:135-200`) and Flutter's (`subtitle_preference.dart:46-105`) — the same table in
/// three languages, and it has to stay that way or the clients will disagree about whether two tracks are
/// the same language.
public enum SubtitleLanguage {

    /// ISO 639-2/B and 639-2/T → 639-1 where one exists. Unknown codes pass through unchanged, which is
    /// deliberate: a language we have never heard of still matches itself.
    static let aliases: [String: String] = [
        "eng": "en", "per": "fa", "fas": "fa", "ger": "de", "deu": "de",
        "fre": "fr", "fra": "fr", "spa": "es", "ara": "ar", "rus": "ru",
        "tur": "tr", "ita": "it", "por": "pt", "dut": "nl", "nld": "nl",
        "swe": "sv", "chi": "zh", "zho": "zh", "jpn": "ja", "kor": "ko",
        "hin": "hi", "gre": "el", "ell": "el", "cze": "cs", "ces": "cs",
        "rum": "ro", "ron": "ro", "pol": "pl", "dan": "da", "fin": "fi",
        "nor": "no", "hun": "hu", "bul": "bg", "srp": "sr", "hrv": "hr",
        "ukr": "uk", "vie": "vi", "tha": "th", "ind": "id", "heb": "he",
        "urd": "ur", "ben": "bn", "tam": "ta", "tel": "te", "kur": "ku",
        "aze": "az", "kaz": "kk", "arm": "hy", "hye": "hy", "geo": "ka",
        "kat": "ka", "slo": "sk", "slk": "sk", "alb": "sq", "sqi": "sq",
        "mac": "mk", "mkd": "mk"
    ]

    /// Lowercased, region subtag dropped (`en-US` → `en`), aliases resolved.
    ///
    /// `nil` for empty, `und` and `unknown` — the codes a muxer writes when it does not know. Treating
    /// those as a language would make every unlabelled track match every other one.
    public static func normalized(_ language: String?) -> String? {
        guard let language else { return nil }
        let primary = language
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0 == "-" || $0 == "_" })
            .first
            .map(String.init) ?? ""
        guard !primary.isEmpty, primary != "und", primary != "unknown" else { return nil }
        return aliases[primary] ?? primary
    }

    /// Every spelling mpv might use for a canonical code — `en` → `["en", "eng"]`.
    ///
    /// This is what `slang` takes, and `slang` is the cheap path: a language preselected **before** the
    /// file opens costs nothing, while switching `sid` afterwards makes mpv flush its demuxer cache and
    /// re-read (mpv#7780/#8422) — the stall that showed up as a black frame. Flutter builds its `slang`
    /// the same way (`player_page_platform.dart:1386-1405`).
    public static func variants(of normalized: String) -> [String] {
        [normalized] + aliases.filter { $0.value == normalized }.keys.sorted()
    }

    /// Lowercased and trimmed, or `nil` when there is nothing to compare.
    public static func normalizedTitle(_ title: String?) -> String? {
        let normalized = title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized?.isEmpty == false ? normalized : nil
    }
}

// MARK: - Matching a preference to this stream's tracks

/// Anything with a language and a title can be matched. Keeps this file free of the player's types, which
/// is what lets it be tested without one. Both the subtitle and the audio track conform.
public protocol TrackDescribing {
    var trackLanguage: String? { get }
    var trackTitle: String? { get }
}

/// One remembered track, matched to whatever this stream happens to carry.
///
/// The order is React's `matchPreferredSubtitleTrack` (`subtitle-prefs.ts:222-247`) and Flutter's
/// `_matchPreferredSubtitle` (`player_page_platform.dart:1458-1490`), which are the same three rungs:
///
/// 1. **Same language**, with the title breaking a tie between several tracks in it — a stream often
///    carries two Persian tracks, one of them forced or signage-only, or two English audio tracks where
///    one is a commentary.
/// 2. **Title alone**, for the streams that label nothing but name everything ("Farsi/Persian").
/// 3. **Nothing**, and nothing means nothing: a stream without the chosen language must not fall back to
///    the first track it has. A language the user did not choose is worse than the default, and this is
///    the rung most likely to be "improved" into a bug later.
public enum TrackPreferenceMatcher {
    public static func match<Track: TrackDescribing>(
        language: String?,
        title: String?,
        in tracks: [Track]
    ) -> Track? {
        guard !tracks.isEmpty else { return nil }

        let preferredLanguage = SubtitleLanguage.normalized(language)
        let preferredTitle = SubtitleLanguage.normalizedTitle(title)

        if let preferredLanguage {
            let sameLanguage = tracks.filter {
                SubtitleLanguage.normalized($0.trackLanguage) == preferredLanguage
            }
            if !sameLanguage.isEmpty {
                if let preferredTitle,
                   let exact = sameLanguage.first(where: {
                       SubtitleLanguage.normalizedTitle($0.trackTitle) == preferredTitle
                   }) {
                    return exact
                }
                return sameLanguage.first
            }
        }

        if let preferredTitle {
            return tracks.first { SubtitleLanguage.normalizedTitle($0.trackTitle) == preferredTitle }
        }

        return nil
    }
}

/// The audio track the user last chose for a title.
///
/// The subtitle's sibling, and deliberately **not** the same type: a subtitle can be remembered as
/// explicitly *off*, and audio cannot — a film with the sound turned off is not a preference anyone
/// expresses through a track picker. Sharing one type would mean an `off` that is meaningless on one
/// half of it.
///
/// Neither React nor Flutter remembers audio today; this is tvOS asking for it. The shape is the
/// subtitle's minus `off`, so the bridge payload it would become is already obvious.
public struct AudioTrackPreference: Codable, Equatable, Sendable {
    public let language: String?
    public let title: String?

    public init(language: String? = nil, title: String? = nil) {
        self.language = language?.isEmpty == true ? nil : language
        self.title = title?.isEmpty == true ? nil : title
    }

    /// `nil` when a track carries neither — there would be nothing to match on next time, and storing it
    /// would only mask the absence of a real preference.
    public init?(language: String?, title: String?, requiringSomething: Bool) {
        guard language?.isEmpty == false || title?.isEmpty == false else { return nil }
        self.init(language: language, title: title)
    }

    public func match<Track: TrackDescribing>(in tracks: [Track]) -> Track? {
        TrackPreferenceMatcher.match(language: language, title: title, in: tracks)
    }
}

extension SubtitlePreference {

    /// The track in `tracks` this preference means, or `nil` — see `TrackPreferenceMatcher` for the rungs.
    ///
    /// A remembered `off` matches nothing by definition; the caller turns subtitles off instead of
    /// looking for a track.
    public func match<Track: TrackDescribing>(in tracks: [Track]) -> Track? {
        guard !off else { return nil }
        return TrackPreferenceMatcher.match(language: language, title: title, in: tracks)
    }
}
