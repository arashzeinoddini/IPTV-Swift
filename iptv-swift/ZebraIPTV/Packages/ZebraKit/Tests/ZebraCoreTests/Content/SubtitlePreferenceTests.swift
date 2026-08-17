import XCTest
@testable import ZebraCore

/// A stand-in for one of the player's subtitle tracks.
private struct Track: TrackDescribing, Equatable {
    let trackLanguage: String?
    let trackTitle: String?

    init(_ language: String?, _ title: String? = nil) {
        trackLanguage = language
        trackTitle = title
    }
}

/// What a title's preference is filed under.
final class SubtitlePreferenceKeyTests: XCTestCase {

    func testAMovieIsKeyedByItsTmdbId() {
        XCTAssertEqual(SubtitlePreferenceKey(kind: .movie, tmdbId: 550)?.rawValue, "movie:550")
    }

    /// **One preference per series, not per episode.** Choosing Persian on episode 1 must carry to
    /// episode 2 — otherwise the feature is worth very little on the content it matters most for.
    func testASeriesIsKeyedByItsSeriesId() {
        let first = SubtitlePreferenceKey(kind: .series, tmdbId: 1399, seriesId: 77)
        let second = SubtitlePreferenceKey(kind: .series, tmdbId: 1399, seriesId: 77)

        XCTAssertEqual(first?.rawValue, "series:77")
        XCTAssertEqual(first, second)
    }

    /// An episode launched without a provider series id still joins the series' preference rather than
    /// starting one of its own — React's same fallback.
    func testASeriesWithoutASeriesIdFallsBackToTmdbId() {
        XCTAssertEqual(SubtitlePreferenceKey(kind: .series, tmdbId: 1399)?.rawValue, "series:1399")
    }

    /// A channel has no per-title subtitle choice worth keeping, and no stable id space shared with
    /// movies — `movie:42` and a live stream 42 are not the same thing.
    func testLiveHasNoKey() {
        XCTAssertNil(SubtitlePreferenceKey(kind: .live, tmdbId: 42, seriesId: 42))
    }

    func testNothingToKeyOnMeansNoKey() {
        XCTAssertNil(SubtitlePreferenceKey(kind: .movie, tmdbId: nil))
        XCTAssertNil(SubtitlePreferenceKey(kind: .series, tmdbId: nil, seriesId: nil))
    }
}

/// The language table the three clients share.
final class SubtitleLanguageTests: XCTestCase {

    func testThreeLetterCodesResolveToTheirTwoLetterForm() {
        XCTAssertEqual(SubtitleLanguage.normalized("per"), "fa")
        XCTAssertEqual(SubtitleLanguage.normalized("fas"), "fa")
        XCTAssertEqual(SubtitleLanguage.normalized("eng"), "en")
    }

    func testRegionSubtagsAreDropped() {
        XCTAssertEqual(SubtitleLanguage.normalized("en-US"), "en")
        XCTAssertEqual(SubtitleLanguage.normalized("fa_IR"), "fa")
    }

    func testCaseAndPaddingDoNotMatter() {
        XCTAssertEqual(SubtitleLanguage.normalized("  ENG  "), "en")
    }

    /// **The codes a muxer writes when it does not know.** Treating them as a language would make every
    /// unlabelled track match every other unlabelled track, so a remembered Persian could land on Korean.
    func testTheUnknownCodesAreNotALanguage() {
        XCTAssertNil(SubtitleLanguage.normalized("und"))
        XCTAssertNil(SubtitleLanguage.normalized("unknown"))
        XCTAssertNil(SubtitleLanguage.normalized(""))
        XCTAssertNil(SubtitleLanguage.normalized(nil))
    }

    /// A language we have never heard of still has to match itself.
    func testAnUnknownCodePassesThrough() {
        XCTAssertEqual(SubtitleLanguage.normalized("xyz"), "xyz")
    }

    /// `slang` has to name every spelling mpv might see, or the cheap preselect misses and the switch
    /// falls back to the expensive one.
    func testVariantsCoverTheAliases() {
        XCTAssertEqual(Set(SubtitleLanguage.variants(of: "fa")), ["fa", "fas", "per"])
        XCTAssertEqual(Set(SubtitleLanguage.variants(of: "en")), ["en", "eng"])
    }

    func testTheCanonicalCodeIsAlwaysFirst() {
        XCTAssertEqual(SubtitleLanguage.variants(of: "fa").first, "fa")
    }
}

/// Finding the remembered track in *this* stream.
final class SubtitlePreferenceMatchingTests: XCTestCase {

    private let persian = SubtitlePreference(off: false, language: "fa", title: "Farsi")

    func testTheSameLanguageWins() {
        let tracks = [Track("en", "English"), Track("fa", "Persian")]

        XCTAssertEqual(persian.match(in: tracks), tracks[1])
    }

    /// Spelt differently in the stream than in the preference — the whole reason the alias table exists.
    func testALanguageSpeltDifferentlyStillMatches() {
        let tracks = [Track("eng"), Track("per")]

        XCTAssertEqual(persian.match(in: tracks), tracks[1])
    }

    /// A stream often carries two tracks in one language, one of them forced or signage-only. The title
    /// is what tells them apart.
    func testTheTitleBreaksATieWithinALanguage() {
        let tracks = [Track("fa", "Forced"), Track("fa", "Farsi")]

        XCTAssertEqual(persian.match(in: tracks), tracks[1])
    }

    func testWithNoTitleMatchTheFirstOfTheLanguageIsTaken() {
        let tracks = [Track("fa", "Signs"), Track("fa", "Songs")]

        XCTAssertEqual(persian.match(in: tracks), tracks[0])
    }

    /// Some streams label nothing and name everything.
    func testTheTitleAloneCanMatchWhenNoLanguageDoes() {
        let tracks = [Track(nil, "English"), Track(nil, "Farsi")]

        XCTAssertEqual(persian.match(in: tracks), tracks[1])
    }

    /// **Nothing means nothing.** A stream without the chosen language must show *no* subtitle rather
    /// than the first one it happens to carry — a language the user did not pick is worse than none, and
    /// this is the rung most likely to be "improved" into a bug later.
    func testAnAbsentLanguageMatchesNothingRatherThanAnything() {
        XCTAssertNil(persian.match(in: [Track("en", "English"), Track("de", "German")]))
    }

    /// A remembered *off* is a choice, and the caller acts on it directly — there is no track to find.
    func testOffMatchesNothing() {
        let off = SubtitlePreference(off: true)

        XCTAssertNil(off.match(in: [Track("fa", "Farsi")]))
    }

    func testAStreamWithNoSubtitlesMatchesNothing() {
        XCTAssertNil(persian.match(in: [Track]()))
    }

    /// Empty strings are not values. A preference built from a track with a blank language must not then
    /// match every blank-language track in the next stream.
    func testBlankFieldsAreTreatedAsAbsent() {
        let blank = SubtitlePreference(off: false, language: "", title: "")

        XCTAssertNil(blank.language)
        XCTAssertNil(blank.title)
        XCTAssertNil(blank.match(in: [Track("fa", "Farsi")]))
    }
}

/// The stored map.
@MainActor
final class SubtitlePreferenceStoreTests: XCTestCase {

    private var client: QueryClient!
    private let movie = SubtitlePreferenceKey(kind: .movie, tmdbId: 550)

    override func setUp() async throws {
        client = QueryClient(cache: QueryCache(), persister: InMemoryQueryPersister(), sleep: { _ in })
    }

    func testWhatIsSavedComesBack() {
        let choice = SubtitlePreference(off: false, language: "fa", title: "Farsi")

        SubtitlePreferenceStore.save(choice, for: movie, in: client)

        XCTAssertEqual(SubtitlePreferenceStore.preference(for: movie, in: client), choice)
    }

    func testATitleNeverWatchedHasNoPreference() {
        XCTAssertNil(SubtitlePreferenceStore.preference(for: movie, in: client))
    }

    /// **Off is a remembered choice, not the absence of one.** Storing it as `nil` would make the player
    /// re-enable subtitles on a title the user deliberately turned them off for.
    func testOffIsRemembered() {
        SubtitlePreferenceStore.save(SubtitlePreference(off: true), for: movie, in: client)

        XCTAssertEqual(SubtitlePreferenceStore.preference(for: movie, in: client)?.off, true)
    }

    func testTitlesDoNotShareAPreference() {
        let other = SubtitlePreferenceKey(kind: .movie, tmdbId: 680)
        SubtitlePreferenceStore.save(SubtitlePreference(off: false, language: "fa"), for: movie, in: client)
        SubtitlePreferenceStore.save(SubtitlePreference(off: false, language: "en"), for: other, in: client)

        XCTAssertEqual(SubtitlePreferenceStore.preference(for: movie, in: client)?.language, "fa")
        XCTAssertEqual(SubtitlePreferenceStore.preference(for: other, in: client)?.language, "en")
    }

    /// Every episode of a series reads and writes the one entry.
    func testEveryEpisodeOfASeriesSharesOneEntry() {
        let episodeOne = SubtitlePreferenceKey(kind: .series, tmdbId: 1399, seriesId: 77)
        let episodeTwo = SubtitlePreferenceKey(kind: .series, tmdbId: 1400, seriesId: 77)

        SubtitlePreferenceStore.save(SubtitlePreference(off: false, language: "fa"), for: episodeOne, in: client)

        XCTAssertEqual(SubtitlePreferenceStore.preference(for: episodeTwo, in: client)?.language, "fa")
    }

    func testAnUnkeyableTitleIsSilentlySkipped() {
        SubtitlePreferenceStore.save(SubtitlePreference(off: false, language: "fa"), for: nil, in: client)

        XCTAssertNil(SubtitlePreferenceStore.preference(for: nil, in: client))
    }

    /// The cap keeps the map bounded; the oldest choice is the one worth losing.
    func testTheOldestEntriesAreEvictedBeyondTheCap() {
        let start = Date(timeIntervalSince1970: 0)
        for index in 0...SubtitlePreferenceStore.maximumEntries {
            SubtitlePreferenceStore.save(
                SubtitlePreference(off: false, language: "fa"),
                for: SubtitlePreferenceKey(kind: .movie, tmdbId: index),
                in: client,
                now: start.addingTimeInterval(Double(index))
            )
        }

        let oldest = SubtitlePreferenceKey(kind: .movie, tmdbId: 0)
        let newest = SubtitlePreferenceKey(kind: .movie, tmdbId: SubtitlePreferenceStore.maximumEntries)
        XCTAssertNil(SubtitlePreferenceStore.preference(for: oldest, in: client))
        XCTAssertNotNil(SubtitlePreferenceStore.preference(for: newest, in: client))
    }

    /// **It must outlive the cache's ordinary lifetime.** Everything else here is a server answer that
    /// goes stale in a day; a user's decision does not, and 24 hours would silently forget it.
    func testThePreferenceIsNotGarbageCollectedWithTheRestOfTheCache() {
        SubtitlePreferenceStore.save(SubtitlePreference(off: false, language: "fa"), for: movie, in: client)

        client.cache.collectGarbage(now: Date().addingTimeInterval(365 * 24 * 60 * 60))

        XCTAssertEqual(SubtitlePreferenceStore.preference(for: movie, in: client)?.language, "fa")
    }
}

/// The audio half. Same matching, one rule of its own.
final class AudioTrackPreferenceTests: XCTestCase {

    private let persian = AudioTrackPreference(language: "fa", title: "Persian")

    func testTheSameLanguageWins() {
        let tracks = [Track("en", "English"), Track("fa", "Persian")]

        XCTAssertEqual(persian.match(in: tracks), tracks[1])
    }

    /// Two tracks in one language is common for audio too — the second is usually a commentary.
    func testTheTitleBreaksATieWithinALanguage() {
        let tracks = [Track("en", "Commentary"), Track("en", "English")]
        let preference = AudioTrackPreference(language: "en", title: "English")

        XCTAssertEqual(preference.match(in: tracks), tracks[1])
    }

    /// **Audio has no "nothing".** Where an absent subtitle language means show none, an absent audio
    /// language means keep whatever mpv chose — the caller does not switch. Silence is never the better
    /// answer, so this returns `nil` and the player leaves the track alone rather than muting.
    func testAnAbsentLanguageMatchesNothingAndTheCallerKeepsTheDefault() {
        XCTAssertNil(persian.match(in: [Track("en", "English"), Track("de", "German")]))
    }

    /// A track with neither a language nor a name gives nothing to match on next time.
    func testATrackWithNothingToMatchOnIsNotWorthStoring() {
        XCTAssertNil(AudioTrackPreference(language: nil, title: nil, requiringSomething: true))
        XCTAssertNil(AudioTrackPreference(language: "", title: "", requiringSomething: true))
        XCTAssertNotNil(AudioTrackPreference(language: "fa", title: nil, requiringSomething: true))
        XCTAssertNotNil(AudioTrackPreference(language: nil, title: "Persian", requiringSomething: true))
    }
}

/// Both tracks live in one entry per title.
@MainActor
final class TrackPreferenceStoreTests: XCTestCase {

    private var client: QueryClient!
    private let movie = SubtitlePreferenceKey(kind: .movie, tmdbId: 550)

    override func setUp() async throws {
        client = QueryClient(cache: QueryCache(), persister: InMemoryQueryPersister(), sleep: { _ in })
    }

    /// The reason they share an entry: picking one must not forget the other.
    func testSavingAnAudioChoiceKeepsTheSubtitleOne() {
        SubtitlePreferenceStore.save(SubtitlePreference(off: false, language: "fa"), for: movie, in: client)
        SubtitlePreferenceStore.save(AudioTrackPreference(language: "en"), for: movie, in: client)

        XCTAssertEqual(SubtitlePreferenceStore.preference(for: movie, in: client)?.language, "fa")
        XCTAssertEqual(SubtitlePreferenceStore.audioPreference(for: movie, in: client)?.language, "en")
    }

    func testSavingASubtitleChoiceKeepsTheAudioOne() {
        SubtitlePreferenceStore.save(AudioTrackPreference(language: "en"), for: movie, in: client)
        SubtitlePreferenceStore.save(SubtitlePreference(off: true), for: movie, in: client)

        XCTAssertEqual(SubtitlePreferenceStore.audioPreference(for: movie, in: client)?.language, "en")
        XCTAssertEqual(SubtitlePreferenceStore.preference(for: movie, in: client)?.off, true)
    }

    func testAudioIsRememberedPerSeriesToo() {
        let episodeOne = SubtitlePreferenceKey(kind: .series, tmdbId: 1399, seriesId: 77)
        let episodeTwo = SubtitlePreferenceKey(kind: .series, tmdbId: 1400, seriesId: 77)

        SubtitlePreferenceStore.save(AudioTrackPreference(language: "fa"), for: episodeOne, in: client)

        XCTAssertEqual(SubtitlePreferenceStore.audioPreference(for: episodeTwo, in: client)?.language, "fa")
    }

    func testATitleWithNoAudioChoiceHasNone() {
        SubtitlePreferenceStore.save(SubtitlePreference(off: true), for: movie, in: client)

        XCTAssertNil(SubtitlePreferenceStore.audioPreference(for: movie, in: client))
    }
}
