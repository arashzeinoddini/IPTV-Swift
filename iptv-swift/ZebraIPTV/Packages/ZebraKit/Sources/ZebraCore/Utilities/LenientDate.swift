import Foundation

/// Date parsing for a backend that sends the same instant in three different shapes:
/// ISO-8601 strings (with or without fractional seconds), unix **seconds** as an all-digit string,
/// and unix seconds/milliseconds as numbers.
///
/// Wire models keep every date field as `String` (see the model files) — parsing is opt-in through
/// this helper, because real payloads carry empty strings (`exp_date: ""`) and unix-seconds strings
/// where an ISO date is declared, so decoding straight into `Date` would either throw or lose parity
/// with the web client.
///
/// Nothing here ever throws: unparseable input is `nil`.
public enum LenientDate {
    /// Numeric values below this are unix seconds; at or above, unix milliseconds.
    private static let millisecondThreshold: Double = 1_000_000_000_000

    /// Parses a wire date string.
    ///
    /// - An all-digit string is unix **seconds** (`"1799856714"` → 2027-01-13), matching the web
    ///   client's `/^\d+$/.test(value) ? new Date(Number(value) * 1000) : new Date(value)`.
    /// - Otherwise ISO-8601 is attempted, both with (`2026-01-12T18:33:27.628Z`) and without
    ///   (`2026-01-01T00:00:00Z`) fractional seconds.
    /// - `nil`, empty/whitespace, and unparseable input return `nil`.
    public static func parse(_ value: String?) -> Date? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }

        if trimmed.allSatisfy({ $0.isASCII && $0.isNumber }), let seconds = Double(trimmed) {
            return Date(timeIntervalSince1970: seconds)
        }

        return fractionalSecondsFormatter.date(from: trimmed) ?? internetDateTimeFormatter.date(from: trimmed)
    }

    /// Parses a numeric wire date: `< 1e12` is unix seconds, otherwise unix milliseconds.
    /// `nil` and non-finite input return `nil`.
    public static func parse(unix value: Double?) -> Date? {
        guard let value, value.isFinite else { return nil }
        let seconds = abs(value) < millisecondThreshold ? value : value / 1000
        return Date(timeIntervalSince1970: seconds)
    }

    /// ISO-8601 in UTC with millisecond precision — the exact format JavaScript's
    /// `Date.prototype.toISOString()` emits, so normalized dates stay byte-comparable with the
    /// web client's persisted values.
    public static func isoString(from date: Date) -> String {
        fractionalSecondsFormatter.string(from: date)
    }

    // MARK: - Formatters

    // `ISO8601DateFormatter` is only mutated at construction time; both instances are read-only
    // afterwards, so sharing them across tasks is safe.
    private nonisolated(unsafe) static let fractionalSecondsFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    private nonisolated(unsafe) static let internetDateTimeFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()
}
