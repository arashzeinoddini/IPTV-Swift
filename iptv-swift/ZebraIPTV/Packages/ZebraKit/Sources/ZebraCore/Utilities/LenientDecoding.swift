import Foundation

/// Decoding tolerance for provider-sourced payloads (**KI-23**).
///
/// Wire models whose fields originate at the Xtream provider must decode a *partial* payload the way
/// JavaScript does: a missing key is `undefined`, not an error. In Swift a single absent field would
/// otherwise throw and fail the whole `GET /v1/me` decode, which the splash screen's status-agnostic
/// `catch` (**KI-1**) turns into a forced logout.
///
/// Every helper below therefore follows one rule: **absent key, JSON `null`, or wrong JSON type →
/// the default. Never throw.** Wrong-type tolerance is not theoretical — the provider disagrees with
/// our API on several fields (**KI-20**): `active_cons` / `max_connections` are `String` here but
/// arrive as numbers, so `0` must decode as `"0"`.
///
/// These helpers are deliberately *not* used for identity fields (`id`, `email`, …): those stay
/// required, because a payload without them describes no usable object.
extension KeyedDecodingContainer {
    /// A `String` field that tolerates absence and numbers. A JSON number yields its digits
    /// (`0` → `"0"`); anything else unusable yields `defaultValue`.
    func decodeLenientString(forKey key: Key, default defaultValue: String = "") -> String {
        lenientString(forKey: key) ?? defaultValue
    }

    /// A `String?` field: missing, null, and unusable values are all `nil`.
    func decodeLenientOptionalString(forKey key: Key) -> String? {
        lenientString(forKey: key)
    }

    /// An `Int` field that tolerates absence, non-integral numbers, and all-digit strings.
    func decodeLenientInt(forKey key: Key, default defaultValue: Int = 0) -> Int {
        lenientInt(forKey: key) ?? defaultValue
    }

    /// An `Int?` field: missing, null, and unusable values are all `nil`.
    func decodeLenientOptionalInt(forKey key: Key) -> Int? {
        lenientInt(forKey: key)
    }

    /// A `Double?` field that tolerates absence, integers, and numeric strings.
    ///
    /// Added by S2: `voteAverage` arrives as a **number or a string** depending on the endpoint
    /// (S2 §3.1), and watch-progress seconds arrive as `Int` on one shape and `Double` on the other.
    /// Missing, null and unparseable values are all `nil`.
    func decodeLenientOptionalDouble(forKey key: Key) -> Double? {
        if let number = try? decodeIfPresent(Double.self, forKey: key), number.isFinite {
            return number
        }
        if let text = try? decodeIfPresent(String.self, forKey: key) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let number = Double(trimmed), number.isFinite else { return nil }
            return number
        }
        return nil
    }

    /// A `[String]` field: missing, null, and any other shape yield `[]`.
    func decodeLenientStringArray(forKey key: Key) -> [String] {
        (try? decodeIfPresent([String].self, forKey: key)) ?? []
    }

    /// A nested model that must degrade to `nil` instead of failing its parent.
    ///
    /// This covers both "key absent" and "object present but undecodable" (e.g. a playlist without
    /// its required `id`) — a malformed nested object must not cascade into a failed session decode.
    func decodeLenientNested<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        try? decodeIfPresent(type, forKey: key)
    }

    /// A `Bool` field coming from the Xtream provider, which types some flags as
    /// `boolean | string | number` (**KI-20**, e.g. `is_trial`).
    ///
    /// Real booleans and `"true"` / `"false"` behave exactly like `decodeLenientBool(forKey:default:)`;
    /// additionally a number is truthy when non-zero (`1` → `true`, `0` → `false`), matching JS.
    /// Missing, null, and unrecognized values yield `defaultValue`.
    func decodeProviderBool(forKey key: Key, default defaultValue: Bool = false) -> Bool {
        if let flag = try? decodeIfPresent(Bool.self, forKey: key) {
            return flag
        }
        if let text = try? decodeIfPresent(String.self, forKey: key), let flag = LenientBool.parse(text) {
            return flag
        }
        if let number = try? decodeIfPresent(Double.self, forKey: key), number.isFinite {
            return number != 0
        }
        return defaultValue
    }

    // MARK: - Shape sniffing

    private func lenientString(forKey key: Key) -> String? {
        if let text = try? decodeIfPresent(String.self, forKey: key) {
            return text
        }
        // The provider sends several declared-`String` fields as numbers (KI-20).
        if let whole = try? decodeIfPresent(Int.self, forKey: key) {
            return String(whole)
        }
        if let number = try? decodeIfPresent(Double.self, forKey: key), number.isFinite {
            return number == number.rounded() && abs(number) < 1e15
                ? String(Int64(number))
                : String(number)
        }
        return nil
    }

    private func lenientInt(forKey key: Key) -> Int? {
        if let whole = try? decodeIfPresent(Int.self, forKey: key) {
            return whole
        }
        if let number = try? decodeIfPresent(Double.self, forKey: key), number.isFinite,
           number > -9.2e18, number < 9.2e18 {
            return Int(number)
        }
        if let text = try? decodeIfPresent(String.self, forKey: key) {
            return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }
}
