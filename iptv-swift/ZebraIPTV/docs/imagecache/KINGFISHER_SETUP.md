# Kingfisher Setup for iOS 🦅

## Quick Setup (2 minutes)

### Step 1: Add Kingfisher via Swift Package Manager

1. **Open Xcode**
   ```bash
   open iosApp/iosApp.xcodeproj
   ```

2. **Add Package Dependency**
   - File → Add Package Dependencies...
   - Or click **+** in Project Navigator → Package Dependencies section

3. **Enter Kingfisher URL**
   ```
   https://github.com/onevcat/Kingfisher.git
   ```

4. **Version**
   - Dependency Rule: **Up to Next Major Version**
   - Version: **7.10.0**
   - Click **Add Package**

5. **Add to Target**
   - Check **iosApp** target
   - Click **Add Package**

### Step 2: Verify Installation

Once added, you'll see **Kingfisher** in:
- Project Navigator → Package Dependencies → Kingfisher

### Step 3: Build & Run

That's it! The iOS app now uses Kingfisher for smart image caching! 🎉

---

## What You Get

### **Multi-Layer Caching (Automatic)**

```
Layer 1: Memory Cache
├── Size: 50MB
├── Access Time: < 1ms (instant!)
├── Stores: ~50-100 recently viewed images
└── Cleared when: App terminates, memory pressure

Layer 2: Disk Cache
├── Size: 300MB
├── Access Time: 10-50ms (very fast)
├── Stores: ~500-1000 images
└── Cleared when: Manual, or after 14-30 days

Layer 3: Network
├── Downloads from server
├── Saves to both caches
└── Only happens for new/uncached images
```

### **Smart Features Enabled**

✅ **Automatic Caching**
- First view: Downloads from server
- Subsequent views: Instant from cache

✅ **Image Downsampling**
- Large images downscaled appropriately
- Saves memory and improves performance

✅ **Smooth Transitions**
- Fade-in animations (0.2-0.3s)
- No jarring "pop-in" effect

✅ **Aggressive Slider Caching**
- Slider images cached for 30 days (vs 14 for others)
- Kept in memory for 10 minutes (vs 5 for others)
- Why? Slider auto-scrolls every 3s, needs to be instant!

✅ **Failure Handling**
- Fallback placeholder on error
- Retry logic built-in

✅ **Thread Safety**
- All operations thread-safe
- No race conditions

---

## Configuration

Default config (optimized for ZebraIPTV):

```swift
Memory Cache: 50MB
Disk Cache: 300MB
Expiration: 14 days (slider: 30 days)
Prefetching: Enabled
WiFi-only prefetch: Yes
```

To change config, edit `ImageCacheConfig` in the KMP module.

---

## Troubleshooting

### "Cannot find 'Kingfisher' in scope"

**Solution**: Make sure package is added:
1. Xcode → File → Add Package Dependencies
2. Add Kingfisher URL
3. Clean build folder (Cmd + Shift + K)
4. Rebuild

### "Package resolution failed"

**Solution**: 
1. Xcode → File → Packages → Reset Package Caches
2. Try adding package again

---

## Next Steps

After adding Kingfisher:
1. Build iOS framework: `./gradlew :shared:linkDebugFrameworkIosSimulatorArm64`
2. Build iOS app: Press **Cmd + R** in Xcode
3. Test the app - images should load MUCH faster on subsequent launches! 🚀

---

**Created**: 2025-10-29
