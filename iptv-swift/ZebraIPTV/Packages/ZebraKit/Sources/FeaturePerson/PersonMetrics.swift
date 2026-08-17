import SwiftUI
import ZebraDesignSystem

/// Every number the Person screen draws with, read off React and converted once.
///
/// The conversion is `1rem = 16px` throughout, which is what the web app's root font size makes it.
/// Where a value is a Tailwind class the class is named, because that is the only way a later reader
/// can check the number without re-deriving it.
enum PersonMetrics {

    // MARK: Hero — `PersonHero.tsx:77-108`

    /// `h-[25rem]`.
    static let heroHeight: CGFloat = 400
    /// `pt-16 px-12` on the text column.
    static let heroTopPadding: CGFloat = 64
    static let heroHorizontalPadding: CGFloat = 48
    /// `space-y-6` between name, birthday and roles.
    static let heroLineSpacing: CGFloat = 24
    /// `w-1/2` — the artwork occupies the trailing half.
    static let heroArtworkFraction: CGFloat = 0.5
    /// Half of a 1920 pt stage. The skeleton needs a concrete width because it has no `GeometryReader`
    /// above it to take a fraction of.
    static let heroArtworkWidth: CGFloat = 960

    // MARK: Overview — `PersonOverview.tsx:53-93`

    /// `px-12 mt-8`.
    static let overviewHorizontalPadding: CGFloat = 48
    static let overviewTopPadding: CGFloat = 32
    /// `mb-6` under the "Overview" heading.
    static let overviewHeadingSpacing: CGFloat = 24
    /// `space-x-8` between the portrait and the biography card.
    static let overviewColumnSpacing: CGFloat = 32
    /// `w-60 h-[22.5rem]`.
    static let portraitWidth: CGFloat = 240
    static let portraitHeight: CGFloat = 360
    /// `rounded-3xl`.
    static let portraitCornerRadius: CGFloat = 24

    /// `rounded-2xl`.
    static let biographyCornerRadius: CGFloat = 16
    /// `p-10`.
    static let biographyPadding: CGFloat = 40
    /// `max-h-[22.5rem]` — the card matches the portrait beside it.
    static let biographyMaxHeight: CGFloat = 360
    /// `bg-white/10`.
    static let biographyFillOpacity: Double = 0.1
    /// `border border-gray-400`.
    static let biographyStrokeOpacity: Double = 0.5
    static let biographyStrokeWidth: CGFloat = 1
    /// `mb-4` under the name inside the card.
    static let biographyNameSpacing: CGFloat = 16
    /// `line-clamp-6`.
    static let biographyLineLimit = 6
    /// React appends "Read More" only past this length (`PersonOverview.tsx:79`).
    static let readMoreThreshold = 200

    // MARK: Biography modal — `PersonBiographyModal.tsx:72-99`

    /// `bg-black/80`.
    static let modalScrimOpacity: Double = 0.8
    /// `max-w-5xl`.
    static let modalMaxWidth: CGFloat = 1024
    /// `max-h-[80vh]` of a 1080 pt stage.
    static let modalMaxHeight: CGFloat = 864
    /// `max-h-[40vh]` — the text region's own cap, inside the card.
    static let modalTextMaxHeight: CGFloat = 432
    /// `p-6`, doubled: 24 pt of padding reads as nothing on a panel this size, and the card is the
    /// only thing on screen.
    static let modalPadding: CGFloat = 48
    /// `space-y-6`.
    static let modalContentSpacing: CGFloat = 24
    static let modalCornerRadius: CGFloat = 24
    static let modalStrokeOpacity: Double = 0.2
    /// `scrollBy({ top: ±150 })` (`PersonBiographyModal.tsx:54, 58`).
    static let modalScrollStep: CGFloat = 150
    /// React asks for `behavior: 'smooth'` and leaves the curve to the browser.
    static let modalScrollAnimation: Animation = .easeOut(duration: 0.25)
    /// Between the name and the "Biography" line under it.
    static let modalTitleSpacing: CGFloat = 8
    /// Room for the action pill's focus growth: `ZebraFocus.scaleButton` is a `scaleEffect`, which
    /// occupies no layout, so without this the focused pill overruns the card's edge.
    static let modalActionInset: CGFloat = 40
    /// How much of the text box's height the bottom fade covers.
    static let modalFadeFraction: CGFloat = 0.18
    static let modalScrollBarWidth: CGFloat = 6
    static let modalScrollBarMinHeight: CGFloat = 48
    static let modalScrollBarOpacity: Double = 0.35
    static let modalScrollBarSpacing: CGFloat = 16

    // MARK: Rows

    /// `mt-8` above the first credit row (`PersonCollections.tsx:33`).
    static let collectionsTopPadding: CGFloat = 32
    /// How near the end of a row triggers the next page. React's infinite query fires from the last
    /// rendered card; a three-card lead-in is this codebase's equivalent and matches the feed's.
    static let prefetchLeadIn = 3
    /// Cards drawn while a row's first page is in flight.
    static let rowPlaceholderCount = 6
}
