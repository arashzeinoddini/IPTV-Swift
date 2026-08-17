# Playlist Detail Popup Focus & Sidebar Handling (tvOS)

Summary of fixes applied to keep focus inside the playlist detail popup and prevent sidebar expansion:

- **Dedicated focus scope**: The popup uses its own `Namespace` for focus (`detailModalNamespace`) and wraps content with `.focusScope` and `.focusSection`, plus `.prefersDefaultFocus(true, in: detailModalNamespace)`.
- **Force focus to Close**: On appear, `focusedClose = true`. An `.onMoveCommand` on the popup view reasserts focus to Close to avoid focus escaping to underlying content when pressing arrow keys.
- **Sidebar state**: When showing the popup, set `navigationViewModel.isModalPresented = true`, `shouldHideSidebarForModal = false`, and collapse the sidebar (`isSidebarFocused = false`, `collapseSidebar()`) with an immediate and slight delayed collapse to prevent re-expansion.
- **Dismiss cleanup**: On dismiss, clear menu state, restore `focusedPlaylistId` (using the stored target id), reset modal flags, and collapse the sidebar (again with a delayed collapse for safety).
- **Expired tiles focusable**: Tiles are no longer `.disabled` when expired, so focus can move to them while tap handling still guards selection.

Key files:
- `appleApp/appleApp-tvOS/Views/Playlists/PlaylistsContentView.swift`
- `appleApp/appleApp-tvOS/Views/Playlists/Components/PlaylistDetailPopupView.swift`

Pattern to reuse for other popups:
1. Give the popup its own focus namespace and scope/section with `prefersDefaultFocus`.
2. Set initial focus on appear and reassert it on `onMoveCommand` to trap focus.
3. Mark `isModalPresented = true` on show, collapse sidebar, and clear it on dismiss (with a brief delayed collapse to prevent re-expansion).
4. Restore underlying focus (e.g., the triggering item) after dismiss.
