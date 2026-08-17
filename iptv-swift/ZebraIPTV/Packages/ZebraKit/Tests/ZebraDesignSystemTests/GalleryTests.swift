import XCTest
@testable import ZebraDesignSystem

/// T1.6 §6. The gallery is a manual instrument, so this coverage is deliberately thin — it pins
/// only the three things that can silently drift: the section/focus mapping, the sample-data
/// counts the sections claim in their captions, and the launch-argument literal that the app-side
/// check and the hand-over instructions both quote.
final class GalleryTests: XCTestCase {

    // MARK: - 1. GalleryFocus covers every section

    /// §6.1 — the section list and the spec's §3.2 must stay in step.
    func testSectionCountMatchesSpec() {
        XCTAssertEqual(GallerySection.allCases.count, 9)
    }

    /// §6.1 — every section has its own, distinct focus value.
    func testEverySectionHasADistinctFocusValue() {
        let values = GallerySection.allCases.map(GalleryFocus.section)
        XCTAssertEqual(Set(values).count, GallerySection.allCases.count)
    }

    /// §6.1 — `GalleryFocus` is `Hashable`, and the payload cases do not collide with each other.
    func testFocusCasesDoNotCollideAcrossKinds() {
        var values: Set<GalleryFocus> = []
        values.formUnion(GallerySection.allCases.map(GalleryFocus.section))
        values.formUnion(FocusLabTarget.allCases.map(GalleryFocus.lab))
        values.formUnion(GalleryModalTarget.allCases.map(GalleryFocus.modal))
        values.formUnion((0..<5).map(GalleryFocus.labRowItem))

        let expected = GallerySection.allCases.count
            + FocusLabTarget.allCases.count
            + GalleryModalTarget.allCases.count
            + 5
        XCTAssertEqual(values.count, expected)
    }

    /// Every section row renders a title, so an empty one would ship a blank button.
    func testEverySectionHasATitle() {
        for section in GallerySection.allCases {
            XCTAssertFalse(section.title.isEmpty, "\(section) has no title")
        }
    }

    // MARK: - 2. Sample-data counts

    /// §6.2 — the counts the poster-row captions claim (12 portrait, 8 landscape, 10 person).
    func testSampleRailCounts() {
        XCTAssertEqual(GallerySampleData.portraitPosters.count, 12)
        XCTAssertEqual(GallerySampleData.landscapePosters.count, 8)
        XCTAssertEqual(GallerySampleData.people.count, 10)
    }

    /// The focus-lab rails: three marquee probes, six stacked-binding cards, twenty scroll cards,
    /// eight edge-clipping cards.
    func testFocusLabRailCounts() {
        XCTAssertEqual(GallerySampleData.marqueeItems.count, 3)
        XCTAssertEqual(GallerySampleData.stackedBindingRail.count, 6)
        XCTAssertEqual(GallerySampleData.longRail.count, 20)
        XCTAssertEqual(GallerySampleData.edgeClippingRail.count, 8)
    }

    /// Q6 asks the owner to judge the FIRST and LAST card specifically, so both ends must be
    /// labelled on screen — an unnamed end makes the answer ambiguous.
    func testEdgeClippingRailNamesBothEnds() {
        let rail = GallerySampleData.edgeClippingRail
        XCTAssertTrue(rail.first?.title.contains("FIRST") == true)
        XCTAssertTrue(rail.last?.title.contains("LAST") == true)
    }

    /// `PosterRow` keys its `ForEach` and its `scrollTo` off `item.id`; duplicate ids across the
    /// gallery's rails would make the focus-lab readout ambiguous.
    func testSampleItemIDsAreGloballyUnique() {
        let all = GallerySampleData.portraitPosters
            + GallerySampleData.landscapePosters
            + GallerySampleData.people
            + GallerySampleData.marqueeItems
            + GallerySampleData.stackedBindingRail
            + GallerySampleData.longRail
            + GallerySampleData.edgeClippingRail
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
    }

    /// Spec §3.2: a couple of real `https://` posters so a genuine load can be observed, with the
    /// rest `nil` so the fallback path is on screen at the same time.
    func testPortraitRailMixesRemoteAndFallbackImages() {
        let remote = GallerySampleData.portraitPosters.filter { $0.imageURL != nil }
        XCTAssertEqual(remote.count, 2)
        XCTAssertTrue(remote.allSatisfy { $0.imageURL?.scheme == "https" })
        XCTAssertTrue(GallerySampleData.portraitPosters.contains { $0.imageURL == nil })
    }

    // MARK: - 3. Launch argument

    /// §6.3 — the literal the app-side `#if DEBUG` check and the owner's instructions both use.
    func testLaunchArgumentFlag() {
        XCTAssertEqual(GalleryLaunchArgument.flag, "-ZebraGallery")
    }

    /// §6.3 — detection is an exact match, so `-ZebraGalleryFoo` must not switch the root view.
    func testLaunchArgumentDetection() {
        XCTAssertTrue(GalleryLaunchArgument.isPresent(in: ["app", "-ZebraGallery"]))
        XCTAssertFalse(GalleryLaunchArgument.isPresent(in: ["app"]))
        XCTAssertFalse(GalleryLaunchArgument.isPresent(in: ["app", "-ZebraGalleryFoo"]))
        XCTAssertFalse(GalleryLaunchArgument.isPresent(in: ["app", "ZebraGallery"]))
    }

    // MARK: - 4. Focus readout

    /// The focus-lab readout is how questions 4 and 5 are observed; an unreadable description
    /// would make the screenshot useless.
    func testFocusReadoutDescriptions() {
        XCTAssertEqual(FocusLabSection.describe(nil), "nil")
        XCTAssertEqual(FocusLabSection.describe(.section(.focusLab)), "section(.focusLab)")
        XCTAssertEqual(FocusLabSection.describe(.lab(.glowProbe)), "lab(.glowProbe)")
        XCTAssertEqual(FocusLabSection.describe(.labRowItem(503)), "labRowItem(503)")
        XCTAssertEqual(FocusLabSection.describe(.modal(.cancel)), "modal(.cancel)")
    }
}
