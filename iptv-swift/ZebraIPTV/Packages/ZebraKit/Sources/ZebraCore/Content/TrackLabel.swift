import Foundation

/// What an audio or subtitle track is **called**, in the one shape all three clients show.
///
/// ## Why this exists
///
/// The same track was reading four different ways. For an MKV subtitle with `Name="Farsi"` and
/// `Language=per`:
///
/// | | shown |
/// |---|---|
/// | tvOS | `PER • SUBRIP` |
/// | Flutter | `FARSI` |
/// | webOS, HTML5 path | `PER` |
/// | webOS, MKV path | `Farsi` |
///
/// Every one of them starts from the same two fields — the container's own track name and its language
/// tag — and then composes a different string from them. tvOS's was the worst of the four, and in a way
/// worth naming: it built the human name correctly in `MPVTrackInfo.displayName` and then **threw it
/// away**, because its own `displayName` appended the language and the codec and only fell back to the
/// title when there was neither.
///
/// That is not only a cosmetic split. `TrackPreferenceMatcher` matches a remembered track on its language
/// and its **title**, so a title that differs between two clients is a remembered subtitle that does not
/// survive the trip between them.
///
/// ## The rule
///
/// Owner, 2026-08-09: *"label + language — `FA - Farsi`. If only one of them is there, show just that
/// one."*
///
///     code and label  →  "FA - Farsi"
///     code only       →  "FA"
///     label only      →  "Farsi"
///     neither         →  "Subtitle 3"
///
/// The code is the **normalised** language, so `per` and `fas` both read `FA` and one stream cannot spell
/// the same language two ways. The label is the container's, verbatim — it is the only part a human
/// wrote, so it is not upper-cased, abbreviated or reordered. Codec and channel count are gone from all
/// of them: they were tvOS's alone, and they are what made its rows unrecognisable beside the others'.
public enum TrackLabel {

    /// - Parameters:
    ///   - label: the container's own track name — mpv's `title`, Matroska's `Name`, HTML5's `label`.
    ///     Blank and whitespace count as absent.
    ///   - language: the raw language tag. Normalised here, so `per`/`fas`/`fa-IR` all give `FA`, and
    ///     `und`/`unknown` give nothing (`SubtitleLanguage.normalized`).
    ///   - fallback: what to say when the track carries neither — `"Subtitle 3"`, built by the caller
    ///     because only it knows the kind and the index.
    public static func make(label: String?, language: String?, fallback: String) -> String {
        let code = SubtitleLanguage.normalized(language)?.uppercased()
        let name = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (name?.isEmpty == false) ? name : nil

        switch (code, title) {
        case let (code?, title?):
            // A muxer that wrote the code into the name field as well — `lang=fa`, `Name="FA"` — would
            // otherwise read `FA - FA`.
            guard title.compare(code, options: .caseInsensitive) != .orderedSame else { return code }
            return "\(code)\(separator)\(title)"
        case let (code?, nil):
            return code
        case let (nil, title?):
            return title
        case (nil, nil):
            return fallback
        }
    }

    /// The one place the dash is written. Spaced, so it reads as a separator and not as a hyphenated word.
    public static let separator = " - "

    /// `"Audio 2"`, `"Subtitle 3"` — the last resort, and the only part of the label that is English
    /// rather than the stream's.
    public static func fallback(kind: Kind, index: Int) -> String {
        "\(kind.noun) \(index)"
    }

    public enum Kind: Sendable {
        case audio
        case subtitle

        var noun: String {
            switch self {
            case .audio: return "Audio"
            case .subtitle: return "Subtitle"
            }
        }
    }
}
