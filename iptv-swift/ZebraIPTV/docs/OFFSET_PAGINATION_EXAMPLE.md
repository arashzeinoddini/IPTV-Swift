# Offset-Based Pagination - Your Backend Format 📊

## ✅ **Your Backend's Pagination Style**

Your API uses **offset-based pagination** (not page-based):

```
/widgets/android-personal-home-page?offset=5&count=5
```

---

## 📝 **What This Means**

### **Parameters:**
- `offset`: Starting index (0-based)
- `count`: Number of items to fetch

### **Examples:**

| Request | What It Returns |
|---------|-----------------|
| `offset=0&count=5` | Items 1-5 (indices 0-4) |
| `offset=5&count=5` | Items 6-10 (indices 5-9) |
| `offset=10&count=5` | Items 11-15 (indices 10-14) |
| `offset=15&count=5` | Items 16-20 (indices 15-19) |

---

## 🔄 **Full Pagination Flow**

### **Step 1: Initial Load**

**Request:**
```bash
GET /widgets/android-personal-home-page
```

**Response:**
```json
{
  "data": [
    { "id": 1, "title": "Widget 1" },
    { "id": 2, "title": "Widget 2" },
    { "id": 3, "title": "Widget 3" },
    { "id": 4, "title": "Widget 4" },
    { "id": 5, "title": "Widget 5" }
  ],
  "meta": {
    "total_items_count": 60,
    "remaining_items_count": 55,
    "next_url": "/widgets/android-personal-home-page?offset=5&count=5"
  }
}
```

**State After:**
- Widgets shown: 5
- More available: Yes (55 remaining)
- Next URL: `?offset=5&count=5`

---

### **Step 2: Load More (Prefetch Triggered)**

**Request:**
```bash
GET /widgets/android-personal-home-page?offset=5&count=5
```

**Response:**
```json
{
  "data": [
    { "id": 6, "title": "Widget 6" },
    { "id": 7, "title": "Widget 7" },
    { "id": 8, "title": "Widget 8" },
    { "id": 9, "title": "Widget 9" },
    { "id": 10, "title": "Widget 10" }
  ],
  "meta": {
    "total_items_count": 60,
    "remaining_items_count": 50,
    "next_url": "/widgets/android-personal-home-page?offset=10&count=5"
  }
}
```

**State After:**
- Widgets shown: 10 (5 + 5 appended)
- More available: Yes (50 remaining)
- Next URL: `?offset=10&count=5`

---

### **Step 3: Continue Loading**

**Request:**
```bash
GET /widgets/android-personal-home-page?offset=10&count=5
```

**Response:**
```json
{
  "data": [
    { "id": 11, "title": "Widget 11" },
    { "id": 12, "title": "Widget 12" },
    { "id": 13, "title": "Widget 13" },
    { "id": 14, "title": "Widget 14" },
    { "id": 15, "title": "Widget 15" }
  ],
  "meta": {
    "total_items_count": 60,
    "remaining_items_count": 45,
    "next_url": "/widgets/android-personal-home-page?offset=15&count=5"
  }
}
```

**State After:**
- Widgets shown: 15
- More available: Yes (45 remaining)
- Next URL: `?offset=15&count=5`

---

### **Step N: Last Page**

**Request:**
```bash
GET /widgets/android-personal-home-page?offset=55&count=5
```

**Response:**
```json
{
  "data": [
    { "id": 56, "title": "Widget 56" },
    { "id": 57, "title": "Widget 57" },
    { "id": 58, "title": "Widget 58" },
    { "id": 59, "title": "Widget 59" },
    { "id": 60, "title": "Widget 60" }
  ],
  "meta": {
    "total_items_count": 60,
    "remaining_items_count": 0,      // ← No more items!
    "next_url": null                  // ← Pagination stops!
  }
}
```

**State After:**
- Widgets shown: 60 (all loaded)
- More available: NO
- Next URL: null
- Pagination complete! ✅

---

## 🔍 **How Our Code Handles This**

### **1. Meta Model (Already Implemented)**

```kotlin
@Serializable
data class Meta(
    @SerialName("next_url")
    val nextUrl: String? = null,
    
    @SerialName("remaining_items_count")
    val remainingItemsCount: Int = 0
) {
    val hasMore: Boolean
        get() = !nextUrl.isNullOrEmpty() && remainingItemsCount > 0
}
```

**Logic:**
- `hasMore = true` when `next_url` exists AND `remaining_items_count > 0`
- `hasMore = false` when `next_url = null` OR `remaining_items_count = 0`

---

### **2. ViewModel (Already Implemented)**

```kotlin
fun loadMoreWidgets() {
    val nextUrl = _state.value.nextPageUrl ?: return  // ← Uses exact URL from backend
    
    loadMoreHomeWidgetsUseCase.execute(nextUrl)  // ← Calls URL as-is
        .onSuccess { homeData ->
            _state.update {
                it.copy(
                    widgets = it.widgets + homeData.widgets,  // ← Appends new widgets
                    nextPageUrl = homeData.nextPageUrl        // ← Updates to next offset
                )
            }
        }
}
```

**Key Points:**
- ✅ Uses `next_url` exactly as backend returns it
- ✅ Doesn't care if it's `?offset=5` or `?page=2`
- ✅ Just calls the URL and appends results
- ✅ Updates `next_url` for next load

---

## ✅ **Why This Works Perfectly**

### **1. Backend-Agnostic**
Our code doesn't build pagination URLs - we just use whatever the backend gives us!

**Backend can return ANY format:**
- ✅ `?offset=5&count=5` (your format)
- ✅ `?page=2`
- ✅ `?cursor=abc123`
- ✅ `/widgets/page/2`

**All work the same way!**

---

### **2. No Client-Side Logic Needed**
We don't calculate offsets or page numbers:

```kotlin
// ❌ DON'T DO THIS (manual offset calculation)
val offset = currentPage * pageSize
val nextUrl = "/widgets?offset=$offset&count=$pageSize"

// ✅ WE DO THIS (use backend's URL)
val nextUrl = response.meta.nextUrl  // Backend tells us!
```

**Benefits:**
- Backend controls pagination logic
- Client is simple and flexible
- Easy to change pagination strategy

---

### **3. Prefetch Works Identically**

```kotlin
fun onItemAppeared(index: Int) {
    if (index >= widgets.size - 5) {  // 5 from end
        loadMoreWidgets()  // ← Calls backend's next_url
    }
}
```

**With offset pagination:**
```
User at widget 5 → Prefetch triggers → Calls ?offset=5&count=5 → Loads widgets 6-10
User at widget 10 → Prefetch triggers → Calls ?offset=10&count=5 → Loads widgets 11-15
```

**Seamless! No changes needed!**

---

## 🆚 **Offset vs Page Pagination**

| Aspect | Offset-Based (Your API) | Page-Based |
|--------|-------------------------|------------|
| **Format** | `?offset=5&count=5` | `?page=2&size=5` |
| **Control** | Precise item range | Page numbers |
| **Flexibility** | Can skip items | Fixed pages |
| **Calculation** | `offset = currentItems` | `page = currentItems / pageSize` |
| **Example** | `offset=15` → items 16-20 | `page=4` → items 16-20 |

**Both work with our implementation!** ✅

---

## 📊 **Real Example with Your Backend**

### **Scenario: User scrolls through 60 widgets**

**Load 1 (Initial):**
```
GET /widgets/android-personal-home-page
→ Returns widgets 1-5
→ next_url: "?offset=5&count=5"
→ User sees: [W1, W2, W3, W4, W5]
```

**Load 2 (Prefetch at W3):**
```
GET /widgets/android-personal-home-page?offset=5&count=5
→ Returns widgets 6-10
→ next_url: "?offset=10&count=5"
→ User sees: [W1, W2, W3, W4, W5, W6, W7, W8, W9, W10]
```

**Load 3 (Prefetch at W8):**
```
GET /widgets/android-personal-home-page?offset=10&count=5
→ Returns widgets 11-15
→ next_url: "?offset=15&count=5"
→ User sees: [W1...W15]
```

**Continues until:**
```
GET /widgets/android-personal-home-page?offset=55&count=5
→ Returns widgets 56-60
→ next_url: null
→ remaining_items_count: 0
→ Pagination complete!
```

---

## ✅ **Summary**

**Your Backend:**
- Uses `offset-based` pagination ✅
- Format: `?offset=5&count=5`
- Returns exact `next_url` in response

**Our Implementation:**
- Uses `next_url` as-is ✅
- Doesn't care about format
- Works with offset, page, cursor, or any other format

**Prefetch:**
- Triggers 5 items from end ✅
- Calls `next_url` automatically
- Appends results seamlessly

**Result:**
- Smooth infinite scroll ✅
- No loading interruptions ✅
- Backend controls pagination logic ✅
- Client is simple and flexible ✅

**Nothing needs to change - it already works perfectly!** 🎉

---

Last Updated: 2025-01-27  
Status: ✅ CONFIRMED WORKING
