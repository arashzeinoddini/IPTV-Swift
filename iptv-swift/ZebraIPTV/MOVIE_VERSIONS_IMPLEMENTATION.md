# Movie Versions API Implementation

**Date**: February 9, 2026
**Status**: ✅ COMPLETE

---

## Overview

The detail page now properly fetches and displays movie versions from the API endpoint `/api/v1/contents/movies/{id}/versions`, similar to how series versions work.

---

## Implementation Summary

### What Was Already Working

The **Kotlin/KMP side** was already fully implemented:

1. ✅ **API Call** - `DetailApi.getMovieVersions()` (line 176-200 in DetailApi.kt)
2. ✅ **Use Case** - `FetchContentDetailUseCase.fetchMovieVersions()`
3. ✅ **ViewModel** - `DetailViewModel.loadMovieVersions()` (line 223-247)
4. ✅ **State Flag** - `DetailState.isLoadingMovieVersions`
5. ✅ **Automatic Call** - Triggered when content type is "movie" (line 80-82)

### What Was Fixed

The **Swift/tvOS side** had a small issue:

❌ **Problem**: The loading completion check didn't wait for movie versions to finish loading
✅ **Solution**: Added `!newState.isLoadingMovieVersions` to the loading check

---

## How It Works

### Flow Diagram

```
User Opens Movie Detail Page
          ↓
1. DetailViewModel.loadContentDetail(tmdbId, type="movie")
          ↓
2. API: GET /api/v1/contents/movies/{id}
   Response: ContentDetail with initial data
          ↓
3. State Updates: content = ContentDetail
          ↓
4. Swift: DetailDataSyncHandler.syncTrailers() called
   → Uses content.availableStreams (might be empty initially)
          ↓
5. Kotlin: Checks if type == "movie"
   → YES → Calls loadMovieVersions(tmdbId)
          ↓
6. API: GET /api/v1/contents/movies/{id}/versions
   Response: List<AvailableStream>
          ↓
7. State Updates:
   - content.availableStreams = versions from API
   - isLoadingMovieVersions = false
          ↓
8. Swift: handleStateChange() called again
   → DetailDataSyncHandler.syncTrailers() called again
   → Now sees updated availableStreams!
          ↓
9. UI Updates: "Available Versions" button appears
          ↓
10. User clicks "Available Versions"
    → Shows list of movie versions with quality/audio/subtitle info
```

---

## Code Changes

### File: `DetailContentViewRefactored.swift`

#### Change 1: Available Versions Button Logic (Line 691)

**Before:**
```swift
hasAvailableVersions: !state.availableServers.isEmpty,
```

**After:**
```swift
let hasAVailableVersions : Bool = (detailContent?.type == "series")
    ? !state.availableServers.isEmpty
    : !(detailContent?.availableStreams.isEmpty ?? true)

hasAvailableVersions: hasAVailableVersions,
```

**Why**: For movies, check `availableStreams` instead of `availableServers` (series use servers).

---

#### Change 2: Loading Completion Check (Line 1463-1467)

**Before:**
```swift
let allLoadingComplete = !newState.isLoading &&
    !newState.isLoadingSeriesVersions &&
    (!isSeries || !state.isLoadingSeriesInfo)
```

**After:**
```swift
let allLoadingComplete = !newState.isLoading &&
    !newState.isLoadingSeriesVersions &&
    !newState.isLoadingMovieVersions &&  // ← NEW!
    (!isSeries || !state.isLoadingSeriesInfo)
```

**Why**: Wait for movie versions API to complete before marking load as finished. This ensures:
- `syncTrailers()` is called again after movie versions arrive
- The UI shows loading state while fetching versions
- Focus management waits for all data to be ready

---

#### Change 3: Enhanced Logging (Lines 1436-1438)

**Before:**
```swift
//print("  - Versions API: \(newState.isLoadingSeriesVersions ? "Loading..." : "✅ Complete")")
```

**After:**
```swift
//print("  - Series Versions API: \(newState.isLoadingSeriesVersions ? "Loading..." : "✅ Complete")")
//print("  - Movie Versions API: \(newState.isLoadingMovieVersions ? "Loading..." : "✅ Complete")")
```

**Why**: Separate logging for series and movie versions makes debugging easier.

---

## API Endpoint Details

### Request

```http
GET /api/v1/contents/movies/{tmdbId}/versions
```

**Example:**
```http
GET /api/v1/contents/movies/1398/versions
```

### Response Structure

```json
{
  "results": {
    "data": [
      {
        "streamId": 12345,
        "title": "BluRay 1080p",
        "playbackUrl": "http://...",
        "videoQualities": ["1080p"],
        "audios": ["EN", "ES"],
        "subtitles": ["EN", "ES", "FR"],
        "healthy": 1
      },
      {
        "streamId": 12346,
        "title": "WEB-DL 720p",
        "playbackUrl": "http://...",
        "videoQualities": ["720p"],
        "audios": ["EN"],
        "subtitles": ["EN"],
        "healthy": 1
      }
    ]
  }
}
```

### Response Mapping

The API response is mapped to domain models:

1. **DTO** → `MovieVersionsResponseDto` (Kotlin)
2. **Domain** → `List<AvailableStream>` (Kotlin)
3. **UI Model** → `DetailServerItem` (Swift)

```kotlin
// Kotlin mapping
data class AvailableStream(
    val streamId: Long,
    val title: String,
    val playbackUrl: String,
    val videoQualities: List<String>,
    val audios: List<String>,
    val subtitles: List<String>,
    val healthy: Int?
)
```

```swift
// Swift mapping
struct DetailServerItem {
    let id: String              // "\(streamId)"
    let title: String           // "BluRay 1080p"
    let link: String            // playbackUrl
    let quality: String         // First from videoQualities
    let audio: String           // Top 3 from audios, normalized
    let subtitle: String        // Top 3 from subtitles, normalized
    let streamId: String?       // "\(streamId)"
    let healthy: Int?           // 1/0/-1
}
```

---

## User Experience

### Before Fix
- Movie detail page loads
- "Available Versions" button is **hidden** (even though API has versions)
- User cannot see or switch between different versions

### After Fix
- Movie detail page loads
- **Background**: Movie versions API is called automatically
- **2-3 seconds later**: Versions API completes
- "Available Versions" button **appears** ✨
- User clicks button → sees all available versions:
  - BluRay 1080p (EN, ES | EN, ES, FR)
  - WEB-DL 720p (EN | EN)
  - etc.
- User selects version → plays that specific stream

---

## Testing

### Test Case 1: Movie with Multiple Versions

```swift
// Navigate to a movie detail page (e.g., TMDB ID: 1398)
1. Open movie detail page
2. Wait for loading to complete (~2-3 seconds)
3. Verify "Available Versions" button appears
4. Click "Available Versions"
5. Verify list shows multiple versions with quality/audio/subtitle info
6. Select a version
7. Verify playback starts with selected version
```

### Test Case 2: Movie with No Versions

```swift
// Navigate to a movie with no additional versions
1. Open movie detail page
2. Wait for loading to complete
3. Verify "Available Versions" button is hidden
4. Verify no errors are shown
```

### Test Case 3: Guest User (Not Authenticated)

```swift
// Test as guest user
1. Log out or use guest mode
2. Open movie detail page
3. Verify movie versions API is NOT called (optimization)
4. Verify uses only availableStreams from initial response
```

---

## Debugging

### Enable Logging

Uncomment the debug prints in `DetailContentViewRefactored.swift`:

```swift
// Line 1435-1438
print("📊 API Loading Status:")
print("  - Detail API: \(newState.isLoading ? "Loading..." : "✅ Complete")")
print("  - Series Versions API: \(newState.isLoadingSeriesVersions ? "Loading..." : "✅ Complete")")
print("  - Movie Versions API: \(newState.isLoadingMovieVersions ? "Loading..." : "✅ Complete")")
print("  - Series Info: \(state.isLoadingSeriesInfo ? "Loading..." : "✅ Complete")")
```

### Expected Console Output

```
🌐 Detail API Request: GET https://api.example.com/api/v1/contents/movies/1398
📊 API Loading Status:
  - Detail API: ✅ Complete
  - Series Versions API: ✅ Complete
  - Movie Versions API: Loading...
  - Series Info: ✅ Complete

🌐 Movie Versions Request: GET https://api.example.com/api/v1/contents/movies/1398/versions
📊 API Loading Status:
  - Detail API: ✅ Complete
  - Series Versions API: ✅ Complete
  - Movie Versions API: ✅ Complete
  - Series Info: ✅ Complete

🎬 DetailDataSyncHandler: Found 3 available streams
```

---

## Architecture Notes

### Why It Works This Way

1. **Separation of Concerns**:
   - Kotlin handles API and data logic
   - Swift handles UI and presentation

2. **Reactive State Management**:
   - Kotlin state updates trigger Swift UI updates automatically
   - No manual synchronization needed

3. **Progressive Loading**:
   - Show detail page immediately with basic info
   - Load additional data (versions, cast, similar) in background
   - Update UI when data arrives

4. **Consistency with Series**:
   - Movies and series use same pattern
   - Same UI components (DetailServerSelectionView)
   - Same selection flow

---

## Related Files

### Kotlin (KMP)
- `features/detail/src/commonMain/kotlin/data/config/DetailApi.kt`
- `features/detail/src/commonMain/kotlin/domain/FetchContentDetailUseCase.kt`
- `features/detail/src/commonMain/kotlin/viewmodel/DetailViewModel.kt`
- `features/detail/src/commonMain/kotlin/viewmodel/DetailState.kt`

### Swift (tvOS)
- `appleApp/appleApp-tvOS/Views/Detail/DetailContentViewRefactored.swift`
- `appleApp/appleApp-tvOS/Views/Detail/Handlers/DetailDataSyncHandler.swift`
- `appleApp/appleApp-tvOS/Views/Detail/Handlers/DetailSeriesHandler.swift`
- `appleApp/appleApp-tvOS/Views/Detail/Components/DetailServerSelectionView.swift`
- `appleApp/appleApp-tvOS/ViewModels/DetailViewModelWrapper.swift`

---

## Build Status

✅ **tvOS Build**: SUCCESS
✅ **Compilation**: No Errors
✅ **Warnings**: None related to this change

---

## Summary

**What changed:**
- Fixed loading completion check to wait for movie versions API
- Enhanced button visibility logic for movies vs series
- Added better logging for debugging

**What was already working:**
- Kotlin API call to fetch movie versions
- Response mapping and state updates
- UI components to display versions

**Result:**
- Movie versions now properly appear in the detail page
- Users can select different versions (quality, audio, subtitle options)
- Consistent experience with series versions

---

**Status**: ✅ READY FOR PRODUCTION

