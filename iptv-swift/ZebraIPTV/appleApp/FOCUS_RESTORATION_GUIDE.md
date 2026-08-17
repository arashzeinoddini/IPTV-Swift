# Focus Restoration from Sidebar - Implementation Guide

## Problem Statement
When users navigate to the sidebar and then press right arrow (or swipe right) to return to content, focus should restore to the nearest visible item on screen (e.g., if they were viewing row 5, item 3, focus should return there instead of going to the first item).

## Root Causes Identified

### 1. Conflicting Focus Mechanisms
- **Issue**: Setting `shouldPullContentFocus = true` in `setFocus()` caused the first item to become the default focus
- **Why**: First item in `FeedSectionRowView` uses `.prefersDefaultFocus(shouldPullContentFocus && isFirstItem, in: focusNamespace)`, which overrides specific item focus
- **Solution**: Don't set `shouldPullContentFocus = true` when restoring to a specific item

### 2. Focus Anchor Interference
- **Issue**: Setting `contentFocus = true` tried to focus a placeholder anchor view instead of the actual content card
- **Why**: `contentFocus` is bound to a `Color.clear` anchor for general content area focus, not specific cards
- **Solution**: Let SwiftUI's `@FocusState` automatically manage focus to specific cards

### 3. Timing Issues
- **Issue**: Sidebar focus was cleared before `focusedContentId` was updated
- **Why**: tvOS focus system needs to know where to move focus when sidebar loses focus
- **Solution**: Update `focusedContentId` BEFORE clearing sidebar focus

### 4. Mode Restrictions
- **Issue**: `handleContentResumeRequest()` only worked for home mode
- **Why**: Had `guard mode == .home` check
- **Solution**: Remove mode restriction and handle all modes (home, favorites, external, etc.)

## Solution Architecture

### Flow Diagram
```
User on content (row 5, item 3)
  ↓
lastFocusedContentId = "section_5_item3" (tracked automatically)
  ↓
User presses LEFT → moves to sidebar
  ↓
User presses RIGHT from sidebar
  ↓
Time 0.0s: contentResumeFocusRequest++
  ↓
Time 0.1s: handleContentResumeRequest() runs
  ↓
           restoreNearestVisibleFocus() finds lastFocusedContentId
  ↓
           setFocus() updates focusedContentId = "section_5_item3"
  ↓
Time 0.15s: Sidebar focus cleared (focusedItem = nil)
  ↓
tvOS focus system sees focusedContentId and moves focus to that card
  ↓
User sees focus on row 5, item 3 ✅
```

## Implementation Changes

### 1. SidebarNavigationView.swift - Right Arrow Handler

**Before**:
```swift
navigationViewModel.collapseSidebar()
navigationViewModel.isSidebarFocused = false
focusedItem = nil
navigationViewModel.contentResumeFocusRequest += 1

// Then incremented specific focus requests (homeFocusRequest, etc.)
// This caused views to refresh and focus first item
```

**After**:
```swift
// Increment FIRST to update focusedContentId
navigationViewModel.contentResumeFocusRequest += 1

// Wait for focus state to update, then clear sidebar
DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
    navigationViewModel.collapseSidebar()
    navigationViewModel.isSidebarFocused = false
    focusedItem = nil
}

// No specific focus requests - rely on contentResumeFocusRequest
```

**Why**: Ensures `focusedContentId` is set before sidebar loses focus, and avoids triggering page refresh.

### 2. ContentFeedView.swift - handleContentResumeRequest()

**Before**:
```swift
private func handleContentResumeRequest(_ request: Int) {
    guard mode == .home else { return } // ❌ Only worked for home
    guard request != lastContentResumeRequest else { return }

    lastContentResumeRequest = request

    if restoreNearestVisibleFocus() {
        return
    }

    // Fallback to first item
    shouldPullContentFocus = true
    shouldRestoreFirstItemFocus = true
    restoreFirstItemFocusIfNeeded()
}
```

**After**:
```swift
private func handleContentResumeRequest(_ request: Int) {
    guard request != lastContentResumeRequest else { return }

    lastContentResumeRequest = request

    // Add delay to allow sidebar to lose focus first
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        if restoreNearestVisibleFocus() {
            return
        }

        // Fallback: handle all modes
        shouldPullContentFocus = true
        if mode == .favorites {
            focusFirstFavoriteIfAvailable()
        } else {
            shouldRestoreFirstItemFocus = true
            restoreFirstItemFocusIfNeeded()
        }
    }
}
```

**Why**:
- Removed mode restriction to support all pages
- Added delay for proper focus transition timing
- Handles favorites mode separately

### 3. ContentFeedView.swift - setFocus()

**Before**:
```swift
private func setFocus(_ resolved: ...) {
    shouldPullContentFocus = true // ❌ Conflicts with specific focus
    focusedContentId = resolved.contentId
    focusedItem = resolved.item
    focusedSectionKey = resolved.section.key
    focusedSectionIndex = resolved.sectionIndex
    contentFocus = true // ❌ Focuses anchor instead of card
}
```

**After**:
```swift
private func setFocus(_ resolved: ...) {
    // DON'T set shouldPullContentFocus = true
    // That would make first item default focus

    focusedContentId = resolved.contentId
    focusedItem = resolved.item
    focusedSectionKey = resolved.section.key
    focusedSectionIndex = resolved.sectionIndex

    // No contentFocus = true
    // SwiftUI @FocusState handles it automatically
}
```

**Why**:
- Removed `shouldPullContentFocus = true` to avoid first-item default focus
- Removed `contentFocus = true` to let SwiftUI handle card focus
- Trust `@FocusState` binding on cards (`.focused($focusedContentId, equals: uniqueItemId)`)

## Key Concepts

### 1. @FocusState in SwiftUI
Each card has: `.focused($focusedContentId, equals: uniqueItemId)`

When you set `focusedContentId = "trending_0_1306368"`, SwiftUI automatically:
- Finds the view with matching binding
- Moves tvOS focus to that view
- Scrolls it into view if needed

### 2. prefersDefaultFocus Conflict
```swift
.focused($focusedContentId, equals: uniqueItemId)
.prefersDefaultFocus(shouldPullContentFocus && isFirstItem, in: focusNamespace)
```

When `shouldPullContentFocus = true`, the first item becomes the default focus, overriding any specific `focusedContentId` value. Solution: Don't set `shouldPullContentFocus = true` when restoring to a specific item.

### 3. Focus Tracking
```swift
.onChange(of: focusedContentId) { oldValue, newValue in
    if let newValue = newValue, newValue != oldValue {
        lastFocusedContentId = newValue
        lastFocusedItem = focusedItem
    }
}
```

Automatically tracks last focused position. When restoring, use:
1. `lastFocusedContentId` (preferred - more reliable)
2. `lastFocusedItem` (fallback - in case content changes)

## Applying to Other Pages

To implement this pattern on any content page:

### Step 1: Track Focus State
Ensure your view has:
```swift
@FocusState private var focusedContentId: String?
@State private var lastFocusedContentId: String?
@State private var lastFocusedItem: YourItemType?
@State private var lastContentResumeRequest = 0
```

### Step 2: Track Focus Changes
```swift
.onChange(of: focusedContentId) { oldValue, newValue in
    if let newValue = newValue, newValue != oldValue {
        lastFocusedContentId = newValue
        lastFocusedItem = currentItem // your current item
    }
}
```

### Step 3: Handle contentResumeFocusRequest
```swift
.onChange(of: navigationViewModel.contentResumeFocusRequest) { _, newValue in
    handleContentResumeRequest(newValue)
}

private func handleContentResumeRequest(_ request: Int) {
    guard request != lastContentResumeRequest else { return }
    lastContentResumeRequest = request

    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        if restoreNearestVisibleFocus() {
            return
        }
        // Fallback: focus first item
        focusFirstItem()
    }
}
```

### Step 4: Implement restoreNearestVisibleFocus()
```swift
@discardableResult
private func restoreNearestVisibleFocus() -> Bool {
    guard let targetId = lastFocusedContentId else { return false }

    // Find item by ID in your data source
    if let item = findItem(byId: targetId) {
        focusedContentId = targetId
        // Update other focus state as needed
        return true
    }

    return false
}
```

### Step 5: Bind Focus to Items
In your item view:
```swift
YourCardView()
    .focused($focusedContentId, equals: uniqueItemId)
    .prefersDefaultFocus(
        shouldPullContentFocus && isFirstItem,
        in: focusNamespace
    )
```

**Important**: When restoring focus, DON'T set `shouldPullContentFocus = true` or you'll focus the first item instead.

## Testing Checklist

- [ ] Navigate to content page
- [ ] Scroll down to row 4-5
- [ ] Press left to open sidebar
- [ ] Press right to return to content
- [ ] Verify focus returns to the item you were viewing (not first item)
- [ ] Test with different rows (first row, middle rows, last row)
- [ ] Test with different pages (Home, Favorites, Movies, etc.)
- [ ] Test when content changes (items added/removed)
- [ ] Verify fallback to first item works when last focused item not found

## Common Pitfalls

1. **Setting shouldPullContentFocus = true when restoring**
   - This makes first item default focus
   - Only use when you WANT to focus first item

2. **Clearing sidebar focus before updating focusedContentId**
   - tvOS won't know where to move focus
   - Always update focusedContentId FIRST

3. **Using contentFocus anchor for specific items**
   - Anchor is for general content area focus
   - Use focusedContentId for specific cards

4. **Not adding delay in handleContentResumeRequest**
   - Sidebar needs time to lose focus first
   - 0.1s delay ensures proper focus transition

5. **Mode restrictions**
   - Don't limit to specific modes unless necessary
   - Handle all modes for consistent UX

## Debugging

Add logging to track focus flow:
```swift
print("[MOVE FOCUS] contentResumeFocusRequest -> \(request)")
print("[MOVE FOCUS] lastFocusedContentId=\(lastFocusedContentId ?? "nil")")
print("[MOVE FOCUS] Restored focus to \(focusedContentId ?? "nil")")
```

Expected log sequence:
```
[MOVE FOCUS] 🧭 Right arrow pressed from sidebar
[MOVE FOCUS] 🧭 contentResumeFocusRequest -> 1
[MOVE FOCUS] 🔄 handleContentResumeRequest - lastFocusedContentId=section_5_item3
[MOVE FOCUS] 🎯 setFocus: Setting focus to item (id: section_5_item3)
[MOVE FOCUS] ✅ Successfully restored to nearest visible item
[MOVE FOCUS] 🧭 Sidebar focus cleared
```

If focus is lost, check:
- Is `shouldPullContentFocus` being set to true?
- Is `lastFocusedContentId` nil or invalid?
- Is timing correct (focusedContentId set before sidebar cleared)?
- Are cards using `.focused($focusedContentId, equals: uniqueItemId)`?
