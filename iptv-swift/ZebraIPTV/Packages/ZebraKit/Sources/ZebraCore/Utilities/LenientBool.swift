import Foundation

/// Boolean parsing for fields the backend sends either as real booleans or as the literal strings
/// `"true"` / `"false"` (the web client's `readBoolean`). Unrecognized input is `nil`; decoding
/// helpers fall back to a default instead of throwing.
public enum LenientBool {
    /// `"true"` / `"false"` (case-insensitive, whitespace-trimmed) → the matching `Bool`.
    /// Anything else, including `nil`, returns `nil`.
    public static func parse(_ value: String?) -> Bool? {
        switch value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }
}

extension KeyedDecodingContainer {
    /// Decodes a boolean that may arrive as a real boolean or as `"true"` / `"false"`.
    /// Missing, null, and unrecognized values yield `defaultValue`; never throws.
    func decodeLenientBool(forKey key: Key, default defaultValue: Bool = false) -> Bool {
        if let flag = try? decodeIfPresent(Bool.self, forKey: key) {
            return flag
        }
        if let text = try? decodeIfPresent(String.self, forKey: key), let flag = LenientBool.parse(text) {
            return flag
        }
        return defaultValue
    }

    /// Same as `decodeLenientBool(forKey:default:)`, but tries several key spellings in order
    /// (camelCase first, then snake_case) and returns the first recognizable value.
    func decodeLenientBool(forFirstOf keys: [Key], default defaultValue: Bool = false) -> Bool {
        for key in keys {
            if let flag = try? decodeIfPresent(Bool.self, forKey: key) {
                return flag
            }
            if let text = try? decodeIfPresent(String.self, forKey: key), let flag = LenientBool.parse(text) {
                return flag
            }
        }
        return defaultValue
    }
}
