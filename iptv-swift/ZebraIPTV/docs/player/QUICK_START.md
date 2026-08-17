# Player Module Quick Start 🚀

Get video playback working in 10 minutes!

## TL;DR

✅ **Multi-format support** (MP4, MKV, FLV, HLS, etc.)  
✅ **Smart player selection** (ExoPlayer, AVPlayer, VLC)  
✅ **Full ad support** (IMA SDK - pre/mid/post roll)  
✅ **Apple TV ready** (local proxy for MKV)  
✅ **Cross-platform** (Android, iOS, Apple TV)  
✅ **NOT yet integrated** - Module ready to use when needed  

---

## Platform Overview

### Android (Mobile & TV)
- **Player:** ExoPlayer
- **Formats:** ALL (MP4, MKV, FLV, HLS, etc.)
- **Ads:** IMA SDK (full support)
- **Special handling:** None needed

### iOS (iPhone/iPad)
- **Player:** AVPlayer (MP4/HLS) + VLC (MKV/FLV)
- **Formats:** ALL
- **Ads:** IMA SDK (AVPlayer only)
- **Special handling:** VLC for MKV/FLV

### Apple TV (tvOS)
- **Player:** AVPlayer + Local Proxy
- **Formats:** ALL
- **Ads:** IMA SDK (full support)
- **Special handling:** Proxy remuxing for MKV/FLV (~20sec delay)

---

## Setup (When Ready to Integrate)

### Step 1: Add Dependencies

**Android (libs.versions.toml):**
```toml
[versions]
exoplayer = "2.19.1"

[libraries]
exoplayer-core = { module = "com.google.android.exoplayer:exoplayer-core", version.ref = "exoplayer" }
exoplayer-ui = { module = "com.google.android.exoplayer:exoplayer-ui", version.ref = "exoplayer" }
exoplayer-ima = { module = "com.google.android.exoplayer:extension-ima", version.ref = "exoplayer" }
```

**iOS/tvOS (Podfile):**
```ruby
# iOS
target 'iosApp' do
  pod 'GoogleAds-IMA-iOS-SDK', '~> 3.19'
  pod 'MobileVLCKit', '~> 3.5'
end

# Apple TV
target 'tvOSApp' do
  pod 'GoogleAds-IMA-tvOS-SDK', '~> 4.9'
  pod 'mobile-ffmpeg-full', '~> 4.4'
  pod 'GCDWebServer', '~> 3.5'
end
```

### Step 2: Add Koin Modules

```kotlin
// Android
startKoin {
    modules(
        androidPlayerModule,  // ← Add this
        playerModule,         // ← Add this
        // ... other modules
    )
}

// iOS
startKoin {
    modules(
        iosPlayerModule,  // ← Add this
        playerModule,     // ← Add this
        // ... other modules
    )
}
```

### Step 3: Use in Your App

```kotlin
// Get player factory
val factory: PlayerFactory = get()

// Create player
val player = factory.createPlayer(
    url = "https://cdn.zebraiptv.ir/video.mp4",
    adConfig = AdConfig.withVast("https://ads.com/vast.xml")
)

// Observe state
player.playbackState.collect { state ->
    // Update UI based on state
}

// Play
player.play()

// Control
player.pause()
player.seekTo(60000)

// Cleanup
player.release()
```

---

## Minimal Example (No Ads)

```kotlin
val player = factory.createPlayer(url, adConfig = null)

launch {
    player.playbackState.collect { state ->
        when (state.state) {
            PlayerState.PLAYING -> showPauseButton()
            PlayerState.PAUSED -> showPlayButton()
            PlayerState.BUFFERING -> showLoader()
            PlayerState.ERROR -> showError(state.error?.message)
            else -> {}
        }
    }
}

player.play()
```

---

## With Ads Example

```kotlin
val adConfig = AdConfig.withVast("https://pubads.g.doubleclick.net/...")
val player = factory.createPlayer(url, adConfig)

// Observe ad events
launch {
    adPlayer.adEvents.collect { event ->
        when (event) {
            is AdEvent.AdStarted -> showAdUI()
            is AdEvent.AdCompleted -> hideAdUI()
        }
    }
}

player.play()  // Ads play automatically
```

---

## Format Support Quick Reference

| Format | Android | iOS | Apple TV |
|--------|---------|-----|----------|
| MP4 | ✅ ExoPlayer | ✅ AVPlayer | ✅ AVPlayer |
| HLS | ✅ ExoPlayer | ✅ AVPlayer | ✅ AVPlayer |
| MKV | ✅ ExoPlayer | ✅ VLC | ✅ Proxy+AVPlayer |
| FLV | ✅ ExoPlayer | ✅ VLC | ✅ Proxy+AVPlayer |

---

## Next Steps

1. ✅ **Module is ready** - All infrastructure built
2. 📖 **Add dependencies** when ready to integrate
3. 🎬 **Create player UI** in app modules
4. 🔗 **Wire with Koin** in app initialization
5. 📺 **Test all formats** on all platforms

---

**Full Documentation:** `PLAYER_MODULE_COMPLETE.md`  
**Last Updated:** 2025-01-27
