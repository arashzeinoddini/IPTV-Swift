# Seasons Skeleton View

## Implementation

Added skeleton view for seasons section that shows by default when viewing series content on initial load.

## Changes Made

### 1. DetailActionButtonsView.swift

Added new parameter:
```swift
let isSeriesContent: Bool
```

Updated seasons display logic:
```swift
// Show actual seasons if loaded
if !availableSeriesSeasons.isEmpty {
    // ... display seasons
}
// Show skeleton for series content when no seasons loaded yet
else if isSeriesContent && availableSeriesSeasons.isEmpty {
    // ... display skeleton with shimmer
}
```

### 2. DetailContentViewRefactored.swift

Pass `isSeriesContent` to DetailActionButtonsView:
```swift
isSeriesContent: detailContent?.type.lowercased().contains("series") == true,
```

### 3. DetailEpisodeItemView.swift

Added episode ID badge overlay on bottom right corner:
```swift
.overlay(alignment: .bottomTrailing) {
    Text(episode.episodeId)
        .zebraiptvTypography(.labelSmall)
        .foregroundColor(ZebraIPTVTheme.Colors.white100)
        .padding(...)
        .background(...)
}
```

## Behavior

### For Series Content:

**Initial Load (no data yet):**
```
┌─────────────────────────────────────┐
│ 💀 Skeleton Seasons (4 placeholders)│
│    - Shimmer animation             │
│    - Semi-transparent gray         │
│    - 60pt height each              │
└─────────────────────────────────────┘
```

**After Series Info API Completes:**
```
┌─────────────────────────────────────┐
│ ✅ Actual Seasons                  │
│    - Season 1                      │
│    - Season 2                      │
│    - Season 3                      │
│    - ...                           │
└─────────────────────────────────────┘
```

### For Non-Series Content:
- No skeleton shown (seasons section not applicable)
- Only shows trailers, cast & crew, and more like this buttons

## Loading Sequence for Series

```
1. Page loads → Show detail skeleton
2. Detail API completes → Still showing detail skeleton
3. Versions API completes → Still showing detail skeleton
   └─> Seasons skeleton shows in action buttons area
4. Series Info API completes → Hide all skeletons
   └─> Real seasons appear
   └─> Episodes load for selected season
```

## Visual Design

The skeleton seasons use:
- **Shape**: Rounded rectangles (12pt corner radius)
- **Color**: `ZebraIPTVTheme.Colors.surface.opacity(0.3)`
- **Border**: White 60% opacity (30% opacity), 1pt width
- **Height**: 60pt per skeleton item
- **Count**: 4 placeholder items
- **Animation**: Shimmer effect (moving gradient)
- **Spacing**: Small spacing between items

## Episode ID Badge

Each episode thumbnail now shows:
- **Position**: Bottom right corner
- **Content**: Episode ID (e.g., "S1:E1", "12345")
- **Style**: Small label typography
- **Background**: Black 75% opacity
- **Text**: White 100%
- **Corner Radius**: Small (matching theme)
- **Padding**: Small horizontal, extra-small vertical

## Benefits

✅ **Better UX**: Users see placeholder UI instead of empty space
✅ **Visual Feedback**: Shimmer animation indicates loading
✅ **Consistent**: Matches other skeleton views in the app
✅ **Series-specific**: Only shows for series content
✅ **Episode Tracking**: Episode ID clearly visible on thumbnails
