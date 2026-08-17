# Why state.availableServers Is Sometimes Empty

**Date**: February 9, 2026

---

## The Problem

**Observation**: For some series:
- ✅ `detailContent.availableVersions` has data
- ❌ `state.availableServers` is EMPTY

**Why?** The Swift code **filters out** the selected version!

---

## Root Cause

### The Filtering Logic

**File**: `DetailDataSyncHandler.swift` (lines 25-68)

```swift
private static func handleSeriesSync(content: ContentDetail, state: DetailContentState) {
    // Line 35: Check if defaultVersion exists
    if let defaultVersion = content.defaultVersion as? SeriesVersion {

        // Line 40-45: Map and select the default version
        let defaultServers = mapSeriesVersionsToServerItems([defaultVersion])
        selectSeriesServer(mappedServers: defaultServers, ...)

        // Line 48-55: Build the SELECTABLE list
        if let availableVersions = content.availableVersions as? [SeriesVersion],
           !availableVersions.isEmpty {

            // ⚠️ THIS LINE FILTERS OUT THE SELECTED VERSION:
            let filtered = availableVersions.filter {
                $0.seriesId != defaultVersion.seriesId
            }

            let mapped = mapSeriesVersionsToServerItems(filtered)
            state.availableServers = mapped  // ← May be empty after filtering!
        } else {
            state.availableServers = []
        }
    } else {
        // Line 57-59: No defaultVersion → clear everything
        state.availableServers = []
        state.selectedServer = nil
    }
}
```

---

## Scenarios Where state.availableServers Is Empty

### Scenario 1: Only One Version (The Selected One)

**API Response**:
```json
{
  "defaultVersion": {
    "seriesId": 12345,
    "title": "BluRay 1080p"
  },
  "availableVersions": [
    {
      "seriesId": 12345,  // Same as defaultVersion!
      "title": "BluRay 1080p"
    }
  ]
}
```

**What Happens**:
```swift
// detailContent.availableVersions has 1 item ✅
availableVersions.count = 1

// But after filtering:
let filtered = availableVersions.filter {
    $0.seriesId != defaultVersion.seriesId  // 12345 != 12345 → FALSE
}
filtered.count = 0  // ❌ Empty!

// Result:
state.availableServers = []  // ❌ Empty!
```

**Why This Happens**:
- The series only has ONE version available
- That version is currently selected
- After filtering it out, nothing remains to show in "Available Versions"

---

### Scenario 2: No defaultVersion From API

**API Response**:
```json
{
  "defaultVersion": null,  // ❌ Missing!
  "availableVersions": [
    {"seriesId": 12345, "title": "BluRay 1080p"},
    {"seriesId": 67890, "title": "WEB-DL 720p"}
  ]
}
```

**What Happens**:
```swift
// Line 35: defaultVersion is nil
if let defaultVersion = content.defaultVersion as? SeriesVersion {
    // This block NEVER executes! ❌
}

// Line 57-59: Goes to else block
else {
    state.availableServers = []  // ❌ Cleared!
    state.selectedServer = nil
}
```

**Result**:
- `detailContent.availableVersions` has 2 items ✅
- `state.availableServers` is empty ❌
- No selected server ❌

**Why This Happens**:
- API didn't return a `defaultVersion`
- Code requires `defaultVersion` to exist
- Without it, ALL versions are ignored

---

### Scenario 3: Guest User + Empty Initial Response

**API Response (Initial)**:
```json
{
  "defaultVersion": null,
  "availableVersions": []  // Empty initially
}
```

**What Happens**:
```kotlin
// In DetailViewModel.kt (line 73-83)
val isGuest = authStateManager.authState.value is NotAuthenticated

if (!isGuest) {
    loadSeriesVersions(tmdbId)  // ← Called ONLY if authenticated
}
```

**Result for Guest Users**:
- No versions API call
- `availableVersions` stays empty
- `state.availableServers` is empty

**Result for Authenticated Users**:
- Versions API called
- `availableVersions` gets updated
- `state.availableServers` gets populated

---

### Scenario 4: All Versions Have Same seriesId

**API Response**:
```json
{
  "defaultVersion": {
    "seriesId": 12345,
    "title": "Version A"
  },
  "availableVersions": [
    {"seriesId": 12345, "title": "Version A"},
    {"seriesId": 12345, "title": "Version B"},  // Same seriesId!
    {"seriesId": 12345, "title": "Version C"}   // Same seriesId!
  ]
}
```

**What Happens**:
```swift
let filtered = availableVersions.filter {
    $0.seriesId != 12345  // All versions have seriesId = 12345
}
filtered.count = 0  // ❌ All filtered out!

state.availableServers = []  // ❌ Empty!
```

**Why This Might Happen**:
- Backend bug: All versions point to same series
- API inconsistency
- Wrong mapping in backend

---

## The Design Intent

### Why Filter Out The Selected Version?

The UI design is:

```
┌──────────────────────────────────┐
│ Current Version (Non-focusable)  │
│ ┏━━━━━━━━━━━━━━━━━━━━━━━━━━━┓  │
│ ┃ BluRay 1080p [SELECTED]   ┃  │ ← Shows selected version
│ ┗━━━━━━━━━━━━━━━━━━━━━━━━━━━┛  │   (from state.selectedServer)
├──────────────────────────────────┤
│ Other Versions (Scrollable)      │
│                                  │
│ □ WEB-DL 720p                    │ ← Shows OTHER versions
│ □ CAM 480p                       │   (from state.availableServers)
│                                  │
└──────────────────────────────────┘
```

**Logic**:
- **Selected version**: Shown at top (non-interactive)
- **Other versions**: Shown in scrollable list (interactive)
- **Prevents duplicate**: Don't show selected version twice

**But this causes a problem when there's only ONE version!**

---

## How To Debug

### Enable Logging

Uncomment the print statements in `DetailDataSyncHandler.swift`:

```swift
private static func handleSeriesSync(...) {
    print("📺 DetailDataSyncHandler: handleSeriesSync started")
    print("   - Content type: \(content.type)")
    print("   - Content title: \(content.title)")

    let isAuthenticated = AuthSessionStore.shared.token != nil
    print("   - isAuthenticated: \(isAuthenticated)")

    if let defaultVersion = content.defaultVersion as? Shared.SeriesVersion {
        print("📺 Using defaultVersion from API response")
        print("   - defaultVersion title: '\(defaultVersion.title)'")
        print("   - defaultVersion seriesId: \(defaultVersion.seriesId)")

        if let availableVersions = content.availableVersions as? [Shared.SeriesVersion] {
            print("   - availableVersions count: \(availableVersions.count)")

            for (i, version) in availableVersions.enumerated() {
                print("     [\(i)] seriesId: \(version.seriesId), title: '\(version.title)'")
            }

            let filtered = availableVersions.filter { $0.seriesId != defaultVersion.seriesId }
            print("   - After filtering: \(filtered.count) versions")

            state.availableServers = mapSeriesVersionsToServerItems(filtered)
            print("ℹ️ state.availableServers: \(state.availableServers.count) items")
        }
    } else {
        print("❌ No defaultVersion available")
        print("   - availableVersions: \(content.availableVersions)")
    }
}
```

### Expected Output

**Case: Only one version**
```
📺 DetailDataSyncHandler: handleSeriesSync started
   - Content type: series
   - Content title: Breaking Bad
   - isAuthenticated: true
📺 Using defaultVersion from API response
   - defaultVersion title: 'BluRay 1080p'
   - defaultVersion seriesId: 12345
   - availableVersions count: 1
     [0] seriesId: 12345, title: 'BluRay 1080p'
   - After filtering: 0 versions  ← FILTERED OUT!
ℹ️ state.availableServers: 0 items  ← EMPTY!
```

**Case: Multiple versions**
```
📺 DetailDataSyncHandler: handleSeriesSync started
   - Content type: series
   - Content title: Breaking Bad
   - isAuthenticated: true
📺 Using defaultVersion from API response
   - defaultVersion title: 'BluRay 1080p'
   - defaultVersion seriesId: 12345
   - availableVersions count: 3
     [0] seriesId: 12345, title: 'BluRay 1080p'
     [1] seriesId: 67890, title: 'WEB-DL 720p'
     [2] seriesId: 99999, title: 'CAM 480p'
   - After filtering: 2 versions  ← Kept 2
ℹ️ state.availableServers: 2 items  ← Populated!
```

**Case: No defaultVersion**
```
📺 DetailDataSyncHandler: handleSeriesSync started
   - Content type: series
   - Content title: Breaking Bad
   - isAuthenticated: true
❌ No defaultVersion available
   - availableVersions: [SeriesVersion(...), SeriesVersion(...)]
```

---

## The Fix Options

### Option 1: Show All Versions (Including Selected)

**Change**: Don't filter out the selected version

```swift
// Before:
let filtered = availableVersions.filter {
    $0.seriesId != defaultVersion.seriesId
}

// After:
let filtered = availableVersions  // Show ALL versions
```

**Pros**:
- Always shows versions even if only one exists
- Consistent behavior

**Cons**:
- Selected version appears twice (top + list)
- May confuse users

---

### Option 2: Hide "Available Versions" Button When Only One

**Change**: Check if there are OTHER versions before showing button

```swift
// In DetailContentViewRefactored.swift
let hasMultipleVersions = (detailContent?.availableVersions.count ?? 0) > 1

hasAvailableVersions: hasMultipleVersions
```

**Pros**:
- Clean UI (button only shows when there are choices)
- No confusion

**Cons**:
- Users can't see current version details
- May wonder what version they're watching

---

### Option 3: Always Show Selected Version, Hide List If Empty

**Change**: Keep current logic but adjust UI

```swift
// Current View shows:
// 1. Selected version (always)
// 2. Other versions (only if state.availableServers not empty)

if !state.availableServers.isEmpty {
    Text("Other Versions")
    // Show list
} else {
    // Don't show "Other Versions" section
}
```

**Pros**:
- Users always see what they're watching
- List only appears when alternatives exist

**Cons**:
- Button still shows even with one version
- Clicking opens panel with just selected version

---

## Recommended Solution

**Use Option 3** (current implementation is close):

1. **Always show** the selected version at top
2. **Only show** "Other Versions" section if `state.availableServers` not empty
3. **Update button logic** to check for actual alternatives:

```swift
let hasAlternatives = !state.availableServers.isEmpty
```

This is actually what the code already does at line 691:
```swift
let hasAvailableVersions: Bool = (detailContent?.type == "series")
    ? !state.availableServers.isEmpty
    : !(detailContent?.availableStreams.isEmpty ?? true)
```

**So the current implementation is correct!**

The "Available Versions" button should:
- ✅ Show when there are OTHER versions to choose from
- ❌ Hide when there's only the selected version

---

## Summary

**Why `state.availableServers` is sometimes empty:**

1. ✅ **By Design**: Only shows OTHER versions (filters out selected)
2. ✅ **Expected**: Empty when series has only one version
3. ❌ **Bug**: Empty when `defaultVersion` is missing (should handle this)
4. ❌ **Bug**: Empty for guest users (should use initial data)

**When `detailContent.availableVersions` has data but `state.availableServers` is empty:**

- Usually means: Only ONE version exists (the selected one)
- Less common: Missing `defaultVersion` from API
- For guests: Versions API not called

**The code is working as intended** for most cases, but could be improved to handle:
- Missing `defaultVersion` gracefully
- Guest users seeing initial versions

---

**Last Updated**: February 9, 2026
