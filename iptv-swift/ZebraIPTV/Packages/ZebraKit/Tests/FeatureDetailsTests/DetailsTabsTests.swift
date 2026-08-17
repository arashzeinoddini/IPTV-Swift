import XCTest
import ZebraCore
@testable import FeatureDetails

final class DetailsTabsTests: XCTestCase {

    private func resolve(
        kind: ContentKind = .series,
        isPlayable: Bool = true,
        hasVersion: Bool = true,
        isGuest: Bool = false,
        versionsCount: Int = 3,
        seasons: [ContentSeason] = [],
        seasonsLoading: Bool = false
    ) -> [DetailsTab] {
        DetailsTabs.resolve(
            kind: kind,
            isPlayable: isPlayable,
            hasVersion: hasVersion,
            isGuest: isGuest,
            versionsCount: versionsCount,
            seasons: seasons,
            seasonsLoading: seasonsLoading
        )
    }

    // MARK: - The versions tab's four gates

    func testVersionsTabNeedsAllFourConditions() {
        XCTAssertEqual(resolve(kind: .movie).first, .versions(count: 3))
        XCTAssertNotEqual(resolve(kind: .movie, isPlayable: false).first, .versions(count: 3))
        XCTAssertNotEqual(resolve(kind: .movie, hasVersion: false).first, .versions(count: 3))
        XCTAssertNotEqual(resolve(kind: .movie, isGuest: true).first, .versions(count: 3))
        XCTAssertNotEqual(resolve(kind: .movie, versionsCount: 0).first, .versions(count: 3))
    }

    func testVersionCountCopyIsSingularAtOne() {
        XCTAssertEqual(DetailsTab.versions(count: 1).subtitle, "1 version")
        XCTAssertEqual(DetailsTab.versions(count: 4).subtitle, "4 versions")
    }

    // MARK: - Seasons

    func testAMovieNeverGetsSeasonTabsEvenWhileSeasonsWouldBeLoading() {
        XCTAssertEqual(resolve(kind: .movie, seasonsLoading: true).map(\.id),
                       ["versions", "trailers", "cast-crew", "more-like-this"])
    }

    func testOneTabPerSeasonWithItsMergedEpisodeCount() {
        let tabs = resolve(seasons: [Fx.season(1), Fx.season(2, episodes: [Fx.episode(season: 2)])])
        XCTAssertEqual(tabs[1], .season(number: 1, episodeCount: 2))
        XCTAssertEqual(tabs[2], .season(number: 2, episodeCount: 1))
        XCTAssertEqual(tabs[2].subtitle, "1 episodes")
        XCTAssertEqual(tabs[1].subtitle, "2 episodes")
    }

    func testThreeShimmerPillsWhileTheSeasonsLoad() {
        let tabs = resolve(seasonsLoading: true)
        XCTAssertEqual(
            tabs.map(\.id),
            ["versions", "season-placeholder-0", "season-placeholder-1", "season-placeholder-2",
             "trailers", "cast-crew", "more-like-this"]
        )
    }

    /// Loaded seasons win over a stale loading flag — a shimmer must never cover content that has
    /// already arrived.
    func testLoadedSeasonsBeatTheLoadingFlag() {
        let tabs = resolve(seasons: [Fx.season(1)], seasonsLoading: true)
        XCTAssertEqual(tabs[1], .season(number: 1, episodeCount: 2))
    }

    /// A shimmer pill is not a focus candidate — walking into one is a dead end (focus-playbook rule 4).
    func testPlaceholdersAreNotFocusable() {
        XCTAssertFalse(DetailsTab.seasonPlaceholder(index: 0).isFocusable)
        XCTAssertTrue(DetailsTab.season(number: 1, episodeCount: 1).isFocusable)
        XCTAssertTrue(DetailsTab.trailers.isFocusable)
    }

    // MARK: - The three static tabs

    func testTheThreeStaticTabsAreAlwaysLastAndAlwaysPresent() {
        for tabs in [resolve(), resolve(isGuest: true), resolve(isPlayable: false),
                     resolve(kind: .movie, versionsCount: 0)] {
            XCTAssertEqual(tabs.suffix(3), [.trailers, .castCrew, .moreLikeThis])
        }
    }

    /// **The three static tabs carry no count.** React gives all three `subtitle: ""` explicitly
    /// (`DetailsTabs.tsx:134-153`); the board's `3 video` / `5 video` were read off a screenshot, and
    /// the board is not the authority on what is on the screen.
    func testTheStaticTabsCarryNoCount() {
        XCTAssertEqual(DetailsTab.trailers.subtitle, "")
        XCTAssertEqual(DetailsTab.castCrew.subtitle, "")
        XCTAssertEqual(DetailsTab.moreLikeThis.subtitle, "")
    }

    /// React's copy: `${episodeCount} episodes` is **always plural** (`DetailsTabs.tsx:106`), while
    /// versions pluralise properly (`:88`).
    func testTheCountCopyIsReacts() {
        XCTAssertEqual(DetailsTab.season(number: 1, episodeCount: 10).subtitle, "10 episodes")
        XCTAssertEqual(DetailsTab.season(number: 1, episodeCount: 1).subtitle, "1 episodes")
        XCTAssertEqual(DetailsTab.versions(count: 8).subtitle, "8 versions")
        XCTAssertEqual(DetailsTab.versions(count: 1).subtitle, "1 version")
    }

    // MARK: - The default panel

    func testTheDefaultPanelIsVersionsOnlyWhenPlayableAndNotAGuest() {
        XCTAssertTrue(DetailsTabs.showsVersionsByDefault(isPlayable: true, isGuest: false))
        XCTAssertFalse(DetailsTabs.showsVersionsByDefault(isPlayable: false, isGuest: false))
        XCTAssertFalse(DetailsTabs.showsVersionsByDefault(isPlayable: true, isGuest: true))
    }
}
