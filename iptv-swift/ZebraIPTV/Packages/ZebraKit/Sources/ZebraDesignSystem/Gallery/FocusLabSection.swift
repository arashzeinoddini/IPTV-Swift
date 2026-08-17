import SwiftUI

/// Spec §4 — one control per open focus question, so each verdict comes from something a person
/// actually drove with a remote rather than from reading the source.
///
/// The section owns **no** focus state: it takes the screen's `@FocusState` binding
/// (focus-playbook rule 1) and the modal presentation is the root's job.
struct FocusLabSection: View {

    @FocusState.Binding var focus: GalleryFocus?

    let onPresentPlainModal: () -> Void
    let onPresentTextFieldModal: () -> Void

    init(
        focus: FocusState<GalleryFocus?>.Binding,
        onPresentPlainModal: @escaping () -> Void,
        onPresentTextFieldModal: @escaping () -> Void
    ) {
        self._focus = focus
        self.onPresentPlainModal = onPresentPlainModal
        self.onPresentTextFieldModal = onPresentTextFieldModal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxLarge) {
            readout
            questionOne
            questionTwo
            questionThree
            questionFour
            questionFive
            questionSix
        }
    }

    // MARK: Readout

    /// Live view of the screen's `@FocusState`. This is what makes question 4 answerable: if the
    /// outer binding never updates while the rail's internal one does, the readout stays `nil`.
    private var readout: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            Text("screen @FocusState")
                .zebraTextStyle(ZebraTypography.footnote)
                .foregroundStyle(ZebraColors.textTertiary)
            Text(Self.describe(focus))
                .zebraTextStyle(ZebraTypography.control)
                .foregroundStyle(ZebraColors.textPrimary)
        }
        .padding(Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: CornerRadius.large, style: .continuous)
                .fill(ZebraColors.surface)
        }
    }

    static func describe(_ focus: GalleryFocus?) -> String {
        guard let focus else { return "nil" }
        switch focus {
        case .section(let section): return "section(.\(section.rawValue))"
        case .lab(let target): return "lab(.\(target.rawValue))"
        case .labRowItem(let id): return "labRowItem(\(id))"
        case .modal(let target): return "modal(.\(target.rawValue))"
        }
    }

    // MARK: Q1 — modal Back trap

    private var questionOne: some View {
        GalleryGroup(
            title: "Q1 — Open the modal with a text field, move focus into the field, "
                + "press Menu: does the modal close?",
            note: "Try the plain modal first as the control — Menu must close that one. If the "
                + "modal WITH the field stays up, the `useModalBackButton` text-field exemption is "
                + "a tvOS focus trap (focus-playbook rule 7). Answer: closes / stays up."
        ) {
            HStack(spacing: Spacing.medium) {
                FocusableButton("Modal without a field", variant: .primary, action: onPresentPlainModal)
                    .focused($focus, equals: .lab(.openPlainModal))
                FocusableButton("Modal with a text field", action: onPresentTextFieldModal)
                    .focused($focus, equals: .lab(.openTextFieldModal))
            }
        }
    }

    // MARK: Q2 — glow brightness

    private var questionTwo: some View {
        GalleryGroup(
            title: "Q2 — Focus each card in turn, then step back from the TV: is the white inner "
                + "glow bright enough to read?",
            note: "Intent is CSS `inset 0 0 20px 2px rgba(255,255,255,0.7)`. The right-hand card "
                + "sits on a light panel so the glow has to fight for contrast. "
                + "Answer: dimmer / about right / too strong."
        ) {
            HStack(alignment: .center, spacing: Spacing.giant) {
                VStack(spacing: Spacing.xSmall) {
                    GalleryPosterButton(
                        shape: .portrait,
                        item: GalleryPosterItem(id: 800, title: "glow on background")
                    )
                    .focused($focus, equals: .lab(.glowProbe))
                    GalleryCaption(text: "over ZebraColors.background")
                }

                ZStack {
                    RoundedRectangle(cornerRadius: CornerRadius.xxxxLarge, style: .continuous)
                        .fill(ZebraColors.gray100)
                        .frame(width: 400, height: 520)
                    VStack(spacing: Spacing.xSmall) {
                        GalleryPosterButton(
                            shape: .portrait,
                            item: GalleryPosterItem(id: 801, title: "glow on a bright panel")
                        )
                        GalleryCaption(text: "over gray100")
                    }
                }
            }
            .padding(.vertical, Spacing.xxLarge)
        }
    }

    // MARK: Q3 — ZebraCard material

    private var questionThree: some View {
        GalleryGroup(
            title: "Q3 — Compare the two cards: does the one over the bright panel lift too much?",
            note: "Same `ZebraCard` over a near-white panel (left) and over the app background "
                + "(right). CSS is a fixed `blur(18px)`; SwiftUI uses `.ultraThinMaterial`, which "
                + "brightens with what is behind it. Answer: fine / too bright — and if too "
                + "bright, should `ZebraCard.fallbackFill` become the default?"
        ) {
            HStack(alignment: .top, spacing: Spacing.giant) {
                ZStack {
                    RoundedRectangle(cornerRadius: CornerRadius.xxxxLarge, style: .continuous)
                        .fill(ZebraColors.gray100)
                        .frame(width: 640, height: 320)
                    ZebraCard(maxWidth: 520) { probeCardContent(caption: "over gray100") }
                }
                ZStack {
                    RoundedRectangle(cornerRadius: CornerRadius.xxxxLarge, style: .continuous)
                        .fill(ZebraColors.background)
                        .frame(width: 640, height: 320)
                    ZebraCard(maxWidth: 520) { probeCardContent(caption: "over background") }
                }
            }
        }
    }

    private func probeCardContent(caption: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            ZebraCardTitle("Material probe")
            ZebraCardDescription(caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Q4 — stacked focus bindings

    private var questionFour: some View {
        GalleryGroup(
            title: "Q4 — Move across this rail: does the readout at the top name each card?",
            // T1.5f §4.6: `PosterRow` no longer keeps a `@FocusState` of its own, so the
            // "stacked bindings" half of this question is answered by construction — there is only
            // one binding now, the caller's. What is left to check is that the readout tracks it.
            note: "Each card carries `.focused($focus, equals: .labRowItem(id))`, and it is now the "
                + "ONLY binding on the card — `PosterRow`'s private one went away with `scrollTo`. "
                + "Answer: readout tracks every card / readout dead."
        ) {
            PosterRow(
                title: nil,
                items: GallerySampleData.stackedBindingRail,
                focusStop: PosterRowFocusStop(shape: .portrait)
            ) { item in
                GalleryPosterButton(shape: .portrait, item: item)
                    .focused($focus, equals: .labRowItem(item.id))
            }
        }
    }

    // MARK: Q5 — scroll-into-view double-scrolling

    private var questionFive: some View {
        GalleryGroup(
            title: "Q5 — Hold Right across this rail: does it scroll smoothly?",
            // T1.5f §4.6 CLOSED this question by removing the second scroller. The shipped
            // FeedSectionRowView has no ScrollViewReader at all (see StickyScrollList's comment),
            // so there is nothing left for the focus engine to fight.
            note: "ANSWERED by T1.5f: `PosterRow`'s `scrollTo(anchor: .center)` is REMOVED, because "
                + "the shipped row deliberately avoids `ScrollViewReader` with the focus engine. "
                + "20 items here; the only scroller now is tvOS's own, so cards scroll just far "
                + "enough to be visible rather than centring. Confirm: smooth / still double-jumps."
        ) {
            PosterRow(
                title: nil,
                items: GallerySampleData.longRail,
                focusStop: PosterRowFocusStop(shape: .portrait)
            ) { item in
                GalleryPosterButton(shape: .portrait, item: item)
            }
        }
    }

    // MARK: Q6 — horizontal clipping at the rail's ends

    /// T1.5b left this unresolved: `PosterRow` adds no `.clipped()`, but a `ScrollView` still
    /// bounds its content. Since T1.5f the lane carries `.scrollClipDisabled()` (the shipped row
    /// does too) and cards grow their frame rather than scaling, so this should now be clean — but
    /// the gradient edge fades also arrived, and they are the thing to judge at the ends.
    private var questionSix: some View {
        GalleryGroup(
            title: "Q6 — Focus the FIRST card, then the LAST card: is the grown card cut off at "
                + "the screen edge?",
            note: "Look at the left half of the FIRST card and the right half of the LAST card "
                + "while each is focused — the white glow must run all the way around, not stop at "
                + "a straight vertical line. Answer: clipped / not clipped, and which end."
        ) {
            PosterRow(
                title: nil,
                items: GallerySampleData.edgeClippingRail,
                focusStop: PosterRowFocusStop(shape: .portrait)
            ) { item in
                GalleryPosterButton(shape: .portrait, item: item)
            }
        }
    }
}
