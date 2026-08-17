import Foundation

/// Turns a feed image field into a `URL`.
///
/// **The server sends absolute URLs** in `poster` / `backdrop` — the shipped row does exactly
/// `item.posterPath.flatMap { URL(string: $0) }` (`FeedSectionRowView.swift:282`) with no image base
/// anywhere in the app or in KMP. So there is deliberately no TMDB prefix here: inventing one would be
/// inventing a contract. A relative path yields `nil`, which renders the sanctioned fallback tile —
/// the same thing the shipped card does.
///
/// Moved down from `FeatureHome` with the hero in S7: Details resolves the same fields from the same
/// server, so a second copy of this rule would be a second place for it to be wrong.
public enum FeedImageURL {
    public static func make(from path: String?) -> URL? {
        guard let path = path?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else {
            return nil
        }
        // **Protocol-relative, because a browser resolves it.** React hands the field straight to
        // `<img src>` (`FeedGridItem.tsx:444`), and `//host/path` there loads over the page's own scheme.
        // A `URL(string:)` would return a scheme-less URL that `LazyImageView` cannot fetch, so the one
        // scheme this platform ever serves over is supplied. This is the only rewriting that happens
        // here — see the type doc for why a TMDB or API prefix is not.
        let resolved = path.hasPrefix("//") ? "https:\(path)" : path
        guard let url = URL(string: resolved),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }
}
