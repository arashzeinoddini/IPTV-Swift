import SwiftUI
#if os(tvOS)
import UIKit
#endif

// MARK: - Variants

/// React `ui/input.tsx` variants.
public enum TextFieldVariant: String, CaseIterable, Sendable {
    case `default`
    case outline
}

/// React `ui/input.tsx` sizes. `.small` and `.medium` share a height and differ only in type size.
public enum TextFieldSizeVariant: String, CaseIterable, Sendable {
    case small
    case medium
    case large
}

// MARK: - Appearance (the testable value)

/// The text field's colors and stroke widths for one interactive state. Pure, per T1.5a §2.
public struct TextFieldAppearance: Equatable, Sendable {
    public let background: Color
    public let foreground: Color
    public let borderColor: Color
    public let borderWidth: CGFloat
    /// The extra ring drawn *outside* the border — `.outline` when focused only. `nil` otherwise.
    public let ringColor: Color?
    /// `0` when there is no ring.
    public let ringWidth: CGFloat
    public let placeholderColor: Color

    public init(
        background: Color,
        foreground: Color,
        borderColor: Color,
        borderWidth: CGFloat,
        ringColor: Color?,
        ringWidth: CGFloat,
        placeholderColor: Color
    ) {
        self.background = background
        self.foreground = foreground
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.ringColor = ringColor
        self.ringWidth = ringWidth
        self.placeholderColor = placeholderColor
    }
}

/// The text field's geometry and type ramp. Pure, per T1.5a §2.
///
/// `height` is a **minimum**, not a fixed frame: T1.5c §3.2 — a clipped field is worse than a
/// taller one, so the chrome may grow for a large type ramp but never shrink below this. It is
/// `ZebraLayout.controlHeight`, the same token `ButtonMetrics.minHeight` reads, so a field and an
/// unfocused button beside it are the same 66 pt (owner report, 2026-08-05).
public struct TextFieldMetrics: Equatable, Sendable {
    public let height: CGFloat
    public let textStyle: ZebraTextStyle
    public let cornerRadius: CGFloat
    public let horizontalPadding: CGFloat

    public init(
        height: CGFloat,
        textStyle: ZebraTextStyle,
        cornerRadius: CGFloat,
        horizontalPadding: CGFloat
    ) {
        self.height = height
        self.textStyle = textStyle
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
    }
}

public extension TextFieldVariant {
    func appearance(focused: Bool) -> TextFieldAppearance {
        switch self {
        case .default:
            return focused
                ? TextFieldAppearance(
                    background: ZebraColors.invertedFill,
                    foreground: ZebraColors.textOnInverted,
                    borderColor: .white,
                    borderWidth: ZebraFocus.controlBorderWidth,
                    ringColor: nil,
                    ringWidth: 0,
                    placeholderColor: ZebraColors.textTertiary
                )
                : TextFieldAppearance(
                    // T1.5f §4.2 — the shipped resting surface (`CustomTextField.swift:121,142`):
                    // a barely-there white wash, not React's `gray800 @ 0.5`. It reads as a
                    // recessed field on `#121212` without introducing a second grey.
                    background: .white.opacity(ZebraTextField.restingFillOpacity),
                    foreground: ZebraColors.textPrimary,
                    borderColor: .white.opacity(ZebraTextField.restingBorderOpacity),
                    borderWidth: ZebraTextField.restingBorderWidth,
                    ringColor: nil,
                    ringWidth: 0,
                    placeholderColor: ZebraColors.textTertiary
                )

        case .outline:
            return focused
                ? TextFieldAppearance(
                    background: .clear,
                    foreground: ZebraColors.textPrimary,
                    borderColor: .white,
                    borderWidth: ZebraFocus.controlBorderWidth,
                    ringColor: .white.opacity(ZebraTextField.ringOpacity),
                    ringWidth: ZebraFocus.ringWidth,
                    placeholderColor: ZebraColors.textTertiary
                )
                : TextFieldAppearance(
                    background: .clear,
                    foreground: ZebraColors.textPrimary,
                    borderColor: .white.opacity(ZebraTextField.restingBorderOpacity),
                    borderWidth: ZebraTextField.restingBorderWidth,
                    ringColor: nil,
                    ringWidth: 0,
                    placeholderColor: ZebraColors.textTertiary
                )
        }
    }
}

public extension TextFieldSizeVariant {
    /// ⚠️ **All three sizes are identical** since T1.5f §4.2.
    ///
    /// The shipping app has exactly one text field: 66 pt tall, radius 12,
    /// `ZebraTypography.field` (25 medium), 24 pt horizontal pad
    /// (`CustomTextField.swift:120,135-139`). React's 48/48/66 height ramp and its 14/16/36 type
    /// ramp had no shipped counterpart, so under ground rule 4 they are gone; the web's ramp is
    /// recorded in `REACT_DESIGN_DEBT.md`.
    ///
    /// The `TextFieldSizeVariant` enum itself is **kept** rather than deleted: it is public API that
    /// `FeatureAuth` and the gallery already spell, and a size axis is the natural place for a
    /// second field to land if the app ever grows one. Logged in T1.5f §7.
    var metrics: TextFieldMetrics {
        switch self {
        case .small, .medium, .large:
            return .shipped
        }
    }
}

public extension TextFieldMetrics {
    /// The one shipped field. See `TextFieldSizeVariant.metrics`.
    ///
    /// `height` reads `ZebraLayout.controlHeight` (via its `inputHeight` alias) — the token an
    /// unfocused `FocusableButton` also reads, so the two cannot desynchronize.
    static let shipped = TextFieldMetrics(
        height: ZebraLayout.inputHeight,
        textStyle: ZebraTypography.field,
        cornerRadius: ZebraTextField.cornerRadius,
        horizontalPadding: Spacing.xLarge
    )
}

// MARK: - View

/// React `ui/input.tsx`.
///
/// The focus inversion eases over `ZebraMotion.controlDuration` — `.easeInOut(0.2)`, the shipped
/// `CustomTextField.swift:147` transition, which happens to be what React's
/// `transition-all duration-200` asked for too. Since T1.5f the button eases the same way.
///
/// Placeholder color is `ZebraColors.textTertiary`. React's `placeholder:text-muted-foreground`
/// names a color that was never defined — a silent no-op (`REACT_DESIGN_DEBT.md` §2), so a real
/// color is used here rather than porting the bug.
///
/// ## tvOS: why this is not a `SwiftUI.TextField` (T1.5c)
///
/// On tvOS a `SwiftUI.TextField` is not an inline editor. It is a focusable control that draws
/// **its own** near-white rounded container — one that `.textFieldStyle(.plain)` does not suppress
/// and whose radius and height we cannot set — and then hands off to the system text-entry surface.
/// T1.5a wrapped that in a second custom container, which is the nested "pill inside a rectangle"
/// the owner saw, and the system container grows on focus so it escaped ours.
///
/// Worse, the same wrapper killed text entry: every keystroke mutates `text`, which re-runs `body`,
/// which re-resolves the focus-dependent appearance and re-applies `.frame` / `.background` /
/// `.overlay` **around the `TextField` itself**. SwiftUI rebuilds the backing `UITextField`, the
/// first responder is dropped, and the keyboard session tears down on the first key press.
///
/// So on tvOS the ownership is inverted the other way: the visible control is a plain `Button`
/// wearing our chrome (one shape, our radius, our height), and text entry is delegated to a
/// transparent `UITextField` that lives in a `UIViewRepresentable` **outside** the focus-dependent
/// subtree. Nothing about the representable depends on focus, so re-rendering the chrome cannot
/// disturb the responder — `updateUIView` only ever *acquires* first responder, never resigns it.
/// This is the technique already shipping in the tvOS app
/// (`appleApp-tvOS/Components/Common/CustomTextField.swift`).
///
/// **Not a bug:** tvOS text entry happening on a separate full-screen system keyboard rather than
/// inline is standard platform behavior. Do not try to build an inline editor.
public struct ZebraTextField: View {
    /// Resting stroke width — **1.5**, the shipped value (`CustomTextField.swift:142`). Was 1
    /// (React's `border` utility) until T1.5f. The focused state still gets
    /// `ZebraFocus.controlBorderWidth` (2).
    public static let restingBorderWidth: CGFloat = 1.5

    /// Resting fill: white at **7 %** (`CustomTextField.swift:121`).
    public static let restingFillOpacity: Double = 0.07

    /// Resting stroke: white at **20 %** (`CustomTextField.swift:142`).
    ///
    /// Numerically equal to `ringOpacity`, and deliberately a separate constant: that one is the
    /// `.outline` variant's focus ring, this one is every variant's resting edge. They coincide
    /// today and are free to diverge.
    public static let restingBorderOpacity: Double = 0.2

    /// The `.outline` focus ring's alpha, **0.2** — the value in T1.5a §3.4.
    ///
    /// ⚠️ This is deliberately *not* `ZebraFocus.ringOpacity` (0.4). That token is React's
    /// `ring-white/40` on the plan card; the input's own ring is `ring-white/20`. The two rings
    /// genuinely differ in the shipped app, so the input keeps its own constant. Recorded in the
    /// spec's §6 deviations log. The *width* is shared: `ZebraFocus.ringWidth`.
    public static let ringOpacity: Double = 0.2

    /// **The one and only corner radius a Zebra text field ever has** (T1.5c §3.3) — **12** since
    /// T1.5f §4.2 (`CustomTextField.swift:120`), was `CornerRadius.medium` (8).
    ///
    /// Every size's `metrics.cornerRadius` reads this constant, and the view builds its single
    /// `RoundedRectangle` through `shape(cornerRadius:)` — the only rounded-rect initializer in
    /// this file. T1.5a's defect was two shapes with two different radii; one constant plus one
    /// factory is the structural guard against that returning.
    /// `ComponentStyleTests.testTextFieldHasExactlyOneCornerRadius` pins it.
    public static let cornerRadius: CGFloat = CornerRadius.large

    /// The bullet a secure field shows per character.
    public static let secureBullet: Character = "●"

    #if os(tvOS)
    /// The alpha of the off-screen entry proxy.
    ///
    /// It must be **greater than zero**: UIKit refuses first responder to a fully transparent or
    /// hidden view, so a truly invisible proxy would never open the keyboard. 0.011 is the value
    /// the shipping app settled on — visually nothing, legally visible.
    public static let entryProxyOpacity: Double = 0.011
    #endif

    private let placeholder: String
    @Binding private var text: String
    private let variant: TextFieldVariant
    private let size: TextFieldSizeVariant
    private let isSecure: Bool

    /// Component-local focus, used purely for styling this one control.
    ///
    /// Focus-playbook rule 1 forbids a component owning a *screen's* `@FocusState`; it does not —
    /// and cannot — forbid a text field tracking whether it itself is focused, since SwiftUI
    /// exposes no other way to style it. Screen-level focus stays with the screen; nothing here is
    /// exported.
    @FocusState private var isFieldFocused: Bool

    #if os(tvOS)
    /// True from the moment Select opens the system keyboard until the entry session ends.
    ///
    /// Distinct from `isFieldFocused`, which is merely "the remote is pointing at this control".
    @State private var isEnteringText = false
    #endif

    public init(
        _ placeholder: String,
        text: Binding<String>,
        variant: TextFieldVariant = .default,
        size: TextFieldSizeVariant = .medium,
        isSecure: Bool = false
    ) {
        self.placeholder = placeholder
        self._text = text
        self.variant = variant
        self.size = size
        self.isSecure = isSecure
    }

    /// The single rounded rectangle this control is made of — fill, border and ring all use it.
    /// The only `RoundedRectangle` initializer in this file (see `ZebraTextField.cornerRadius`).
    static func shape(cornerRadius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    public var body: some View {
        #if os(tvOS)
        tvOSBody
        #else
        inlineBody
        #endif
    }

    // MARK: Shared chrome

    /// The one visible container. Everything focus-dependent lives here and nowhere else.
    private func chrome<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let appearance = variant.appearance(focused: isFieldFocused)
        let metrics = size.metrics
        let shape = Self.shape(cornerRadius: metrics.cornerRadius)

        return content()
            .zebraTextStyle(metrics.textStyle)
            .foregroundStyle(appearance.foreground)
            .padding(.horizontal, metrics.horizontalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            // §3.2: a minimum, never a fixed frame — a taller field beats a clipped one.
            .frame(minHeight: metrics.height)
            .background(shape.fill(appearance.background))
            .overlay(border(shape: shape, appearance: appearance))
            .overlay(ring(shape: shape, appearance: appearance))
            .contentShape(shape)
            .animation(ZebraMotion.control, value: isFieldFocused)
    }

    // MARK: Stroke placement (T1.5d §3)

    /// Where the ring stroke starts, measured **inward** from the field's own edge. Always `0`.
    ///
    /// T1.5a §3.4 puts the `.outline` ring *outside* the border, which is what CSS does — a CSS
    /// ring paints outside the border box. T1.5a ported that literally, as a **negative** overlay
    /// padding of `-(borderWidth + ringWidth) / 2`, so the ring rendered entirely outside the
    /// field's frame and painted 2 pt over whatever sat next to it. T1.5d §3 forbids exactly that:
    /// nothing the field draws on focus may leave the field's own footprint.
    ///
    /// Both requirements hold at once if the two strokes are stacked **inward from the edge**
    /// rather than outward from the border: the ring takes the outermost band and the border sits
    /// immediately inside it. The ring is still outside the border, and both are inside the field.
    /// This value is a constant rather than a computation precisely so the negative inset has
    /// nowhere to come back from; `testFocusedTextFieldDrawsInsideItsOwnBounds` pins it.
    ///
    /// Resulting bands, in points inward from the edge:
    ///
    /// | | resting | focused `.default` | focused `.outline` |
    /// |---|---|---|---|
    /// | ring | — | — | `0 ..< 2` |
    /// | border | `0 ..< 1` | `0 ..< 2` | `2 ..< 4` |
    public static func ringInset(for appearance: TextFieldAppearance) -> CGFloat {
        0
    }

    /// Where the border stroke starts, measured **inward** from the field's own edge.
    ///
    /// Zero unless a ring is present, in which case the border steps in by the ring's width so the
    /// ring can occupy the outer band without the two strokes overlapping. See `ringInset(for:)`.
    public static func borderInset(for appearance: TextFieldAppearance) -> CGFloat {
        appearance.ringColor == nil ? 0 : appearance.ringWidth
    }

    /// The border, inset far enough for the ring to sit outside it. See `borderInset(for:)`.
    private func border(shape: RoundedRectangle, appearance: TextFieldAppearance) -> some View {
        shape
            .strokeBorder(appearance.borderColor, lineWidth: appearance.borderWidth)
            .padding(Self.borderInset(for: appearance))
    }

    /// The ring: the outermost band the field draws, flush with its edge. See `ringInset(for:)`.
    @ViewBuilder
    private func ring(shape: RoundedRectangle, appearance: TextFieldAppearance) -> some View {
        if let ringColor = appearance.ringColor, appearance.ringWidth > 0 {
            shape
                .strokeBorder(ringColor, lineWidth: appearance.ringWidth)
                .padding(Self.ringInset(for: appearance))
        }
    }

    // MARK: tvOS

    #if os(tvOS)
    private var tvOSBody: some View {
        ZStack(alignment: .leading) {
            Button {
                isEnteringText = true
            } label: {
                chrome { valueText }
            }
            // A **custom** style, not `.plain` — see `NoSystemChromeButtonStyle`. T1.5c used
            // `.plain`, which is still a system tvOS style and still draws the focus plate.
            .buttonStyle(NoSystemChromeButtonStyle())
            // Belt and braces: also opt out of the focus-effect environment. This alone was not
            // enough in T1.5c, but it costs nothing and the shipping app carries it too.
            .focusEffectDisabled()
            .focused($isFieldFocused)

            // Keyboard capture only. Deliberately outside the focus-dependent chrome so a focus
            // or text change can never rebuild it and drop the editing session.
            TVTextEntryProxy(text: $text, isEditing: $isEnteringText, isSecure: isSecure)
                .frame(maxWidth: .infinity)
                .frame(height: size.metrics.height)
                .allowsHitTesting(false)
                .opacity(Self.entryProxyOpacity)
        }
        // Reports the *keyboard session*, not mere control focus. If this reported focus, an
        // enclosing `ZebraModal` would swallow Back whenever the remote merely rested on the
        // field — the focus trap focus-playbook rule 7 warns about. While the system keyboard is
        // up it consumes Menu itself, so the exemption is only ever claimed when it is real.
        .preference(key: ZebraTextEditingPreferenceKey.self, value: isEnteringText)
    }

    /// What the chrome displays: placeholder, bullets, or the value. tvOS never renders a caret —
    /// editing happens on the system surface.
    ///
    /// Single line, tail-truncated: `minHeight` would happily let a long value wrap the field into
    /// a paragraph, and a text input that changes height as you type looks broken.
    private var valueText: some View {
        displayedText
            .lineLimit(1)
            .truncationMode(.tail)
    }

    @ViewBuilder
    private var displayedText: some View {
        if text.isEmpty {
            Text(placeholder)
                .foregroundStyle(variant.appearance(focused: isFieldFocused).placeholderColor)
        } else if isSecure {
            Text(String(repeating: String(Self.secureBullet), count: text.count))
        } else {
            Text(text)
        }
    }
    #endif

    // MARK: macOS / previews

    #if !os(tvOS)
    private var inlineBody: some View {
        chrome {
            field(placeholderColor: variant.appearance(focused: isFieldFocused).placeholderColor)
                .textFieldStyle(.plain)
                .focused($isFieldFocused)
        }
        .preference(key: ZebraTextEditingPreferenceKey.self, value: isFieldFocused)
    }

    /// The `prompt:` overloads take a styled `Text`, which is the only way to colour a SwiftUI
    /// placeholder without reaching for AppKit.
    @ViewBuilder
    private func field(placeholderColor: Color) -> some View {
        let prompt = Text(placeholder).foregroundColor(placeholderColor)
        if isSecure {
            SecureField("", text: $text, prompt: prompt)
        } else {
            TextField("", text: $text, prompt: prompt)
        }
    }
    #endif
}

// MARK: - tvOS focus-plate suppression

#if os(tvOS)
/// A `ButtonStyle` that adds **nothing at all** — the label is the entire button.
///
/// ## Why this exists (T1.5d)
///
/// On tvOS every *system* button style brings its own focus treatment. `.automatic` lifts the
/// label onto a floating card; `.plain` — despite the name — still attaches the platform highlight
/// to the label, a light rounded plate laid out **outside** the label's bounds on all four sides.
/// That is precisely the plate the owner reported overlapping neighbouring specimens.
///
/// It survived T1.5c because the plate is drawn by the *style's own body*, not by the focus-effect
/// machinery that `.focusEffectDisabled()` switches off: that modifier sets
/// `\.isFocusEffectEnabled`, which governs `.focusEffect`-style decoration, and a system style's
/// built-in highlight is not asking that environment value for permission. So the two modifiers
/// T1.5c applied were suppressing something that was never the source.
///
/// The moment a **custom** `ButtonStyle` is supplied, SwiftUI resolves no system style at all, so
/// there is no system body left to draw a plate, a lift or a shadow: the button renders exactly
/// what `makeBody` returns. That is the differential evidence for this diagnosis — every other
/// focusable control in this package already wears a custom style (`FocusableButton` →
/// `ZebraButtonStyle`, the gallery poster → `GalleryPosterCardStyle`) and none of them grew a
/// plate; `ZebraTextField` was the one control on `.plain`, and it was the one control that did.
/// The shipping app's own field agrees: it uses a custom
/// `UniversalTVOSTextFieldWhiteFocusButtonStyle`
/// (`appleApp-tvOS/Extensions/ZebraIPTVExtensions.swift:242`, applied at
/// `appleApp-tvOS/Components/Common/CustomTextField.swift:145`), never `.plain`.
///
/// `ZebraTextField` already paints its full chrome inside the label (it needs `@FocusState` for the
/// placeholder colour anyway), so the style has nothing to add and deliberately adds nothing —
/// including no `isPressed` treatment: on tvOS the press feedback for this control is the system
/// keyboard appearing.
private struct NoSystemChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
#endif

// MARK: - tvOS text entry proxy

#if os(tvOS)
/// A transparent `UITextField` whose only job is to own the keyboard session.
///
/// Ported from `appleApp-tvOS/Components/Common/CustomTextField.swift`'s `TVOSKeyboardCapture`,
/// which is the construction already proven on device.
///
/// The contract that keeps the session alive:
/// - `makeUIView` runs **once** — the representable's inputs are the text binding, the session
///   flag and static configuration, none of which are focus-derived, so SwiftUI never re-creates
///   the view when the chrome restyles;
/// - `updateUIView` only ever *becomes* first responder, never resigns;
/// - while the coordinator is editing, the value is not written back into the field, so the
///   `text` mutation each keystroke causes cannot reset the insertion point or the session.
///
/// ## Why this is *not* the focus plate (T1.5d §3.3)
///
/// The spec asks whether this proxy is the node the focus engine lands on, drawing the system halo
/// itself. It is not, and the proof is arithmetic: the whole representable is rendered at
/// `entryProxyOpacity` (0.011), so *anything* it draws — halo included — is multiplied by 1.1 %
/// and cannot be the bright plate the owner saw. It also carries `.allowsHitTesting(false)`. And
/// had focus actually gone here instead of to the `Button`, `isFieldFocused` would have stayed
/// false and the chrome would not have inverted — but the owner's report has the focused chrome
/// present, *inside* the plate.
///
/// So the proxy is deliberately left as a stock `UITextField`, exactly as the shipping reference
/// leaves it. Overriding `canBecomeFocused` to `false` was considered and rejected: it fixes
/// nothing here, it is not what the proven construction does, and `becomeFirstResponder()` on tvOS
/// is the one thing the keyboard session depends on — this file does not gamble that for a
/// speculative belt.
private struct TVTextEntryProxy: UIViewRepresentable {
    @Binding var text: String
    /// Set to `true` to open the keyboard; the coordinator clears it when the session ends.
    @Binding var isEditing: Bool
    let isSecure: Bool

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.backgroundColor = .clear
        field.borderStyle = .none
        field.isSecureTextEntry = isSecure
        field.textColor = .clear
        field.tintColor = .clear
        field.text = text
        field.delegate = context.coordinator
        field.addTarget(
            context.coordinator,
            action: #selector(Coordinator.textChanged(_:)),
            for: .editingChanged
        )
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.parent = self

        // Only *on change*. `-[UITextField setSecureTextEntry:]` is not a plain property write: it
        // can reconfigure the input session and call `reloadInputViews`, which on tvOS tears the
        // text-entry surface down. `updateUIView` runs on every keystroke (the text binding is one
        // of this representable's inputs), so an unconditional write here put that call on the
        // keypress path — the one path that must never disturb the responder. `isSecure` is a `let`
        // on the view, so in practice the guard makes this a no-op; that is the point. The shipping
        // reference (`TVOSKeyboardCapture`) sets it in `makeUIView` only, and this is the last place
        // this file still diverged from it. Not a reproduced fix — see the T1.5e §7.1 log.
        if uiView.isSecureTextEntry != isSecure {
            uiView.isSecureTextEntry = isSecure
        }

        if isEditing, !uiView.isFirstResponder {
            // Deferred: `becomeFirstResponder()` presents the keyboard, which mutates state, and
            // that is illegal inside a SwiftUI update pass.
            DispatchQueue.main.async { uiView.becomeFirstResponder() }
        }
        // Never overwrite what the user is currently typing.
        if !context.coordinator.isEditing, uiView.text != text {
            uiView.text = text
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: TVTextEntryProxy
        private(set) var isEditing = false

        init(_ parent: TVTextEntryProxy) { self.parent = parent }

        @objc func textChanged(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            isEditing = true
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            isEditing = false
            parent.isEditing = false
        }
    }
}
#endif

/// Propagates "a Zebra text field currently has an open text-entry session" up the view tree.
///
/// Read by `ZebraModal` so its Back handler can bail out, exactly as React's `useModalBackButton`
/// bails when `document.activeElement` is an INPUT / TEXTAREA / contenteditable.
struct ZebraTextEditingPreferenceKey: PreferenceKey {
    static let defaultValue = false

    /// Any editing field anywhere in the subtree wins.
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}
