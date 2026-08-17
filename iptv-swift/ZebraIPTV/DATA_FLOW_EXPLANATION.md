# Data Flow: availableVersions vs availableServers

**Date**: February 9, 2026

---

## The Confusion

**Question**: Why do I sometimes see series versions in `detailContent.availableVersions` and sometimes in `state.availableServers`?

**Answer**: They're the **SAME DATA** at different stages of processing! One is the raw Kotlin domain model, the other is the processed Swift UI model.

---

## The Two Data Layers

### 1. Kotlin Layer (Domain Models)

**Location**: `ContentDetail` from Kotlin/KMP

```kotlin
// ContentDetail.kt (lines 35-41)
data class ContentDetail(
    // ... other fields ...

    // For MOVIES:
    val availableStreams: List<AvailableStream> = emptyList(),
    val defaultStream: AvailableStream? = null,

    // For SERIES:
    val availableVersions: List<SeriesVersion> = emptyList(),
    val defaultVersion: SeriesVersion? = null
)
```

**Purpose**:
- Raw data from API
- Kotlin domain models
- Platform-agnostic
- Shared across iOS, Android, Web

**Access in Swift**:
```swift
let detailContent = detailViewModel.state.content

// For series:
detailContent?.availableVersions  // List<SeriesVersion>
detailContent?.defaultVersion     // SeriesVersion?

// For movies:
detailContent?.availableStreams   // List<AvailableStream>
detailContent?.defaultStream      // AvailableStream?
```

---

### 2. Swift Layer (UI Models)

**Location**: `DetailContentState` in Swift

```swift
// DetailContentState.swift (line 11)
@MainActor
class DetailContentState: ObservableObject {
    // ... other fields ...

    // UNIFIED UI MODEL for both series AND movies:
    @Published var availableServers: [DetailServerItem] = []
    @Published var selectedServer: DetailServerItem?
}
```

**Purpose**:
- Processed UI-ready data
- Swift-friendly models
- Optimized for SwiftUI display
- Includes formatting (normalized languages, etc.)

**Access in Swift**:
```swift
let state = DetailContentState()

// For BOTH series AND movies:
state.availableServers    // [DetailServerItem]
state.selectedServer      // DetailServerItem?
```

---

## The Flow: Raw Data → UI Data

### For Series

```
┌─────────────────────────────────────────────────┐
│ 1. API Response                                 │
│    /api/v1/contents/series/{id}                 │
└─────────────────────────────────────────────────┘
                    ↓
┌─────────────────────────────────────────────────┐
│ 2. Kotlin Domain Model (ContentDetail)          │
│    availableVersions: List<SeriesVersion>       │
│    [                                            │
│      SeriesVersion(                             │
│        seriesId = 12345,                        │
│        title = "BluRay 1080p",                  │
│        videoQualities = ["1080p"],              │
│        audios = ["english", "spanish"],         │
│        subtitles = ["en", "es", "fr"]           │
│      ),                                         │
│      ...                                        │
│    ]                                            │
└─────────────────────────────────────────────────┘
                    ↓
┌─────────────────────────────────────────────────┐
│ 3. Swift Processing (DetailDataSyncHandler)     │
│    DetailSeriesHandler.mapSeriesVersionsToServerItems()
│                                                 │
│    Transforms:                                  │
│    - Normalizes languages (english → EN)        │
│    - Builds quality/audio/subtitle strings      │
│    - Creates UI-friendly IDs                    │
│    - Adds health status                         │
└─────────────────────────────────────────────────┘
                    ↓
┌─────────────────────────────────────────────────┐
│ 4. Swift UI Model (DetailContentState)          │
│    state.availableServers: [DetailServerItem]   │
│    [                                            │
│      DetailServerItem(                          │
│        id = "12345_BluRay 1080p",               │
│        title = "BluRay 1080p",                  │
│        quality = "1080p",                       │
│        audio = "EN, ES",                        │
│        subtitle = "EN, ES, FR",                 │
│        seriesId = "12345",                      │
│        healthy = 1                              │
│      ),                                         │
│      ...                                        │
│    ]                                            │
└─────────────────────────────────────────────────┘
                    ↓
┌─────────────────────────────────────────────────┐
│ 5. SwiftUI Display                              │
│    DetailServerSelectionView uses:              │
│    state.availableServers                       │
│                                                 │
│    Shows: "BluRay 1080p | EN, ES | EN, ES, FR"  │
└─────────────────────────────────────────────────┘
```

---

### For Movies

```
┌─────────────────────────────────────────────────┐
│ 1. API Calls                                    │
│    A) /api/v1/contents/movies/{id}              │
│    B) /api/v1/contents/movies/{id}/versions     │
└─────────────────────────────────────────────────┘
                    ↓
┌─────────────────────────────────────────────────┐
│ 2. Kotlin Domain Model (ContentDetail)          │
│    availableStreams: List<AvailableStream>      │
│    [                                            │
│      AvailableStream(                           │
│        streamId = 67890,                        │
│        title = "WEB-DL 720p",                   │
│        playbackUrl = "http://...",              │
│        videoQualities = ["720p"],               │
│        audios = ["EN"],                         │
│        subtitles = ["EN"]                       │
│      ),                                         │
│      ...                                        │
│    ]                                            │
└─────────────────────────────────────────────────┘
                    ↓
┌─────────────────────────────────────────────────┐
│ 3. Swift Processing (DetailDataSyncHandler)     │
│    DetailSeriesHandler.mapAvailableStreamsToServerItems()
│                                                 │
│    Transforms:                                  │
│    - Same normalization as series               │
│    - Builds quality/audio/subtitle strings      │
│    - Uses streamId instead of seriesId          │
└─────────────────────────────────────────────────┘
                    ↓
┌─────────────────────────────────────────────────┐
│ 4. Swift UI Model (DetailContentState)          │
│    state.availableServers: [DetailServerItem]   │
│    [                                            │
│      DetailServerItem(                          │
│        id = "67890",                            │
│        title = "WEB-DL 720p",                   │
│        quality = "720p",                        │
│        audio = "EN",                            │
│        subtitle = "EN",                         │
│        streamId = "67890",                      │
│        healthy = 1                              │
│      ),                                         │
│      ...                                        │
│    ]                                            │
└─────────────────────────────────────────────────┘
                    ↓
┌─────────────────────────────────────────────────┐
│ 5. SwiftUI Display                              │
│    Same component: DetailServerSelectionView    │
│    Uses: state.availableServers                 │
│                                                 │
│    Shows: "WEB-DL 720p | EN | EN"               │
└─────────────────────────────────────────────────┘
```

---

## Key Differences

| Aspect | `detailContent.availableVersions` | `state.availableServers` |
|--------|-----------------------------------|--------------------------|
| **Language** | Kotlin | Swift |
| **Type** | `List<SeriesVersion>` (series only) | `[DetailServerItem]` (unified) |
| **Also for movies** | `detailContent.availableStreams` | Same `state.availableServers` |
| **Source** | Direct from API | Processed from Kotlin data |
| **Format** | Raw domain model | UI-ready model |
| **Languages** | "english", "spanish" | "EN, ES" (normalized) |
| **Purpose** | Business logic | UI display |
| **When to use** | Kotlin side logic | SwiftUI views |

---

## Why Two Layers?

### Kotlin Layer Benefits
✅ **Platform-agnostic**: Works on iOS, Android, Web
✅ **Type-safe**: Strong types (`SeriesVersion` vs `AvailableStream`)
✅ **Business logic**: Can add validation, transformations
✅ **Testable**: Unit tests in KMP

### Swift Layer Benefits
✅ **UI-optimized**: Perfect for SwiftUI `@Published`
✅ **Formatted**: Languages normalized, strings ready to display
✅ **Unified**: Same model for series and movies (simplifies UI)
✅ **SwiftUI-friendly**: ObservableObject, Binding, etc.

---

## When To Use Which?

### Use `detailContent.availableVersions` (Kotlin) When:

❌ **RARELY in Swift code**

Usually only when:
- Debugging: Check raw API data
- Comparison: Verify mapping is correct
- Special logic: Need access to original Kotlin type

**Example**:
```swift
// Check if versions API returned data
if let versions = detailContent?.availableVersions as? [Shared.SeriesVersion],
   !versions.isEmpty {
    print("✅ Got \(versions.count) series versions from API")
}
```

---

### Use `state.availableServers` (Swift) When:

✅ **ALWAYS for UI**

For:
- Displaying server list
- Checking if versions button should show
- Rendering server selection UI
- Binding to SwiftUI views

**Example**:
```swift
// Show "Available Versions" button
if !state.availableServers.isEmpty {
    Button("Available Versions") { ... }
}

// Display server list
ForEach(state.availableServers) { server in
    Text("\(server.title) | \(server.quality)")
}
```

---

## Code Examples

### ❌ WRONG: Using Kotlin data directly in UI

```swift
// DON'T DO THIS:
if let versions = detailContent?.availableVersions as? [Shared.SeriesVersion] {
    ForEach(versions, id: \.seriesId) { version in
        Text(version.title)  // ❌ Languages not normalized
        Text(version.audios.joined())  // ❌ Shows "english, spanish"
    }
}
```

**Problems**:
- Languages not normalized ("english" instead of "EN")
- No formatting applied
- Different code for series vs movies
- Breaking Swift conventions

---

### ✅ CORRECT: Using Swift UI model

```swift
// DO THIS:
ForEach(state.availableServers) { server in
    VStack {
        Text(server.title)        // ✅ Clean title
        Text(server.audio)        // ✅ Shows "EN, ES"
        Text(server.quality)      // ✅ Shows "1080p"
    }
}
```

**Benefits**:
- Normalized and formatted
- Same code for series and movies
- SwiftUI-friendly
- Easy to maintain

---

## The Mapping Code

### Series: SeriesVersion → DetailServerItem

**File**: `DetailSeriesHandler.swift` (lines 11-220)

```swift
static func mapSeriesVersionsToServerItems(
    _ versions: [Shared.SeriesVersion]
) -> [DetailServerItem] {
    return versions.map { version in
        // Normalize languages
        let audios = Array(version.audios)
        let audio = joinTop3(audios, map: normalizeLang, placeholder: "Default")

        // Extract quality
        let videoQualities = Array(version.videoQualities)
        let quality = videoQualities.first ?? "HD"

        // Build subtitle string
        let subtitles = Array(version.subtitles)
        let subtitle = joinTop3(subtitles, map: normalizeLang, placeholder: "None")

        return DetailServerItem(
            id: seriesServerId(for: version),
            title: version.title,
            link: "series://\(version.seriesId)/version/\(version.title)",
            quality: quality,
            audio: audio,
            subtitle: subtitle,
            seriesId: "\(version.seriesId)",
            healthy: version.healthy as? Int
        )
    }
}
```

---

### Movies: AvailableStream → DetailServerItem

**File**: `DetailSeriesHandler.swift` (lines 222-239)

```swift
static func mapAvailableStreamsToServerItems(
    _ streams: [Shared.AvailableStream]
) -> [DetailServerItem] {
    return streams.map { stream in
        return DetailServerItem(
            id: "\(stream.streamId)",
            title: stream.title,
            link: stream.playbackUrl,
            quality: Array(stream.videoQualities).first ?? "Stream",
            audio: Array(stream.audios).first ?? "Default",
            subtitle: Array(stream.subtitles).first ?? "None",
            streamId: "\(stream.streamId)",
            healthy: stream.healthy as? Int
        )
    }
}
```

---

## Where The Mapping Happens

**File**: `DetailDataSyncHandler.swift`

### For Series (lines 25-68)

```swift
private static func handleSeriesSync(
    content: Shared.ContentDetail,
    state: DetailContentState
) {
    // Get raw Kotlin data
    let availableVersions = content.availableVersions as? [Shared.SeriesVersion]

    // Transform to Swift UI models
    let mapped = DetailSeriesHandler.mapSeriesVersionsToServerItems(
        availableVersions
    )

    // Store in Swift state
    state.availableServers = mapped
}
```

### For Movies (lines 70-147)

```swift
private static func handleNonSeriesSync(
    content: Shared.ContentDetail,
    state: DetailContentState
) {
    // Get raw Kotlin data
    let streams = content.availableStreams as? [Shared.AvailableStream]

    // Transform to Swift UI models
    let mappedServers = DetailSeriesHandler.mapAvailableStreamsToServerItems(
        streams
    )

    // Store in Swift state
    state.availableServers = mappedServers
}
```

---

## Summary

**The Answer**:

You see data in two places because there are **two layers**:

1. **Kotlin Layer** (`detailContent`):
   - Raw API data
   - Domain models
   - Different types for series vs movies

2. **Swift Layer** (`state`):
   - Processed UI data
   - Unified model
   - Same type for both series and movies

**They're the SAME data**, just:
- ✅ Different formats (raw vs formatted)
- ✅ Different locations (Kotlin vs Swift)
- ✅ Different purposes (business logic vs UI)

**Best Practice**:
- Use `state.availableServers` for ALL UI code
- Only access `detailContent.availableVersions` for debugging or special cases

---

**Last Updated**: February 9, 2026
