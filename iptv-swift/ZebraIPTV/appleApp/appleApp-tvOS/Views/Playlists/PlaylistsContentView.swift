import SwiftUI
import Foundation
import Combine
import FeatureAuth
import ZebraCore
import ZebraDesignSystem
import FeatureHome
import FeaturePlaylists











@MainActor
/// The playlist card's long-press menu, from React (`PlaylistCardDropdown.tsx:13`).
enum PlaylistMenuAction: Hashable {
    case details
    case select
    case remove
    case cancel
}

struct PlaylistsContentView: View {

    

    @EnvironmentObject private var navigationViewModel: NavigationViewModel
    /// The app's one playlists model — see `tvOSApp`. Shared because the add-playlist wizard is a
    /// global overlay and would otherwise watch a different build than this screen shows.
    @Environment(FeaturePlaylists.PlaylistsViewModel.self) private var playlists
    @EnvironmentObject private var addPlaylistPresenter: AddPlaylistPresenter
    @Environment(\.authGate) private var authGate
    @FocusState private var focusedPlaylistId: String?
    @FocusState private var focusedGuestButton: Bool
    @Namespace private var playlistsFocusNamespace
    @Namespace private var contextMenuNamespace
    @Namespace private var detailModalNamespace
    @State private var longPressTarget: PlaylistItemUIModel?

    /// `holdDuration: 300` (`PlaylistCard.tsx:80`) — see the gesture below.
    private static let menuHoldDuration: TimeInterval = 0.3

    /// The plan-has-ended prompt, raised by the Add New card. See `handleTileTap`.
    @State private var isShowingSubscriptionEnded = false
    @State private var isContextMenuVisible = false
    @State private var isMenuActive = false
    @State private var isDetailPopupVisible = false
    @State private var detailPlaylist: PlaylistDetails?
    @State private var detailErrorMessage: String?
    @State private var isDetailLoading = false
    @FocusState private var detailCloseFocused: Bool
    @State private var isDeleteConfirmVisible = false
    @State private var deleteTarget: PlaylistItemUIModel?
    @Namespace private var deleteModalNamespace
    @State private var deleteReturnFocusId: String?
    @State private var detailTargetId: String?
    @State private var pendingSelectionId: String?
    @State private var tileFrames: [String: CGRect] = [:]
    
    
    @State private var lastFocusedPlaylistId: String? = nil
    
    

    
    private let focusTrigger: Int

    

    init(focusTrigger: Int = 0) {
        self.focusTrigger = focusTrigger
    }

    
    
    private var cornerRadius: CGFloat {
        32
    }
    
    private let titleText = "Your Playlists"
    
    private var subtitleText: String {
        let hasPlaylists = !playlists.playlists.isEmpty
        return hasPlaylists
            ? "Manage your connected sources or add a new one anytime."
            : "Add your first playlist to explore all your channels, movies, and shows"
    }

    private var gridSpacing: CGFloat {
        Spacing.xxLarge * 1.5
    }

    private var tileSize: CGFloat {
        UIScreen.main.bounds.width / 5
    }

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.fixed(tileSize), spacing: gridSpacing, alignment: .center),
            count: 3
        )
    }

    private var isFirstPlaylist: Bool {
        playlists.playlists.isEmpty
    }
    
    
    /// S1c §4.1: was `AuthSessionStore.shared.token != nil`.
    private var isAuthenticated: Bool {
        authGate.isAuthenticated
    }

    
    
    private var playlistTiles: [PlaylistItemUIModel] {
        let domainPlaylists = playlists.playlists
        let mapped = domainPlaylists.map {
            let displayName = $0.title.isEmpty ? $0.providerUrl : $0.title
            return PlaylistItemUIModel(
                id: $0.id,
                name: displayName,
                isAddAction: false,
                isSelected: playlists.isSelected($0),
                expireAt: $0.expireAt
            )
        }
        return [PlaylistItemUIModel.addNewTile()] + mapped
    }

    

    var body: some View {
        NavigationStack {
            ZStack {
                ZebraIPTVTheme.Colors.background
                    .ignoresSafeArea()

                if isAuthenticated {
                    VStack(spacing: Spacing.large) {
                        header
                            .padding(.top, Spacing.xxLarge)

                        playlistsGrid
                    }
                    .disabled(
                        addPlaylistPresenter.isPresented ||
                        isContextMenuVisible ||
                        isDetailPopupVisible ||
                        isDeleteConfirmVisible
                    )
                    .allowsHitTesting(
                        !(isContextMenuVisible || isDetailPopupVisible || isDeleteConfirmVisible)
                    )
                    .padding(.horizontal, Spacing.xxLarge)
                    .padding(.bottom, Spacing.xxLarge)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .onChange(of: playlists.isLoading) { _, newValue in
                        
                        
                        if !isContextMenuVisible && !isMenuActive && !newValue && !playlistTiles.isEmpty {
                            restoreFocusAfterLoad()
                        }
                    }
                    .onChange(of: playlistTiles.count) { oldCount, newCount in
                        guard !isContextMenuVisible, !isMenuActive, !playlists.isLoading, !playlistTiles.isEmpty else { return }
                        restoreFocusAfterLoad()
                    }
                    .onChange(of: focusedPlaylistId) { _, newValue in
                        
                        if let newValue {
                            lastFocusedPlaylistId = newValue
                        }
                    }
                    .onAppear {
                        Task { await playlists.ensureLoaded() }
                        if !isContextMenuVisible {
                            // Defer so the add tile is laid out and can receive default focus
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                focusAddTile()
                            }
                        }
                    }
                    .onChange(of: focusTrigger) { _, _ in
                        
                        if !isContextMenuVisible {
                            Task { @MainActor in
                                await playlists.reload()
                            }
                            
                            focusAddTile()
                        }
                    }
                } else {
                    guestView
                }
            }
            .coordinateSpace(name: "playlistArea")
            .onPreferenceChange(TileFramePreferenceKey.self) { value in
                tileFrames = value
            }
            .onChange(of: isContextMenuVisible) { _, newValue in
                
            }
            .onChange(of: navigationViewModel.playlistsRefreshRequest) { _, _ in
                print("[REFRESH] 🔄 Playlists refresh requested from sidebar navigation")
                Task { await playlists.reload() }
            }
            .overlay(alignment: .topLeading) {
                if isContextMenuVisible, let target = longPressTarget, let frame = tileFrames[target.id] {
                    // **The same panel the home cards use.** This was `AnchoredContextMenu`, the older
                    // shipped component, and the owner: *"the dropdown in the playlists list is broken —
                    // replace it with the one on the home cards; its content and behaviour differ, read
                    // React."* Both were true: a different component, and three rows where React has four.
                    AnchoredMenu(
                        rows: playlistMenuRows(for: target),
                        target: frame,
                        // React auto-focuses the **first** option (`PlaylistCardDropdown.tsx:90-94`), not
                        // the enabled one — a selected playlist opens with focus on a `Details` row.
                        initialFocus: .details,
                        onSelect: { action in performPlaylistMenuAction(action, on: target) },
                        onDismiss: dismissContextMenu
                    )
                    .transition(.opacity)
                    .zIndex(3)
                }
            }
            .overlay {
                if isShowingSubscriptionEnded {
                    ZebraConfirmModal(
                        title: "Your Plan Has Ended",
                        message: "Choose a plan to continue watching.",
                        confirmTitle: "Choose a Plan",
                        // React's word for the escape on this one prompt (`SubscriptionEndModal.tsx:70`).
                        cancelTitle: ZebraConfirmModalStrings.notNow,
                        onCancel: { isShowingSubscriptionEnded = false },
                        onConfirm: {
                            isShowingSubscriptionEnded = false
                            navigationViewModel.selectItem(.account)
                        }
                    )
                    .zIndex(4)
                }
            }
            .overlay {
                if isDetailPopupVisible {
                    PlaylistDetailPopupView(
                        isPresented: $isDetailPopupVisible,
                        focusedClose: $detailCloseFocused,
                        playlist: detailPlaylist,
                        isLoading: isDetailLoading,
                        errorMessage: detailErrorMessage,
                        modalFocusNamespace: detailModalNamespace,
                        onDismiss: {
                            isMenuActive = false
                            detailPlaylist = nil
                            detailErrorMessage = nil
                            focusedPlaylistId = detailTargetId ?? playlistTiles.first?.id
                            detailTargetId = nil
                            navigationViewModel.isModalPresented = false
                            navigationViewModel.shouldHideSidebarForModal = true
                            navigationViewModel.isSidebarFocused = false
                            navigationViewModel.collapseSidebar()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                navigationViewModel.isSidebarFocused = false
                                navigationViewModel.collapseSidebar()
                            }
                        }
                    )
                    .zIndex(4)
                }
                if isDeleteConfirmVisible {
                    PlaylistDeleteConfirmationModal(
                        playlistName: deleteTarget?.name,
                        modalFocusNamespace: deleteModalNamespace,
                        onCancel: {
                            
                            focusAddTile()
                            isDeleteConfirmVisible = false
                            isMenuActive = false
                            navigationViewModel.isModalPresented = false
                            navigationViewModel.shouldHideSidebarForModal = false
                            
                            if let returnId = deleteReturnFocusId {
                                focusedPlaylistId = returnId
                            }
                        },
                        onConfirm: {
                            if let target = deleteTarget {
                                
                                focusAddTile()
                                deletePlaylist(target)
                            }
                        }
                    )
                    .zIndex(5)
                }
            }
        }
    }

    private func presentDeleteConfirmation(for item: PlaylistItemUIModel) {
        deleteTarget = item
        deleteReturnFocusId = focusedPlaylistId ?? item.id
        isDeleteConfirmVisible = true
        isMenuActive = true
        navigationViewModel.isModalPresented = true
        navigationViewModel.shouldHideSidebarForModal = false
        navigationViewModel.isSidebarFocused = false
        navigationViewModel.collapseSidebar()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            navigationViewModel.isSidebarFocused = false
            navigationViewModel.collapseSidebar()
        }
        focusedPlaylistId = nil
    }

    private func deletePlaylist(_ item: PlaylistItemUIModel) {
        isDetailPopupVisible = false
        isDeleteConfirmVisible = false
        navigationViewModel.isModalPresented = false
        navigationViewModel.shouldHideSidebarForModal = false

        Task {
            if await playlists.delete(id: item.id) {
                focusAddTile()
                ToastCenter.shared.show("Playlist removed successfully.")
            } else {
                detailErrorMessage = playlists.error
            }
            isMenuActive = false
            deleteTarget = nil
            deleteReturnFocusId = nil
        }
    }

    

    private var header: some View {
        VStack(spacing: Spacing.small) {
            Text(titleText)
                .font(Font.sfPro(size: 51, weight: .bold))
                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)

            Text(subtitleText)
                .font(Font.sfPro(size: 25, weight: .bold))
                .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    

    @ViewBuilder
    private var playlistsGrid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: columns, alignment: .center, spacing: gridSpacing) {
                
                if let addTile = playlistTiles.first(where: { $0.isAddAction }) {
                    playlistTile(for: addTile)
                        .transition(.opacity)
                }

                
                let actualItems = playlistTiles.filter { !$0.isAddAction }
                ForEach(actualItems) { item in
                    playlistTile(for: item)
                        .transition(.opacity)
                }

                
                if playlists.isLoading {
                    let skeletonCount = max(0, 5 - actualItems.count)
                    ForEach(0..<skeletonCount, id: \.self) { _ in
                        skeletonTile
                            .transition(.opacity)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.25), value: playlistTiles.map { $0.id })
            .animation(.easeInOut(duration: 0.25), value: playlists.isLoading)
            .padding(.top, Spacing.large)
        }
        .focusSection()
        .focusScope(playlistsFocusNamespace)
        .prefersDefaultFocus(
            !isContextMenuVisible && !isDetailPopupVisible && !isDeleteConfirmVisible,
            in: playlistsFocusNamespace
        )
    }
    
    
    private var skeletonTile: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(ZebraIPTVTheme.Colors.surface.opacity(0.35))
            .frame(width: tileSize, height: tileSize)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(ZebraIPTVTheme.Colors.white100.opacity(0.1), lineWidth: 1)
            )
            .allowsHitTesting(false)
    }

    
    
    
    
    
    private func playlistTile(for item: PlaylistItemUIModel) -> some View {
        Group {
            if item.isAddAction {
                Button {
                    handleTileTap(for: item)
                } label: {
                    PlaylistTileContent(item: item, tileSize: tileSize, cornerRadius: cornerRadius)
                }
                .buttonStyle(PlaylistTileButtonStyle())
            } else {
                Menu {
                    systemContextMenu(for: item)
                } label: {
                    PlaylistTileContent(item: item, tileSize: tileSize, cornerRadius: cornerRadius)
                } primaryAction: {
                    handleTileTap(for: item)
                }
                .buttonStyle(PlaylistTileButtonStyle())
                .simultaneousGesture(
                    // **300 ms, and it is this screen's own number.** React's `usePressAndHoldEnter`
                    // defaults to 500 and the feed cards pass 500 explicitly (`FeedGridItem.tsx:229`,
                    // `FeedLiveItem.tsx:203`) — which is what `CardMenuPressArbiter.holdDuration` matches.
                    // The playlist card overrides it (`PlaylistCard.tsx:80`), and a bare
                    // `LongPressGesture()` is 0.5, so this list was 200 ms slower to open than the design.
                    LongPressGesture(minimumDuration: Self.menuHoldDuration).onEnded { _ in
                        isMenuActive = true
                    }
                )
            }
        }
        .frame(width: tileSize, height: tileSize)
        .focused($focusedPlaylistId, equals: item.id)
        .focusSection()
        .prefersDefaultFocus(
            item.isAddAction &&
            !isContextMenuVisible &&
            !isDetailPopupVisible &&
            !isDeleteConfirmVisible,
            in: playlistsFocusNamespace
        )
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: TileFramePreferenceKey.self,
                    value: [item.id: proxy.frame(in: .named("playlistArea"))]
                )
            }
        )
    }
    
    
    
    
    
    private func handleTileTap(for item: PlaylistItemUIModel) {
        
        if item.isAddAction {
            // **A lapsed subscriber cannot add a playlist.** React's, at `Playlist.screen.tsx:154-163`: the
            // Add New card checks the subscription and opens the plan-has-ended prompt instead of the add
            // modal. A prompt rather than a jump to another tab, because the user asked for *this* — React
            // gives him `Not Now` and so does this.
            guard authGate.subscriptionActive else {
                isShowingSubscriptionEnded = true
                return
            }
            presentAddPlaylistModal()
        } else if item.isExpired {
            
            ToastCenter.shared.show(
                "This playlist has expired.\nPlease update it to watch.",
                iconName: "exclamationmark.triangle.fill",
                iconColor: ZebraIPTVTheme.Colors.error90
            )
        } else {
            
            
            Task {
                // The toast waits for the server, not for the optimistic tick: telling the user the
                // playlist is active before the `PUT` lands is how they end up watching the old one.
                if await playlists.select(id: item.id) {
                    ToastCenter.shared.show("Playlist selected.\nYou can start watching now.")
                }
            }
        }
    }

    private func presentAddPlaylistModal() {
        addPlaylistPresenter.present(
            isFirstPlaylist: isFirstPlaylist,
            onSubmit: { submission, completion in
                handleCreatePlaylist(submission: submission, completion: completion)
            },
            onCancel: {
                refocusFirstPlaylist()
            }
        )
    }

    private func handleCreatePlaylist(
        submission: AddPlaylistSubmission,
        completion: @escaping () -> Void
    ) {
        let trimmedName = submission.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedTitle = trimmedName.isEmpty ? (URL(string: submission.url)?.host ?? "Playlist") : trimmedName

        

        
        Task {
            await playlists.create(
                title: resolvedTitle,
                url: submission.url,
                username: submission.username,
                password: submission.password
            )
            // The POST has answered. Either the build is running — the wizard now renders
            // `playlists.build` — or it refused and `playlists.error` says why; both release the form.
            completion()
            focusAddTile()
        }
    }

    private func refocusFirstPlaylist() {
        focusAddTile()
    }

    private func focusAddTile() {
        if isContextMenuVisible { return }
        lastFocusedPlaylistId = nil
        navigationViewModel.isSidebarFocused = false
        navigationViewModel.collapseSidebar()
        focusedPlaylistId = playlistTiles.first?.id
    }

    
    
    
    private func restoreFocusAfterLoad() {
        if isContextMenuVisible { return }
        navigationViewModel.isSidebarFocused = false
        navigationViewModel.collapseSidebar()
        if let lastId = lastFocusedPlaylistId,
           playlistTiles.contains(where: { $0.id == lastId }) {
            focusedPlaylistId = lastId
        } else {
            focusedPlaylistId = playlistTiles.first?.id
        }
    }

    

    private func presentContextMenu(for item: PlaylistItemUIModel) {
        guard !item.isAddAction else { return }
        
        isMenuActive = true
        longPressTarget = item
        isContextMenuVisible = true
        navigationViewModel.isModalPresented = true
        navigationViewModel.shouldHideSidebarForModal = false
        navigationViewModel.isSidebarFocused = false
        navigationViewModel.collapseSidebar()
        focusedPlaylistId = nil
        navigationViewModel.isSidebarFocused = false
        focusedPlaylistId = item.id
        
    }

    private func dismissContextMenu() {
        isContextMenuVisible = false
        isMenuActive = false
        let targetId = longPressTarget?.id
        if let targetId {
            
        } else {
            
        }
        longPressTarget = nil
        navigationViewModel.isModalPresented = false
        navigationViewModel.shouldHideSidebarForModal = true
        if let targetId {
            focusedPlaylistId = targetId
        } else {
            focusedPlaylistId = playlistTiles.first?.id
        }
    }

    /// React's four rows, in its order (`PlaylistCardDropdown.tsx:51-58`).
    ///
    /// The one that was missing is **Select**, and it is the reason the panel felt broken: the whole point
    /// of this list is choosing which playlist is active, and the menu offered no way to do it. React
    /// disables it — not hides it — when the card is already the selected playlist, so the row count never
    /// changes and the panel never resizes under the user's thumb.
    ///
    /// `canActivate` rather than SwiftUI's `.disabled`: on tvOS `.disabled` removes a row from the focus
    /// engine, which would make Down skip it and the panel's geometry lie about where focus can go. See
    /// `AnchoredMenuRow.canActivate`.
    private func playlistMenuRows(for item: PlaylistItemUIModel) -> [AnchoredMenuRow<PlaylistMenuAction>] {
        [
            AnchoredMenuRow(id: .details, title: "Details", systemImage: "info.circle"),
            AnchoredMenuRow(
                id: .select,
                title: "Select",
                systemImage: "checkmark.circle",
                canActivate: !item.isSelected
            ),
            AnchoredMenuRow(id: .remove, title: "Remove", systemImage: "minus.circle"),
            AnchoredMenuRow(id: .cancel, title: "Cancel", systemImage: "xmark.circle")
        ]
    }

    /// `handleDropdownAction` (`PlaylistCard.tsx:98-110`): close first, then act. `cancel` only closes.
    private func performPlaylistMenuAction(_ action: PlaylistMenuAction, on item: PlaylistItemUIModel) {
        dismissContextMenu()
        switch action {
        case .details: showPlaylistDetail(for: item)
        case .select:
            // Guarded here as well as in the row: `canActivate` stops the press, and this stops a
            // programmatic call from re-selecting what is already selected.
            guard !item.isSelected else { return }
            handleTileTap(for: item)
        case .remove: presentDeleteConfirmation(for: item)
        case .cancel: break
        }
    }

    @ViewBuilder
    private func systemContextMenu(for item: PlaylistItemUIModel) -> some View {
        Group {
            Button {
                isMenuActive = true
                showPlaylistDetail(for: item)
            } label: {
                Label("Detail", systemImage: "info.circle")
            }
            .prefersDefaultFocus(true, in: contextMenuNamespace)

            Button {
                isMenuActive = true
                presentDeleteConfirmation(for: item)
            } label: {
                HStack(spacing: Spacing.small) {
                    Text("Remove")

                    Spacer()
                        Image(systemName: "minus.circle")
                            .font(.system(size: 25, weight: .semibold))

                }
            }

            Button("Cancel", role: .cancel) {
                isMenuActive = false
            }
        }
        .focusSection()
        .focusScope(contextMenuNamespace)
        .prefersDefaultFocus(true, in: contextMenuNamespace)
    }

    private func showPlaylistDetail(for item: PlaylistItemUIModel) {
        isMenuActive = true
        isDetailPopupVisible = true
        isDetailLoading = true
        detailErrorMessage = nil
        detailPlaylist = nil
        detailCloseFocused = true
        detailTargetId = item.id
        navigationViewModel.isModalPresented = true
        navigationViewModel.shouldHideSidebarForModal = false
        navigationViewModel.isSidebarFocused = false
        navigationViewModel.collapseSidebar()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            navigationViewModel.isSidebarFocused = false
            navigationViewModel.collapseSidebar()
        }

        Task {
            let details = await playlists.details(id: item.id)
            isDetailLoading = false
            if let details {
                detailPlaylist = details
            } else {
                detailErrorMessage = playlists.error ?? "Failed to load playlist details"
            }
        }
    }

    private var guestView: some View {
        GeometryReader { geo in
            VStack(spacing: 60) {
                Image("user")
                    .resizable()
                    .frame(width: 180, height: 180)

                Text("Sign in to access your playlists, favorites, and personalized experience")
                    .font(.system(size: 31, weight: .bold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 700)

                CustomButton(
                    style: .normal,
                    action: {
                        
                        navigationViewModel.selectItem(.account)
                    },
                    title: "Login",
                    alignment: .center
                )
                .frame(width: geo.size.width * 0.4)
                .focused($focusedGuestButton)
                .prefersDefaultFocus(true, in: playlistsFocusNamespace)
                .padding(.top, 120)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(Spacing.xxxLarge)
        }
        .focusScope(playlistsFocusNamespace)
        .onAppear {
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                focusedGuestButton = true
            }
        }
    }
}



private struct TileFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

#Preview {
    PlaylistsContentView()
        .environmentObject(NavigationViewModel())
        .environmentObject(AddPlaylistPresenter())
}
