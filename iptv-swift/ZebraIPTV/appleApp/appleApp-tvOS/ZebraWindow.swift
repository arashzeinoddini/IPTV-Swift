import UIKit

// MARK: - PlayerArrowPressInterceptor

/// Singleton that receives raw left/right arrow press events at the UIWindow level,
/// before SwiftUI's focus engine or any responder chain element can consume them.
///
/// When `onPressBegan` is set and returns `true`, the event is consumed so SwiftUI
/// never sees it (no spurious onMoveCommand fires). The interceptor also owns a
/// repeat timer so held-arrow presses keep triggering seeks every 0.12 s.
final class PlayerArrowPressInterceptor {

    static let shared = PlayerArrowPressInterceptor()
    private init() {}

    /// Called on the FIRST press of a left/right arrow.
    /// Return `true` to consume (swallow) the event from SwiftUI, `false` to pass through.
    var onPressBegan: ((_ isRight: Bool) -> Bool)?

    /// Called on every repeat tick while the arrow is held.
    var onPressRepeat: ((_ isRight: Bool) -> Void)?

    /// Called when the held arrow is released.
    var onPressEnded: ((_ isRight: Bool) -> Void)?

    /// Set by the player view when seek bar focus changes. Only when true do we consume left/right for seek.
    var isSeekBarFocused: Bool = false

    private var repeatTimer: Timer?
    private var currentIsRight: Bool = false

    // MARK: - Called by ZebraWindow

    func handlePressesBegan(_ presses: Set<UIPress>) -> Bool {
        guard let handler = onPressBegan else { return false }
        var consumed = false
        for press in presses {
            guard press.type == .leftArrow || press.type == .rightArrow else { continue }
            let isRight = press.type == .rightArrow
            if handler(isRight) {
                consumed = true
                startRepeatTimer(isRight: isRight)
            }
        }
        return consumed
    }

    func handlePressesEnded(_ presses: Set<UIPress>) {
        for press in presses {
            guard press.type == .leftArrow || press.type == .rightArrow else { continue }
            stopRepeatTimer()
            onPressEnded?(press.type == .rightArrow)
        }
    }

    // MARK: - Repeat timer

    private func startRepeatTimer(isRight: Bool) {
        stopRepeatTimer()
        currentIsRight = isRight
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.onPressRepeat?(self.currentIsRight)
        }
    }

    private func stopRepeatTimer() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}

// MARK: - MenuPressInterceptor

/// The remote's Back (Menu) button, caught at the window.
///
/// ## Why here, and not `.onExitCommand`
///
/// `.onExitCommand` on the shell's root produced **no reaction and no log at all** — the owner pressed
/// Back everywhere and nothing happened. It never fired, because two legacy UIKit views in this target
/// take the press first and never call `super`: `ContentMenuBackDetectorUIView`
/// (`ContentFeedView.swift:19-25`), which calls `becomeFirstResponder()` in `didMoveToWindow` and so
/// sits at the head of the responder chain for as long as that feed screen has been mounted, and
/// `ExitCaptureView` on the old Details screen. A press that a first responder swallows never reaches a
/// SwiftUI ancestor, whatever that ancestor is attached to.
///
/// The window is the one place above all of them, and this file already proves the technique works for
/// the arrow keys — the interception that makes the player's seek bar possible.
///
/// ## It consumes only what it is sure about
///
/// `handler` returns **false** to let the press continue down the normal chain, which is what an open
/// modal, an open dropdown and the player all need: each has its own `onExitCommand` and each is nearer
/// the user's intent than the shell is. The shell answers `true` only for the cases `BackAction`
/// resolves to a real navigation — move to the rail, or pop.
final class MenuPressInterceptor {
    static let shared = MenuPressInterceptor()

    /// Installed by `SidebarNavigationView`. Returns whether the press was consumed.
    var handler: (() -> Bool)?

    private init() {}

    func handle() -> Bool {
        guard let handler else {
            print("[BACK] menu press — no handler installed")
            return false
        }
        return handler()
    }
}

// MARK: - ZebraWindow

/// Custom UIWindow that intercepts left/right arrow presses at the very top of the
/// event pipeline — before SwiftUI's focus engine or any responder chain element.
///
/// When PlayerArrowPressInterceptor has an active handler and returns `true` (consumed),
/// the event is dropped so SwiftUI never sees it (no spurious onMoveCommand fires).
/// When there is no handler, events pass through normally.
final class ZebraWindow: UIWindow {

    // MARK: - Installation

    /// Call once at app startup. Observes UIWindow.didBecomeKeyNotification and
    /// swaps any plain UIWindow SwiftUI creates to ZebraWindow via object_setClass.
    /// ZebraWindow has no extra stored properties so this is safe.
    static func installAsKeyWindow() {
        NotificationCenter.default.addObserver(
            ZebraWindowInstaller.shared,
            selector: #selector(ZebraWindowInstaller.windowDidBecomeKey(_:)),
            name: UIWindow.didBecomeKeyNotification,
            object: nil
        )
    }

    // MARK: - Press interception

    /// **The only hook that is genuinely above the responder chain.**
    ///
    /// `pressesBegan` was the first attempt and it produced nothing at all — not even a log — because
    /// press delivery starts at the *first responder* and bubbles **up**, so the window is the last link
    /// in the chain, not the first. Anything below that handles Menu without calling `super` ends the
    /// journey before the window is reached, and this target has two such views (see
    /// `MenuPressInterceptor`). Arrow interception happens to work from `pressesBegan` only because
    /// nothing below consumes arrows.
    ///
    /// `sendEvent` is called on the window before the event is dispatched into the chain at all, so it
    /// sees the press whatever holds first responder.
    override func sendEvent(_ event: UIEvent) {
        if let presses = (event as? UIPressesEvent)?.allPresses,
           presses.contains(where: Self.isBackPress),
           MenuPressInterceptor.shared.handle() {
            return
        }
        super.sendEvent(event)
    }

    /// Menu on a remote, **or Escape on a keyboard**.
    ///
    /// ⚠️ **The keyboard half was missing, and it cost four rounds on the player's Back button.** This
    /// checked `type == .menu` only. A remote's Menu is that; the Escape key on a Mac keyboard — which is
    /// how the simulator is driven, and how the owner tests — is a `.keyboard` press carrying
    /// `UIKeyboardHIDUsage.keyboardEscape`. It matched nothing here, so the app's one chokepoint for Back
    /// never saw it.
    ///
    /// What answered it instead was tvOS itself: SwiftUI closed the focused track picker's own
    /// `onExitCommand` *and* the presentation controller dismissed the `fullScreenCover`, both from the
    /// same press. That is the "Esc on an open dropdown exits the player" report, and it is why the
    /// device logs showed neither `[BACK]` nor `⏮️ [VLC] Back`: no handler of ours was ever reached, so
    /// every fix aimed at them was tested against an event that could not arrive.
    ///
    /// `interactiveDismissDisabled()` did not help either — on tvOS that governs swipe dismissal, not
    /// Menu. Catching the press here is the app's own answer to the same problem for every other overlay,
    /// and now it covers both spellings of the button.
    private static func isBackPress(_ press: UIPress) -> Bool {
        guard press.phase == .began else { return false }
        if press.type == .menu {
            print("🔙 [WINDOW] back press (menu) → interceptor")
            return true
        }
        if press.key?.keyCode == .keyboardEscape {
            print("🔙 [WINDOW] back press (escape) → interceptor")
            return true
        }
        return false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let consumed = PlayerArrowPressInterceptor.shared.handlePressesBegan(presses)
        if !consumed {
            super.pressesBegan(presses, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        PlayerArrowPressInterceptor.shared.handlePressesEnded(presses)
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        PlayerArrowPressInterceptor.shared.handlePressesEnded(presses)
        super.pressesCancelled(presses, with: event)
    }
}

// MARK: - ZebraWindowInstaller

private final class ZebraWindowInstaller: NSObject {
    static let shared = ZebraWindowInstaller()

    @objc func windowDidBecomeKey(_ note: Notification) {
        guard let window = note.object as? UIWindow,
              type(of: window) == UIWindow.self else { return }
        object_setClass(window, ZebraWindow.self)
    }
}
