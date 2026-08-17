# Pagination Debugging Guide 🔍

## Issue: Next Page Not Fetching

You mentioned `next_url` is returning a value but pagination isn't working. I've added debug logging to help diagnose!

---

## 🐛 Debug Logs Added

### **What to Look For**

When you run the iOS app, open Xcode console and look for these logs:

### **1. Initial Load**
```
✅ Initial home widgets loaded:
  - Widgets count: 10
  - Has more: true
  - Next URL: /api-v2/widgets/android-personal-home-page?page=2
```

**What to check:**
- ✅ `Has more: true` ← Should be true if there's a next page
- ✅ `Next URL: <some url>` ← Should not be null
- ❌ `Next URL: null` ← Problem! API not returning next_url

---

### **2. Scrolling (onItemAppeared)**

As you scroll, you'll see logs for each item:

```
🔍 Pagination Debug:
  - Current index: 7
  - Total items: 10
  - Threshold: 5 (trigger at 5 items from end)
  - Has more: true
  - Next URL: /api-v2/widgets/android-personal-home-page?page=2
  - Should prefetch: true
```

**What to check:**
- ✅ Index increases as you scroll (0, 1, 2, 3...)
- ✅ `Should prefetch: true` when index >= threshold
- ✅ Threshold should be `totalItems - 5` (e.g., 10 - 5 = 5)

---

### **3. Loading Next Page**

When pagination triggers:

```
📄 LoadMoreWidgets called:
  - nextPageUrl: /api-v2/widgets/android-personal-home-page?page=2
  - hasMore: true
  - isLoadingMore: false
  - Current widgets count: 10

🚀 Starting to load next page from: /api-v2/widgets/android-personal-home-page?page=2

✅ Loaded next page successfully:
  - New widgets: 10
  - Total widgets: 20
  - Next hasMore: true
  - Next URL: /api-v2/widgets/android-personal-home-page?page=3
```

**What to check:**
- ✅ `LoadMoreWidgets called` ← Function should be called
- ✅ `Starting to load next page` ← Network request initiated
- ✅ `Loaded next page successfully` ← Response received
- ✅ Total widgets increases (10 → 20 → 30...)

---

## 🎯 Common Issues & Solutions

### **Issue 1: nextPageUrl is null**

**Logs you'll see:**
```
✅ Initial home widgets loaded:
  - Next URL: null  ← Problem!
  - Has more: false
```

**Cause:** API response doesn't include `meta.nextUrl`

**Check:**
```kotlin
// In your API response, check if meta.nextUrl exists
{
  "data": [...],
  "meta": {
    "nextUrl": "/api-v2/widgets/...?page=2",  ← Should exist
    "hasMore": true
  }
}
```

**Solution:** Verify API response structure. The mapper expects:
```kotlin
response.meta.nextUrl  // Must exist
response.meta.hasMore  // Must be true
```

---

### **Issue 2: hasMore is false**

**Logs you'll see:**
```
🔍 Pagination: hasMore=false, skipping prefetch
```

**Cause:** API says there's no more content

**Check:**
```json
{
  "meta": {
    "hasMore": false,  ← API says no more pages
    "nextUrl": null
  }
}
```

**This is CORRECT** if there's truly no more content.

---

### **Issue 3: Threshold never reached**

**Logs you'll see:**
```
🔍 Pagination Debug:
  - Current index: 0
  - Total items: 10
  - Threshold: 5
  - Should prefetch: false  ← Never becomes true
```

**Cause:** User not scrolling far enough

**Solution:** Scroll down! Pagination triggers at index 5 (when 5 items from end).

---

### **Issue 4: onItemAppeared not called**

**Logs you'll see:**
```
(No pagination logs at all when scrolling)
```

**Cause:** SwiftUI not calling `.onAppear` 

**Check:** Make sure HomeView has:
```swift
.onAppear {
    viewModel.onItemAppeared(index: Int32(index))
}
```

**Solution:** Already in place! Should work.

---

### **Issue 5: API request failing**

**Logs you'll see:**
```
🚀 Starting to load next page from: /api-v2/widgets/...?page=2
❌ Failed to load more: Network error
```

**Cause:** Network request failed

**Check:**
- Is the URL correct? (Should be full URL or relative path)
- Is the server responding?
- Check network connectivity

---

## 🔍 How to Debug

### **Step 1: Run the iOS app in Xcode**

1. Open Xcode
2. Run the app (Cmd + R)
3. **Open Debug Console** (Cmd + Shift + Y)

### **Step 2: Watch the logs**

Look for these logs in order:

```
1️⃣ App launches:
   ✅ Initial home widgets loaded:
      - Widgets count: X
      - Has more: true/false
      - Next URL: <url or null>

2️⃣ User scrolls:
   🔍 Pagination Debug:
      - Current index: X
      - Should prefetch: true/false

3️⃣ Pagination triggers:
   📄 LoadMoreWidgets called:
   🚀 Starting to load next page
   ✅ Loaded next page successfully
```

### **Step 3: Identify the problem**

Based on the logs, you'll see exactly where it's failing:

| Log Missing | Problem | Solution |
|-------------|---------|----------|
| ✅ Never shows | `hasMore = false` | Check API response |
| Next URL is null | API not returning `next_url` | Fix API response structure |
| Should prefetch: false | Not scrolling far enough | Scroll more |
| LoadMoreWidgets never called | Logic issue | Check threshold calculation |
| Network request fails | API error | Check server/URL |

---

## 📊 Expected Log Flow

### **Normal Working Pagination:**

```
// App opens
✅ Initial home widgets loaded:
  - Widgets count: 10
  - Has more: true
  - Next URL: /api-v2/widgets/android-personal-home-page?page=2

// User scrolls to index 5
🔍 Pagination Debug:
  - Current index: 5
  - Total items: 10
  - Threshold: 5
  - Should prefetch: true  ← TRIGGER!

📄 LoadMoreWidgets called:
  - nextPageUrl: /api-v2/widgets/android-personal-home-page?page=2
  - hasMore: true
  - isLoadingMore: false
  - Current widgets count: 10

🚀 Starting to load next page from: /api-v2/widgets/android-personal-home-page?page=2

✅ Loaded next page successfully:
  - New widgets: 10
  - Total widgets: 20
  - Next hasMore: true
  - Next URL: /api-v2/widgets/android-personal-home-page?page=3

// User continues scrolling to index 15
🔍 Pagination Debug:
  - Current index: 15
  - Total items: 20
  - Threshold: 15
  - Should prefetch: true  ← TRIGGER AGAIN!

📄 LoadMoreWidgets called: (page 3)
...
```

---

## 🎯 Most Likely Issues

### **1. API Response Structure**

Check if your API returns this structure:

```json
{
  "data": [
    { "type": "mainSlider", ... },
    { "type": "carousel", ... }
  ],
  "meta": {
    "hasMore": true,           ← Must exist
    "nextUrl": "/widgets?page=2",  ← Must exist if hasMore=true
    "currentPage": 1,
    "totalPages": 5
  }
}
```

**If meta.nextUrl is missing**, pagination won't work!

### **2. Relative vs Absolute URL**

Check what `nextUrl` contains:

```kotlin
// Relative URL (good)
nextUrl = "/api-v2/widgets/android-personal-home-page?page=2"

// Absolute URL (also good)
nextUrl = "https://zebraiptv.ir/api-v2/widgets/android-personal-home-page?page=2"

// Just params (BAD - won't work)
nextUrl = "?page=2"  // ❌ Missing base path!
```

The API implementation should handle both:

```kotlin
override suspend fun getHomeWidgets(url: String?): Result<ApiResponse<List<Widget>>> =
    safeNetworkCall {
        val requestUrl = url ?: HOME_ENDPOINT
        httpClient.get(requestUrl).body<ApiResponse<List<Widget>>>()
    }
```

---

## 🔧 Quick Fixes

### **Fix 1: If nextUrl is null**

Check your API response. The mapper expects:

```kotlin
// HomeMapper.kt
fun ApiResponse<List<Widget>>.toDomain(): HomeData {
    return HomeData(
        widgets = this.data,
        hasMore = this.meta.hasMore,
        nextPageUrl = this.meta.nextUrl  ← Must exist in response
    )
}
```

### **Fix 2: If hasMore is false**

API is telling us there's no more content. Verify:

```json
{
  "meta": {
    "hasMore": false,  ← Check this value
    "nextUrl": null
  }
}
```

### **Fix 3: If threshold calculation wrong**

Already fixed! Was:
```kotlin
val threshold = maxOf(prefetchThreshold, totalItems - prefetchThreshold)  // ❌ Wrong
```

Now:
```kotlin
val threshold = totalItems - prefetchThreshold  // ✅ Correct
```

---

## 🚀 How to Test

### **Test Pagination:**

1. **Run iOS app** (Cmd + R)
2. **Open Debug Console** (Cmd + Shift + Y in Xcode)
3. **Watch logs** as app loads
4. **Scroll down** slowly
5. **Watch for pagination trigger** at index ~5

### **Expected Behavior:**

```
Widgets loaded: 10 items
Scroll to item 5 → Pagination triggers
Loading indicator shows
New widgets load: Total now 20 items
Scroll to item 15 → Pagination triggers again
New widgets load: Total now 30 items
...continues until hasMore = false
```

---

## 📝 Next Steps

1. **Run the app** and check debug console
2. **Find which log is missing** (tells you where it's failing)
3. **Report back** what you see:
   - What's the `nextUrl` value?
   - What's the `hasMore` value?
   - At what index does it stop triggering?
   - Any error messages?

Then I can pinpoint the exact issue and fix it! 🎯

---

**Debug logs are now active in the iOS framework!** 

Run the app and let me know what the console shows! 🔍
