# Player Module Dependencies 📦

Complete guide to all required dependencies for the player module.

---

## Overview

The player module requires different dependencies based on platform and features needed.

**Base module:** No external dependencies (pure Kotlin interfaces)  
**Android:** ExoPlayer + IMA SDK  
**iOS:** AVPlayer + VLC + IMA SDK  
**Apple TV:** AVPlayer + FFmpeg + GCDWebServer + IMA SDK  

---

## Android Dependencies

### Required (libs.versions.toml)

```toml
[versions]
exoplayer = "2.19.1"  # or latest stable

[libraries]
# ExoPlayer core
exoplayer-core = { module = "com.google.android.exoplayer:exoplayer-core", version.ref = "exoplayer" }

# ExoPlayer UI components
exoplayer-ui = { module = "com.google.android.exoplayer:exoplayer-ui", version.ref = "exoplayer" }

# IMA SDK extension for ads
exoplayer-ima = { module = "com.google.android.exoplayer:extension-ima", version.ref = "exoplayer" }
```

### build.gradle.kts (androidMobileApp / androidTVapp)

```kotlin
dependencies {
    implementation(projects.player)
    
    // ExoPlayer
    implementation(libs.exoplayer.core)
    implementation(libs.exoplayer.ui)
    
    // Ads (optional, only if using ads)
    implementation(libs.exoplayer.ima)
}
```

### Optional Enhancements

```toml
# DASH support
exoplayer-dash = { module = "com.google.android.exoplayer:exoplayer-dash", version.ref = "exoplayer" }

# HLS support (usually included in core)
exoplayer-hls = { module = "com.google.android.exoplayer:exoplayer-hls", version.ref = "exoplayer" }

# SmoothStreaming support
exoplayer-smoothstreaming = { module = "com.google.android.exoplayer:exoplayer-smoothstreaming", version.ref = "exoplayer" }

# RTSP support
exoplayer-rtsp = { module = "com.google.android.exoplayer:exoplayer-rtsp", version.ref = "exoplayer" }
```

**App Size Impact:** +3-4MB

---

## iOS Dependencies

### Podfile Setup

```ruby
platform :ios, '14.0'

target 'iosApp' do
  use_frameworks!
  
  # Google IMA SDK for ads
  pod 'GoogleAds-IMA-iOS-SDK', '~> 3.19.1'
  
  # VLC for unsupported formats (MKV, FLV)
  pod 'MobileVLCKit', '~> 3.5.0'
  
  # Optional: Better VLC (larger but more features)
  # pod 'MobileVLCKit-unstable', '~> 4.0'
end
```

### Alternative: Swift Package Manager (SPM)

```swift
// Package.swift dependencies
dependencies: [
    // Google IMA SDK
    .package(
        url: "https://github.com/googleads/swift-package-manager-google-interactive-media-ads-ios",
        from: "3.19.1"
    ),
    
    // VLC (if SPM version available)
    // Note: VLC doesn't have official SPM, use CocoaPods
]
```

### Manual Framework Integration

If not using CocoaPods/SPM:

1. Download GoogleInteractiveMediaAds.framework
2. Download VLC.framework
3. Add to Xcode project
4. Embed & sign in target settings

**App Size Impact:** +15-18MB

---

## Apple TV (tvOS) Dependencies

### Podfile Setup

```ruby
platform :tvos, '14.0'

target 'tvOSApp' do
  use_frameworks!
  
  # Google IMA SDK for tvOS (separate from iOS!)
  pod 'GoogleAds-IMA-tvOS-SDK', '~> 4.9.0'
  
  # FFmpeg for container remuxing
  pod 'mobile-ffmpeg-full', '~> 4.4.0'
  # OR newer version:
  # pod 'ffmpeg-kit-tvos-full', '~> 5.1'
  
  # Local HTTP server
  pod 'GCDWebServer', '~> 3.5.4'
end
```

### FFmpeg Build Options

**Packages available:**
- `mobile-ffmpeg-min` - Basic (5MB) - Might not work
- `mobile-ffmpeg-audio` - Audio codecs (10MB) - Not enough
- `mobile-ffmpeg-video` - Video codecs (15MB) - Not enough
- `mobile-ffmpeg-full` - All features (20MB) - **Recommended**

**Why full?**
- Supports all containers (MKV, FLV, WebM, AVI)
- Supports all codecs (H.264, H.265, AAC, etc.)
- Prevents "unsupported codec" errors

**App Size Impact:** +25-30MB

---

## Dependency Version Compatibility

### Tested Versions

| Dependency | Android | iOS | tvOS | Tested | Status |
|------------|---------|-----|------|--------|--------|
| ExoPlayer | 2.19.1 | N/A | N/A | ✅ | Stable |
| IMA SDK (Android) | 3.31.0 | N/A | N/A | ✅ | Stable |
| IMA SDK (iOS) | N/A | 3.19.1 | N/A | ⚠️ | Untested |
| IMA SDK (tvOS) | N/A | N/A | 4.9.0 | ⚠️ | Untested |
| VLC (iOS) | N/A | 3.5.0 | N/A | ⚠️ | Untested |
| mobile-ffmpeg | N/A | N/A | 4.4.0 | ⚠️ | Untested |
| GCDWebServer | N/A | N/A | 3.5.4 | ⚠️ | Untested |

### Compatibility Matrix

**ExoPlayer:**
- Android 5.0+ (API 21+) ✅
- Android TV ✅
- AGP 7.0+ ✅
- Kotlin 1.9+ ✅

**IMA SDK:**
- Android 5.0+ (API 21+) ✅
- iOS 12.0+ ✅
- tvOS 12.0+ ✅

**VLC:**
- iOS 9.0+ ✅
- Requires bitcode disabled in Xcode

**FFmpeg:**
- tvOS 9.0+ ✅
- ~20MB app size increase

---

## Gradle Configuration

### Player Module (player/build.gradle.kts)

**Current state:** Infrastructure only, no external dependencies

**To activate (when ready):**

Uncomment in `player/build.gradle.kts`:
```kotlin
androidMain.dependencies {
    // Currently commented, uncomment when ready:
    // implementation(libs.exoplayer.core)
    // implementation(libs.exoplayer.ui)
    // implementation(libs.exoplayer.ima)
}
```

---

## CocoaPods Setup (iOS/tvOS)

### Create Podfile (if not exists)

```ruby
platform :ios, '14.0'
use_frameworks!

target 'iosApp' do
  pod 'GoogleAds-IMA-iOS-SDK', '~> 3.19.1'
  pod 'MobileVLCKit', '~> 3.5.0'
end

platform :tvos, '14.0'

target 'tvOSApp' do
  pod 'GoogleAds-IMA-tvOS-SDK', '~> 4.9.0'
  pod 'mobile-ffmpeg-full', '~> 4.4.0'
  pod 'GCDWebServer', '~> 3.5.4'
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '14.0'
      config.build_settings['TVOS_DEPLOYMENT_TARGET'] = '14.0'
    end
  end
end
```

### Install Dependencies

```bash
cd iosApp
pod install
```

### Xcode Configuration

After pod install:
- Open `iosApp.xcworkspace` (NOT .xcodeproj)
- Build settings → Enable Bitcode: NO (for VLC)
- Embed frameworks in app target

---

## Troubleshooting Dependencies

### ExoPlayer not found

```
Error: Unresolved reference: ExoPlayer
```

**Solution:**
1. Add to `libs.versions.toml`
2. Sync Gradle
3. Uncomment in `player/build.gradle.kts`

---

### IMA SDK missing on Android

```
Error: Could not find com.google.android.exoplayer:extension-ima
```

**Solution:**
1. Add `exoplayer-ima` to `libs.versions.toml`
2. Sync Gradle
3. Check internet connection (downloads from Maven)

---

### VLC pod install fails

```
Error: Unable to find a specification for MobileVLCKit
```

**Solution:**
```bash
pod repo update
pod install --repo-update
```

---

### FFmpeg too large for Apple TV

**Issue:** App size > 100MB with full FFmpeg

**Solution:**
```ruby
# Use smaller package (may not support all formats)
pod 'mobile-ffmpeg-video', '~> 4.4.0'  # 15MB instead of 20MB
```

**Trade-off:** May not support some exotic MKV variants

---

### GCDWebServer conflicts

```
Error: Duplicate symbols for GCDWebServer
```

**Solution:**
- Check if another pod includes GCDWebServer
- Use `pod 'GCDWebServer', :modular_headers => true`

---

## Dependency Update Strategy

**Before updating:**
1. Check release notes
2. Test on all platforms
3. Update one dependency at a time

**Update frequency:**
- ExoPlayer: Every 3-6 months
- IMA SDK: Every 6-12 months
- VLC: Every 12 months (stable releases only)
- FFmpeg: Only if needed (very stable)

**Breaking changes:**
- ExoPlayer 2.x → 3.x: Major API changes
- IMA SDK: Usually backward compatible
- VLC: Rare breaking changes

---

**Last Updated:** 2025-01-27  
**Version:** 1.0  
**Status:** Dependencies NOT yet added (module ready, waiting for integration)
