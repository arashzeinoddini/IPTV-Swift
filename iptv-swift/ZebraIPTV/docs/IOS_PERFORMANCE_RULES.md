# iOS Performance Rules

**MANDATORY RULES - ALL AGENTS MUST FOLLOW**

These rules are non-negotiable for maintaining 60 FPS smooth scrolling in the iOS app. Any code that violates these rules will cause UI lag and must be rejected.

---

## ⚠️ CRITICAL: Main Thread Rules

### Rule 1: Main Thread is ONLY for UI
**The main thread is EXCLUSIVELY for:**
- ✅ UI rendering and layout
- ✅ User interaction handling
- ✅ SwiftUI view updates
- ✅ Animation

**NEVER on main thread:**
- ❌ Network requests
- ❌ File I/O operations
- ❌ Image processing
- ❌ Data parsing/serialization
- ❌ Heavy computations
- ❌ Database operations
- ❌ UserDefaults synchronization
- ❌ DI initialization

### Rule 2: Use Background Threads
**All heavy operations MUST run on background threads:**

```swift
// ✅ CORRECT - Background thread
DispatchQueue.global(qos: .userInitiated).async {
    // Heavy operation here
}

// ❌ WRONG - Main thread (causes lag)
func someFunction() {
    heavyOperation() // This blocks UI!
}
```

### Rule 3: Image Loading Must Be Async
**Image loading configuration:**

```swift
// ✅ CORRECT
KFImage.url(url)
    .backgroundDecode()  // MANDATORY
    .callbackQueue(.dispatch(.global(qos: .userInitiated)))  // MANDATORY
    .fade(duration: 0.1)  // Max 0.1s
    .onSuccess { result in
        // Quick updates only
    }

// ❌ WRONG - Blocks main thread
KFImage.url(url)
    .loadDiskFileSynchronously()  // NEVER USE THIS
    .resizable()
```

---

## 🎨 Rendering Rules

### Rule 4: GPU Acceleration for Scrollable Items
**ALL items in scrollable lists MUST use `.drawingGroup()`:**

```swift
// ✅ CORRECT - GPU accelerated
struct CardView: View {
    var body: some View {
        VStack {
            // Card content
        }
        .drawingGroup()  // MANDATORY for list items
    }
}

// ❌ WRONG - CPU rendering every frame
struct CardView: View {
    var body: some View {
        VStack {
            // Card content
        }
        // Missing .drawingGroup() = LAG
    }
}
```

### Rule 5: LazyHStack/LazyVStack for Lists
**Use Lazy containers for horizontal/vertical scrolling:**

```swift
// ✅ CORRECT
ScrollView(.horizontal) {
    LazyHStack(spacing: 12) {
        ForEach(items) { item in
            ItemView(item: item)
                .id("item-\(item.id)")  // Explicit IDs
        }
    }
}

// ❌ WRONG - Renders all items upfront
ScrollView(.horizontal) {
    HStack(spacing: 12) {  // Not lazy = poor performance
        ForEach(items) { item in
            ItemView(item: item)
        }
    }
}
```

### Rule 6: No ProgressView in Placeholders
**ProgressView causes animation overhead during loading:**

```swift
// ✅ CORRECT - Static placeholder
.placeholder {
    Rectangle()
        .fill(Color.gray)
}

// ❌ WRONG - Animated progress = lag
.placeholder {
    ProgressView()  // Animates = GPU overhead
}
```

---

## 📸 Image Optimization Rules

### Rule 7: Downsampling is Mandatory
**ALL images MUST be downsampled:**

```swift
// ✅ CORRECT
.setProcessor(DownsamplingImageProcessor(size: CGSize(width: 400, height: 600)))

// ❌ WRONG - Full resolution image in memory
KFImage.url(url)
    .resizable()  // No downsampling = memory issues
```

### Rule 8: Fixed Image Sizes
**Use `.frame()` instead of `.scaledToFill()`:**

```swift
// ✅ CORRECT - Fixed size, no recalculation
.frame(width: 140, height: 200)
.clipped()

// ❌ WRONG - Recalculates on every frame
.scaledToFill()
.frame(width: 140, height: 200)
```

---

## 🔧 ViewModifier Rules

### Rule 9: Offload ViewModel Operations
**Heavy ViewModel operations on background thread:**

```swift
// ✅ CORRECT
.onAppear {
    DispatchQueue.global(qos: .utility).async {
        viewModel.onItemAppeared(index: index)
    }
}

// ❌ WRONG - Blocks scroll
.onAppear {
    viewModel.onItemAppeared(index: index)  // Synchronous!
}
```

### Rule 10: Minimal Shimmer Effects
**Shimmer must be lightweight:**

```swift
// ✅ CORRECT - Simple gradient, no blur
LinearGradient(colors: [.clear, .white.opacity(0.3), .clear])
    .frame(width: geometry.size.width * 0.3)
    .allowsHitTesting(false)  // MANDATORY

// ❌ WRONG - Complex multi-layer shimmer
ZStack {
    LinearGradient(...).blur(radius: 20)  // Too heavy
    LinearGradient(...).blur(radius: 15)
    LinearGradient(...).blur(radius: 10)
}
```

---

## 📊 Monitoring Rules

### Rule 11: UI Thread Monitoring Must Be Active
**In DEBUG builds, monitoring is mandatory:**

```swift
#if DEBUG
UIThreadMonitor.shared.startMonitoring()
#endif
```

**Any blocking > 16.67ms will be logged:**
```
⚠️ MAIN THREAD BLOCKED: 45.23ms | Dropped 2 frames
```

### Rule 12: No Blocking Operations in Init
**App initialization must be async:**

```swift
// ✅ CORRECT
init() {
    DispatchQueue.global(qos: .userInitiated).async {
        DIHelper.shared.initialize()
        ImageCacheManager.shared.configure()
    }
}

// ❌ WRONG - Blocks app launch
init() {
    DIHelper.shared.initialize()  // Synchronous = slow launch
}
```

---

## 🚀 Scroll Performance Checklist

Before submitting ANY iOS code, verify:

- [ ] No synchronous operations on main thread
- [ ] All images use `.backgroundDecode()`
- [ ] All images use `DownsamplingImageProcessor`
- [ ] All list items use `.drawingGroup()`
- [ ] All horizontal lists use `LazyHStack`
- [ ] All vertical lists use `LazyVStack`
- [ ] No `ProgressView` in image placeholders
- [ ] No `.scaledToFill()` with dynamic sizing
- [ ] ViewModel operations are async
- [ ] Shimmer effects are minimal
- [ ] UI thread monitoring is active (DEBUG)
- [ ] Build succeeds with zero warnings

---

## 🔍 How to Test

Run the app and monitor Xcode console:

1. **✅ Success:** No blocking messages during scroll
2. **⚠️ Warning:** Occasional blocking < 30ms
3. **❌ Failure:** Frequent blocking > 30ms or severe blocking > 50ms

**If you see blocking, check:**
- Stack traces in console
- What operation is blocking
- Move it to background thread

---

## 📝 Code Review Requirements

**Before approving any iOS PR:**

1. Run UIThreadMonitor and verify no blocking
2. Test scrolling with 20+ items
3. Check memory usage (should be < 150MB)
4. Verify 60 FPS with Xcode Instruments
5. No force unwrapping or force casts in Swift code

---

## 🎯 Performance Targets

| Metric | Target | Maximum |
|---|---|---|
| Main thread blocking | 0ms | 16ms |
| Scroll FPS | 60 FPS | 50 FPS |
| Image load time | < 100ms | 200ms |
| Memory per image | < 1MB | 2MB |
| App launch time | < 1s | 2s |
| Total memory | < 150MB | 250MB |

**Any code that violates these targets must be refactored before merge.**

---

## ⚡ Emergency Performance Fix

If users report lag:

1. Enable UIThreadMonitor (already enabled in DEBUG)
2. Scroll and collect logs
3. Find blocking operations in stack traces
4. Move to background thread
5. Add `.drawingGroup()` if missing
6. Verify with monitoring

---

**Last Updated:** 2025-11-02
**Status:** MANDATORY FOR ALL iOS CODE
**Violations:** Code review rejection + refactor required
