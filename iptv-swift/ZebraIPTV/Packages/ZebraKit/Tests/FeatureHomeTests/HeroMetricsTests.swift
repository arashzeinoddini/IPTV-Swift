import XCTest
import SwiftUI
import ZebraCore
import ZebraDesignSystem
@testable import FeatureHome
import ZebraHero

/// S2 §4.6's guard rail.
///
/// The shimmer/real geometry agreement is enforced by *construction* — both views read
/// `HeroMetrics.standard` and both wrap their slots in the same `HeroColumnFrame` — so what a test can
/// add is proof that the derivation is still sound: every slot height comes from the text style that
/// occupies it, the slots fit the fixed column, and the placeholder line count matches the real clamp.
/// A future edit that hard-codes a number, or that lets the shimmer drift, fails here.
///
/// What this cannot check, and nobody should claim it does: whether the two look identical on screen.
/// That is the owner's eye (spec §6).
final class HeroMetricsTests: XCTestCase {
    private let metrics = HeroMetrics.standard

    // MARK: - Slots are derived, not typed in

    func testEverySlotHeightIsDerivedFromTheStyleThatOccupiesIt() {
        XCTAssertEqual(
            metrics.titleSlotHeight,
            ZebraTypography.heroTitleLarge.lineHeight,
            "one line of the large title style"
        )
        XCTAssertEqual(metrics.metaSlotHeight, ZebraTypography.heroMeta.lineHeight)
        // The progress bar has no slot of its own — it sits on the meta line, as React's hero does.
        // Owner, 2026-08-05, sending two React screenshots: *"I don't think these two gaps are
        // deliberate."* They were not: a reserved block for a bar most items do not have is a hole.
        XCTAssertEqual(metrics.slotHeights.count, 4, "title, meta, genres, overview — and nothing else")
        XCTAssertFalse(
            metrics.slotHeights.contains(
                ZebraLayout.heroProgressBarHeight + Spacing.xSmall + ZebraTypography.heroMeta.lineHeight
            ),
            "the old bar+gap+label band must not be reserved anywhere in the stack"
        )
        XCTAssertEqual(
            metrics.overviewSlotHeight,
            ZebraTypography.heroMeta.lineHeight * CGFloat(HeroPresentation.overviewLineLimit),
            "exactly as many lines as the real overview is clamped to"
        )
        XCTAssertGreaterThanOrEqual(
            metrics.overviewSlotHeight,
            ZebraLayout.heroOverviewSlotHeight,
            "never tighter than the shipped reservation"
        )
    }

    func testPlaceholderBarsAreGlyphHeightInsideLineHeightSlots() {
        XCTAssertEqual(metrics.titlePlaceholderBarHeight, ZebraTypography.heroTitleLarge.size)
        XCTAssertEqual(metrics.metaPlaceholderBarHeight, ZebraTypography.heroMeta.size)

        // A bar shorter than its slot is what makes the placeholder read as a line of text; a bar
        // *taller* than its slot would overflow and move the block below it.
        XCTAssertLessThan(metrics.titlePlaceholderBarHeight, metrics.titleSlotHeight)
        XCTAssertLessThan(metrics.metaPlaceholderBarHeight, metrics.metaSlotHeight)
    }

    // MARK: - The column fits

    func testTheSlotsAndGapsFitInsideTheFixedColumn() {
        XCTAssertEqual(metrics.slotHeights.count, 4, "title, meta, genres/rating, overview")
        XCTAssertLessThanOrEqual(
            metrics.contentHeight,
            metrics.columnHeight,
            """
            The column height is fixed (\(metrics.columnHeight)) so a focus move cannot reflow the rows. \
            If the slots outgrow it the trailing Spacer vanishes and the overview is clipped — raise \
            ZebraLayout.heroPanelHeight rather than shrinking a slot.
            """
        )
        XCTAssertEqual(metrics.columnHeight, ZebraLayout.heroPanelHeight)
        XCTAssertEqual(metrics.maxWidth, ZebraLayout.heroPanelMaxWidth)
    }

    func testOverviewPlaceholderLinesTileTheirSlotExactly() {
        XCTAssertEqual(
            metrics.overviewPlaceholderFractions.count,
            HeroPresentation.overviewLineLimit,
            "one placeholder line per line the real overview may occupy"
        )
        XCTAssertEqual(
            metrics.overviewPlaceholderLineHeight * CGFloat(metrics.overviewPlaceholderFractions.count),
            metrics.overviewSlotHeight,
            accuracy: 0.001,
            "the lines must fill the slot, or the shimmer's overview band sits higher than the real one"
        )
    }

    func testTheMetaAndGenrePlaceholderRowsExist() {
        // Both rows share `metaSlotHeight`; the widths are the only thing that differs, and widths do
        // not move neighbours.
        XCTAssertFalse(metrics.metaPlaceholderFractions.isEmpty)
        XCTAssertFalse(metrics.genrePlaceholderFractions.isEmpty)
        for fraction in metrics.metaPlaceholderFractions + metrics.genrePlaceholderFractions {
            XCTAssertGreaterThan(metrics.placeholderWidth(fraction), 0)
            XCTAssertLessThanOrEqual(metrics.placeholderWidth(fraction), metrics.maxWidth)
        }
        XCTAssertLessThanOrEqual(
            metrics.maxWidth * metrics.titlePlaceholderWidthFraction,
            metrics.maxWidth
        )
    }

    /// **The skeleton has to promise the size the text actually arrives at.**
    ///
    /// The owner, on a cold start: *"the hero shimmers aren't the real size — after it loaded I was
    /// startled, because the text was much bigger."* The bars were absolute points chosen for shorter
    /// copy: the title filled 0.55 of the panel against real titles that run its whole width, and the
    /// overview's lines were around 60 % of what the real ones reach.
    ///
    /// Every width is a fraction of the panel now, so `heroPanelMaxWidth` cannot move without taking the
    /// skeleton with it. The floors below are what stop the old, too-timid numbers coming back.
    func testThePlaceholderBarsAreAsWideAsTheTextTheyStandInFor() {
        XCTAssertGreaterThanOrEqual(
            metrics.titlePlaceholderWidthFraction,
            0.75,
            "a hero title fills most of its line — 0.55 read as a short title and then jumped"
        )

        // The overview is the block that startled the owner: three lines, the first two nearly full.
        XCTAssertGreaterThanOrEqual(metrics.overviewPlaceholderFractions[0], 0.9)
        XCTAssertGreaterThanOrEqual(metrics.overviewPlaceholderFractions[1], 0.9)
        XCTAssertLessThan(
            metrics.overviewPlaceholderFractions[2],
            metrics.overviewPlaceholderFractions[1],
            "…and the last one trails off, as prose does"
        )

        // The meta line reads as year · kind · runtime, so its three bars are short, medium, long.
        XCTAssertEqual(metrics.metaPlaceholderFractions.count, 3)
        XCTAssertLessThan(metrics.metaPlaceholderFractions[0], metrics.metaPlaceholderFractions[1])
        XCTAssertLessThan(metrics.metaPlaceholderFractions[1], metrics.metaPlaceholderFractions[2])

        // Genres and the rating: one long run of names, one short number.
        XCTAssertEqual(metrics.genrePlaceholderFractions.count, 2)
        XCTAssertGreaterThan(metrics.genrePlaceholderFractions[0], metrics.genrePlaceholderFractions[1])

        // Nothing may exceed the panel — a bar wider than the column is a different jump.
        for fraction in metrics.metaPlaceholderFractions + metrics.genrePlaceholderFractions
            + metrics.overviewPlaceholderFractions + [metrics.titlePlaceholderWidthFraction] {
            XCTAssertLessThanOrEqual(fraction, 1)
        }
    }

    // MARK: - Motion

    func testTheColumnHasOneQuarterSecondEaseInOut() {
        // The shipped panel's curve (`FocusedItemDetailsView.swift:41`). Named here so a change to it
        // is a change to a pinned value rather than a silent retune.
        XCTAssertEqual(metrics.valueTransitionDuration, 0.25)
    }

    // MARK: - Rows

    /// The row half of §4.6 is enforced the same way: a loading row and a loaded row are both a
    /// `PosterRow`, so they share `PosterRowMetrics.standard` outright. This pins the card size the
    /// placeholder is built at, which is the one number `HomeFeedRowView` names itself.
    func testTheRowShimmerUsesThePosterCardGeometry() {
        XCTAssertEqual(PosterShape.portrait.restingSize.width, ZebraLayout.posterCardWidth)
        XCTAssertEqual(PosterShape.portrait.restingSize.height, ZebraLayout.posterCardHeight)
        XCTAssertEqual(PosterRow<HomeRow, EmptyView>.metrics, PosterRowMetrics.standard)
        XCTAssertEqual(RowShimmer.placeholderCount, 10, "both apps render exactly ten")
    }
}

/// The header card's copy and the five-case mapping.
final class HomeHeaderCardCopyTests: XCTestCase {

    func testEveryCardExceptNoneHasCopy() {
        XCTAssertNil(HomeHeaderCardCopy.copy(for: .none), ".none renders nothing at all")

        for card in [HomeHeaderCard.getStarted, .addPlaylist, .managePlaylist, .renewPlan] {
            let copy = HomeHeaderCardCopy.copy(for: card)
            XCTAssertFalse(copy?.title.isEmpty ?? true, "\(card) title")
            XCTAssertFalse(copy?.body.isEmpty ?? true, "\(card) body")
            XCTAssertFalse(copy?.ctaTitle.isEmpty ?? true, "\(card) CTA")
        }
    }

    /// Verbatim from the shipped app (ground rule 4). If one of these strings changes, it should be
    /// because the shipped copy changed — not by accident.
    func testTheFourSourcedStringsAreVerbatim() {
        XCTAssertEqual(
            HomeHeaderCardCopy.copy(for: .getStarted)?.title,
            "Welcome, guest!",
            "WelcomePopupView.swift:42"
        )
        XCTAssertEqual(
            HomeHeaderCardCopy.copy(for: .getStarted)?.body,
            "You can explore for now — add your server to start watching.",
            "WelcomePopupView.swift:48"
        )
        XCTAssertEqual(
            HomeHeaderCardCopy.copy(for: .addPlaylist)?.body,
            "Add a playlist to start watching movies, series, and live TV.",
            "ContentFeedView.swift:1361"
        )
        XCTAssertEqual(
            HomeHeaderCardCopy.copy(for: .managePlaylist)?.body,
            "Your last playlist has expired. Add or renew a playlist to start watching again",
            "ContentFeedView.swift:1365"
        )
        XCTAssertEqual(
            HomeHeaderCardCopy.copy(for: .managePlaylist)?.ctaTitle,
            "Manage Playlist",
            "ContentFeedView.swift:1380"
        )
    }

    /// ⚠️ `.renewPlan`'s copy is **authored**, not sourced — neither app has renew-plan copy anywhere
    /// (see `HomeHeaderCardCopy`'s doc). This test exists to say so out loud, so that S9, which owns the
    /// plan chooser, knows it is replacing a placeholder rather than a translated string.
    func testRenewPlanCopyIsAPlaceholderPendingS9() {
        let copy = HomeHeaderCardCopy.copy(for: .renewPlan)
        XCTAssertEqual(copy?.ctaTitle, "Renew Plan")
        XCTAssertNotEqual(
            copy?.body,
            HomeHeaderCardCopy.copy(for: .managePlaylist)?.body,
            "a subscription is not a playlist — the two prompts must not share copy"
        )
    }
}
