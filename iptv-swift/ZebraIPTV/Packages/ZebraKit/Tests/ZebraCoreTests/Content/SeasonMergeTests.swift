import XCTest
@testable import ZebraCore

/// The sensitive half of S7. Every case maps to one numbered rule in `SeasonMerge`'s doc comment,
/// which in turn maps to a line range in `useGetSeriesSeasonsVersionsQuery.ts:189-359`.
final class SeasonMergeTests: XCTestCase {

    private let credentials = PlaylistCredentials(
        providerUrl: "http://provider.example",
        username: "u",
        password: "p"
    )

    // MARK: - Fixtures

    private func tmdbEpisode(
        _ number: Int,
        season: Int = 1,
        title: String? = nil,
        plot: String = "tmdb plot",
        airDate: String = "2020-01-01",
        vote: Double = 8.5
    ) -> SeasonEpisode {
        SeasonEpisode(
            seasonNumber: season,
            episodeNumber: number,
            title: title ?? "TMDB Episode \(number)",
            tmdbId: "t\(number)",
            duration: "45",
            plot: plot,
            brief: "tmdb brief",
            averageVote: vote,
            airDate: airDate,
            backdropPath: "/tmdb-still.jpg"
        )
    }

    private func tmdbSeason(_ number: Int, episodes: [SeasonEpisode], name: String? = nil) -> ContentSeason {
        ContentSeason(
            seasonNumber: number,
            name: name ?? "TMDB Season \(number)",
            episodeCount: episodes.count,
            episodes: episodes,
            tmdbId: "s\(number)",
            cover: "/tmdb-cover.jpg"
        )
    }

    private func providerEpisode(
        _ number: Int,
        id: String? = nil,
        title: String? = "Provider Episode",
        ext: String? = "mkv",
        plot: String? = "provider plot",
        image: String? = "/provider-still.jpg",
        rating: Double? = 6.0
    ) -> ProviderEpisode {
        ProviderEpisode(
            id: id ?? "\(1000 + number)",
            episodeNum: number,
            title: title,
            containerExtension: ext,
            info: .init(
                tmdbId: 900 + number,
                releasedate: "2021-02-03",
                plot: plot,
                duration: "40",
                movieImage: image,
                rating: rating
            )
        )
    }

    // MARK: - Rule 1 — no provider data

    func testNoProviderDataYieldsNoSeasonsRatherThanTheTMDBList() {
        let tmdb = [tmdbSeason(1, episodes: [tmdbEpisode(1), tmdbEpisode(2)])]

        XCTAssertEqual(SeasonMerge.merge(tmdb: tmdb, provider: nil, credentials: credentials), [])
        XCTAssertEqual(
            SeasonMerge.merge(tmdb: tmdb, provider: ProviderSeriesInfo(episodes: [:]), credentials: credentials),
            [],
            "an empty episodes map is the same 'nothing' as a failed request — KI-47"
        )
    }

    // MARK: - Rule 4a-i — the episode exists in both

    func testEpisodeInBothKeepsTMDBTextAndTakesProviderPlayability() {
        let merged = SeasonMerge.merge(
            tmdb: [tmdbSeason(1, episodes: [tmdbEpisode(1)])],
            provider: ProviderSeriesInfo(episodes: ["1": [providerEpisode(1, id: "555")]]),
            credentials: credentials
        )

        let episode = try? XCTUnwrap(merged.first?.episodes.first)
        XCTAssertEqual(episode?.title, "TMDB Episode 1")
        XCTAssertEqual(episode?.plot, "tmdb plot")
        XCTAssertEqual(episode?.airDate, "2020-01-01")
        XCTAssertEqual(episode?.averageVote, 8.5)
        XCTAssertEqual(episode?.backdropPath, "/tmdb-still.jpg")
        XCTAssertEqual(episode?.streamId, 555, "playability is the provider's contribution")
        XCTAssertEqual(episode?.playbackUrl, "http://provider.example/series/u/p/555.mkv")
    }

    // MARK: - Rule 4a-ii — TMDB only

    func testEpisodeTMDBHasAndTheProviderDoesNotIsDroppedSilently() {
        let merged = SeasonMerge.merge(
            tmdb: [tmdbSeason(1, episodes: [tmdbEpisode(1), tmdbEpisode(2), tmdbEpisode(3)])],
            provider: ProviderSeriesInfo(episodes: ["1": [providerEpisode(1), providerEpisode(3)]]),
            credentials: credentials
        )

        XCTAssertEqual(merged.first?.episodes.map(\.episodeNumber), [1, 3])
        XCTAssertEqual(merged.first?.episodeCount, 2, "the count is the merged count, not TMDB's 3")
    }

    // MARK: - Rule 4a-iii — provider only, inside a known season

    func testEpisodeOnlyTheProviderHasIsAppendedWithProviderMetadata() {
        let merged = SeasonMerge.merge(
            tmdb: [tmdbSeason(1, episodes: [tmdbEpisode(1)])],
            provider: ProviderSeriesInfo(episodes: [
                "1": [providerEpisode(1), providerEpisode(2, title: nil)]
            ]),
            credentials: credentials
        )

        let stranger = merged.first?.episodes.last
        XCTAssertEqual(stranger?.episodeNumber, 2)
        XCTAssertEqual(stranger?.title, "Episode 2", "no provider title falls back to the number")
        XCTAssertEqual(stranger?.plot, "provider plot")
        XCTAssertEqual(stranger?.brief, "provider plot", "one blob of provider text fills both fields")
        XCTAssertEqual(stranger?.averageVote, 6.0)
        XCTAssertEqual(stranger?.airDate, "2021-02-03")
        XCTAssertEqual(stranger?.backdropPath, "/provider-still.jpg")
    }

    // MARK: - Rule 4b / rule 2 — whole seasons

    func testSeasonOnlyTheProviderHasIsBuiltFromTheProvider() {
        let merged = SeasonMerge.merge(
            tmdb: [tmdbSeason(1, episodes: [tmdbEpisode(1)])],
            provider: ProviderSeriesInfo(episodes: [
                "1": [providerEpisode(1)],
                "2": [providerEpisode(1), providerEpisode(2)]
            ]),
            credentials: credentials
        )

        XCTAssertEqual(merged.map(\.seasonNumber), [1, 2])
        let strangerSeason = merged.last
        XCTAssertEqual(strangerSeason?.name, "Season 2")
        XCTAssertEqual(strangerSeason?.cover, "/provider-still.jpg")
        XCTAssertEqual(strangerSeason?.episodeCount, 2)
    }

    func testSeasonOnlyTMDBHasIsNotShown() {
        let merged = SeasonMerge.merge(
            tmdb: [
                tmdbSeason(1, episodes: [tmdbEpisode(1)]),
                tmdbSeason(2, episodes: [tmdbEpisode(1, season: 2)])
            ],
            provider: ProviderSeriesInfo(episodes: ["1": [providerEpisode(1)]]),
            credentials: credentials
        )

        XCTAssertEqual(merged.map(\.seasonNumber), [1], "the provider gates the list — owner ruling D1")
    }

    // MARK: - Rule 3

    func testProviderSeasonWithNoEpisodesIsSkipped() {
        let merged = SeasonMerge.merge(
            tmdb: [tmdbSeason(1, episodes: [tmdbEpisode(1)])],
            provider: ProviderSeriesInfo(episodes: ["1": [providerEpisode(1)], "2": []]),
            credentials: credentials
        )

        XCTAssertEqual(merged.map(\.seasonNumber), [1])
    }

    // MARK: - KI-49 — the field failure mode

    func testTotalEpisodeNumberMismatchYieldsProviderOnlyMetadata() {
        // The provider numbers 0-based; TMDB numbers 1-based. Nothing matches.
        let merged = SeasonMerge.merge(
            tmdb: [tmdbSeason(1, episodes: [tmdbEpisode(1), tmdbEpisode(2), tmdbEpisode(3)])],
            provider: ProviderSeriesInfo(episodes: [
                "1": [providerEpisode(0), providerEpisode(1), providerEpisode(2)]
            ]),
            credentials: credentials
        )

        let season = merged.first
        XCTAssertEqual(season?.episodeCount, 3, "a plausible count — which is why this is hard to spot")

        // Episode 1 exists in both numbering schemes, so it is the one that *does* match and keeps
        // its TMDB text. Episodes 0 and 2 are provider strangers.
        let stranger = season?.episodes.first { $0.episodeNumber == 0 }
        XCTAssertEqual(stranger?.plot, "provider plot", "KI-49: TMDB text is gone")
        XCTAssertEqual(stranger?.airDate, "2021-02-03")
        XCTAssertEqual(stranger?.averageVote, 6.0)

        // And the TMDB episode that had no counterpart is simply gone.
        XCTAssertNil(
            season?.episodes.first { $0.title == "TMDB Episode 3" },
            "KI-49: the TMDB episode with no provider counterpart is dropped without a diagnostic"
        )
    }

    // MARK: - Ordering

    func testSeasonsAndEpisodesAreSortedNumericallyNotLexically() {
        let merged = SeasonMerge.merge(
            tmdb: [],
            provider: ProviderSeriesInfo(episodes: [
                "10": [providerEpisode(2), providerEpisode(10), providerEpisode(1)],
                "2": [providerEpisode(1)]
            ]),
            credentials: credentials
        )

        XCTAssertEqual(merged.map(\.seasonNumber), [2, 10], "\"10\" must not sort before \"2\"")
        XCTAssertEqual(merged.last?.episodes.map(\.episodeNumber), [1, 2, 10])
    }

    func testUnparseableSeasonKeyIsDropped() {
        let merged = SeasonMerge.merge(
            tmdb: [],
            provider: ProviderSeriesInfo(episodes: ["specials": [providerEpisode(1)], "1": [providerEpisode(1)]]),
            credentials: credentials
        )

        XCTAssertEqual(merged.map(\.seasonNumber), [1])
    }

    // MARK: - The playback URL

    func testPlaybackURLDefaultsToMP4AndDoesNotDoubleATrailingSlash() {
        let merged = SeasonMerge.merge(
            tmdb: [],
            provider: ProviderSeriesInfo(episodes: ["1": [providerEpisode(1, id: "77", ext: nil)]]),
            credentials: PlaylistCredentials(
                providerUrl: "http://provider.example/",
                username: "user",
                password: "pass"
            )
        )

        XCTAssertEqual(
            merged.first?.episodes.first?.playbackUrl,
            "http://provider.example/series/user/pass/77.mp4",
            "mp4 is React's default; the shipped tvOS app's 'ts' is the outlier"
        )
    }

    func testNonIntegerProviderIDLeavesTheEpisodeListedButUnplayable() {
        let merged = SeasonMerge.merge(
            tmdb: [],
            provider: ProviderSeriesInfo(episodes: ["1": [providerEpisode(1, id: "not-a-number")]]),
            credentials: credentials
        )

        let episode = merged.first?.episodes.first
        XCTAssertEqual(episode?.episodeNumber, 1, "the episode is still listed, as it is in React")
        XCTAssertNil(episode?.streamId)
        XCTAssertNil(
            episode?.playbackUrl,
            "React builds '.../NaN.mp4' here; we decline to invent a URL out of a JS artefact"
        )
    }

    // MARK: - The shipped tvOS app's bug, explicitly not reproduced

    func testEpisodeNumberComesFromEpisodeNumNotTheArrayIndex() {
        // A sparse, out-of-order provider array. `DetailSeriesInfoLoader.swift:180` would number these
        // 1, 2, 3 by position; the correct answer is 7, 3, 12.
        let merged = SeasonMerge.merge(
            tmdb: [],
            provider: ProviderSeriesInfo(episodes: [
                "1": [providerEpisode(7), providerEpisode(3), providerEpisode(12)]
            ]),
            credentials: credentials
        )

        XCTAssertEqual(merged.first?.episodes.map(\.episodeNumber), [3, 7, 12])
    }

    // MARK: - Season stamping

    func testMergedEpisodesCarryTheSeasonNumberTheyWereMergedUnder() {
        let merged = SeasonMerge.merge(
            tmdb: [tmdbSeason(4, episodes: [tmdbEpisode(1, season: 0)])],
            provider: ProviderSeriesInfo(episodes: ["4": [providerEpisode(1), providerEpisode(2)]]),
            credentials: credentials
        )

        XCTAssertEqual(merged.first?.episodes.map(\.seasonNumber), [4, 4])
    }
}
