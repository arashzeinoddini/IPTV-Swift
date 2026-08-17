import Foundation



enum MetaButton: Hashable {
    /// Only present for a series that has one — see `VLCMetaButtons.availableButtons`.
    case nextEpisode
    case subtitle
    case audio
}

enum MetaPopupType {
    case audio
    case subtitle
}
