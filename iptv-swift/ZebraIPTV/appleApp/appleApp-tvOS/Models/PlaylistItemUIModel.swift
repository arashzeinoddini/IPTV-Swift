import Foundation



struct PlaylistItemUIModel: Identifiable, Equatable {
    let id: String
    let name: String
    let isAddAction: Bool
    let isSelected: Bool
    let expireAt: String?
    
    
    var isExpired: Bool {
        guard let expireAt = expireAt, !expireAt.isEmpty else { return false }
        guard let expireDate = parseDate(expireAt) else { return false }
        return expireDate < Date()
    }
    
    
    var daysUntilExpiration: Int? {
        guard let expireAt = expireAt, !expireAt.isEmpty else { return nil }
        guard let expireDate = parseDate(expireAt) else { return nil }
        let calendar = Calendar.current
        let components = calendar.dateComponents([.day], from: Date(), to: expireDate)
        return components.day
    }

    init(
        id: String = UUID().uuidString,
        name: String,
        isAddAction: Bool = false,
        isSelected: Bool = false,
        expireAt: String? = nil
    ) {
        self.id = id
        self.name = name
        self.isAddAction = isAddAction
        self.isSelected = isSelected
        self.expireAt = expireAt
    }

    
    static func addNewTile() -> PlaylistItemUIModel {
        PlaylistItemUIModel(
            id: "playlists-add-tile",
            name: "Add Playlist",
            isAddAction: true
        )
    }
    
    
    private func parseDate(_ dateString: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: dateString) ?? ISO8601DateFormatter().date(from: dateString)
    }
}
