import Foundation
import ZebraCore
@testable import FeatureDetails

/// Shared fixtures. Every value here is the *uninteresting* one, so a test's own arguments are the only
/// thing that differs from the default and the reader can see the case at a glance.
enum Fx {

    static func gate(
        isGuest: Bool = false,
        subscriptionActive: Bool = true,
        hasPlaylist: Bool = true,
        playlistExpired: Bool = false
    ) -> AuthSnapshot {
        AuthSnapshot(
            isAuthenticated: !isGuest,
            isGuest: isGuest,
            subscriptionActive: subscriptionActive,
            hasUsedFreeTrial: false,
            hasPlaylist: hasPlaylist,
            playlistExpired: playlistExpired
        )
    }

    static func content(
        kind: ContentKind = .movie,
        tmdbId: Int = 550,
        title: String = "Fight Club",
        runtime: Int? = 139,
        year: Int? = 1999
    ) -> ContentStatic {
        ContentStatic(
            tmdbId: tmdbId,
            type: kind,
            title: title,
            overview: "An overview.",
            posterPath: "https://img.example/poster.jpg",
            backdropPath: "https://img.example/backdrop.jpg",
            voteAverage: 8.4,
            genres: [],
            trailers: [],
            originalLanguage: "en",
            releaseDate: "1999-10-15",
            year: year,
            runtime: runtime
        )
    }

    static func movieVersion(
        streamId: Int = 11,
        title: String = "1080p Source",
        url: String? = "http://provider/movie/u/p/11.mp4",
        isSelected: Bool = false
    ) -> ContentVersion {
        ContentVersion(
            handle: .stream(streamId), title: title, playbackUrl: url, isSelected: isSelected
        )
    }

    static func seriesVersion(
        seriesId: Int = 77,
        title: String = "Main Source",
        isSelected: Bool = false
    ) -> ContentVersion {
        ContentVersion(handle: .series(seriesId), title: title, playbackUrl: nil, isSelected: isSelected)
    }

    static func episode(
        season: Int = 1,
        number: Int = 1,
        title: String = "Pilot",
        streamId: Int? = 5001,
        url: String? = "http://provider/series/u/p/5001.mp4"
    ) -> SeasonEpisode {
        SeasonEpisode(
            seasonNumber: season,
            episodeNumber: number,
            title: title,
            plot: "plot",
            brief: "brief",
            averageVote: 7.5,
            airDate: "2020-01-01",
            backdropPath: "https://img.example/still.jpg",
            streamId: streamId,
            playbackUrl: url
        )
    }

    static func season(_ number: Int = 1, episodes: [SeasonEpisode]? = nil) -> ContentSeason {
        let list = episodes ?? [episode(season: number, number: 1), episode(season: number, number: 2)]
        return ContentSeason(
            seasonNumber: number,
            name: "Season \(number)",
            episodeCount: list.count,
            episodes: list
        )
    }

    static func progress(
        current: Double? = 600,
        duration: Double? = 3_000,
        season: Int? = nil,
        episode: Int? = nil,
        streamId: Int? = nil,
        seriesId: Int? = nil
    ) -> WatchProgress {
        WatchProgress(
            current: current,
            duration: duration,
            season: season,
            episode: episode,
            streamId: streamId,
            seriesId: seriesId
        )
    }
}
