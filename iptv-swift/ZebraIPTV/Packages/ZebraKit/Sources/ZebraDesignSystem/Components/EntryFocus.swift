import SwiftUI

/// Take entry focus on a screen or a sheet, once, shortly after it appears.
///
/// **`.defaultFocus` is not this.** It *names* a value for the focus engine to prefer; it does not
/// drive one. It binds only if the view it names happens to be mounted and focusable at the instant
/// the focus scope resolves, and on this app's screens that is usually not true — content arrives from
/// a request, and modals mount a frame after they are asked for. Five screens used it and none of them
/// focused anything (the owner, on the account menu: *"the initial autofocus doesn't work"*).
///
/// A write after a short delay does work, and it is the pattern `DetailsScreen` and `HomeScreen`
/// already use. KI-54 is the underlying fact: a `@FocusState` write naming a view the layout has not
/// mounted is dropped in silence.
///
/// The write is guarded by `once` so a rebuild cannot yank focus back from wherever the user has since
/// moved it — that is the difference between an *entry* position and a policy.
public extension View {
    /// - Parameters:
    ///   - binding: the screen's focus state.
    ///   - value: where focus should start. **`nil` means "not yet"** — nothing is written, and the
    ///     attempt is made again if it later becomes non-nil. That is what a screen whose first
    ///     focusable arrives with its data needs: the plan grid has nothing to focus until the plans
    ///     land, and writing a placeholder in the meantime would spend the one entry write on it.
    ///   - delay: `ZebraFocus.entryDelay` unless a screen has a reason to differ.
    func entryFocus<Value: Hashable>(
        _ binding: FocusState<Value?>.Binding,
        _ value: Value?,
        after delay: Duration = ZebraFocus.entryDelay
    ) -> some View {
        modifier(EntryFocusModifier(binding: binding, value: value, delay: delay))
    }
}

private struct EntryFocusModifier<Value: Hashable>: ViewModifier {
    let binding: FocusState<Value?>.Binding
    let value: Value?
    let delay: Duration

    /// The sidebar's Right press, counted. See `EnvironmentValues.contentResumeFocusRequest`.
    @Environment(\.contentResumeFocusRequest) private var resumeRequest

    @State private var hasTaken = false
    @State private var lastResume = 0

    func body(content: Content) -> some View {
        // Keyed on the value **and** the resume counter, so this fires for both reasons it needs to:
        // the screen gaining something to focus, and the shell handing focus back.
        content.task(id: Key(value: value, resume: resumeRequest)) {
            guard let value else { return }
            // A bumped counter re-arms the write. Without it the guard below would refuse, and focus
            // handed back from the rail would land nowhere — which is the case the owner hit: the
            // shell disables the content while the rail holds focus, so the *entry* write had already
            // been dropped into a disabled subtree and `hasTaken` was set regardless.
            if resumeRequest != lastResume {
                lastResume = resumeRequest
                hasTaken = false
            }
            guard !hasTaken else { return }
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            hasTaken = true
            binding.wrappedValue = value
        }
    }

    private struct Key: Equatable {
        let value: Value?
        let resume: Int
    }
}

public extension EnvironmentValues {
    /// The shell's `contentResumeFocusRequest`, counted up on every Right press out of the sidebar.
    ///
    /// Passed through the environment rather than as a parameter on every screen: five screens in the
    /// account section need it, none of them for any reason of their own, and threading it through
    /// five signatures would put shell plumbing in five places that do not otherwise know the shell
    /// exists.
    @Entry var contentResumeFocusRequest: Int = 0

    /// Reported by a content screen when its own focus lands or leaves — **the signal the shell has no
    /// other way to get.**
    ///
    /// The shell can see where focus is in the *sidebar* (`focusedItem`) and it can see the bridging
    /// anchor, but the screens own their focus and until now told it nothing. That gap is why
    /// `RailArrival` first shipped reading the anchor alone, and why it then bounced a legitimate Left on
    /// first entry to Home: `HomeScreen` claims `.card(0, 0)` directly, so the anchor never held focus and
    /// the shell concluded the content had none.
    ///
    /// `true` means *something in this screen holds focus right now*. Left out of a screen in that state is
    /// the user; focus arriving on the rail while it is `false` is the engine filling a vacuum.
    @Entry var contentFocusReporter: (Bool) -> Void = { _ in }
}
