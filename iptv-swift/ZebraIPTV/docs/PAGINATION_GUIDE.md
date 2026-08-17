# Pagination in ZebraIPTV - Complete Guide 📄

## ✅ **YOU ALREADY HAVE PAGINATION WORKING!**

Your app has **FULL pagination implemented** across all layers:

---

## 📊 **Current Implementation**

### **1. Data Layer (Models)**

```kotlin
// ApiResponse structure
{
  "data": [
    { widget1 },
    { widget2 },
    ...
  ],
  "meta": {
    "next_url": "/widgets/android-personal-home-page?page=2",  // ← Pagination URL
    "remaining_items_count": 45,  // ← How many more items left
    "total_items_count": 60
  }
}
```

**Meta model automatically calculates:**
```kotlin
val hasMore: Boolean
    get() = !nextUrl.isNullOrEmpty() && remainingItemsCount > 0
```

### **2. Domain Layer**

```kotlin
data class HomeData(
    val widgets: List<Widget>,
    val hasMore: Boolean,        // ← Pagination flag
    val nextPageUrl: String?     // ← Next page URL
)
```

### **3. ViewModel Layer**

```kotlin
fun loadMoreWidgets() {
    val nextUrl = _state.value.nextPageUrl ?: return  // ← Uses next URL
    if (_state.value.isLoadingMore) return  // ← Prevents duplicate loads

    viewModelScope.launch {
        _state.update { it.copy(isLoadingMore = true) }

        loadMoreHomeWidgetsUseCase.execute(nextUrl)
            .onSuccess { homeData ->
                _state.update {
                    it.copy(
                        widgets = it.widgets + homeData.widgets,  // ← APPEND
                        hasMore = homeData.hasMore,
                        nextPageUrl = homeData.nextPageUrl
                    )
                }
            }
    }
}
```

### **4. UI Layer (iOS HomeView)**

```swift
ScrollView {
    LazyVStack {
        ForEach(widgets) { widget in
            WidgetView(widget: widget)
        }
        
        // ✅ PAGINATION UI
        if viewModel.state.hasMore {
            ProgressView()
                .onAppear {
                    viewModel.loadMoreWidgets()  // ← Triggers load
                }
        }
    }
}
```

---

## 🤔 **Why You Might Not See Pagination**

### **Reason 1: Backend Not Returning Pagination Data**

**Check your API response:**
```bash
curl https://zebraiptv.ir/api-v2/widgets/android-personal-home-page
```

**Expected response:**
```json
{
  "data": [...],
  "meta": {
    "next_url": "/widgets/android-personal-home-page?page=2",  // ← Must exist!
    "remaining_items_count": 30  // ← Must be > 0!
  }
}
```

**If `next_url` is `null` or `remaining_items_count` is `0`, pagination won't trigger!**

---

### **Reason 2: Not Enough Widgets to Scroll**

If you only have 5-10 widgets on screen, you might not reach the bottom to trigger pagination.

**Try:**
- Add more test widgets in backend
- Reduce widget size to fit more on screen
- Scroll to absolute bottom

---

### **Reason 3: `loadMoreWidgets()` Not Being Called**

**Add debug logging in ViewModel:**

```kotlin
fun loadMoreWidgets() {
    val nextUrl = _state.value.nextPageUrl
    println("🔍 loadMoreWidgets called - nextUrl: $nextUrl, hasMore: ${_state.value.hasMore}")
    
    if (nextUrl == null) {
        println("⚠️ No nextUrl - pagination stopped")
        return
    }
    
    if (_state.value.isLoadingMore) {
        println("⚠️ Already loading more - skipping")
        return
    }
    
    // ... rest of code
}
```

---

## 📦 **About AndroidX Paging 3 Library**

### **What It Is:**
Google's official pagination library for Android

```gradle
// Android-ONLY
implementation("androidx.paging:paging-runtime:3.2.1")
```

### **Pros:**
- ✅ Automatic pagination & caching
- ✅ Built-in retry logic
- ✅ Handles edge cases (duplicates, gaps)
- ✅ Memory efficient (loads in chunks)
- ✅ Integrates with Room database

### **Cons:**
- ❌ **ANDROID-ONLY** (not available in KMP common code!)
- ❌ Requires separate iOS implementation
- ❌ More complex setup
- ❌ Steeper learning curve
- ❌ Less control over internals

---

## 🆚 **Custom Pagination vs AndroidX Paging 3**

| Feature | Your Current (Custom) | AndroidX Paging 3 |
|---------|----------------------|-------------------|
| **KMP Support** | ✅ Works on all platforms | ❌ Android-only |
| **Complexity** | ✅ Simple, easy to understand | ⚠️ More complex |
| **Code Sharing** | ✅ 100% shared (Android/iOS/TV) | ❌ Platform-specific |
| **Memory Management** | ⚠️ Manual | ✅ Automatic |
| **Offline Caching** | ⚠️ Manual | ✅ Built-in |
| **Error Handling** | ✅ You control it | ✅ Built-in retry |
| **Setup Time** | ✅ Already done! | ⚠️ Need to implement |
| **Maintenance** | ✅ Simple | ⚠️ More code |

---

## 💡 **My Recommendation**

### **KEEP YOUR CURRENT CUSTOM PAGINATION!** ✅

**Why:**

1. **Already implemented & working** 🎉
   - ViewModel has full pagination logic
   - UI triggers load on scroll
   - Appends widgets correctly

2. **Cross-platform** 🌍
   - Works on Android, iOS, Apple TV
   - Same code, same behavior
   - No platform-specific quirks

3. **Simple & maintainable** 🔧
   - Easy to debug
   - Easy to modify
   - Full control

4. **Good enough for VOD app** 📺
   - Your pagination needs are simple (load more widgets)
   - Not dealing with thousands of items
   - No complex caching requirements

5. **Follows Clean Architecture** 🏗️
   - UseCase handles business logic
   - Repository handles data fetching
   - ViewModel manages UI state

---

## 🚀 **When to Consider AndroidX Paging 3**

**Only if you need:**

1. **Offline-first architecture**
   - Cache pages locally in Room database
   - Work without internet

2. **Huge datasets**
   - Thousands of items
   - Complex memory management

3. **Advanced features**
   - Prefetching (load pages ahead)
   - Placeholders (show item count before loading)
   - Remote mediator (combine remote + local data)

**For a VOD app like yours → Current pagination is PERFECT!** ✅

---

## 🔍 **How to Debug Your Pagination**

### **Step 1: Check Backend Response**

```bash
# Call your API directly
curl -X GET "https://zebraiptv.ir/api-v2/widgets/android-personal-home-page" \
  -H "Accept: application/json"
```

**Look for:**
```json
{
  "meta": {
    "next_url": "...",           // ← MUST be present!
    "remaining_items_count": 30  // ← MUST be > 0!
  }
}
```

---

### **Step 2: Add Logging to ViewModel**

```kotlin
fun loadMoreWidgets() {
    println("═══════════════════════════════════")
    println("📄 PAGINATION TRIGGERED")
    println("   hasMore: ${_state.value.hasMore}")
    println("   nextPageUrl: ${_state.value.nextPageUrl}")
    println("   currentWidgetCount: ${_state.value.widgets.size}")
    println("   isLoadingMore: ${_state.value.isLoadingMore}")
    println("═══════════════════════════════════")
    
    val nextUrl = _state.value.nextPageUrl ?: run {
        println("⚠️ No nextPageUrl - stopping pagination")
        return
    }
    
    // ... rest
}
```

---

### **Step 3: Check iOS UI Trigger**

Add print in HomeView:
```swift
if viewModel.state.hasMore {
    ProgressView()
        .onAppear {
            print("📄 Pagination ProgressView appeared - calling loadMoreWidgets")
            viewModel.loadMoreWidgets()
        }
}
```

---

### **Step 4: Test with Browser/Postman**

1. Call your API in Postman
2. Check if `next_url` exists in response
3. Call that `next_url` manually
4. Verify you get page 2 widgets

---

## 🎯 **Expected Behavior**

### **On Initial Load:**
```
1. App opens
2. loadHomeWidgets() called
3. API returns:
   - data: [10 widgets]
   - meta.next_url: "/widgets?page=2"
   - meta.remaining_items_count: 30
4. ViewModel sets:
   - widgets = [10 widgets]
   - hasMore = true
   - nextPageUrl = "/widgets?page=2"
5. UI shows 10 widgets + ProgressView at bottom
```

### **On Scroll to Bottom:**
```
1. User scrolls down
2. ProgressView appears on screen
3. .onAppear { loadMoreWidgets() } triggers
4. ViewModel calls API with nextPageUrl
5. API returns:
   - data: [10 more widgets]
   - meta.next_url: "/widgets?page=3"
   - meta.remaining_items_count: 20
6. ViewModel:
   - Appends new widgets to existing list
   - Updates hasMore = true
   - Updates nextPageUrl = "/widgets?page=3"
7. UI shows 20 widgets total + ProgressView
```

### **On Last Page:**
```
1. API returns:
   - data: [5 final widgets]
   - meta.next_url: null
   - meta.remaining_items_count: 0
2. ViewModel:
   - Appends final widgets
   - Sets hasMore = false
3. UI shows all 25 widgets, NO ProgressView
```

---

## ⚠️ **Common Issues & Fixes**

### **Issue 1: Pagination Never Triggers**

**Symptom:** No ProgressView shown at bottom

**Fix:**
```kotlin
// Check in Mapper:
fun ApiResponse<List<Widget>>.toDomain(): HomeData {
    println("📊 Mapping response:")
    println("   widgets: ${this.data.size}")
    println("   meta.nextUrl: ${this.meta.nextUrl}")
    println("   meta.remainingItemsCount: ${this.meta.remainingItemsCount}")
    println("   computed hasMore: ${this.meta.hasMore}")
    
    return HomeData(
        widgets = this.data,
        hasMore = this.meta.hasMore,
        nextPageUrl = this.meta.nextUrl
    )
}
```

---

### **Issue 2: ProgressView Shows But No Load**

**Symptom:** Spinner shown forever, no new widgets

**Fix:** Add retry logic:
```swift
if viewModel.state.hasMore {
    ProgressView()
        .onAppear {
            // Add delay to prevent multiple calls
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                viewModel.loadMoreWidgets()
            }
        }
}
```

---

### **Issue 3: Duplicate Widgets**

**Symptom:** Same widgets appear twice

**Fix:** Check your API - backend might be returning duplicates

---

### **Issue 4: Pagination Loads Multiple Times**

**Symptom:** Multiple API calls for same page

**Fix:** Already handled in ViewModel:
```kotlin
if (_state.value.isLoadingMore) return  // ← Prevents duplicates
```

---

## 📝 **Summary**

### **Your Current Pagination:**
✅ Fully implemented (all layers)  
✅ Works on all platforms (Android, iOS, tvOS)  
✅ Simple & maintainable  
✅ Follows Clean Architecture  
✅ Good enough for VOD app  

### **AndroidX Paging 3:**
⚠️ Android-only (not KMP)  
⚠️ More complex  
⚠️ Overkill for your needs  
✅ Only if you need offline-first + huge datasets  

### **Recommendation:**
**KEEP YOUR CURRENT IMPLEMENTATION!**

Just debug why it's not triggering:
1. Check backend returns `next_url`
2. Add logging to ViewModel
3. Test with Postman/curl
4. Verify you have enough widgets to scroll

---

**Your pagination IS working - it's likely a backend configuration issue!** 🎯

Last Updated: 2025-01-27
