import SwiftUI
import ZebraCore
import FeaturePlaylists
import ZebraDesignSystem

// ⚠️ **This file is no longer `IntroView`.**
//
// S1c replaced the login half of the old 507-line `IntroView` with `FeatureAuth.LoginScreen` +
// `WizardLoginScreen`. What is left is the half that had no ZebraKit counterpart and is a real
// feature: **first-playlist onboarding** (spec §5.4 — "lift it, do not rebuild it"). The code below is
// the old view's `playlistFlowOverlay` (`:145-203`), `triggerAddPlaylist` (`:424-449`),
// `handleCreationProgressChange`, `handleSuccessLetsGo`, `resolvedPlaylistName` and its
// `PlaylistFlowState` enum, moved across unchanged apart from the callback rename
// (`onSuccess(nil)` → `onFinished()`).
//
// The **file keeps its old name on purpose**: S1c is allowed to touch `project.pbxproj` only to remove
// the files it deletes (spec §5.1), and renaming a file means editing its `PBXFileReference.path`.
// Renaming `IntroView.swift` → `FirstPlaylistFlowView.swift` is a one-line follow-up for whichever
// slice next has permission to edit the project file (S11 owns the navigation shell). Recorded in the
// spec's §8.

/// First-playlist onboarding: presents the add-playlist modal, then the creation progress, then the
/// success card, and reports back when the user is done (or cancels).
///
/// Shown after a successful login by `tvOSApp` when the account is a first-time login with no playlist
/// yet. In the shipping app this flow was gated on `OnboardingViewModelWrapper.PostLoginAction`'s
/// `.showAddPlaylist` case — which **`handlePlaylistsFromPayload` never produced**, so the screen was
/// unreachable. See the spec's §8; the trigger is the one thing here that is new rather than lifted.
struct FirstPlaylistFlowView: View {

    /// Called exactly once, whichever way the flow ends: created, cancelled, or dismissed. The host
    /// then enters the main app.
    let onFinished: () -> Void

    @EnvironmentObject private var addPlaylistPresenter: AddPlaylistPresenter
    /// The app's one playlists model — see `tvOSApp`.
    @Environment(FeaturePlaylists.PlaylistsViewModel.self) private var playlists

    @FocusState private var playlistFocusedField: AddPlaylistModal.Field?
    @Namespace private var playlistModalNamespace

    @State private var playlistFlowState: PlaylistFlowState = .idle
    @State private var localCreationProgress: PlaylistBuildState?
    @State private var completedPlaylist: (name: String?, vod: Int, series: Int, live: Int)?
    @State private var didStart = false

    var body: some View {
        ZStack {
            // `IntroView`'s base field, so the modal sits on the same backdrop it always did.
            Color(hex: "202020")
                .ignoresSafeArea()
        }
        .overlay { playlistFlowOverlay }
        .overlay { AddPlaylistOverlay() }
        .edgesIgnoringSafeArea(.all)
        .onAppear {
            guard !didStart else { return }
            didStart = true
            triggerAddPlaylist()
        }
        .onChange(of: playlists.build) { _, newValue in
            localCreationProgress = newValue
            playlistFlowState = newValue == nil ? (playlistFlowState == .progress ? .idle : playlistFlowState) : .progress
        }
        // **The outcome, not a hand-read status.** `PlaylistBuildOutcome` already decides whether a build
        // succeeded and with what counts, and it is tested; this screen used to re-derive it from
        // `status == .success && progress >= 100`.
        .onChange(of: playlists.buildOutcome) { _, outcome in
            guard case let .succeeded(vod, series, live) = outcome else { return }
            completedPlaylist = (
                name: resolvedPlaylistName(),
                vod: vod ?? 0,
                series: series ?? 0,
                live: live ?? 0
            )
            playlistFlowState = .success
            addPlaylistPresenter.isPresented = false
        }
    }

    // MARK: - Overlay (lifted verbatim from `IntroView.playlistFlowOverlay`)

    @ViewBuilder
    private var playlistFlowOverlay: some View {
        switch playlistFlowState {
        case .idle:
            EmptyView()
        case .input:
            ZStack {
                Color.black.opacity(0.85).ignoresSafeArea()
                AddPlaylistModal(
                    playlistName: $addPlaylistPresenter.playlistName,
                    playlistUrl: $addPlaylistPresenter.playlistUrl,
                    username: $addPlaylistPresenter.manualUsername,
                    password: $addPlaylistPresenter.manualPassword,
                    showCredentialFields: addPlaylistPresenter.shouldShowCredentialFields,
                    needsUsernameField: addPlaylistPresenter.needsUsernameField,
                    needsPasswordField: addPlaylistPresenter.needsPasswordField,
                    createButtonEnabled: addPlaylistPresenter.createButtonEnabled,
                    isLoading: $addPlaylistPresenter.isLoading,
                    focusedField: $playlistFocusedField,
                    onUrlChange: { addPlaylistPresenter.updateUrl($0) },
                    isFirstPlaylist: addPlaylistPresenter.isFirstPlaylist,
                    onCreate: addPlaylistPresenter.submit,
                    onCancel: {
                        addPlaylistPresenter.cancel()
                        addPlaylistPresenter.isPresented = false
                        playlistFlowState = .idle
                        onFinished()
                    },
                    focusNamespace: playlistModalNamespace
                )
                .padding(.horizontal, Spacing.large)
                .onAppear {
                    playlistFocusedField = .url
                }
            }
        case .progress:
            if let progress = localCreationProgress {
                ZStack {
                    Color.black.opacity(0.85).ignoresSafeArea()
                    PlaylistCreationProgressModal(build: progress)
                        .padding(.horizontal, Spacing.large)
                }
            }
        case .success:
            if let completed = completedPlaylist {
                ZStack {
                    Color.black.opacity(0.85).ignoresSafeArea()
                    PlaylistSuccessModal(
                        playlistName: completed.name,
                        vodCount: completed.vod,
                        seriesCount: completed.series,
                        liveCount: completed.live,
                        onLetsGo: handleSuccessLetsGo
                    )
                    .padding(.horizontal, Spacing.large)
                }
            }
        }
    }

    // MARK: - Flow (lifted verbatim from `IntroView`)

    private func triggerAddPlaylist() {
        let isFirst = playlists.playlists.isEmpty
        addPlaylistPresenter.present(
            isFirstPlaylist: isFirst,
            onSubmit: { submission, completion in
                let resolvedTitle = submission.title ?? (URL(string: submission.url)?.host ?? "Playlist")
                Task {
                    await playlists.create(
                        title: resolvedTitle,
                        url: submission.url,
                        username: submission.username,
                        password: submission.password
                    )
                    completion()
                }
            },
            onCancel: {
                onFinished()
            },
            onComplete: {
                onFinished()
            }
        )
        playlistFlowState = .input
        addPlaylistPresenter.isPresented = true
    }

    private func handleSuccessLetsGo() {
        playlistFlowState = .idle
        localCreationProgress = nil
        completedPlaylist = nil
        addPlaylistPresenter.isPresented = false
        addPlaylistPresenter.fireComplete()
        Task { await playlists.reload() }
        onFinished()
    }

    private func resolvedPlaylistName() -> String? {
        if let newPlaylist = playlists.playlists.first(where: playlists.isSelected), !newPlaylist.title.isEmpty {
            return newPlaylist.title
        }
        let presenterName = addPlaylistPresenter.playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
        return presenterName.isEmpty ? nil : presenterName
    }
}

private enum PlaylistFlowState {
    case idle
    case input
    case progress
    case success
}
