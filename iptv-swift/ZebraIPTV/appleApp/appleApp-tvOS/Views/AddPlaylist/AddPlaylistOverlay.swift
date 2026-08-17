import SwiftUI
import ZebraCore
import FeaturePlaylists
import ZebraDesignSystem






struct AddPlaylistOverlay: View {
    @EnvironmentObject private var presenter: AddPlaylistPresenter
    @EnvironmentObject private var navigationViewModel: NavigationViewModel
    /// The app's one playlists model — see `tvOSApp`. The build it reports is the same one the playlists
    /// screen shows, which is why this is shared rather than owned here.
    @Environment(FeaturePlaylists.PlaylistsViewModel.self) private var playlists

    @FocusState private var focusedField: AddPlaylistModal.Field?
    @Namespace private var modalFocusNamespace
    @State private var showSuccessModal = false

    /// Whether anything at all should be on screen.
    private var isShowing: Bool {
        presenter.isPresented || playlists.build != nil || playlists.error != nil || showSuccessModal
    }

    var body: some View {
        if isShowing {
            ZStack {
                Color.black.opacity(0.85)
                    .ignoresSafeArea()
                    .transition(.opacity)

                content
                    .padding(.horizontal, Spacing.large)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
            .focusScope(modalFocusNamespace)
            .onAppear {
                navigationViewModel.isModalPresented = true
                navigationViewModel.shouldHideSidebarForModal = true
                if playlists.build == nil && !showSuccessModal {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        focusedField = .url
                    }
                }
            }
            .onDisappear {
                navigationViewModel.isSidebarFocused = false
                navigationViewModel.collapseSidebar()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    navigationViewModel.isModalPresented = false
                    navigationViewModel.shouldHideSidebarForModal = true
                }
                focusedField = nil
            }
            .animation(.easeInOut(duration: 0.25), value: presenter.isPresented)
            .animation(.easeInOut(duration: 0.25), value: playlists.build != nil)
            .animation(.easeInOut(duration: 0.25), value: showSuccessModal)
            // **The outcome drives this, not a hand-written status machine.** The Kotlin version watched
            // two published values, rebuilt a `PlaylistsState` field by field to inject an error into the
            // progress object, and had a separate 3-second timer to dismiss itself. `PlaylistBuildOutcome`
            // is the whole of that decision and it is tested.
            .onChange(of: playlists.buildOutcome) { _, outcome in
                guard case .succeeded = outcome else { return }
                // Half a second so the bar is seen to reach 100 rather than vanishing at 97.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    showSuccessModal = true
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if showSuccessModal, case let .succeeded(vod, series, live) = playlists.buildOutcome {
            PlaylistSuccessModal(
                playlistName: playlistName,
                vodCount: vod ?? 0,
                seriesCount: series ?? 0,
                liveCount: live ?? 0,
                onLetsGo: handleLetsGo
            )
        } else if case let .failed(message) = playlists.buildOutcome {
            AddPlaylistErrorModal(message: message, onDismiss: dismissAfterFailure)
        } else if let error = playlists.error, playlists.build == nil {
            // The POST itself refused — the user is still on the form, with the server's own words.
            AddPlaylistErrorModal(message: error, onDismiss: dismissAfterFailure)
        } else if let build = playlists.build {
            PlaylistCreationProgressModal(build: build)
        } else {
            AddPlaylistModal(
                playlistName: $presenter.playlistName,
                playlistUrl: $presenter.playlistUrl,
                username: $presenter.manualUsername,
                password: $presenter.manualPassword,
                showCredentialFields: presenter.shouldShowCredentialFields,
                needsUsernameField: presenter.needsUsernameField,
                needsPasswordField: presenter.needsPasswordField,
                createButtonEnabled: presenter.createButtonEnabled,
                isLoading: $presenter.isLoading,
                focusedField: $focusedField,
                onUrlChange: { presenter.updateUrl($0) },
                isFirstPlaylist: presenter.isFirstPlaylist,
                onCreate: presenter.submit,
                onCancel: presenter.cancel,
                focusNamespace: modalFocusNamespace
            )
        }
    }

    /// The new playlist's name, for the summary. The server has just selected it, so the store knows it.
    private var playlistName: String? {
        if let selected = playlists.playlists.first(where: playlists.isSelected) {
            return selected.title.isEmpty ? nil : selected.title
        }
        return presenter.playlistName.isEmpty ? nil : presenter.playlistName
    }

    private func dismissAfterFailure() {
        playlists.cancelBuild()
        presenter.cancel()
        showSuccessModal = false
    }

    private func handleLetsGo() {
        playlists.cancelBuild()
        presenter.cancel()
        showSuccessModal = false
        presenter.fireComplete()
        navigationViewModel.selectItem(.home, forceReload: true)
    }
}

/// The build refused, or the socket died. **React's version of this screen has no button at all**
/// (`PlaylistReadyStep.tsx:86-114`) — a dead end reachable only by the remote's Back key. This one says
/// what happened and offers the way out.
private struct AddPlaylistErrorModal: View {
    let message: String
    let onDismiss: () -> Void

    @FocusState private var isDismissFocused: Bool

    var body: some View {
        VStack(spacing: Spacing.large) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 56, weight: .semibold))
                .foregroundColor(ZebraIPTVTheme.Colors.error90)

            Text("Couldn't add the playlist")
                .font(Font.sfPro(size: 31, weight: .bold))
                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)

            Text(message)
                .font(Font.sfPro(size: 23, weight: .regular))
                .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 700)

            CustomButton(style: .normal, action: onDismiss, title: "Close", alignment: .center)
                .frame(width: 400)
                .focused($isDismissFocused)
                .padding(.top, Spacing.large)
        }
        .padding(Spacing.xxxLarge)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.xxxLarge, style: .continuous)
                .fill(ZebraIPTVTheme.Colors.surface)
        )
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { isDismissFocused = true }
        }
    }
}

#Preview {
    AddPlaylistOverlay()
        .environmentObject(AddPlaylistPresenter())
        .environmentObject(NavigationViewModel())
}
