import SwiftUI
import ZebraDesignSystem



struct AddPlaylistModal: View {
    enum Field: Hashable {
        case name
        case url
        case username
        case password
    }

    @Binding var playlistName: String
    @Binding var playlistUrl: String
    @Binding var username: String
    @Binding var password: String
    let showCredentialFields: Bool
    let needsUsernameField: Bool
    let needsPasswordField: Bool
    let createButtonEnabled: Bool
    @Binding var isLoading: Bool
    @FocusState.Binding var focusedField: Field?
    @FocusState private var createButtonFocused: Bool
    @FocusState private var cancelButtonFocused: Bool
    let onUrlChange: (String) -> Void

    let isFirstPlaylist: Bool
    let onCreate: () -> Void
    let onCancel: () -> Void
    var focusNamespace: Namespace.ID?
    @Namespace private var defaultNamespace

    private var activeNamespace: Namespace.ID {
        focusNamespace ?? defaultNamespace
    }

    private var containerPadding: CGFloat {
        Spacing.xxxLarge
    }

    private var sectionSpacing: CGFloat {
        Spacing.large
    }

    private var fieldSpacing: CGFloat {
        Spacing.medium
    }

    private var buttonSpacing: CGFloat {
        Spacing.small
    }
    
    private var allRequiredFieldsFilled: Bool {
        let urlOK = !playlistUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let userOK = !needsUsernameField || !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let passOK = !needsPasswordField || !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return urlOK && userOK && passOK
    }

    var body: some View {
        AnimatedModalView {
            GeometryReader { geometry in
                VStack(spacing: sectionSpacing) {

                    
                    Text(isFirstPlaylist ? "Add Your First Playlist" : "Add Playlist")
                        .font(Font.sfPro(size: 38, weight: .bold))
                        .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                        .multilineTextAlignment(.center)

                    
                    Text("Enter your Xtream URL to build your playlist and start watching.")
                        .font(Font.sfPro(size: 25, weight: .bold))
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)

                    
                    VStack(spacing: fieldSpacing) {
                        CustomTextField(
                            label: "Playlist Name (Optional)",
                            placeholder: "My Family IPTV",
                            text: $playlistName,
                            autocapitalization: .words,
                            autocorrectionDisabled: true
                        )
                        .focused($focusedField, equals: .name)

                        CustomTextField(
                            label: "URL",
                            placeholder: "https://example.com",
                            text: $playlistUrl,
                            keyboardType: .URL,
                            autocapitalization: .never,
                            autocorrectionDisabled: true
                        )
                        .focused($focusedField, equals: .url)
                        .applyDefaultFocus(if: focusNamespace != nil, namespace: focusNamespace)

                        if showCredentialFields {
                            CustomTextField(
                                label: "Username",
                                placeholder: "Enter username",
                                text: $username,
                                autocapitalization: .never,
                                autocorrectionDisabled: true
                            )
                            .focused($focusedField, equals: .username)

                            CustomTextField(
                                label: "Password",
                                placeholder: "Enter password",
                                text: $password,
                                autocapitalization: .never,
                                autocorrectionDisabled: true,
                                isSecureTextEntry: true
                            )
                            .focused($focusedField, equals: .password)
                        }
                    }

                    
                    VStack(spacing: buttonSpacing) {
                        if isLoading {
                            CustomButton(style: .disabled, action: {}) {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: ZebraIPTVTheme.Colors.textPrimary))
                            }
                        } else if createButtonEnabled {
                            CustomButton(style: .noBackground, action: onCreate, title: "Create Playlist", alignment: .center)
                                .focused($createButtonFocused)
                        } else {
                            CustomButton(style: .disabled, action: {}, title: "Create Playlist", alignment: .center)
                        }

                        CustomButton(
                            style: isLoading ? .disabled : .noBackground,
                            action: onCancel,
                            title: "Cancel",
                            alignment: .center
                        )
                        .focused($cancelButtonFocused)
                    }
                }
                .onChange(of: showCredentialFields) { _, newValue in
                    if newValue {
                        focusedField = .username
                    }
                }
                .onChange(of: username) { _, newValue in
                    if showCredentialFields, focusedField == .username, !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, needsPasswordField {
                        focusedField = .password
                    }
                    if allRequiredFieldsFilled && createButtonEnabled && !isLoading {
                        createButtonFocused = true
                    }
                }
                .onChange(of: password) { _, _ in
                    if allRequiredFieldsFilled && createButtonEnabled && !isLoading {
                        createButtonFocused = true
                    }
                }
                .onChange(of: playlistUrl) { _, _ in
                    if allRequiredFieldsFilled && createButtonEnabled && !isLoading {
                        createButtonFocused = true
                    }
                }
                .onChange(of: createButtonEnabled) { _, enabled in
                    if enabled,
                       showCredentialFields,
                       !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       !isLoading {
                        createButtonFocused = true
                    }
                }
                .padding(containerPadding)
                .frame(width: geometry.size.width * 0.7)
                .background(
                    RoundedRectangle(cornerRadius: 24)
                        .fill(ZebraIPTVTheme.Colors.surface.opacity(0.9))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24)
                                .stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.2), lineWidth: 2)
                        )
                        .shadow(color: Color.black.opacity(0.5), radius: 30, x: 0, y: 15)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focusScope(activeNamespace)
                .focusSection()
                .prefersDefaultFocus(true, in: activeNamespace)
                .onAppear {
                    
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        focusedField = .url
                    }
                }
                .onMoveCommand { direction in
                    
                    let hasFocus = focusedField != nil || createButtonFocused || cancelButtonFocused
                    if !hasFocus {
                        
                        cancelButtonFocused = true
                    }
                }
            }
        }
        .onExitCommand {
            onCancel()
        }
        .onChange(of: playlistUrl) { _, newValue in
            onUrlChange(newValue)
        }
    }
}

private extension View {
    func applyDefaultFocus(if shouldApply: Bool, namespace: Namespace.ID?) -> some View {
        guard shouldApply, let namespace else { return AnyView(self) }
        return AnyView(
            self.prefersDefaultFocus(true, in: namespace)
        )
    }
}

#Preview {
    struct PreviewWrapper: View {
        @State private var playlistName = ""
        @State private var playlistUrl = ""
        @State private var username = ""
        @State private var password = ""
        @State private var isLoading = false
        @FocusState private var focusedField: AddPlaylistModal.Field?

        var body: some View {
            AddPlaylistModal(
                playlistName: $playlistName,
                playlistUrl: $playlistUrl,
                username: $username,
                password: $password,
                showCredentialFields: true,
                needsUsernameField: true,
                needsPasswordField: true,
                createButtonEnabled: false,
                isLoading: $isLoading,
                focusedField: $focusedField,
                onUrlChange: { _ in },
                isFirstPlaylist: true,
                onCreate: {},
                onCancel: {},
                focusNamespace: nil
            )
        }
    }

    return PreviewWrapper()
}
