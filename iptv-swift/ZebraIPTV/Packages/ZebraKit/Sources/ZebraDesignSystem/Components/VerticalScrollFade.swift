import SwiftUI

/// The gradient that softens the top edge of a vertically scrolling column, so a row leaving the viewport
/// dissolves instead of being cut off by the scroll clip.
///
/// ## Static, and paired with a runway
///
/// The rule everywhere else in this file's neighbourhood is *"a gradient only appears over content it is
/// actually hiding"*. Three earlier versions implemented that as a **decision**: watch the scroll view,
/// work out whether anything is leaving, size the band accordingly. Every one of them wrote `@State` while
/// a focus-driven scroll was animating, and Home began navigating itself — one press of Down and focus
/// walked to the bottom of the list and into the sidebar (KI-40).
///
/// So the condition moved out of the logic and into the layout. The scrolling content carries a **runway**
/// of empty space at its top, exactly as tall as this gradient, and the column's own top is raised by the
/// same amount. At rest the gradient sits over the runway and dims nothing; once the column scrolls, the
/// outgoing row passes through it. No observation, no state, nothing for the focus engine to trip over.
/// `HomeScreen.rowsColumn` is where the two halves meet.
///
/// **Top only.** The owner's design call, from the Figma board: the row below stays plainly visible,
/// because a half-seen row is how the user knows to keep going down.
///
/// ## No shipped original
///
/// Every other value here came from the shipped tvOS app (ground rule 4). This one could not:
/// `ContentFeedView.swift:1598-1610`'s `scrollMask` is **inert** — its gradient is built and then given
/// `.frame(height: 0)`, so it has never faded a pixel.
public struct VerticalScrollFadeMask: View {
    private let topHeight: CGFloat

    public init(topHeight: CGFloat = ZebraLayout.homeRowsTopFadeHeight) {
        self.topHeight = topHeight
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Two stops, not the lane's three: this band is only as tall as the strip an outgoing row
            // passes through, so every point of it should be dissolving.
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: topHeight)

            // No trailing gradient: the row coming up from below stays fully legible.
            Rectangle()
        }
    }
}

extension View {
    /// Dissolve whatever scrolls out of a vertical scroll view's **top** edge.
    ///
    /// Apply to the `ScrollView`. The caller owes the mask a runway — `topHeight` points of empty space at
    /// the head of the scrolling content — or the gradient will dim the first row where it rests.
    public func verticalScrollFade(
        topHeight: CGFloat = ZebraLayout.homeRowsTopFadeHeight
    ) -> some View {
        mask(VerticalScrollFadeMask(topHeight: topHeight))
    }
}
