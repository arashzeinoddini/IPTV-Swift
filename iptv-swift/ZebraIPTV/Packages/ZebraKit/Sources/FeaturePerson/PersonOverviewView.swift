import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

/// "Overview": the portrait, and the biography card beside it.
///
/// The card is the screen's **only** focusable thing outside the credit lanes, and pressing it opens
/// the full biography (`PersonOverview.tsx:31`). Its focus treatment is React's inset glow —
/// `inset 0 0 1.25rem 0.25rem rgba(255,255,255,0.80)` (`:88`) — which is what `FocusGlow` draws: a
/// centred stroke, blurred, clipped back to the shape, so the outward half is discarded and the light
/// decays inward from a hard edge.
struct PersonOverviewView: View {
    let details: PersonDetails
    let onOpenBiography: () -> Void
    /// **The screen's binding, attached to the button and not to this container.**
    ///
    /// It was on the container, one level out, and a container is not focusable — so `.biography`
    /// named nothing the engine could land on and `.defaultFocus` had no target. KI-54 is the same
    /// lesson from the other end: a focus value must name a view that actually exists and can take
    /// focus, or the write is dropped without a word.
    @FocusState.Binding var focus: PersonFocus?

    var body: some View {
        VStack(alignment: .leading, spacing: PersonMetrics.overviewHeadingSpacing) {
            Text(PersonStrings.overview)
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textPrimary)

            HStack(alignment: .top, spacing: PersonMetrics.overviewColumnSpacing) {
                portrait
                // **A `Button`, which is the whole fix.** It was a plain view carrying `.focusable()`
                // and an `.onTapGesture`, and on tvOS that combination takes focus but does not answer
                // Select — so the card highlighted and Enter did nothing. A button answers Select for
                // free, and the focus engine treats it as a real destination rather than a focusable
                // container it may or may not choose.
                Button(action: onOpenBiography) { biographyCard }
                    .buttonStyle(BiographyCardButtonStyle())
                    .focused($focus, equals: .biography)
            }
        }
        .padding(.horizontal, PersonMetrics.overviewHorizontalPadding)
        .padding(.top, PersonMetrics.overviewTopPadding)
    }

    private var portrait: some View {
        LazyImageView(url: FeedImageURL.make(from: details.profilePath)) {
            ShimmerBox(
                width: PersonMetrics.portraitWidth,
                height: PersonMetrics.portraitHeight,
                cornerRadius: PersonMetrics.portraitCornerRadius
            )
        }
        .frame(width: PersonMetrics.portraitWidth, height: PersonMetrics.portraitHeight)
        .clipShape(
            RoundedRectangle(cornerRadius: PersonMetrics.portraitCornerRadius, style: .continuous)
        )
    }

    private var biographyCard: some View {
        VStack(alignment: .leading, spacing: PersonMetrics.biographyNameSpacing) {
            Text(details.name)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textPrimary)

            // React puts "Read More" inline at the end of the clamped text, so it is the sixth line's
            // tail rather than a control of its own — there is nothing separate to focus.
            Text(biographyText)
                .zebraTextStyle(ZebraTypography.field)
                .foregroundStyle(ZebraColors.textSecondary)
                .lineLimit(PersonMetrics.biographyLineLimit)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 0)
        }
        .padding(PersonMetrics.biographyPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(maxHeight: PersonMetrics.biographyMaxHeight, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: PersonMetrics.biographyCornerRadius, style: .continuous)
                .fill(ZebraColors.textPrimary.opacity(PersonMetrics.biographyFillOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: PersonMetrics.biographyCornerRadius, style: .continuous)
                .strokeBorder(
                    ZebraColors.textSecondary.opacity(PersonMetrics.biographyStrokeOpacity),
                    lineWidth: PersonMetrics.biographyStrokeWidth
                )
        )
    }

    /// `{overview}` plus `Read More` past 200 characters (`PersonOverview.tsx:78-81`).
    private var biographyText: String {
        let overview = details.overview ?? ""
        guard overview.count > PersonMetrics.readMoreThreshold else { return overview }
        return "\(overview) \(PersonStrings.readMore)"
    }
}

/// The card's own focus treatment: the halo every other card in the app wears, and no plate.
///
/// `.plain` is not the absence of a style on tvOS — it draws a white wash behind the label, which is
/// the same thing `FeatureDetails` and `FeatureHome` each had to strip. `FocusGlow` is the package's
/// one halo, and it is what React's inset box-shadow on this card amounts to
/// (`PersonOverview.tsx:88`).
struct BiographyCardButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                FocusGlow(
                    isFocused: isFocused,
                    appearance: .card(cornerRadius: PersonMetrics.biographyCornerRadius)
                )
            }
    }
}

/// The full biography — the design system's modal, with the text scrolled by the remote while focus
/// stays on **Okay**.
///
/// ## Focus never leaves Okay, and that is the requirement
///
/// The owner's rule: while this is open, focus must not move off the button under any circumstance.
/// So Okay is the **only** focusable thing here — the text region is not, and cannot be entered.
///
/// That is also React's arrangement, arrived at from the other side: on the web a `<div>` cannot hold
/// focus, so it keeps focus on the button and intercepts Up/Down to `scrollBy(±150)` on the text
/// (`PersonBiographyModal.tsx:45-67`). The previous version here made the text focusable instead,
/// which broke the rule *and* left the owner unsure whether scrolling worked at all.
///
/// ## Why the offset is driven by hand
///
/// A `ScrollView` nobody can focus is a `ScrollView` nobody can scroll — on tvOS the remote scrolls a
/// scroll view by moving focus inside it, and there is no focus to move. `ScrollViewReader` is no help
/// either: it scrolls *to an id*, and a single run of prose has no ids to scroll to.
///
/// So the text is offset directly inside a clipped box, which is deterministic: the content height and
/// the viewport height are both measured, the offset is clamped between them, and Up/Down step it by
/// React's own 150. Nothing about it depends on what the focus engine decides to do.
struct PersonBiographyModal: View {
    let name: String
    let biography: String
    let onClose: () -> Void

    @State private var isPresented = true
    @State private var scrollOffset: CGFloat = 0
    @State private var maxScrollOffset: CGFloat = 0
    @FocusState private var isOkayFocused: Bool

    var body: some View {
        ZebraModal(
            isPresented: $isPresented,
            width: .large,
            onClose: onClose,
            // The correct way to focus inside a modal on this platform: the callback fires once the
            // card is mounted, and only then is the write meaningful (KI-54).
            onAutofocus: {
                PersonLog.event("modal autofocus ← okay")
                isOkayFocused = true
            }
        ) {
            VStack(spacing: PersonMetrics.modalContentSpacing) {
                VStack(spacing: PersonMetrics.modalTitleSpacing) {
                    Text(name)
                        .zebraTextStyle(ZebraTypography.titleLarge)
                        .foregroundStyle(ZebraColors.textPrimary)
                        .multilineTextAlignment(.center)

                    // The board's second line, under the name.
                    Text(PersonStrings.biography)
                        .zebraTextStyle(ZebraTypography.bodyLarge)
                        .foregroundStyle(ZebraColors.textTertiary)
                }

                BiographyScrollBox(
                    text: biography,
                    offset: scrollOffset,
                    maxOffset: $maxScrollOffset
                )

                // **The pill is a `default`, not a `ghost`** — the board draws it solid white.
                FocusableButton(size: .large, isFullWidth: true, action: onClose) {
                    Text(PersonStrings.okay)
                }
                .focused($isOkayFocused, equals: true)
                // **Room for the focus growth.** `ZebraButtonStyle` scales the pill by
                // `ZebraFocus.scaleButton` on focus, and a `scaleEffect` takes no layout space — so a
                // full-width pill grew straight through the card's edge, which is what the owner saw.
                // The inset is that growth plus the focused shadow, reserved.
                .padding(.horizontal, PersonMetrics.modalActionInset)
            }
            // Up and Down never move focus, because there is nowhere for it to go — they scroll the
            // text instead. React's two keys and React's step.
            .onMoveCommand { direction in
                switch direction {
                case .up: scroll(by: -PersonMetrics.modalScrollStep)
                case .down: scroll(by: PersonMetrics.modalScrollStep)
                default: break
                }
            }
        }
    }

    private func scroll(by delta: CGFloat) {
        guard maxScrollOffset > 0 else {
            PersonLog.event("modal scroll ignored — text fits (maxOffset=0)")
            return
        }
        let next = min(max(scrollOffset + delta, 0), maxScrollOffset)
        PersonLog.event("modal scroll \(Int(scrollOffset)) → \(Int(next)) of \(Int(maxScrollOffset))")
        withAnimation(PersonMetrics.modalScrollAnimation) { scrollOffset = next }
    }
}

/// The biography, clipped to `max-h-[40vh]` and offset by hand.
///
/// Both heights are measured so the offset can be clamped: without the clamp, Down past the end would
/// scroll the text out of its own box. `maxOffset` is reported back up because the modal owns the
/// offset — it is the thing receiving the key presses.
struct BiographyScrollBox: View {
    let text: String
    let offset: CGFloat
    @Binding var maxOffset: CGFloat

    @State private var contentHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0

    var body: some View {
        HStack(alignment: .top, spacing: PersonMetrics.modalScrollBarSpacing) {
            Text(text)
                .zebraTextStyle(ZebraTypography.field)
                .foregroundStyle(ZebraColors.textSecondary)
                .multilineTextAlignment(.leading)
                // The measurement has to be of the *whole* text, so it must not be capped here.
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    contentHeight = height
                    recomputeMax()
                }
                .offset(y: -offset)
                // The box. `.topLeading` so the text hangs from the top as it moves, and `.clipped()`
                // so the part outside is gone rather than merely invisible.
                .frame(
                    maxWidth: .infinity,
                    maxHeight: PersonMetrics.modalTextMaxHeight,
                    alignment: .topLeading
                )
                .clipped()
                // **A fade belongs on an edge where content is actually cut off, and nowhere else.**
                //
                // The owner's rule, and this codebase has now stated it three times — `PosterRowFade`
                // for the feed lanes, `PanelListFade` for the Details panels, and here. The first
                // version faded the bottom unconditionally, so scrolling to the end left the last
                // lines permanently dissolved and unreadable: the fade was saying "there is more"
                // when there was not.
                .mask { edgeFade }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    viewportHeight = height
                    recomputeMax()
                }

            scrollBar
        }
    }

    /// Black where the text is whole, transparent where it runs past an edge that has more beyond it.
    ///
    /// Top when scrolled away from the start, bottom when short of the end — each independently, so a
    /// text that fits gets no fade at all and a text scrolled to its end gets only the top one.
    private var edgeFade: LinearGradient {
        let fadesTop = offset > 0
        let fadesBottom = offset < maxOffset - 1   // a point of slack: the offset is a float

        var stops: [Gradient.Stop] = []
        if fadesTop {
            stops.append(.init(color: .clear, location: 0))
            stops.append(.init(color: .black, location: PersonMetrics.modalFadeFraction))
        } else {
            stops.append(.init(color: .black, location: 0))
        }
        if fadesBottom {
            stops.append(.init(color: .black, location: 1 - PersonMetrics.modalFadeFraction))
            stops.append(.init(color: .clear, location: 1))
        } else {
            stops.append(.init(color: .black, location: 1))
        }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }

    /// The board's thin indicator down the right edge. Drawn rather than a system one: nothing here is
    /// a real `ScrollView`, so there is no system indicator to ask for — and the proportions are known
    /// exactly, because both heights are already measured.
    @ViewBuilder
    private var scrollBar: some View {
        if maxOffset > 0, viewportHeight > 0 {
            let visible = viewportHeight / contentHeight
            let travel = viewportHeight * (1 - visible)

            Capsule()
                .fill(ZebraColors.textPrimary.opacity(PersonMetrics.modalScrollBarOpacity))
                .frame(
                    width: PersonMetrics.modalScrollBarWidth,
                    height: max(PersonMetrics.modalScrollBarMinHeight, viewportHeight * visible)
                )
                .offset(y: travel * (offset / maxOffset))
                .frame(height: viewportHeight, alignment: .top)
        }
    }

    private func recomputeMax() {
        let next = max(0, contentHeight - viewportHeight)
        guard next != maxOffset else { return }   // geometry settles over several passes
        maxOffset = next
        PersonLog.event("modal text \(Int(contentHeight))pt in \(Int(viewportHeight))pt → scrollable \(Int(next))pt")
    }
}
