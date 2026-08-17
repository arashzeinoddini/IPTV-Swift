import Foundation




struct FavoritesResponse: Decodable {
    let status: Int
    let success: Bool
    let message: String?
    let results: FavoritesResults
}

struct FavoritesResults: Decodable {
    let data: FavoritesData
    let pagination: FavoritesPagination
}

struct FavoritesData: Codable {
    let movie: [FavoriteItem]
    let series: [FavoriteItem]
    let live: [FavoriteItem]
    let person: [FavoriteItem]

    
    var isEmpty: Bool {
        movie.isEmpty && series.isEmpty && live.isEmpty && person.isEmpty
    }

    
    var totalCount: Int {
        movie.count + series.count + live.count + person.count
    }
}

struct FavoriteItem: Codable, Identifiable, Hashable {
    let tmdbId: Int?
    let poster: String?
    let backdrop: String?
    let streamId: Int?
    let type: String
    let isPlayable: Bool?

    var id: String {
        if let streamId {
            return "\(type)_\(streamId)"
        }
        return "\(type)_\(tmdbId ?? 0)"
    }
}

struct FavoritesPagination: Decodable {
    let page: Int
    let perPage: Int
    let totalItems: Int
    let total: Int
    let hasNext: Bool
}




enum FavoritesState {
    case loading
    case loaded(FavoritesData)
    case empty(EmptyStateType)
    case error(String)

    enum EmptyStateType {
        case guest
        case newUser
        case expiredPlaylists
    }

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }

    
    var hasFavoritesContent: Bool {
        if case .loaded(let data) = self {
            return !data.isEmpty
        }
        return false
    }
}



struct FavoritesEmptyStateConfig {
    let title: String
    let description: String
    let buttonTitle: String?
    let buttonAction: FavoritesEmptyAction?

    enum FavoritesEmptyAction {
        case addPlaylist
        case managePlaylist
    }

    static func forState(_ type: FavoritesState.EmptyStateType) -> FavoritesEmptyStateConfig {
        switch type {
        case .guest:
            return FavoritesEmptyStateConfig(
                title: "No Favorites Yet",
                description: "Add your first playlist to start saving favorite movies, shows, and channels.",
                buttonTitle: "Add Play List",
                buttonAction: .addPlaylist
            )
        case .newUser:
            return FavoritesEmptyStateConfig(
                title: "No Favorites Yet",
                description: "Add channels or shows to quickly find them later.",
                buttonTitle: nil,
                buttonAction: nil
            )
        case .expiredPlaylists:
            return FavoritesEmptyStateConfig(
                title: "Favorites unavailable",
                description: "Your playlists have expired. Update or add a new one to restore access.",
                buttonTitle: "Manage Playlist",
                buttonAction: .managePlaylist
            )
        }
    }
}
