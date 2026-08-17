import Foundation

/// A playlist expiry rendered for display.
///
/// `days` is `Int?` because JavaScript's `formatExpiration` yields `NaN` for an unparseable date and
/// then renders the literal text `"Expires in NaN days"`. `nil` is the Swift stand-in for that `NaN`
/// (T1.3 §6.4 / §8).
public struct ExpirationInfo: Equatable, Sendable {
    /// Whole days until expiry, floored — negative once expired. `nil` only when `expireAt` could not
    /// be parsed at all.
    public let days: Int?
    public let text: String
    public let isExpired: Bool

    public init(days: Int?, text: String, isExpired: Bool) {
        self.days = days
        self.text = text
        self.isExpired = isExpired
    }
}

/// Days-until-expiry plus its display text, for a wire `expireAt`.
///
/// `now` is injected (never `Date()` inside the computation) so every caller — and every test — gets a
/// deterministic answer. Parsing goes through `LenientDate`, because `expireAt` carries an ISO string
/// on some records and unix **seconds** on others: it is sometimes populated from the provider's
/// `exp_date` (**KI-20**).
///
/// Faithful edge cases, all reproduced from the web client:
/// - missing/empty → `"No expiration date"`, `days: 0`, **not** expired;
/// - unparseable → `days: nil`, the literal `"Expires in NaN days"`, **not** expired (JS falls through
///   its `else` branch because every `NaN` comparison is `false`);
/// - anything less than 24 h in the future floors to `0` → `"Expires today"`.
public func formatExpiration(_ expireAt: String?, now: Date = Date()) -> ExpirationInfo {
    guard let expireAt, !expireAt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return ExpirationInfo(days: 0, text: "No expiration date", isExpired: false)
    }

    guard let expiry = LenientDate.parse(expireAt) else {
        return ExpirationInfo(days: nil, text: "Expires in NaN days", isExpired: false)
    }

    let milliseconds = expiry.timeIntervalSince(now) * 1000
    let flooredDays = (milliseconds / 86_400_000).rounded(.down)
    // An absurd wire value (e.g. a 400-digit "unix seconds" string) overflows to infinity; JS would
    // print NaN here too, and `Int(...)` would trap.
    guard flooredDays.isFinite, abs(flooredDays) < 9e15 else {
        return ExpirationInfo(days: nil, text: "Expires in NaN days", isExpired: false)
    }
    let days = Int(flooredDays)

    if days < 0 {
        let elapsed = abs(days)
        let text = elapsed == 1 ? "Expired 1 day ago" : "Expired \(elapsed) days ago"
        return ExpirationInfo(days: days, text: text, isExpired: true)
    }
    if days == 0 {
        return ExpirationInfo(days: 0, text: "Expires today", isExpired: false)
    }
    if days == 1 {
        return ExpirationInfo(days: 1, text: "Expires in 1 day", isExpired: false)
    }
    return ExpirationInfo(days: days, text: "Expires in \(days) days", isExpired: false)
}
