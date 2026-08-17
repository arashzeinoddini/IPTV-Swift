import SwiftUI

/// A vertical, focus-driven list that dissolves at both ends and **rests the focused row in the middle**.
///
/// The port of the shipped `Components/ScrollViews/VerticalFadingList.swift`, which every right-hand
/// panel on the Details screen already uses (`DetailEpisodesListView`, `DetailCastAndCrewListView`,
/// `DetailMoreLikeThisListView`, `DetailTrailersListView`). Renamed rather than reused so that a file in
/// the app target that imports both modules can never be ambiguous about which one it means.
///
/// ## How the centring is done, and the two ways it was not
///
/// The owner asked for the left column's rule here: the focused row locks in the middle. That column is a
/// plain stack this project offsets itself, so there it is arithmetic (`ColumnFocusStop.advance`). This is
/// a real `ScrollView`, and two attempts to *ask* it for the same thing changed nothing on device —
/// `.defaultScrollAnchor(.center, for: .alignment)`, then the plain `.defaultScrollAnchor(.center)`. The
/// reason is documented outside this project: `.viewAligned` aligns to the **leading** edge and centring it
/// wants `containerRelativeFrame`/`contentMargins` rather than an anchor, and `ScrollPosition` is reported
/// to ignore the anchor on `scrollTo` outright.
///
/// So the centring is `ScrollViewReader.scrollTo(_:anchor: .center)` on a focus change — which is what the
/// shipped app does in the three lists of its own that centre (`DetailServerSelectionView.swift:140-146`,
/// `LiveTVPageView.swift:1425`, `VLCTrackSelectionModal.swift:237`), animation and all. Three details of
/// that construction are load-bearing and all three are copied:
///
/// 1. **No `.viewAligned`, no `defaultScrollAnchor`.** They are what pins a focused row to the top, and
///    they are what swallowed both anchor attempts. The shipped centring lists carry neither.
/// 2. **A runway at the end.** A scroll view cannot scroll past its content, so without trailing empty space
///    the last rows can never reach the middle. The shipped list appends a flat 300 pt; this one appends
///    half the viewport, which is exactly what centring the final row needs and is not a magic number.
/// 3. **The system still does the scrolling.** `scrollTo` asks; the animation is the one the owner already
///    approves of — *"I don't want to lose my animations, the ones the episode list has now are very smooth
///    and nice"* — which is why the offset-driven construction of the left column is **not** what this
///    became, even though it is the one that was already proven to centre.
///
/// The ends need no clamping of ours: a scroll view will not scroll above its start, so the first rows
/// simply stay where they are, which is the same shape as `ColumnFocusStop`'s clamp.
///
/// ## What it deliberately does not do
///
/// **No scroll observation.** The shipped list computes its top fade from a live `scrollTop` preference.
/// That is precisely the construction behind **KI-40** — writing `@State` while a focus-driven scroll
/// animates made tvOS re-evaluate focus mid-animation and walk down the screen by itself. `drawsTopFade`
/// and `drawsBottomFade` are how an edge is turned off instead, and the caller answers them from **where
/// focus is**, which it already knows.
///
/// React reaches the same two states from the other direction and says why it cannot use ours: its
/// `useMaskedOverflow` sets `at-top` / `at-bottom` from a real `scrollTop`, and its comment is explicit
/// that focus position must not stand in for it, because a mouse wheel scrolls the web list without any
/// focus event. On tvOS there is no wheel — a focus move is the *only* thing that scrolls this list — so
/// the substitution that is unsound there is exact here, and it costs no observation.
public struct FadingScrollList<RowContent: View>: View {
    /// React's `--mask-height` (`index.css:241`).
    ///
    /// It was 200 — the shipped `VerticalFadingList`'s own value — and at that size the gradient reached
    /// most of the way down the first row and left it permanently half dissolved. The owner, on a
    /// screenshot beside the Figma board: *"first make that fade thinner, pull it up."*
    public static var defaultFadeHeight: CGFloat { 48 }

    /// The shipped centring animation, verbatim (`DetailServerSelectionView.swift:144`).
    public static var centringAnimation: Animation { .easeInOut(duration: 0.3) }

    private let itemCount: Int
    private let focusedIndex: Int?
    private let spacing: CGFloat
    /// Room above the first row and below the last for a focused row that grows past its own bounds.
    private let focusOverflow: CGFloat
    private let topFadeHeight: CGFloat
    private let bottomFadeHeight: CGFloat
    private let drawsTopFade: Bool
    private let drawsBottomFade: Bool
    private let row: (Int) -> RowContent

    /// - Parameters:
    ///   - itemCount: how many rows `row` will build. The list tags each one so it can be scrolled to.
    ///   - focusedIndex: which row holds focus, or `nil` when focus is elsewhere. **The only input the
    ///     centring has** — a change in it is what moves the list, and `nil` moves nothing, because a list
    ///     does not rewind when you look away from it.
    ///   - drawsTopFade: whether anything is actually cut off at the top. **A fade belongs on an edge
    ///     where content is cut off, and nowhere else** — the owner's rule for the feed rows
    ///     (`PosterRowFade`) and the left column (`ColumnFade`), and React's `at-top` class. A list at its
    ///     start has nothing above it, so a gradient there only dims its first row for no reason.
    ///   - drawsBottomFade: the same at the other end.
    public init(
        itemCount: Int,
        focusedIndex: Int?,
        spacing: CGFloat = 0,
        focusOverflow: CGFloat = 0,
        topFadeHeight: CGFloat = FadingScrollList.defaultFadeHeight,
        bottomFadeHeight: CGFloat = FadingScrollList.defaultFadeHeight,
        drawsTopFade: Bool = true,
        drawsBottomFade: Bool = true,
        @ViewBuilder row: @escaping (Int) -> RowContent
    ) {
        self.itemCount = itemCount
        self.focusedIndex = focusedIndex
        self.spacing = spacing
        self.focusOverflow = focusOverflow
        self.topFadeHeight = topFadeHeight
        self.bottomFadeHeight = bottomFadeHeight
        self.drawsTopFade = drawsTopFade
        self.drawsBottomFade = drawsBottomFade
        self.row = row
    }

    public var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    // **Room for the first and last rows to grow into.**
                    //
                    // Since the focus reservation became width-only, a focused row overflows vertically
                    // instead of pushing its neighbours — which is what puts the gaps at the board's
                    // numbers. At the ends of the list there is no neighbour to overflow into: the first
                    // row grows up into the top fade and is cut. This is that overflow, reserved once at
                    // each end, so only the ends pay for it.
                    LazyVStack(alignment: .leading, spacing: spacing) {
                        Color.clear.frame(height: focusOverflow)

                        ForEach(0..<itemCount, id: \.self) { index in
                            row(index).id(index)
                        }

                        Color.clear.frame(height: focusOverflow)

                        // The runway. See the type's doc: without it the last rows cannot reach the middle,
                        // because a scroll view will not scroll past its own content.
                        Color.clear
                            .frame(height: geometry.size.height / 2)
                            .allowsHitTesting(false)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
                .onChange(of: focusedIndex) { _, index in
                    guard let index else { return }
                    withAnimation(Self.centringAnimation) {
                        proxy.scrollTo(index, anchor: .center)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .mask {
            VStack(spacing: 0) {
                edge(drawn: drawsTopFade, colors: [.clear, .black], height: topFadeHeight)
                Rectangle().fill(Color.black)
                edge(drawn: drawsBottomFade, colors: [.black, .clear], height: bottomFadeHeight)
            }
        }
    }

    /// One end of the mask: the gradient, or the opaque band that stands in for it when this edge cuts
    /// nothing off. Kept the same height either way, so turning an edge off cannot move the list.
    @ViewBuilder
    private func edge(drawn: Bool, colors: [Color], height: CGFloat) -> some View {
        if drawn {
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom).frame(height: height)
        } else {
            Rectangle().fill(Color.black).frame(height: height)
        }
    }
}
