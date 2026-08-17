# Player Module Architecture 🏗️

Technical architecture and design decisions for the ZebraIPTV player module.

---

## Design Decisions

### 1. Why Multi-Player Approach?

**Problem:**
- Backend doesn't support server-side transcoding
- Must support all video formats on all platforms
- AVPlayer (iOS/tvOS) has limited format support
- VLC not available on Apple TV

**Decision:**
- Android: Single player (ExoPlayer) - supports everything
- iOS: Dual player (AVPlayer + VLC) - cover all formats
- Apple TV: AVPlayer + local proxy - no VLC available

**Alternatives Considered:**
- ❌ Client-side transcoding: Too slow, battery drain
- ❌ Server-side transcoding: Not available
- ❌ Limit supported formats: Bad user experience

---

### 2. Why Local Proxy for Apple TV?

**Problem:**
- Apple TV only has AVPlayer
- AVPlayer doesn't support MKV/FLV
- VLC removed from App Store (not available)

**Decision:**
- Embed FFmpeg in Apple TV app
- Run local HTTP proxy server
- Remux MKV → MP4 (container only, no transcoding)
- Serve via localhost to AVPlayer

**Why Remuxing (Not Transcoding):**
- ✅ 10-20x faster (seconds vs minutes)
- ✅ No quality loss
- ✅ Low battery impact
- ✅ Acceptable latency (~20-30 seconds)

**Alternatives Considered:**
- ❌ Full transcoding: Too slow
- ❌ Limit Apple TV to MP4 only: Bad UX
- ❌ Stream raw MKV to AVPlayer: Won't work

---

### 3. Why IMA SDK for Ads?

**Decision:** Use Google IMA SDK as primary ad solution

**Why:**
- ✅ Industry standard
- ✅ Handles VAST/VMAP automatically
- ✅ Official ExoPlayer extension
- ✅ Official iOS/tvOS SDK
- ✅ Pre/mid/post roll built-in
- ✅ Skip buttons, click-through handled
- ✅ Tracking pixels automatic

**Alternatives Considered:**
- ❌ Custom VAST parser: Too much work, reinventing wheel
- ❌ Other ad SDKs: Less integration with ExoPlayer/AVPlayer

**VLC Exception:**
- VLC doesn't integrate with IMA
- Options: Custom VAST implementation or skip ads
- Decision: Allow ads to be skipped on VLC (rare edge case)

---

### 4. Why expect/actual for PlayerFactory?

**Decision:** Platform-specific player selection via expect/actual

**Why:**
- Android always returns ExoPlayer
- iOS chooses AVPlayer vs VLC based on format
- Can't use interface+DI (need different logic per platform)

**Alternative Considered:**
- Interface + multiple implementations: More boilerplate

---

## Data Flow Diagrams

### Playback Flow (Android)

```
User requests video
    ↓
PlayerFactory.createPlayer()
    ↓
Returns ExoPlayerWrapper
    ↓
player.play(url, adConfig)
    ↓
IMA SDK loads ads (if config provided)
    ↓
Pre-roll ad plays
    ↓
Main content plays
    ↓
Mid-roll ads play at cue points
    ↓
Post-roll ad plays
    ↓
Playback ends
```

### Playback Flow (iOS - MP4)

```
User requests MP4 video
    ↓
FormatDetector.detect() → MP4
    ↓
PlayerFactory.createPlayer() → AVPlayerWrapper
    ↓
player.play(url, adConfig)
    ↓
IMA SDK loads ads
    ↓
Ads play → Content plays
    ↓
Done
```

### Playback Flow (iOS - MKV)

```
User requests MKV video
    ↓
FormatDetector.detect() → MKV
    ↓
PlayerFactory.createPlayer() → VLCPlayerWrapper
    ↓
player.play(url, adConfig)
    ↓
VLC plays content directly (no IMA ads)
    ↓
Done
```

### Playback Flow (Apple TV - MKV)

```
User requests MKV video on Apple TV
    ↓
FormatDetector.detect() → MKV
    ↓
PlayerFactory.createPlayer() → ProxyPlayerWrapper
    ↓
player.play(url)
    ↓
LocalProxyServer.start() (if not running)
    ↓
Download MKV to cache
    ↓
FFmpeg: Remux MKV → MP4 (~15 seconds)
    ↓
Proxy serves: http://localhost:8080/video.mp4
    ↓
AVPlayerWrapper.play(localhost URL)
    ↓
IMA SDK loads ads
    ↓
Ads play → Content plays
    ↓
Auto-cleanup: Delete cached MP4
    ↓
Done
```

---

## Component Interactions

```
┌────────────────────────────────────────────────────────┐
│                    App/UI Layer                        │
│  (Compose VideoPlayer, SwiftUI PlayerView)             │
└────────────────────────────────────────────────────────┘
                         ↓
┌────────────────────────────────────────────────────────┐
│                  PlayerFactory                         │
│  Chooses appropriate player for platform + format      │
└────────────────────────────────────────────────────────┘
                         ↓
        ┌────────────────┴────────────────┐
        ↓                                  ↓
┌──────────────────┐           ┌─────────────────────┐
│  PlayerInterface │           │ AdPlayerInterface   │
│  (Video playback)│           │  (Ad playback)      │
└──────────────────┘           └─────────────────────┘
        ↓                                  ↓
┌─────────────────────────────────────────────────────┐
│           Platform Implementations                   │
├─────────────────┬──────────────┬─────────────────────┤
│  ExoPlayer      │  AVPlayer    │  VLCPlayer          │
│  (Android)      │  (iOS/tvOS)  │  (iOS only)         │
└─────────────────┴──────────────┴─────────────────────┘
                         ↓
┌─────────────────────────────────────────────────────┐
│              Local Proxy (Apple TV)                  │
│  ├─ LocalProxyServer (HTTP server)                   │
│  └─ FormatConverter (FFmpeg remuxing)                │
└─────────────────────────────────────────────────────┘
```

---

## Technology Stack

### Android
- **Player:** ExoPlayer 2.19.1+
- **Ads:** Google IMA SDK for Android
- **Language:** Kotlin
- **Concurrency:** Coroutines + Flow

### iOS
- **Players:** AVPlayer (native) + VLC (MobileVLCKit)
- **Ads:** Google IMA iOS SDK
- **Language:** Kotlin → Swift bridging
- **Concurrency:** Coroutines (shared) + Swift async

### Apple TV (tvOS)
- **Player:** AVPlayer (native)
- **Ads:** Google IMA tvOS SDK
- **Proxy:** GCDWebServer (HTTP server)
- **Conversion:** mobile-ffmpeg (container remuxing)
- **Concurrency:** Coroutines + Swift async

---

## Key Architectural Patterns

### 1. Strategy Pattern (Player Selection)

```kotlin
// Different player strategies per platform
interface PlayerInterface { ... }

class ExoPlayerWrapper : PlayerInterface    // Android strategy
class AVPlayerWrapper : PlayerInterface     // iOS/tvOS strategy
class VLCPlayerWrapper : PlayerInterface    // iOS fallback strategy
```

### 2. Factory Pattern (Player Creation)

```kotlin
// Platform-specific factories via expect/actual
expect class PlayerFactory {
    fun createPlayer(url, adConfig, format): PlayerInterface
}

// Android: Always ExoPlayer
// iOS: AVPlayer or VLC based on format
// tvOS: AVPlayer or AVPlayer+Proxy based on format
```

### 3. Adapter Pattern (Ad Integration)

```kotlin
// Adapts IMA SDK to our AdPlayerInterface
interface AdPlayerInterface { ... }

class ExoPlayerImaAds : AdPlayerInterface   // Adapts IMA to ExoPlayer
class AVPlayerImaAds : AdPlayerInterface    // Adapts IMA to AVPlayer
```

### 4. Proxy Pattern (Local Server)

```kotlin
// Proxy sits between player and video source
LocalProxyServer
    ├─ Intercepts MKV requests
    ├─ Remuxes to MP4
    └─ Serves via localhost
```

---

## Performance Considerations

### Android
- **Startup time:** Instant (ExoPlayer initialization ~100ms)
- **Battery usage:** Low (hardware acceleration)
- **Memory:** ~50-100MB during playback

### iOS (AVPlayer)
- **Startup time:** Instant (~50ms)
- **Battery usage:** Very low (native, hardware accelerated)
- **Memory:** ~30-50MB

### iOS (VLC)
- **Startup time:** ~200-300ms (VLC initialization)
- **Battery usage:** Medium (software decoding)
- **Memory:** ~80-120MB
- **When used:** Only for MKV/FLV (~5% of content)

### Apple TV (Proxy + Remuxing)
- **Startup time:** 20-30 seconds (remuxing delay)
  - Download: ~5-10 seconds
  - Remux: ~10-20 seconds
  - Buffering: ~5-10 seconds
- **CPU usage:** Medium during remuxing, low during playback
- **Memory:** ~100-150MB
- **Disk:** Temporary (auto-cleanup)
- **When used:** Only for MKV/FLV on Apple TV

---

## Security Considerations

### Local Proxy Server (Apple TV)

**Potential risks:**
- Local server on device (port 8080)
- Only binds to localhost (not exposed to network)
- No external access possible
- Temporary files auto-cleaned

**Mitigations:**
- Server only accepts localhost connections
- HTTPS for original download (if supported)
- Cached files encrypted (optional, future enhancement)
- Auto-cleanup after playback

---

## Scalability

### Adding New Formats

**Easy to add:**
1. Add to `VideoFormat` enum
2. Update platform players if needed
3. Update `FormatDetector` logic

**Example: Adding WebM:**
```kotlin
// 1. Add to enum
WEBM(extension = "webm", mimeTypes = listOf("video/webm"))

// 2. Already supported by ExoPlayer and VLC
// 3. Update detection if needed
```

### Adding New Ad Providers

Implement `AdPlayerInterface`:
```kotlin
class CustomAdProvider : AdPlayerInterface {
    // Your ad SDK integration
}
```

### Adding New Players

Implement `PlayerInterface`:
```kotlin
class CustomPlayerWrapper : PlayerInterface {
    // Your player implementation
}
```

---

## Future Enhancements

**Planned:**
- DRM support (Widevine, FairPlay)
- Offline downloads
- PiP (Picture-in-Picture)
- Background audio playback
- Chromecast support
- AirPlay optimization
- Subtitle support
- Multi-audio track support
- Quality selection UI

**Easy to add:**
- More video formats
- Different ad providers
- Custom player implementations
- Analytics integration

---

**Last Updated:** 2025-01-27  
**Version:** 1.0  
**Status:** ✅ Module Created, NOT Integrated
