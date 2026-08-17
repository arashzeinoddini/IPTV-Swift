import XCTest
@testable import ZebraCore

/// One track, one name, on all three clients.
///
/// Owner, 2026-08-09: *"label + language — `FA - Farsi`. If only one of them is there, show just that
/// one."*
final class TrackLabelTests: XCTestCase {

    private func label(_ name: String?, _ language: String?) -> String {
        TrackLabel.make(
            label: name,
            language: language,
            fallback: TrackLabel.fallback(kind: .subtitle, index: 3)
        )
    }

    // MARK: - The four shapes

    func testBothPartsReadCodeThenName() {
        XCTAssertEqual(label("Farsi", "fa"), "FA - Farsi")
    }

    func testALanguageWithNoNameIsJustTheCode() {
        XCTAssertEqual(label(nil, "fa"), "FA")
        XCTAssertEqual(label("", "fa"), "FA")
        XCTAssertEqual(label("   ", "fa"), "FA")
    }

    func testANameWithNoLanguageIsJustTheName() {
        XCTAssertEqual(label("Director's commentary", nil), "Director's commentary")
        XCTAssertEqual(label("Director's commentary", "und"), "Director's commentary")
    }

    func testNeitherFallsBackToTheKindAndIndex() {
        XCTAssertEqual(label(nil, nil), "Subtitle 3")
        XCTAssertEqual(TrackLabel.fallback(kind: .audio, index: 2), "Audio 2")
    }

    // MARK: - What the code is

    /// **Normalised, so one stream cannot spell one language two ways.** The 639-2/B and 639-2/T codes a
    /// muxer picks between (`per` / `fas`) are the same language and now read the same.
    func testTheCodeIsNormalisedBeforeItIsShown() {
        XCTAssertEqual(label("Farsi", "per"), "FA - Farsi")
        XCTAssertEqual(label("Farsi", "fas"), "FA - Farsi")
        XCTAssertEqual(label("Farsi", "fa-IR"), "FA - Farsi")
    }

    /// `und` is what a muxer writes when it does not know, so it is not a language and must not be shown
    /// as one — the same rule `SubtitleLanguage.normalized` already applies to matching.
    func testAnUnknownLanguageIsNotShown() {
        XCTAssertEqual(label(nil, "und"), "Subtitle 3")
        XCTAssertEqual(label(nil, "unknown"), "Subtitle 3")
        XCTAssertEqual(label(nil, ""), "Subtitle 3")
    }

    // MARK: - The name is the human's

    /// It is not upper-cased, abbreviated or reordered — it is the only part of the row a person wrote.
    func testTheNameKeepsItsOwnCase() {
        XCTAssertEqual(label("Forced Signs & Songs", "en"), "EN - Forced Signs & Songs")
    }

    /// A muxer that wrote the code into the name field too would otherwise read `FA - FA`.
    func testANameThatIsJustTheCodeIsNotRepeated() {
        XCTAssertEqual(label("FA", "fa"), "FA")
        XCTAssertEqual(label("fa", "fa"), "FA")
        XCTAssertEqual(label("Fa", "per"), "FA")
    }

    /// But a name that merely *starts* with it is a real name and stays whole.
    func testANameThatOnlyResemblesTheCodeIsKept() {
        XCTAssertEqual(label("FANSUB", "fa"), "FA - FANSUB")
    }
}
