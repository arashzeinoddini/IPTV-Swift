import Foundation

/// The email rule the login wizard applies, with the two messages the web client shows.
///
/// A pure function on purpose: validation runs on submit (react-hook-form's default `onSubmit`
/// mode), never while typing, so the caller decides *when* to ask.
public enum EmailValidator {
    /// Shown when the field is empty. The raw string is checked — the web client does not trim.
    public static let emptyMessage = "Email is required"

    /// Shown for anything non-empty that does not look like an address.
    public static let invalidMessage = "Please enter a valid email address"

    /// - Returns: `nil` when `email` is acceptable, otherwise the message to display.
    public static func validate(_ email: String) -> String? {
        guard !email.isEmpty else { return emptyMessage }
        guard matchesAddressShape(email) else { return invalidMessage }
        return nil
    }

    // MARK: - Shape

    /// `local@domain.tld`: a dot-separated local part, a single `@`, and a domain with at least one
    /// dot, and a TLD of at least two letters — zod's `.email()` requires that last part, so `a@b.c`
    /// is rejected here exactly as it is on the web. Because every dot must be followed by at least
    /// one more character, leading, trailing and consecutive dots are all rejected on both sides; no
    /// character class admits whitespace, and `@` itself appears in neither, so `a@@b.com` cannot
    /// match either.
    ///
    /// `\A` / `\z` rather than `^` / `$`: ICU's `$` also matches before a trailing newline.
    private static let pattern =
        #"\A[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+)*"# +
        #"@(?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}\z"#

    private static let expression = try? NSRegularExpression(pattern: pattern)

    private static func matchesAddressShape(_ email: String) -> Bool {
        guard let expression else { return false }
        let range = NSRange(email.startIndex..<email.endIndex, in: email)
        return expression.firstMatch(in: email, range: range) != nil
    }
}
