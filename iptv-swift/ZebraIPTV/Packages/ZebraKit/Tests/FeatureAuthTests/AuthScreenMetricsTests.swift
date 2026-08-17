import CoreGraphics
import XCTest
import ZebraDesignSystem
@testable import FeatureAuth

/// Pins the auth screens to the **shipping tvOS implementation** they were rebuilt from.
///
/// Ground rule 4 (owner, 2026-08-04): where `appleApp-tvOS` already renders a screen, that
/// implementation is the reference. These screens live in the package, so nothing stops a future
/// edit from drifting back toward the web's numbers — which is exactly what happened once already,
/// and the owner caught it on the simulator rather than in CI. Each expectation below quotes the
/// line of `IntroView.swift` / `SplashScreenView.swift` / `CustomButton.swift` it came from.
///
/// If one of these fails, go and read the native view before editing the expectation.
final class AuthScreenMetricsTests: XCTestCase {

    /// The screen the whole design is authored against.
    private let screenWidth: CGFloat = 1920

    // MARK: - Splash — `Views/Onboarding/SplashScreenView.swift`

    func testSplashLogoIsASeventhOfTheScreen() {
        // `let logoSize = geometry.size.width / 7`
        XCTAssertEqual(SplashScreen.logoWidthFraction, 1.0 / 7.0, accuracy: 0.0001)
        XCTAssertEqual(screenWidth * SplashScreen.logoWidthFraction, 274.3, accuracy: 0.1)
    }

    func testSplashWordmarkMatchesTheNativeScreen() {
        // `.font(.system(size: 48, weight: .heavy))` — not React's `text-7xl` (72).
        XCTAssertEqual(SplashScreen.wordmarkFontSize, 48)
        // `VStack(spacing: 30)`
        XCTAssertEqual(SplashScreen.wordmarkTopMargin, 30)
        // `withAnimation(.easeIn(duration: 0.5))`
        XCTAssertEqual(SplashScreen.fadeInDuration, 0.5, accuracy: 0.0001)
    }

    func testSplashKeepsReactsTiming() {
        // Behaviour, not looks: React waits a flat 2000 ms on every branch.
        // `SplashConfig.default.duration` is 5 s — the KMP-era value. See the type doc.
        XCTAssertEqual(SplashScreen.duration, .milliseconds(2000))
    }

    func testSplashWordmarkUsesTheWebCapitalisation() {
        // Content comes from React/Figma; the native screen spells it "IPTV zebra".
        XCTAssertEqual(SplashScreen.wordmark, "IPTV Zebra")
    }

    // MARK: - Login — `Views/Onboarding/Intro/IntroView.swift`

    func testLoginColumnIsHalfTheScreenInsideSixtyPointPadding() {
        // `.frame(width: geometry.size.width / 2).padding(.horizontal, 60)`
        XCTAssertEqual(LoginScreen.columnWidthFraction, 0.5)
        XCTAssertEqual(LoginScreen.columnHorizontalPadding, 60)
        XCTAssertEqual(screenWidth * LoginScreen.columnWidthFraction, 960)
    }

    func testLoginLogoIsFourPercentOfTheScreenWide() {
        // `.frame(width: geometry.size.width * 0.04)` — 76.8 at 1920, height following the mark.
        XCTAssertEqual(LoginScreen.logoWidthFraction, 0.04, accuracy: 0.0001)
        XCTAssertEqual(screenWidth * LoginScreen.logoWidthFraction, 76.8, accuracy: 0.01)
    }

    func testLoginTypeRampMatchesTheNativeScreen() {
        // `.font(.system(size: 76, weight: .bold))` + `.lineSpacing(96 - 76)`
        XCTAssertEqual(LoginScreen.headlineStyle.size, 76)
        XCTAssertEqual(LoginScreen.headlineStyle.lineHeight, 96)
        XCTAssertEqual(LoginScreen.headlineStyle.lineSpacing, 20)
        // `.font(.system(size: 29, weight: .bold))` + `.lineSpacing(36 - 29)` + `.opacity(0.8)`
        XCTAssertEqual(LoginScreen.subtitleStyle.size, 29)
        XCTAssertEqual(LoginScreen.subtitleStyle.lineSpacing, 7)
        XCTAssertEqual(LoginScreen.subtitleOpacity, 0.8, accuracy: 0.0001)
        // `Font.sfPro(size: 25, weight: .bold)`, capped at 520 pt wide.
        XCTAssertEqual(LoginScreen.hintStyle.size, 25)
        XCTAssertEqual(LoginScreen.hintMaxWidth, 520)
    }

    func testLoginSpacingMatchesTheNativeScreen() {
        // `VStack(alignment: .leading, spacing: 32)` around logo/headline/subtitle.
        XCTAssertEqual(LoginScreen.headerSpacing, 32)
        // `Spacer().frame(maxHeight: 80)`
        XCTAssertEqual(LoginScreen.headerToButtonsSpacing, 80)
        // `VStack(spacing: 20)` around the two buttons.
        XCTAssertEqual(LoginScreen.buttonSpacing, 20)
        // `VStack(spacing: 16)` + `hintLabel.padding(.top, Spacing.xSmall)`.
        XCTAssertEqual(LoginScreen.hintTopMargin, 24)
    }

    func testLoginKeepsReactsContent() {
        // Ground rule 4 leaves content with the web references. Figma's casing differs on three of
        // these ("start with a plan…", "Sign In", "Explore zebra for now") — recorded in §8.
        XCTAssertEqual(LoginScreen.headline, "Streaming, Simplified")
        XCTAssertEqual(LoginScreen.subtitle, "Start with a plan, then make it yours.")
        XCTAssertEqual(LoginScreen.signInTitle, "Sign in")
        XCTAssertEqual(LoginScreen.exploreTitle, "Explore First")
        XCTAssertEqual(LoginScreen.signInHint, "Get started with a plan")
        XCTAssertEqual(LoginScreen.exploreHint, "Explore Zebra for now")
    }

    func testLoginEntryFocusUsesReactsDelay() {
        // Behaviour: React's `setTimeout(…, 100)`. `IntroView` waits a full second, which leaves
        // the remote dead — see the type doc.
        XCTAssertEqual(LoginScreen.entryFocusDelay, .milliseconds(100))
    }

    // MARK: - Buttons — `Components/Common/CustomButton.swift`, style `.normal`

    func testButtonMetricsMatchCustomButton() {
        // `fontSize(isFocused:)` → 28; `horizontalPadding` → 24; `verticalPadding` → 18.
        XCTAssertEqual(LoginPillButtonStyle.labelSize, 28)
        XCTAssertEqual(LoginPillButtonStyle.horizontalPadding, 24)
        XCTAssertEqual(LoginPillButtonStyle.verticalPadding, 18)
        // `.scaleEffect(… ? 1.05 : 1.0)` and `.minimumScaleFactor(0.7)`.
        XCTAssertEqual(LoginPillButtonStyle.focusScale, 1.05)
        XCTAssertEqual(LoginPillButtonStyle.minimumScaleFactor, 0.7, accuracy: 0.0001)
        // `.shadow(color: .black.opacity(0.3), radius: 15, x: 0, y: 5)`.
        XCTAssertEqual(LoginPillButtonStyle.focusShadow.radius, 15)
        XCTAssertEqual(LoginPillButtonStyle.focusShadow.y, 5)
    }

    func testButtonHeightLandsWhereFigmaDrewIt() {
        // The native pill is ~70 pt tall; Figma's is 66 unfocused / 70 focused. The design was drawn
        // from the app, which is the whole argument for ground rule 4 — so this is a corroboration
        // test, with the tolerance a font metric deserves.
        XCTAssertEqual(LoginPillButtonStyle.nominalHeight, 70, accuracy: 6)

        // ⚠️ Known divergence, 2026-08-05: the *design system's* `FocusableButton` was pinned to
        // `ZebraLayout.controlHeight` (66, Figma's unfocused number) so it matches `ZebraTextField`
        // on the wizard. This style is not that button — it reproduces `CustomButton.normal` for the
        // intro screen, which has no field beside it, so it keeps the shipped 18 pt pad and its ~70
        // pt height. Reported to the owner rather than silently changed.
        XCTAssertEqual(LoginPillButtonStyle.verticalPadding, 18)
        XCTAssertNotEqual(LoginPillButtonStyle.nominalHeight, ZebraLayout.controlHeight)
    }

    // MARK: - Wizard step buttons — React `w-[98%] mx-auto`

    /// Device report, 2026-08-05: the email step's buttons were intrinsically sized — they hugged
    /// "Send Link" instead of spanning the card. React puts `w-[98%] mx-auto` on **every** wizard
    /// button (`EnterEmailStep.tsx:91,106`, `CheckEmailStep.tsx:52,65`).
    ///
    /// Content-width, not screen-width: the card is `cardMaxWidth` wide and pads itself, so 98 % is
    /// measured inside that padding.
    func testWizardButtonsSpanNinetyEightPercentOfTheCardsContentWidth() {
        XCTAssertEqual(WizardButtonLayout.widthFraction, 0.98)
        // 1344 (`ZebraModalStyle.Width.large.points`) − 2 × 40 (`Spacing.xxxLarge`).
        XCTAssertEqual(WizardLoginScreen.cardMaxWidth, 1344)
        XCTAssertEqual(WizardLoginScreen.cardPadding, 40)
        XCTAssertEqual(WizardButtonLayout.cardContentWidth, 1264)
        // `mx-auto` on a 98 %-wide child: half the 2 % remainder on each side.
        XCTAssertEqual(WizardButtonLayout.horizontalInset, 12.64, accuracy: 0.001)
        XCTAssertEqual(
            WizardButtonLayout.cardContentWidth - 2 * WizardButtonLayout.horizontalInset,
            1264 * 0.98,
            accuracy: 0.001
        )
    }

    /// Device report, 2026-08-05: the email step's field was shorter than the buttons under it —
    /// 66 pt against the 79 pt an unfocused `.large` pill then measured (22.5 + 34 + 22.5).
    ///
    /// The fix is a shared `ZebraLayout.controlHeight`, and this is the wizard-side half of the pin:
    /// the *sizes the steps actually spell* must resolve to it. `ComponentStyleTests` pins the
    /// component side; between them, neither a token change nor a step swapping `.large` for
    /// `.medium` can put the field and its buttons back out of alignment.
    func testWizardFieldAndButtonsShareTheOneControlHeight() {
        XCTAssertEqual(ZebraLayout.controlHeight, 66)

        let field = WizardButtonLayout.fieldSize.metrics
        let button = WizardButtonLayout.buttonSize.metrics

        XCTAssertEqual(field.height, ZebraLayout.controlHeight)
        XCTAssertEqual(button.restingHeight, ZebraLayout.controlHeight)
        XCTAssertEqual(button.restingHeight, field.height, "the owner's requirement, stated directly")

        // The other half of "visually aligned": both span the same width treatment. The buttons take
        // it from `isFullWidth` inside the 98 % inset; the field is `maxWidth: .infinity` inside the
        // card's full content width, which is the React layout (`w-full` on the input).
        XCTAssertEqual(WizardButtonLayout.widthFraction, 0.98)
    }

    // MARK: - Assets

    func testIntroBackgroundResolvesFromThePackageBundle() {
        // The whole point of the resource: the login screen must not need host wiring for it.
        XCTAssertNotNil(
            Bundle.module.url(forResource: "intro-bg", withExtension: "png"),
            "intro-bg.png must ship in the FeatureAuth resource bundle"
        )
        XCTAssertNotNil(AuthAssets.introBackground)
    }

    func testLogoIsNamedAfterTheAppCatalogEntry() {
        // `SplashScreenView` and `IntroView` both render `Image("brand-logo")`.
        XCTAssertEqual(AuthAssets.appLogoName, "brand-logo")
    }
}
