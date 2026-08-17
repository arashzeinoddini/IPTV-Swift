import Foundation
import ZebraCore




public struct PlayerContentMetadata {
    public let title: String
    public let description: String?
    public let thumbnailUrl: String?
    public let contentType: ContentType
    public let seasonNumber: Int?
    public let episodeNumber: Int?
    public let episodeTitle: String?
    /// Identity, for the things that are remembered per title rather than per playback — currently the
    /// subtitle preference. Optional because a stream can be opened without either.
    public let tmdbId: Int?
    public let seriesId: Int?

    public enum ContentType {
        case movie
        case episode
    }

    public init(
        title: String,
        description: String? = nil,
        thumbnailUrl: String? = nil,
        contentType: ContentType,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        episodeTitle: String? = nil,
        tmdbId: Int? = nil,
        seriesId: Int? = nil
    ) {
        self.title = title
        self.description = description
        self.thumbnailUrl = thumbnailUrl
        self.contentType = contentType
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.episodeTitle = episodeTitle
        self.tmdbId = tmdbId
        self.seriesId = seriesId
    }

    /// What the subtitle preference is keyed by. `nil` when the stream carries no identity to key on.
    public var subtitlePreferenceKey: SubtitlePreferenceKey? {
        SubtitlePreferenceKey(
            kind: contentType == .episode ? .series : .movie,
            tmdbId: tmdbId,
            seriesId: seriesId
        )
    }

    
    public var episodeInfo: String? {
        guard contentType == .episode else { return nil }

        var info = ""
        if let season = seasonNumber {
            info += "S\(season)"
        }
        if let episode = episodeNumber {
            if !info.isEmpty { info += " " }
            info += "E\(episode)"
        }
        if let episodeTitle = episodeTitle {
            if !info.isEmpty { info += " - " }
            info += episodeTitle
        }

        return info.isEmpty ? nil : info
    }
}
