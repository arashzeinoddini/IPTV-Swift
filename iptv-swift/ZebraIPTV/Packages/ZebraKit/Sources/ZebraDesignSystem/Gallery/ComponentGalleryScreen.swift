import Foundation
import SwiftUI

// MARK: - Launch gate

/// The one place the gallery's launch-argument key is spelled.
///
/// `tvOSApp.swift` reads it inside a `#if DEBUG` branch and the acceptance instructions quote it,
/// so a test pins the literal — otherwise the app-side check and the documentation can drift.
public enum GalleryLaunchArgument {
    /// Add this to Xcode → Product → Scheme → Edit Scheme → Run → Arguments.
    public static let flag = "-ZebraGallery"

    /// `true` when the flag was passed on the command line.
    ///
    /// `arguments` is injectable so the check itself is testable without a process launch.
    public static func isPresent(in arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(flag)
    }
}

// MARK: - Sections

/// One screen of gallery content. The left pane lists these in `allCases` order.
public enum GallerySection: String, CaseIterable, Identifiable, Sendable {
    case buttons
    case textFields
    case cardAndToast
    case shimmer
    case modal
    case posterCards
    case posterRows
    case marquee
    case focusLab

    public var id: String { rawValue }

    /// Debug-lab label. Deliberately **not** routed through localization: the gallery is an
    /// instrument, never shipped UI, and inventing localization keys for it would pollute the
    /// real string catalogue (recorded in the spec's deviations log).
    public var title: String {
        switch self {
        case .buttons: return "Buttons"
        case .textFields: return "Text fields"
        case .cardAndToast: return "Card & toast"
        case .shimmer: return "Shimmer"
        case .modal: return "Modal"
        case .posterCards: return "Poster cards"
        case .posterRows: return "Poster rows"
        case .marquee: return "Marquee"
        case .focusLab: return "Focus lab"
        }
    }
}

// MARK: - Focus

/// The focus-lab controls that the screen's `@FocusState` addresses by name.
public enum FocusLabTarget: String, CaseIterable, Hashable, Sendable {
    case openPlainModal
    case openTextFieldModal
    case glowProbe
}

/// The two buttons inside a presented `ZebraModal`.
public enum GalleryModalTarget: String, CaseIterable, Hashable, Sendable {
    case cancel
    case confirm
}

/// The gallery's **one** screen-level focus enum (focus-playbook rule 1).
///
/// Nothing below the root owns it: the section rows, the focus-lab controls and the modal buttons
/// all receive `FocusState<GalleryFocus?>.Binding` from `ComponentGalleryScreen`.
public enum GalleryFocus: Hashable, Sendable {
    /// A row in the left section list — one per `GallerySection`.
    case section(GallerySection)
    /// A named control in the focus lab.
    case lab(FocusLabTarget)
    /// An item in the focus lab's stacked-binding rail (§4 question 4). The payload is the item id.
    case labRowItem(Int)
    /// A button inside a presented modal.
    case modal(GalleryModalTarget)
}

// MARK: - Screen

/// The component gallery: every T1.5a/T1.5b component in every meaningful state, driveable with
/// the remote.
///
/// Shape mirrors the app shell on purpose (spec §3.1) so the sidebar/content focus split
/// (focus-playbook rule 2) is exercised here rather than for the first time in S11: the section
/// list and the content pane are sibling `.focusSection()`s, moving right/left crosses between
/// them purely by geometry (rule 3 — no `onMoveCommand` anywhere in this file).
public struct ComponentGalleryScreen: View {

    @FocusState private var focus: GalleryFocus?

    @State private var selection: GallerySection = .buttons
    @State private var isPlainModalPresented = false
    @State private var isTextFieldModalPresented = false
    @State private var modalReturnFocus: GalleryFocus?
    @State private var modalFieldText = ""

    public init() {}

    private var isAnyModalPresented: Bool {
        isPlainModalPresented || isTextFieldModalPresented
    }

    public var body: some View {
        HStack(spacing: 0) {
            sectionList
            contentPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ZebraColors.background.ignoresSafeArea())
        // Focus must not leak behind a presented modal: tvOS only keeps focus inside *presented*
        // content, and `ZebraModal` is an overlay, not a presentation (focus-playbook rule on
        // `isFocusBoundary`). Disabling the pane is the "disable background interaction" half.
        .disabled(isAnyModalPresented)
        .overlay { modalLayer }
        .defaultFocus($focus, .section(.buttons))
        .onChange(of: focus) { _, newValue in
            // Focus only moves local UI state — never a load (focus-playbook rule 5).
            if case .section(let section) = newValue { selection = section }
        }
        .onExitCommand(perform: handleRootExitCommand)
    }

    // MARK: Left pane

    private var sectionList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("ZebraKit")
                    .zebraTextStyle(ZebraTypography.control)
                    .foregroundStyle(ZebraColors.textTertiary)
                    .padding(.bottom, Spacing.xSmall)

                ForEach(GallerySection.allCases) { section in
                    FocusableButton(section.title, variant: .ghost, size: .medium) {
                        selection = section
                    }
                    .focused($focus, equals: .section(section))
                }
            }
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.xxLarge)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: ZebraLayout.sidebarExpandedWidth)
        .focusSection()
    }

    // MARK: Right pane

    private var contentPane: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                Text(selection.title)
                    .zebraTextStyle(ZebraTypography.title)
                    .foregroundStyle(ZebraColors.textPrimary)

                content(for: selection)
            }
            // `ZebraLayout.contentLeadingInset` is deliberately **not** applied — the gallery is a
            // lab, not the shell (spec §3.1).
            .padding(.horizontal, Spacing.xxLarge)
            .padding(.vertical, Spacing.xxLarge)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focusSection()
    }

    @ViewBuilder
    private func content(for section: GallerySection) -> some View {
        switch section {
        case .buttons:
            ButtonsSection()
        case .textFields:
            TextFieldsSection()
        case .cardAndToast:
            CardAndToastSection()
        case .shimmer:
            ShimmerSection()
        case .modal:
            ModalSection(
                onPresentPlain: { presentPlainModal(returningTo: nil) },
                onPresentTextField: { presentTextFieldModal(returningTo: nil) }
            )
        case .posterCards:
            PosterCardsSection()
        case .posterRows:
            PosterRowsSection()
        case .marquee:
            MarqueeSection()
        case .focusLab:
            FocusLabSection(
                focus: $focus,
                onPresentPlainModal: { presentPlainModal(returningTo: .lab(.openPlainModal)) },
                onPresentTextFieldModal: { presentTextFieldModal(returningTo: .lab(.openTextFieldModal)) }
            )
        }
    }

    // MARK: Modals
    //
    // Hoisted to the root so the scrim covers the whole screen rather than one scroll view, and so
    // the modal's focus lives beside the screen's other focus values instead of in a child.

    @ViewBuilder
    private var modalLayer: some View {
        ZebraModal(
            isPresented: $isPlainModalPresented,
            onClose: restoreFocusAfterModal,
            onAutofocus: { focus = .modal(.cancel) }
        ) {
            modalBody(
                title: "Plain modal",
                description: "Rises from the bottom on `springModal`, opacity-only on exit. "
                    + "Backdrop is plain `.ultraThinMaterial` at "
                    + "\(ZebraModalStyle.defaultScrimOpacity). Cancel is focused after "
                    + "\(ZebraModalStyle.defaultAutofocusDelay). Menu/Back must close it."
            ) {
                EmptyView()
            }
        }

        ZebraModal(
            isPresented: $isTextFieldModalPresented,
            onClose: restoreFocusAfterModal,
            onAutofocus: { focus = .modal(.cancel) }
        ) {
            modalBody(
                title: "Modal with a text field",
                description: "Focus-playbook rule 7: move focus into the field, then press "
                    + "Menu/Back. If the modal will not close, the ported `useModalBackButton` "
                    + "exemption is a tvOS focus trap."
            ) {
                ZebraTextField("Type here", text: $modalFieldText)
                    .frame(width: 480)
            }
        }
    }

    @ViewBuilder
    private func modalBody<Extra: View>(
        title: String,
        description: String,
        @ViewBuilder extra: () -> Extra
    ) -> some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            ZebraCardTitle(title)
            ZebraCardDescription(description)
            extra()
            HStack(spacing: Spacing.medium) {
                FocusableButton("Cancel", variant: .ghost) { dismissModals() }
                    .focused($focus, equals: .modal(.cancel))
                FocusableButton("Confirm", variant: .primary) { dismissModals() }
                    .focused($focus, equals: .modal(.confirm))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func presentPlainModal(returningTo target: GalleryFocus?) {
        modalReturnFocus = target
        isPlainModalPresented = true
    }

    private func presentTextFieldModal(returningTo target: GalleryFocus?) {
        modalReturnFocus = target
        isTextFieldModalPresented = true
    }

    private func dismissModals() {
        isPlainModalPresented = false
        isTextFieldModalPresented = false
        restoreFocusAfterModal()
    }

    /// React restores focus to the opener nowhere except the dropdown (`REACT_DESIGN_DEBT.md`);
    /// `ZebraModal` therefore exposes `onClose` and leaves the policy to the caller. This is the
    /// caller doing the right thing.
    private func restoreFocusAfterModal() {
        guard let target = modalReturnFocus else { return }
        modalReturnFocus = nil
        focus = target
    }

    /// The gallery is a root with no parent, so Back has nowhere to go. Logging only keeps the
    /// handler honest — it never leaves the screen and never traps anything reachable.
    private func handleRootExitCommand() {
        print("[ZebraGallery] exit command at root — no parent to return to")
    }
}
