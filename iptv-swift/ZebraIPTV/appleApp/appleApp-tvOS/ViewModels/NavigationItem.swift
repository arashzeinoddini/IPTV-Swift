import SwiftUI
import ZebraCore

enum NavigationItem: String, CaseIterable, Hashable {
    case search
    case home
    case movies
    case seriesTvShows
    case liveTvChannel
    case favorites
    case playLists
    case account

    /// This item as the tab `BackAction` reasons about, and back again.
    ///
    /// **Written out rather than bridged through `rawValue`.** Three of the eight do not match —
    /// `seriesTvShows`/`liveTvChannel`/`playLists` here against React's `series`/`lives`/`playlists`
    /// (`constants/index.ts:61-70`) — so `NavigationTab(rawValue:)` returned `nil` for exactly those
    /// three, and Back on Series, Live TV and Playlists would have popped instead of moving to the rail.
    /// A switch makes that a compile error the day a case is added; a raw-value lookup makes it silence.
    var backTab: NavigationTab {
        switch self {
        case .search: return .search
        case .home: return .home
        case .movies: return .movies
        case .seriesTvShows: return .series
        case .liveTvChannel: return .lives
        case .favorites: return .favorites
        case .playLists: return .playlists
        case .account: return .account
        }
    }

    init(_ tab: NavigationTab) {
        switch tab {
        case .search: self = .search
        case .home: self = .home
        case .movies: self = .movies
        case .series: self = .seriesTvShows
        case .lives: self = .liveTvChannel
        case .favorites: self = .favorites
        case .playlists: self = .playLists
        case .account: self = .account
        }
    }

    var localizedString: String {
        switch self {
        case .home:
            return "Home"
        case .search:
            return "Search"
        case .movies:
            return "Movies"
        case .seriesTvShows:
            return "Series/ TV Shows"
        case .liveTvChannel:
            return "Live TV/ Channel"
        case .favorites:
            return "Favorites"
        case .playLists:
            return "Playlists"
        case .account:
            return "Account"
        }
    }

    var icon: String {
        switch self {
        case .home:
            return "house.fill"
        case .search:
            return "magnifyingglass"
        case .movies:
            return "movieclapper"
        case .seriesTvShows:
            return "tv"
        case .liveTvChannel:
            return "play.tv"
        case .favorites:
            return "star"
        case .playLists:
            return "list.and.film"
        case .account:
            return "person.crop.circle"
        }
    }
}
