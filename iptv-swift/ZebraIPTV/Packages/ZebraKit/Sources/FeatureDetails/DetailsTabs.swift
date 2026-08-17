import Foundation
import ZebraCore

/// One entry in the left column's tab list.
///
/// **Tabs switch on focus, not on Enter** — moving the remote down the column changes the right panel as
/// you go, in both apps (`DetailsTabs.tsx:159-173`, and the shipped `handleFocusChange`). That is
/// deliberate: on a TV "look at it" is cheaper than "select it", which makes the right panel a preview
/// rather than a destination. Enter on a tab does nothing; Right moves into the panel.
public enum DetailsTab: Equatable, Hashable, Sendable, Identifiable {
    case versions(count: Int)
    case season(number: Int, episodeCount: Int)
    /// One of the three shimmer pills that stand where the season tabs will be.
    case seasonPlaceholder(index: Int)
    /// **No count.** React gives all three static tabs `subtitle: ""` explicitly
    /// (`DetailsTabs.tsx:134-153`); the board's `3 video` / `5 video` are the board's.
    case trailers
    case castCrew
    case moreLikeThis

    public var id: String {
        switch self {
        case .versions: return "versions"
        case let .season(number, _): return "season-\(number)"
        case let .seasonPlaceholder(index): return "season-placeholder-\(index)"
        case .trailers: return "trailers"
        case .castCrew: return "cast-crew"
        case .moreLikeThis: return "more-like-this"
        }
    }

    public var title: String {
        switch self {
        case .versions: return DetailsStrings.availableVersions
        case let .season(number, _): return DetailsStrings.seasonTitle(number)
        case .seasonPlaceholder: return ""
        case .trailers: return DetailsStrings.trailers
        case .castCrew: return DetailsStrings.castAndCrew
        case .moreLikeThis: return DetailsStrings.moreLikeThis
        }
    }

    /// The right-aligned grey count. Empty for the three static tabs — React gives them empty
    /// subtitles explicitly (`DetailsTabs.tsx:134-153`) rather than omitting the slot, so the column
    /// stays aligned.
    public var subtitle: String {
        switch self {
        case let .versions(count): return DetailsStrings.versionCount(count)
        case let .season(_, episodeCount): return DetailsStrings.episodeCount(episodeCount)
        case .seasonPlaceholder, .trailers, .castCrew, .moreLikeThis: return ""
        }
    }

    /// A placeholder pill is **not focusable**: on tvOS a shimmer that takes focus is a dead end the user
    /// can walk into (focus-playbook rule 4).
    public var isFocusable: Bool {
        if case .seasonPlaceholder = self { return false }
        return true
    }
}

public enum DetailsTabs {
    /// Three, staggered `0.1 s × index` while the seasons load (`DetailsTabs.tsx:27-32, 106-130`).
    public static let seasonPlaceholderCount = 3
    public static let seasonPlaceholderStagger: TimeInterval = 0.1

    /// - Parameters:
    ///   - hasVersion: a version has been resolved. React's versions tab is gated on
    ///     `isPlayable && defaultVersion && !isGuest && versionsCount > 0` (`:82-92`) — all four.
    ///   - seasonsLoading: series only; replaces the season block with the placeholders.
    public static func resolve(
        kind: ContentKind,
        isPlayable: Bool,
        hasVersion: Bool,
        isGuest: Bool,
        versionsCount: Int,
        seasons: [ContentSeason],
        seasonsLoading: Bool
    ) -> [DetailsTab] {
        var tabs: [DetailsTab] = []

        if isPlayable, hasVersion, !isGuest, versionsCount > 0 {
            tabs.append(.versions(count: versionsCount))
        }

        if kind == .series {
            if seasons.isEmpty, seasonsLoading {
                tabs.append(contentsOf: (0..<seasonPlaceholderCount).map(DetailsTab.seasonPlaceholder))
            } else {
                tabs.append(contentsOf: seasons.map {
                    .season(number: $0.seasonNumber, episodeCount: $0.episodes.count)
                })
            }
        }

        tabs.append(contentsOf: [.trailers, .castCrew, .moreLikeThis])
        return tabs
    }

    /// What the right panel shows when **no tab is focused** — on entry, and again after Up on the first
    /// tab (`DetailsContentDisplay.tsx:30-41`, `DetailsTabs.tsx:200-208`).
    ///
    /// ⚠️ React's two siblings disagree here: the tab list gates on `isPlayable && defaultVersion` while
    /// the panel gates on the raw flag (research Q-12), so between "versions loaded, none playable" and
    /// "versions still loading" the panel can show a list whose tab is absent. Reproduced — the gate below
    /// is the raw flag, as `DetailsContentDisplay.tsx:24` has it.
    public static func showsVersionsByDefault(isPlayable: Bool, isGuest: Bool) -> Bool {
        isPlayable && !isGuest
    }
}
