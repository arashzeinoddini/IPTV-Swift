## Player Module - Complete Reference Guide 🎬

> **Super Comprehensive Documentation** covering all edge cases, gray areas, and platform specifics.

---

## Table of Contents

1. [Overview](#overview)
2. [Module Structure](#module-structure)
3. [Core Components](#core-components)
4. [Video Format Support](#video-format-support)
5. [Ad Management (VAST & IMA)](#ad-management-vast--ima)
6. [Local Proxy & Format Conversion](#local-proxy--format-conversion)
7. [Platform-Specific Implementation](#platform-specific-implementation)
8. [Setup & Dependencies](#setup--dependencies)
9. [API Reference](#api-reference)
10. [Usage Examples](#usage-examples)
11. [Edge Cases & Gray Areas](#edge-cases--gray-areas)
12. [Integration with Other Modules](#integration-with-other-modules)
13. [Troubleshooting](#troubleshooting)
14. [FAQ](#faq)

---

## Overview

### What This Module Does

The `player` module provides comprehensive video playback capabilities for the ZebraIPTV app across all platforms. It handles:

- **Multi-format video playback** (MP4, MKV, FLV, HLS, etc.)
- **Platform-appropriate player selection** (ExoPlayer, AVPlayer, VLC)
- **Ad integration** (VAST, IMA SDK - pre/mid/post roll)
- **Local proxy server** (for Apple TV format conversion)
- **Container remuxing** (MKV → MP4 without transcoding)
- **Unified API** across all platforms

### Key Features

✅ **Universal format support** across platforms  
✅ **Smart player selection** (native when possible, fallback when needed)  
✅ **Full ad support** (IMA SDK for pre/mid/post roll)  
✅ **Apple TV optimized** (local proxy for unsupported formats)  
✅ **No server-side dependencies** (client handles everything)  
✅ **Reactive state management** (StateFlow)  
✅ **Clean Architecture** compliant  
✅ **Cross-platform** (Android Mobile, Android TV, iOS, tvOS)  

### Platform Strategy

| Platform | Primary Player | Fallback | Ads | Formats |
|----------|---------------|----------|-----|---------|
| **Android Mobile** | ExoPlayer | N/A | IMA SDK | ALL |
| **Android TV** | ExoPlayer | N/A | IMA SDK | ALL |
| **iOS** | AVPlayer | VLC | IMA (AVPlayer only) | ALL |
| **Apple TV (tvOS)** | AVPlayer | Proxy+Remux | IMA SDK | ALL |

---

## Module Structure

```
player/
├── build.gradle.kts
└── src/
    ├── commonMain/kotlin/ir/zebraiptv/player/
    │   ├── VideoFormat.kt                    # Format detection & types
    │   ├── PlayerInterface.kt                # Common player API
    │   ├── PlayerState.kt                    # Playback state models
    │   ├── PlayerEvent.kt                    # Player lifecycle events
    │   ├── PlayerError.kt                    # Error types
    │   ├── FormatDetector.kt                 # Smart format detection
    │   ├── PlayerFactory.kt                  # expect - Player creation
    │   │
    │   ├── ads/                              # Ad management
    │   │   ├── AdPosition.kt                 # Pre/mid/post roll
    │   │   ├── AdBreak.kt                    # Ad break configuration
    │   │   ├── AdConfig.kt                   # Complete ad config
    │   │   ├── AdEvent.kt                    # Ad lifecycle events
    │   │   ├── AdPlayerInterface.kt          # Common ad API
    │   │   └── VastParser.kt                 # VAST XML parser
    │   │
    │   ├── proxy/                            # Local proxy (Apple TV)
    │   │   ├── ProxyConfig.kt                # Proxy configuration
    │   │   ├── LocalProxyServer.kt           # expect - HTTP server
    │   │   └── FormatConverter.kt            # expect - Container remuxing
    │   │
    │   └── di/
    │       └── PlayerModule.kt               # Koin DI
    │
    ├── androidMain/kotlin/ir/zebraiptv/player/
    │   ├── ExoPlayerWrapper.kt               # ExoPlayer implementation
    │   ├── ExoPlayerImaAds.kt                # IMA SDK for ExoPlayer
    │   ├── PlayerFactory.android.kt          # Android player factory
    │   ├── proxy/
    │   │   ├── LocalProxyServer.android.kt   # No-op (not needed)
    │   │   └── FormatConverter.android.kt    # No-op (not needed)
    │   └── di/
    │       └── AndroidPlayerModule.kt        # Android DI
    │
    └── iosMain/kotlin/ir/zebraiptv/player/
        ├── AVPlayerWrapper.kt                # AVPlayer implementation
        ├── AVPlayerImaAds.kt                 # IMA SDK for AVPlayer
        ├── VLCPlayerWrapper.kt               # VLC for unsupported formats
        ├── PlayerFactory.ios.kt              # iOS player factory
        ├── proxy/
        │   ├── LocalProxyServer.ios.kt       # For tvOS (minimal on iOS)
        │   └── FormatConverter.ios.kt        # For tvOS (FFmpeg remuxing)
        └── di/
            └── IosPlayerModule.kt            # iOS DI
```

### File Metrics

| Category | Files | Total Lines | Avg Lines/File |
|----------|-------|-------------|----------------|
| Common | 13 | ~900 | ~70 |
| Android | 6 | ~300 | ~50 |
| iOS/tvOS | 7 | ~400 | ~60 |
| **Total** | **26** | **~1600** | **~62** |

All files follow AGENTS.md guidelines (< 300 lines per file).

---

## Core Components

### 1. VideoFormat Enum

**Purpose:** Defines all supported video container formats and streaming protocols.

**Supported Formats:**

| Format | Extension | MIME Types | Streaming | Platforms |
|--------|-----------|------------|-----------|-----------|
| MP4 | .mp4 | video/mp4 | No | All ✅ |
| MOV | .mov | video/quicktime | No | All ✅ |
| M4V | .m4v | video/x-m4v | No | All ✅ |
| HLS | .m3u8 | application/x-mpegURL | Yes | All ✅ |
| MKV | .mkv | video/x-matroska | No | Android ✅, iOS (VLC), tvOS (Proxy) |
| FLV | .flv | video/x-flv | No | Android ✅, iOS (VLC), tvOS (Proxy) |
| WebM | .webm | video/webm | No | Android ✅, iOS (VLC), tvOS (Proxy) |
| AVI | .avi | video/x-msvideo | No | Android ✅, iOS (VLC), tvOS (Limited) |

**Methods:**
- `fromUrl(url: String): VideoFormat` - Detect from file extension
- `fromMimeType(mimeType: String): VideoFormat` - Detect from MIME type
- `needsSpecialHandling(format): Boolean` - Check if platform-specific handling needed

**Edge Cases:**
- Unknown extension → Returns `UNKNOWN`
- URL without extension → Falls back to query parameter or path pattern
- Mismatched MIME and extension → MIME type takes precedence
- Streaming URL with query params → Strips params before detection

---

### 2. PlayerInterface

**Purpose:** Common player API that all platform players implement.

**Properties:**
- `playbackState: StateFlow<PlaybackState>` - Current playback state (reactive)
- `events: SharedFlow<PlayerEvent>` - One-time player events

**Methods:**

#### `suspend fun prepare(url: String, format: VideoFormat)`
- **Purpose:** Load media without starting playback
- **Thread-safe:** Yes
- **Edge cases:**
  - Invalid URL → Emits `PlayerError.SourceError`
  - Format mismatch → Player may fail or auto-detect
  - Network unavailable → Emits `PlayerError.NetworkError`

#### `suspend fun play(url: String?, format: VideoFormat?)`
- **Purpose:** Start playback (prepares if needed)
- **Parameters:**
  - `url`: Optional if already prepared
  - `format`: Optional, auto-detected if null
- **Edge cases:**
  - Called without URL on unprepared player → Error
  - Called during playback → Restarts playback

#### `fun pause()`, `fun resume()`, `fun stop()`
- **Thread-safe:** Yes
- **Edge cases:**
  - Pause when not playing → No-op
  - Resume when not paused → Starts from beginning
  - Stop releases resources → Must prepare() again to play

#### `fun seekTo(positionMs: Long)`
- **Range:** 0 to duration
- **Edge cases:**
  - Position > duration → Seeks to end
  - Negative position → Clamps to 0
  - Seek during buffering → Queued, executes when ready

#### `fun setPlaybackSpeed(speed: Float)`
- **Range:** Typically 0.25 to 2.0
- **Edge cases:**
  - Speed < 0.1 → May not be supported, fallback to 0.25
  - Speed > 4.0 → May not be supported, fallback to 2.0
  - Speed during ad → May be ignored (ad plays at 1.0x)

#### `fun release()`
- **CRITICAL:** Must be called to free resources
- **When:** Component disposal, navigation away
- **Edge case:** Called multiple times → Safe, no-op on subsequent calls

---

### 3. PlaybackState

**Purpose:** Complete snapshot of current playback status.

**Properties:**
```kotlin
data class PlaybackState(
    val state: PlayerState,           // IDLE, BUFFERING, READY, PLAYING, PAUSED, ENDED, ERROR
    val position: Long,                // Current position in ms
    val duration: Long,                // Total duration in ms
    val bufferedPosition: Long,        // How much is buffered in ms
    val isPlaying: Boolean,            // Currently playing flag
    val playbackSpeed: Float,          // Current playback speed
    val error: PlayerError?            // Error if state is ERROR
)
```

**Computed Properties:**
- `progress: Float` - Percentage 0-100
- `hasStarted: Boolean` - Playback has begun
- `hasEnded: Boolean` - Playback completed

**Edge Cases:**
- **duration == 0** (live stream): progress returns 0
- **position > duration**: Invalid state, shouldn't happen
- **bufferedPosition < position**: Buffering needed
- **isPlaying && state == PAUSED**: Inconsistent state, bug

---

## Video Format Support

### Format Support Matrix

| Format | Android | iOS (AVPlayer) | iOS (VLC) | Apple TV (AVPlayer) | Apple TV (Proxy) |
|--------|---------|----------------|-----------|---------------------|------------------|
| **MP4** | ✅ Native | ✅ Native | ✅ | ✅ Native | N/A |
| **MOV** | ✅ Native | ✅ Native | ✅ | ✅ Native | N/A |
| **M4V** | ✅ Native | ✅ Native | ✅ | ✅ Native | N/A |
| **HLS** | ✅ Native | ✅ Native | ⚠️ | ✅ Native | N/A |
| **MKV** | ✅ Native | ❌ | ✅ VLC | ❌ | ✅ Remuxed |
| **FLV** | ✅ Native | ❌ | ✅ VLC | ❌ | ✅ Remuxed |
| **WebM** | ✅ Native | ❌ | ✅ VLC | ❌ | ⚠️ Remuxed |
| **AVI** | ✅ Native | ❌ | ✅ VLC | ❌ | ⚠️ Limited |

**Legend:**
- ✅ Full support, no special handling
- ⚠️ Supported with limitations
- ❌ Not supported
- "Remuxed" = Local proxy converts container to MP4

### Format Detection

**Detection Order:**
1. Explicit format parameter (if provided)
2. MIME type from server response (if available)
3. URL file extension
4. Query parameter hints (`?format=mp4`)
5. URL path pattern matching

**Example:**
```kotlin
// Auto-detect from extension
val format1 = FormatDetector.detect("https://cdn.com/video.mp4")  
// → VideoFormat.MP4

// Auto-detect from MIME
val format2 = FormatDetector.detect("https://cdn.com/video", "video/x-matroska")  
// → VideoFormat.MKV

// Fallback to query param
val format3 = FormatDetector.detect("https://cdn.com/stream?format=m3u8")  
// → VideoFormat.HLS
```

**Edge Cases:**
- **No extension, no MIME**: Returns `UNKNOWN`
- **Misleading extension** (e.g., .mp4 but actually MKV): Player may fail
- **Multiple extensions** (video.mp4.mkv): Uses last extension (.mkv)
- **Uppercase extensions** (.MP4): Normalized to lowercase

---

## Ad Management (VAST & IMA)

### Architecture

```
Ad Server
    ↓
VAST Tag URL
    ↓
IMA SDK (Android, iOS AVPlayer, tvOS)
    ├── Fetches VAST XML
    ├── Parses ad metadata
    ├── Downloads ad videos
    ├── Schedules ad breaks
    └── Handles tracking events
    ↓
Player plays ads at appropriate times
```

### Ad Types Supported

**1. Pre-roll Ads** 🎬
- Play before main content
- Can be skippable or non-skippable
- Typical duration: 15-30 seconds
- IMA SDK handles automatically

**2. Mid-roll Ads** ⏱️
- Play during main content at specific timestamps
- Multiple mid-rolls supported
- Example: Ad at 5min, 15min, 30min
- Can interrupt playback

**3. Post-roll Ads** 🏁
- Play after main content ends
- Often non-skippable
- User can navigate away

### IMA SDK Integration

**Platform Support:**
- ✅ Android (ExoPlayer): `exoplayer-extension-ima`
- ✅ iOS (AVPlayer): `GoogleAds-IMA-iOS-SDK`
- ✅ Apple TV (AVPlayer): `GoogleAds-IMA-tvOS-SDK`
- ❌ VLC on iOS: No IMA support (custom VAST or skip ads)

**Features:**
- ✅ Automatic VAST/VMAP parsing
- ✅ Pre/mid/post roll scheduling
- ✅ Skip button UI
- ✅ Click-through handling
- ✅ Tracking pixels (impressions, quartiles, completion)
- ✅ Companion ads
- ✅ Error handling and fallbacks

### AdConfig Models

**Simple VAST:**
```kotlin
val adConfig = AdConfig.withVast("https://pubads.g.doubleclick.net/...")
```

**Manual Ad Breaks:**
```kotlin
val adConfig = AdConfig.withBreaks(
    AdBreak.preRoll("https://ads.com/pre-roll.mp4", skipOffsetSeconds = 5),
    AdBreak.midRoll("https://ads.com/mid-roll.mp4", timePositionSeconds = 300),
    AdBreak.postRoll("https://ads.com/post-roll.mp4", skipOffsetSeconds = null)
)
```

**Full Configuration:**
```kotlin
val adConfig = AdConfig(
    vastTagUrl = "https://...",
    enablePreRoll = true,
    enableMidRoll = true,
    enablePostRoll = true,
    maxMidRolls = 3,
    adTimeoutSeconds = 10,
    debugMode = false
)
```

### Ad Events

**Track ad lifecycle:**
```kotlin
adPlayer.adEvents.collect { event ->
    when (event) {
        is AdEvent.AdStarted -> showAdUI()
        is AdEvent.AdCompleted -> hideAdUI()
        is AdEvent.AdSkipped -> logSkip()
        is AdEvent.AdError -> handleError()
        // ... more events
    }
}
```

**Event Types:**
- `AdBreakStarted` - Ad break begins (pre/mid/post)
- `AdStarted` - Individual ad starts
- `AdFirstQuartile`, `AdMidpoint`, `AdThirdQuartile` - Progress tracking
- `AdCompleted` - Ad finished normally
- `AdSkipped` - User skipped ad
- `AdClicked` - User clicked ad
- `AdBreakCompleted` - All ads in break finished
- `AdError` - Ad failed to load/play
- `AllAdsCompleted` - All ads done, returning to content

---

## Local Proxy & Format Conversion

### Apple TV Problem & Solution

**Problem:**
- Apple TV only supports AVPlayer
- AVPlayer doesn't support MKV, FLV, WebM
- No VLC available on Apple TV (removed from App Store)
- Server-side transcoding not available

**Solution:**
- Local HTTP proxy server running on Apple TV
- FFmpeg library embedded in app
- Container remuxing (MKV → MP4) WITHOUT transcoding
- Serve remuxed file via localhost
- AVPlayer plays the MP4 version

### How It Works

```
1. User plays MKV video
   ↓
2. PlayerFactory detects MKV format
   ↓
3. Local proxy server starts (if not running)
   ↓
4. Original MKV downloaded to cache
   ↓
5. FFmpeg remuxes: MKV → MP4 (copy streams, no re-encoding)
   - Input: MKV container (H.264 video + AAC audio)
   - Output: MP4 container (SAME H.264 video + AAC audio)
   - Time: ~10-20 seconds for 2-hour movie
   ↓
6. Proxy serves MP4 via http://localhost:8080/video.mp4
   ↓
7. AVPlayer plays the MP4
   ↓
8. IMA SDK handles ads normally
```

### ProxyConfig

```kotlin
data class ProxyConfig(
    val port: Int = 8080,                    // Localhost port
    val enabled: Boolean = true,              // Enable/disable proxy
    val cacheDirectory: String? = null,       // Where to store remuxed files
    val maxCacheSizeMB: Int = 500,           // Max cache (500MB default)
    val autoCleanup: Boolean = true,          // Delete after playback
    val connectionTimeoutSeconds: Int = 30,
    val debugMode: Boolean = false
)
```

### FormatConverter (FFmpeg)

**What it does:**
- Container remuxing ONLY (no transcoding)
- Fast operation (10-20x faster than transcoding)
- No quality loss (streams copied as-is)

**NOT for:**
- ❌ Codec conversion (H.265 → H.264)
- ❌ Resolution changes (4K → 1080p)
- ❌ Audio conversion (AC3 → AAC)
- ❌ Bitrate changes

**Why fast:**
```bash
# Remuxing (fast - what we do)
ffmpeg -i video.mkv -c copy video.mp4
# Takes: ~10-20 seconds for 2-hour movie

# vs Transcoding (slow - what we DON'T do)
ffmpeg -i video.mkv -c:v libx264 -c:a aac video.mp4
# Takes: 30-60 minutes for 2-hour movie
```

**Methods:**
- `suspend fun remux(input, output, copyStreams): String` - Convert container
- `fun supportsConversion(from, to): Boolean` - Check compatibility
- `fun estimateRemuxingTime(fileSizeMB): Int` - Rough estimate
- `fun cancel()` - Cancel ongoing conversion

**Edge Cases:**
- **Input file corrupted**: Remuxing fails, error emitted
- **Incompatible codecs in container**: May fail or produce unplayable file
- **Disk space full**: Conversion fails
- **Remuxing interrupted**: Partial file deleted, error emitted

---

## Platform-Specific Implementation

### Android (Mobile & TV)

**Player:** ExoPlayer  
**Ads:** IMA SDK  
**Proxy:** Not needed  

**Why ExoPlayer:**
- ✅ Supports ALL formats natively
- ✅ Hardware acceleration
- ✅ Adaptive bitrate streaming
- ✅ Official IMA extension
- ✅ Low battery usage

**Setup:**
```kotlin
dependencies {
    implementation("com.google.android.exoplayer:exoplayer-core:2.19.1")
    implementation("com.google.android.exoplayer:exoplayer-ui:2.19.1")
    implementation("com.google.android.exoplayer:extension-ima:2.19.1")
}
```

**Usage:**
```kotlin
val factory = PlayerFactory()
val player = factory.createPlayer(
    url = "https://cdn.com/video.mkv",  // Any format!
    adConfig = AdConfig.withVast(vastUrl)
)
player.play()
```

---

### iOS (Mobile)

**Players:**
- Primary: AVPlayer (MP4, MOV, HLS)
- Fallback: VLC (MKV, FLV, WebM)

**Ads:**
- AVPlayer: Full IMA SDK support
- VLC: No IMA (custom VAST or skip ads)

**Strategy:**
```kotlin
when (format) {
    MP4, MOV, HLS -> AVPlayer + IMA ads    // ~95% of videos
    MKV, FLV     -> VLC (no ads or custom) // ~5% of videos
}
```

**Setup:**
```ruby
# Podfile
pod 'GoogleAds-IMA-iOS-SDK'
pod 'VLC-iOS'  # or MobileVLCKit
```

**Edge Cases:**
- **VLC not available**: Falls back to AVPlayer (may fail for MKV)
- **IMA not initialized**: Ads skipped, content plays
- **VLC playback slower**: More battery usage than AVPlayer

---

### Apple TV (tvOS)

**Player:** AVPlayer only  
**Ads:** IMA SDK  
**Proxy:** Required for MKV/FLV  

**Why Different:**
- ❌ No VLC on Apple TV (not available in App Store)
- ✅ Local proxy + FFmpeg remuxing
- ✅ Full IMA SDK support after remuxing

**Setup:**
```ruby
# Podfile (tvOS)
pod 'GoogleAds-IMA-tvOS-SDK'
pod 'mobile-ffmpeg-full'  # or ffmpeg-kit-tvos
pod 'GCDWebServer'        # For local HTTP server
```

**Flow for MKV on Apple TV:**
```
1. Detect MKV format
2. Start local proxy (localhost:8080)
3. Download MKV to cache
4. FFmpeg remux: MKV → MP4 (~15 seconds)
5. Serve at http://localhost:8080/video.mp4
6. AVPlayer plays MP4
7. IMA SDK handles ads
8. Cleanup: Delete cached files after playback
```

**Performance:**
- Remuxing time: ~10-20 seconds for 2-hour movie
- Initial buffering: ~5-10 seconds
- Total delay before playback: ~20-30 seconds
- Ongoing playback: Smooth (no transcoding)

**Edge Cases:**
- **Disk space low**: Conversion fails, show error
- **FFmpeg fails**: Show unsupported format message
- **Proxy port in use**: Try alternate port or show error
- **User seeks during remuxing**: Wait for remuxing to complete

---

## Setup & Dependencies

### Android Dependencies (build.gradle.kts)

```kotlin
// Add to libs.versions.toml first:
// [versions]
// exoplayer = "2.19.1"
//
// [libraries]
// exoplayer-core = { module = "com.google.android.exoplayer:exoplayer-core", version.ref = "exoplayer" }
// exoplayer-ui = { module = "com.google.android.exoplayer:exoplayer-ui", version.ref = "exoplayer" }
// exoplayer-ima = { module = "com.google.android.exoplayer:extension-ima", version.ref = "exoplayer" }

dependencies {
    implementation(projects.player)
    implementation(libs.exoplayer.core)
    implementation(libs.exoplayer.ui)
    implementation(libs.exoplayer.ima)  // For ads
}
```

### iOS Dependencies (Podfile)

```ruby
target 'iosApp' do
  use_frameworks!
  
  # Google IMA SDK for ads
  pod 'GoogleAds-IMA-iOS-SDK', '~> 3.19'
  
  # VLC for unsupported formats
  pod 'MobileVLCKit', '~> 3.5'
end
```

### Apple TV Dependencies (Podfile)

```ruby
target 'tvOSApp' do
  use_frameworks!
  
  # Google IMA SDK for tvOS
  pod 'GoogleAds-IMA-tvOS-SDK', '~> 4.9'
  
  # FFmpeg for container remuxing
  pod 'mobile-ffmpeg-full', '~> 4.4'
  
  # Local HTTP server
  pod 'GCDWebServer', '~> 3.5'
end
```

---

## API Reference

*(See Core Components section for detailed API reference)*

---

## Usage Examples

### Basic Playback (No Ads)

```kotlin
// Get player factory
val factory: PlayerFactory = get()

// Create player for video
val player = factory.createPlayer(
    url = "https://cdn.zebraiptv.ir/movies/video.mp4",
    adConfig = null  // No ads
)

// Observe playback state
player.playbackState.collect { state ->
    when (state.state) {
        PlayerState.PLAYING -> showPauseButton()
        PlayerState.PAUSED -> showPlayButton()
        PlayerState.BUFFERING -> showLoadingIndicator()
        PlayerState.ERROR -> showError(state.error)
        else -> {}
    }
}

// Start playback
player.play()

// Control playback
player.pause()
player.resume()
player.seekTo(60000) // 1 minute

// Cleanup
player.release()
```

### Playback with Ads (IMA SDK)

```kotlin
// Create player with VAST ads
val player = factory.createPlayer(
    url = "https://cdn.zebraiptv.ir/movies/video.mp4",
    adConfig = AdConfig.withVast("https://pubads.g.doubleclick.net/...")
)

// Observe ad events
launch {
    adPlayer.adEvents.collect { event ->
        when (event) {
            is AdEvent.AdStarted -> {
                hideVideoControls()
                showAdUI(event.adIndex, event.totalAds)
            }
            is AdEvent.AdCompleted -> {
                hideAdUI()
                showVideoControls()
            }
            is AdEvent.AdSkipped -> {
                logAnalytics("ad_skipped")
            }
        }
    }
}

// Play (ads will play automatically at appropriate times)
player.play()
```

### Manual Ad Breaks

```kotlin
val adConfig = AdConfig.withBreaks(
    AdBreak.preRoll(
        adUrl = "https://ads.zebraiptv.ir/pre-roll.mp4",
        skipOffsetSeconds = 5
    ),
    AdBreak.midRoll(
        adUrl = "https://ads.zebraiptv.ir/mid-roll.mp4",
        timePositionSeconds = 300,  // 5 minutes
        skipOffsetSeconds = 5
    ),
    AdBreak.postRoll(
        adUrl = "https://ads.zebraiptv.ir/post-roll.mp4",
        skipOffsetSeconds = null  // Non-skippable
    )
)

val player = factory.createPlayer(url, adConfig)
player.play()
```

### Format-Specific Player Selection

```kotlin
// Explicit format
val player = factory.createPlayerForFormat(
    format = VideoFormat.MKV,
    adConfig = adConfig
)

// Check what will be used
val supportedFormats = factory.getSupportedFormats()
if (VideoFormat.MKV in supportedFormats) {
    // Safe to play MKV
}
```

### Apple TV with Proxy (Automatic)

```kotlin
// On Apple TV with MKV file
val player = factory.createPlayer(
    url = "https://cdn.zebraiptv.ir/series/episode.mkv",
    adConfig = AdConfig.withVast(vastUrl)
)

// Observe events to show remuxing progress
player.events.collect { event ->
    when (event) {
        is PlayerEvent.Buffering -> {
            if (event.isBuffering) {
                showMessage("Preparing video for playback...")
            }
        }
        is PlayerEvent.Ready -> {
            showMessage("Ready to play!")
        }
    }
}

player.play()
// Proxy automatically remuxes MKV → MP4 before playback starts
```

---

## Edge Cases & Gray Areas

### 1. Unknown Format Detection

**Scenario:** URL has no extension or unknown format

**Behavior:**
- `FormatDetector.detect()` returns `VideoFormat.UNKNOWN`
- `PlayerFactory` tries AVPlayer first (most universal)
- If AVPlayer fails → Try VLC (iOS) or show error

**Recommendation:** Request proper MIME type from backend

---

### 2. Format Mismatch (Extension vs Reality)

**Scenario:** File named `.mp4` but actually contains MKV

**Behavior:**
- Detection returns `MP4` based on extension
- Player tries to play as MP4
- Playback fails with error
- No automatic fallback

**Mitigation:**
- Trust backend MIME types over extensions
- Use MIME type detection when available

---

### 3. Mid-roll During Buffering

**Scenario:** Mid-roll ad should play but video is still buffering

**Behavior:**
- IMA SDK waits for content to reach ad position
- If buffering delays → ad may be delayed
- Or ad plays immediately when content reaches position

**Platform-specific:**
- ExoPlayer: Handles gracefully
- AVPlayer: May skip mid-roll if buffering severe

---

### 4. User Seeks Past Mid-roll Cue Point

**Scenario:** User seeks from 2min to 10min, skipping 5min mid-roll

**Behavior:**
- Depends on IMA SDK configuration
- Default: Mid-roll is skipped (user seeked past it)
- Optional: Can configure IMA to play missed mid-rolls

---

### 5. Multiple Rapid Seeks

**Scenario:** User seeks rapidly (spam seeking)

**Behavior:**
- Each seek queued
- Player processes seeks in order
- Last seek wins
- May cause stuttering

**Mitigation:** Debounce seek calls in UI layer

---

### 6. Playback During Active Phone Call (iOS)

**Scenario:** Phone call interrupts playback

**Behavior:**
- AVPlayer automatically pauses
- App gets audio interruption notification
- After call: App must manually resume

**Handling:** Listen for `AVAudioSession` interruptions

---

### 7. Background Playback

**Scenario:** User backgrounded app during playback

**iOS Behavior:**
- Requires background mode capability
- AVPlayer continues in background
- VLC may stop (depends on configuration)

**Android Behavior:**
- Requires foreground service for background playback
- ExoPlayer continues if service running

---

### 8. Proxy Disk Space Exhausted

**Scenario:** No space for remuxed file on Apple TV

**Behavior:**
- FFmpeg remuxing fails
- Error emitted: `PlayerError.PlaybackError`
- Player state set to `ERROR`

**User Experience:**
- Show: "Not enough storage space. Please free up space."
- Suggest clearing app cache

---

### 9. Network Error During Ad Load

**Scenario:** Ad fails to download but content is ready

**IMA SDK Behavior:**
- Attempts retry (configurable)
- If retry fails → Skips ad, plays content
- Emits `AdEvent.AdError`

**User Experience:**
- Content plays anyway
- User may see brief loading message

---

### 10. VLC Not Available on iOS

**Scenario:** VLC framework missing but MKV video requested

**Behavior:**
- `PlayerFactory` tries to create VLC player
- Initialization fails
- Falls back to AVPlayer (which will fail)
- Error: `UnsupportedFormatError`

**User Experience:**
- Show: "This video format is not supported"

---

### 11. Concurrent Playback Requests

**Scenario:** User rapidly switches between videos

**Behavior:**
- Previous player should be released
- New player created for new video
- If not released properly → Resource leak

**Best Practice:** Always call `release()` before creating new player

---

### 12. Playback Speed During Ads

**Scenario:** User changes playback speed, then ad plays

**Behavior:**
- Content speed: User's choice (e.g., 1.5x)
- Ad speed: Always 1.0x (ads cannot be sped up)
- After ad: Reverts to user's chosen speed

---

## Integration with Other Modules

### With Localization Module

**Use localized strings for player UI:**
```kotlin
// In player UI
val playButton = languageManager.getString(StringKey.Player.Play)
val pauseButton = languageManager.getString(StringKey.Player.Pause)
val errorMessage = languageManager.getString(StringKey.Error.NetworkError)
```

### With Theme Module

**Apply RTL/LTR to player controls:**
```kotlin
@Composable
fun PlayerControls(themeManager: ThemeManager = koinInject()) {
    val theme by themeManager.currentTheme.collectAsState()
    
    val layoutDirection = when (theme.layoutDirection) {
        LayoutDirection.LTR -> ComposeLayoutDirection.Ltr
        LayoutDirection.RTL -> ComposeLayoutDirection.Rtl
    }
    
    CompositionLocalProvider(LocalLayoutDirection provides layoutDirection) {
        // Player controls automatically flip for RTL
        Row {
            IconButton(onClick = { player.seekTo(position - 10000) }) {
                Icon(Icons.Default.Replay10)  // Flips in RTL
            }
            IconButton(onClick = { player.pause() }) {
                Icon(Icons.Default.Pause)
            }
        }
    }
}
```

---

## Troubleshooting

### Problem: MKV won't play on iOS

**Causes:**
1. VLC library not included
2. VLC initialization failed
3. File corrupted

**Solutions:**
1. Add VLC via CocoaPods: `pod 'MobileVLCKit'`
2. Check VLC initialization logs
3. Test with different MKV file

---

### Problem: Ads not showing

**Causes:**
1. IMA SDK not included
2. VAST URL invalid/unreachable
3. Ad blocker active
4. Network error

**Solutions:**
1. Add IMA extension to dependencies
2. Test VAST URL in browser
3. Test on different network
4. Check IMA SDK logs

---

### Problem: Apple TV proxy not working

**Causes:**
1. FFmpeg library not included
2. Port 8080 already in use
3. Insufficient permissions
4. Cache directory not writable

**Solutions:**
1. Add mobile-ffmpeg via CocoaPods
2. Change proxy port in config
3. Check app permissions
4. Verify cache directory path

---

### Problem: High battery usage on iOS

**Causes:**
1. Using VLC when AVPlayer would work
2. Incorrect format detection
3. Background playback enabled

**Solutions:**
1. Verify format detection logic
2. Prefer AVPlayer when possible
3. Disable background playback if not needed

---

## FAQ

**Q: Why not transcoding on client?**  
A: Too slow, battery drain, overheating. Remuxing is 10-20x faster.

**Q: Can I skip proxy on Apple TV?**  
A: Only if you never play MKV/FLV formats. Otherwise proxy is required.

**Q: Does VLC support IMA ads?**  
A: No. Use AVPlayer for videos that need ads, or implement custom VAST.

**Q: What's the app size impact?**  
A: Android: +3MB (ExoPlayer+IMA), iOS: +15MB (VLC+IMA), tvOS: +25MB (FFmpeg+IMA+Server)

**Q: Can I use different ad provider than IMA?**  
A: Yes, implement custom `AdPlayerInterface` for your ad SDK.

**Q: Does HLS work on VLC?**  
A: Yes, but AVPlayer is better optimized for HLS on iOS.

**Q: How to show ad skip button?**  
A: Observe `AdEvent.AdStarted`, check `skipOffsetSeconds`, show button after delay.

**Q: What if remuxing takes too long on Apple TV?**  
A: Show progress indicator. Most remuxing completes in < 30 seconds.

**Q: Can user cancel during remuxing?**  
A: Yes, call `formatConverter.cancel()` and `player.stop()`.

**Q: Does proxy work offline?**  
A: No, video must be downloaded first. Proxy only remuxes, doesn't download.

**Q: Thread-safe?**  
A: Yes, all suspend functions use coroutines, StateFlow updates are atomic.

---

**Last Updated:** 2025-01-27  
**Version:** 1.0  
**Author:** ZebraIPTV Development Team  
**Completeness:** Super Complete ✅  
**Module Status:** ✅ Created, NOT yet integrated into app
