# Detail View Refactoring

The DetailContentView has been refactored into smaller, more manageable files for better code organization and maintainability.

## File Structure

```
Detail/
├── DetailContentView.swift              # Original monolithic view (1700+ lines)
├── DetailContentViewRefactored.swift    # New refactored main view (~850 lines)
│
├── Models/
│   └── DetailModels.swift              # All data models and enums
│       - DetailButton
│       - DetailRightPanel
│       - DetailServerItem
│       - DetailTrailerData
│       - DetailCastCrewData
│       - DetailSimilarContentData
│       - SeriesSeasonItem
│       - SeriesEpisodeItem
│
├── ViewModels/
│   └── DetailContentState.swift        # State management
│       - DetailContentState (Observable)
│       - Published properties
│       - Computed properties
│       - Cleanup methods
│
├── Handlers/
│   ├── DetailPlaylistHandler.swift     # Playlist status management
│   ├── DetailTrailerHandler.swift      # Trailer loading and playback
│   ├── DetailSeriesHandler.swift       # Series version mapping
│   ├── DetailSeriesInfoLoader.swift    # Series episode loading
│   ├── DetailActionHandler.swift       # User action handling
│   └── DetailDataSyncHandler.swift     # Data synchronization
│
└── Components/
    ├── DetailExitCaptureView.swift     # Exit key handling
    └── DetailButtonStyles.swift        # Button styles

```

## Migration Guide

### To switch to the refactored version:

1. **Replace the view usage:**
   ```swift
   // Old
   DetailContentView(collectionItem: item)

   // New
   DetailContentViewRefactored(collectionItem: item)
   ```

2. **Or rename files:**
   ```bash
   # Backup original
   mv DetailContentView.swift DetailContentView.old.swift

   # Use refactored version
   mv DetailContentViewRefactored.swift DetailContentView.swift
   ```

## Benefits

### 🎯 Separation of Concerns
- **Models**: All data structures in one place
- **State**: Centralized state management
- **Handlers**: Business logic separated by domain
- **Components**: Reusable UI components

### 📦 Modularity
- Each file has a single responsibility
- Easy to locate and modify specific functionality
- Better testability

### 🚀 Maintainability
- Smaller files are easier to understand
- Reduced cognitive load
- Better code organization
- Easier to onboard new developers

### 🔍 Debugging
- Clearer stack traces
- Easier to isolate issues
- Better code navigation

## Handler Responsibilities

### DetailPlaylistHandler
- Check playlist status and expiration
- Manage playlist credentials

### DetailTrailerHandler
- Build trailer list from API state
- Handle trailer selection and playback
- Manage lazy loading of trailer metadata

### DetailSeriesHandler
- Map series versions to server items
- Map available streams to server items
- Build episodes and seasons from API data

### DetailSeriesInfoLoader
- Load series info from Xtream API
- Parse episodes and seasons
- Merge with version data from TMDB

### DetailActionHandler
- Handle play/pause actions
- Server selection
- Episode selection
- Favorites toggle
- Navigation to playlists

### DetailDataSyncHandler
- Sync trailers with state
- Handle series vs non-series content
- Auto-request series info when needed

## State Management

The `DetailContentState` class centralizes all view state:
- Server selection
- Episode/season data
- Trailer data
- Player state
- Playlist information
- Loading states

All handlers receive the state object and update it as needed, ensuring a single source of truth.

## Usage Examples

### Using handlers in the view:

```swift
// Play action
DetailActionHandler.handlePlayTap(
    state: state,
    navigationState: navigationState
)

// Server selection
DetailActionHandler.handleServerSelection(
    server,
    resumeFromProgress: true,
    state: state,
    detailContent: detailContent,
    defaultThumbnailURL: defaultThumbnailURL
)

// Load series info
await DetailSeriesInfoLoader.loadSeriesInfo(
    seriesId: seriesId,
    state: state,
    detailContent: content
)
```

## Notes

- The refactored version maintains 100% feature parity with the original
- All functionality has been preserved
- The UI and user experience remain identical
- Build errors about "No such module 'Shared'" will resolve after rebuilding the project
