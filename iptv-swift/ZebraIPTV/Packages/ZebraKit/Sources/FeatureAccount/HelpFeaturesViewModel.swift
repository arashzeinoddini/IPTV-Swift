import Foundation
import Observation
import ZebraCore

/// One chapter of the guide video (`help-features.types.ts:2-8`).
public struct HelpGuideChapter: Codable, Equatable, Sendable {
    public let title: String
    /// Offset in seconds.
    public let startTime: Double
    /// Shown under the list once this chapter is the chosen one.
    public let description: String

    public init(title: String, startTime: Double, description: String) {
        self.title = title
        self.startTime = startTime
        self.description = description
    }
}

public struct HelpFeaturesGuide: Codable, Equatable, Sendable {
    public let videoUrl: String
    public let chapters: [HelpGuideChapter]

    public init(videoUrl: String, chapters: [HelpGuideChapter]) {
        self.videoUrl = videoUrl
        self.chapters = chapters
    }

    /// React's `DEFAULT_HELP_FEATURES_GUIDE` (`default-guide.ts:4-41`), verbatim including the
    /// capitalisation of the descriptions, which is theirs.
    ///
    /// ⚠️ Its `videoUrl` is **an MDN sample of a flower** — the placeholder a developer left in. It is
    /// carried across so the fallback behaves identically, and flagged for the owner: shipping it
    /// would put a stock clip behind "Help & Features". The guide URL comes from configuration in
    /// React (`fetch-help-features-guide.ts:9`), and there is no configured value on this platform yet.
    /// React's `normalizeGuide` (`fetch-help-features-guide.ts:22-28`): the chapters sorted by
    /// `startTime`. `HelpChapterIndex.resolve` breaks out of its scan on the first chapter past the
    /// instant, so an unsorted list would silently stop early — the sort is what makes that safe.
    public var normalized: HelpFeaturesGuide {
        HelpFeaturesGuide(videoUrl: videoUrl, chapters: chapters.sorted { $0.startTime < $1.startTime })
    }

    public static let fallback = HelpFeaturesGuide(
        videoUrl: "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4",
        chapters: [
            HelpGuideChapter(
                title: "Play Content",
                startTime: 0,
                description: "Zebra Selects A Safe Version Automatically. You Can Change It In The Details Screen."
            ),
            HelpGuideChapter(
                title: "Versions",
                startTime: 15,
                description: "Switch Between Available Streams And Quality Options From The Details Page."
            ),
            HelpGuideChapter(
                title: "Audio & Subtitles",
                startTime: 30,
                description: "Pick Audio Tracks And Subtitles That Match Your Language."
            ),
            HelpGuideChapter(
                title: "Live TV",
                startTime: 45,
                description: "Browse Channels And Watch Live Broadcasts Inside Zebra."
            ),
            HelpGuideChapter(
                title: "Search",
                startTime: 60,
                description: "Find Movies, Series, And Channels Quickly From Search."
            ),
            HelpGuideChapter(
                title: "Favorites",
                startTime: 75,
                description: "Save Content For Quick Access. Add Items To Favorites From Details Or Live TV."
            )
        ]
    )
}

/// Where a chapter sits relative to the one **playback** is inside.
public enum HelpChapterState: Equatable, Sendable {
    case passed
    case current
    case ahead
}

/// Which chapter contains a given instant.
///
/// React's `getChapterIndexForTime` (`guide-playback.ts:5-15`), which is the whole of its chapter
/// model: *"the last chapter with `startTime <= t`"*. Pure, so the ladder can be tested without a
/// player — and worth testing, because every visible state on this screen is a function of it.
public enum HelpChapterIndex {
    public static func resolve(_ chapters: [HelpGuideChapter], at time: Double) -> Int {
        guard !chapters.isEmpty else { return 0 }
        var index = 0
        for (offset, chapter) in chapters.enumerated() {
            // React breaks out of the loop rather than scanning on, which matters only because it
            // relies on the list being sorted — `normalized` is what guarantees that here.
            guard chapter.startTime <= time else { break }
            index = offset
        }
        return index
    }
}

@MainActor
@Observable
public final class HelpFeaturesViewModel {
    public enum Phase: Equatable {
        case loading
        case loaded(HelpFeaturesGuide)
        case failed(String)
    }

    public private(set) var phase: Phase = .loading

    /// **The screen is two screens.** `false` is the intro — the branded panel, the ladder greyed out and
    /// one `Start Guide` button; `true` is the guide playing. React's `guideStarted`
    /// (`HelpFeatures.screen.tsx:100`), and the transition is one-way.
    public private(set) var hasStarted = false

    /// Where playback is, in seconds. **The single input the whole ladder is derived from** — see
    /// `playbackIndex`. React keeps the same value in state and feeds it from the video's `timeupdate`
    /// (`:191-196`).
    public private(set) var currentTime: Double = 0

    /// The clip's length, or `0` until the player reports it. React hides its clock until this is
    /// positive (`:297`), and so does this.
    public private(set) var duration: Double = 0

    /// Bumped whenever the model wants the player moved. The view watches it and seeks to
    /// `currentTime`; a plain `currentTime` write could not be told apart from the player's own
    /// reporting, and would make every reported tick a seek back to itself.
    public private(set) var seekRequest = 0

    /// `nil` — no configured URL — means the bundled fallback, which is exactly what React does
    /// (`fetch-help-features-guide.ts:9-11`).
    private let guideURL: URL?

    public init(guideURL: URL? = nil) {
        self.guideURL = guideURL
    }

    // MARK: - Loading

    public func load() async {
        guard case .loading = phase else { return }

        guard let guideURL else {
            phase = .loaded(.fallback.normalized)
            return
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: guideURL)
            let guide = try JSONDecoder().decode(HelpFeaturesGuide.self, from: data)
            phase = .loaded(guide.normalized)
        } catch {
            // React shows an error line here (`:212`). The fallback is used instead, on the owner's
            // rule for this screen — a guide that fails to load must not leave the page empty — and
            // because the fallback is what a device without a configured URL already gets.
            phase = .loaded(.fallback.normalized)
        }
    }

    // MARK: - The ladder

    public var chapters: [HelpGuideChapter] {
        guard case let .loaded(guide) = phase else { return [] }
        return guide.chapters
    }

    /// The chapter playback is inside. Before `Start Guide` there is no such thing, and React reflects
    /// that by drawing every line as `future` in the intro (`:233` uses `IntroChapterLine`, which is
    /// hard-coded to `future`).
    public var playbackIndex: Int {
        HelpChapterIndex.resolve(chapters, at: currentTime)
    }

    public var currentChapter: HelpGuideChapter? {
        let chapters = chapters
        guard chapters.indices.contains(playbackIndex) else { return nil }
        return chapters[playbackIndex]
    }

    public func state(of index: Int) -> HelpChapterState {
        guard hasStarted else { return .ahead }
        if index < playbackIndex { return .passed }
        if index == playbackIndex { return .current }
        return .ahead
    }

    public var canGoPrevious: Bool { hasStarted && playbackIndex > 0 }
    public var canGoNext: Bool { hasStarted && playbackIndex < chapters.count - 1 }

    // MARK: - Commands

    public func start() {
        guard !hasStarted else { return }
        hasStarted = true
        currentTime = 0
        seekRequest += 1
    }

    /// Move the player to a chapter's start. React's `seekToChapter` (`:171-181`): it writes the
    /// player's time, mirrors it into state so the ladder updates before the first `timeupdate`
    /// arrives, and plays.
    public func seek(to index: Int) {
        let chapters = chapters
        guard chapters.indices.contains(index) else { return }
        currentTime = chapters[index].startTime
        seekRequest += 1
    }

    public func goPrevious() { seek(to: max(0, playbackIndex - 1)) }
    public func goNext() { seek(to: min(chapters.count - 1, playbackIndex + 1)) }

    // MARK: - Reported by the player

    public func report(time: Double) {
        guard time.isFinite else { return }
        currentTime = time
    }

    public func report(duration: Double) {
        guard duration.isFinite, duration > 0 else { return }
        self.duration = duration
    }
}

// MARK: - Clock

/// `m:ss`, or `h:mm:ss` past an hour — React's `formatClock` (`:361-371`).
public enum HelpGuideClock {
    public static func text(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let s = total % 60
        let m = (total / 60) % 60
        let h = total / 3600
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }
}
