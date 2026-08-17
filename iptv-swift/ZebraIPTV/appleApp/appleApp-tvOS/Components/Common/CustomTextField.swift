import SwiftUI
import UIKit
import ZebraDesignSystem

// MARK: - TVOSKeyboardCapture
//
// A minimal UIViewRepresentable whose only job is keyboard input.
// It is fully transparent and sits behind the SwiftUI visual layer.
// Call `shouldFocus = true` to programmatically open the tvOS keyboard.

// **Internal, not private** — the search screen needs the same construction. On tvOS a `SwiftUI.TextField`
// draws its own rounded container, and that container's radius cannot be set: `.textFieldStyle(.plain)`
// does not remove it (the reasoning is written up in `ZebraTextField.swift:175-197`). A field that must
// look like anything else therefore has to be a `Button` you draw yourself plus this invisible
// `UITextField` to own the keyboard, which is exactly what `CustomTextField` below does — so the search
// bar reuses it rather than growing a second copy.
struct TVOSKeyboardCapture: UIViewRepresentable {

    @Binding var text: String
    @Binding var shouldFocus: Bool
    var isSecure: Bool
    var keyboardType: UIKeyboardType
    var autocapitalization: TextInputAutocapitalization
    var autocorrectionDisabled: Bool
    /// Return / Enter on the tvOS keyboard. `nil` leaves the key doing nothing, which is what every
    /// existing caller wants.
    var onSubmit: (() -> Void)?

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.backgroundColor = .clear
        field.borderStyle = .none
        field.isSecureTextEntry = isSecure
        field.keyboardType = keyboardType
        field.autocapitalizationType = convert(autocapitalization)
        field.autocorrectionType = autocorrectionDisabled ? .no : .yes
        field.textColor = .clear
        field.tintColor = .clear
        field.delegate = context.coordinator
        field.addTarget(
            context.coordinator,
            action: #selector(Coordinator.textChanged(_:)),
            for: .editingChanged
        )
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        if shouldFocus && !uiView.isFirstResponder {
            DispatchQueue.main.async { uiView.becomeFirstResponder() }
        }
        if !context.coordinator.isEditing && uiView.text != text {
            uiView.text = text
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    private func convert(_ value: TextInputAutocapitalization) -> UITextAutocapitalizationType {
        switch "\(value)" {
        case "never":      return .none
        case "words":      return .words
        case "characters": return .allCharacters
        default:           return .sentences
        }
    }

    class Coordinator: NSObject, UITextFieldDelegate {
        var parent: TVOSKeyboardCapture
        var isEditing = false

        init(_ parent: TVOSKeyboardCapture) { self.parent = parent }

        @objc func textChanged(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            isEditing = true
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            isEditing = false
            parent.shouldFocus = false
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.onSubmit?()
            return true
        }
    }
}

// MARK: - CustomTextField

struct CustomTextField: View {

    let label: String?
    let placeholder: String
    @Binding var text: String
    var rightContent: RightContent = .none
    var keyboardType: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .sentences
    var autocorrectionDisabled: Bool = false
    var isSecureTextEntry: Bool = false

    enum RightContent {
        case none
        case icon(String)
        case button(String, action: () -> Void)
    }

    @FocusState private var isFieldFocused: Bool
    @State private var shouldFocusKeyboard = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {

            if let label {
                Text(label)
                    .font(Font.sfPro(size: 25, weight: .medium))
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
            }

            HStack(spacing: Spacing.medium) {

                ZStack(alignment: .leading) {

                    // ── Button: focus target + visuals ────────────────────────
                    Button {
                        shouldFocusKeyboard = true
                    } label: {
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.white.opacity(isFieldFocused ? 1.0 : 0.07))

                            Group {
                                if text.isEmpty {
                                    Text(placeholder)
                                        .foregroundColor(isFieldFocused ? .black.opacity(0.35) : .white.opacity(0.4))
                                } else if isSecureTextEntry {
                                    Text(String(repeating: "●", count: text.count))
                                        .foregroundColor(isFieldFocused ? .black : .white)
                                } else {
                                    Text(text)
                                        .foregroundColor(isFieldFocused ? .black : .white)
                                        
                                }
                            }
                            .font(Font.sfPro(size: 25, weight: .medium))
                            .padding(.horizontal, 24)
                        }
                        .frame(height: 66)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.white.opacity(isFieldFocused ? 0.0 : 0.2), lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.universalTVOSTextFieldFocus)
                    .focusEffectDisabled()
                    .focused($isFieldFocused)
                    .animation(.easeInOut(duration: 0.2), value: isFieldFocused)

                    // ── Keyboard capture: transparent UITextField ─────────────
                    // Handles all text input. shouldFocusKeyboard = true calls
                    // becomeFirstResponder() directly on the UITextField.
                    TVOSKeyboardCapture(
                        text: $text,
                        shouldFocus: $shouldFocusKeyboard,
                        isSecure: isSecureTextEntry,
                        keyboardType: keyboardType,
                        autocapitalization: autocapitalization,
                        autocorrectionDisabled: autocorrectionDisabled
                    )
                    .frame(height: 80)
                    .allowsHitTesting(false)
                    .opacity(0.011)
                }

                rightContentView
                    .padding(.trailing, 24)
            }
        }
    }

    @ViewBuilder
    private var rightContentView: some View {
        switch rightContent {
        case .none:
            EmptyView()
        case .icon(let name):
            Image(systemName: name)
                .font(.system(size: 28))
                .foregroundColor(isFieldFocused
                    ? ZebraIPTVTheme.Colors.textPrimary
                    : ZebraIPTVTheme.Colors.textSecondary)
                .animation(.easeInOut(duration: 0.2), value: isFieldFocused)
        case .button(let name, let action):
            Button(action: action) {
                Image(systemName: name)
                    .font(.system(size: 28))
                    .foregroundColor(isFieldFocused
                        ? ZebraIPTVTheme.Colors.textPrimary
                        : ZebraIPTVTheme.Colors.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
    }
}

#Preview {
    VStack(spacing: 40) {
        CustomTextField(label: "Email", placeholder: "Enter your email", text: .constant(""))
        CustomTextField(label: nil, placeholder: "Search...", text: .constant(""))
        CustomTextField(label: "Password", placeholder: "Enter password", text: .constant(""), rightContent: .icon("lock.fill"))
        CustomTextField(label: "URL", placeholder: "Enter URL", text: .constant(""), rightContent: .button("xmark.circle.fill", action: {}))
    }
    .padding(60)
}
