import SwiftUI

/// Everything on screen that Back should close, newest first.
///
/// ## Why a registry and not the responder chain
///
/// React solves this with the DOM: a modal registers its Back handler in the **capture** phase and calls
/// `stopImmediatePropagation` (`useModalBackButton.ts:26-33`), so the press reaches the frontmost overlay
/// and stops there. `BackAction` already encodes that priority — `dismissModal` comes before everything.
///
/// On tvOS the equivalent is `.onExitCommand`, and it is not reliable here for one reason and one only:
/// this target has legacy UIKit views that take the Menu press as first responder and never call `super`
/// (`ContentMenuBackDetectorUIView`, `ExitCaptureView`). A press they swallow reaches no SwiftUI handler
/// at all, at any depth. The app therefore catches Menu at the window (`MenuPressInterceptor`), which is
/// above all of them — but that is *also* above the modal, so the shell has to know what is open in order
/// to close the right thing. This is how it knows.
///
/// The order is presentation order, so a dropdown opened over a modal closes first — which is what the
/// user means by Back every time.
///
/// Anything presented over the page registers here. It costs one modifier and it is the difference
/// between Back closing a card's dropdown and Back throwing focus to the sidebar with the dropdown still
/// hanging open — the owner's report, twice.
@MainActor
public final class ZebraDismissStack {
    public static let shared = ZebraDismissStack()

    private var entries: [(id: UUID, dismiss: () -> Void)] = []

    private init() {}

    /// Whether anything is presented over the page. The shell reads this as `isModalPresented`.
    public var isEmpty: Bool { entries.isEmpty }

    public var count: Int { entries.count }

    public func push(id: UUID, dismiss: @escaping () -> Void) {
        remove(id: id)
        entries.append((id, dismiss))
    }

    public func remove(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    /// Close the frontmost thing. Returns whether there was anything to close.
    ///
    /// The entry is **not** popped here: dismissing runs the presenter's own close path, which flips the
    /// `isPresented` that unmounts the view, and `dismissRegistration` removes it on the way out. Popping
    /// it here as well would drop the next overlay down on a second press.
    @discardableResult
    public func dismissTop() -> Bool {
        guard let top = entries.last else { return false }
        top.dismiss()
        return true
    }
}

public extension View {
    /// Registers this view with `ZebraDismissStack` for as long as it is on screen.
    ///
    /// - Parameter isActive: `false` unregisters without unmounting — for a presenter that keeps its
    ///   view built while hidden.
    func dismissRegistration(isActive: Bool = true, onDismiss: @escaping () -> Void) -> some View {
        modifier(DismissRegistration(isActive: isActive, onDismiss: onDismiss))
    }
}

private struct DismissRegistration: ViewModifier {
    let isActive: Bool
    let onDismiss: () -> Void

    /// Identity for this registration. `@State` so it survives the re-renders that happen while the
    /// overlay is up — a fresh id per body would leave a dead entry behind on every one of them.
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { sync() }
            .onDisappear { ZebraDismissStack.shared.remove(id: id) }
            .onChange(of: isActive) { _, _ in sync() }
    }

    private func sync() {
        if isActive {
            ZebraDismissStack.shared.push(id: id, dismiss: onDismiss)
        } else {
            ZebraDismissStack.shared.remove(id: id)
        }
    }
}
