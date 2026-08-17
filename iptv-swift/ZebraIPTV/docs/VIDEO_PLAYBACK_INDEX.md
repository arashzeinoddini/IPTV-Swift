# ZebraIPTV Video Playback Documentation Index

## Overview
This is a Kotlin Multiplatform IPTV application with native tvOS support. The video playback system uses a sophisticated architecture combining **AVPlayer**, **VLCKit**, and **FFmpeg** to support an extensive range of video formats and codecs on tvOS.

---

## Documentation Files

### 1. **CURRENT_VIDEO_PLAYBACK_ARCHITECTURE.md** (390 lines)
**Primary reference for understanding the overall system**

**Contents:**
- Complete system architecture and design philosophy
- Primary frameworks (AVPlayer, VLCKit, FFmpeg)
- Format detection system with all 8+ supported formats
- Codec checking and conversion pipelines
- Video player implementation with state management
- tvOS-specific optimizations and remote control handling
- Multiplatform architecture (Kotlin common + platform-specific)
- Full dependency breakdown
- Error handling and fallback strategies
- Streaming and adaptive playback features
- Architecture diagrams with data flows

**When to read:** Start here for a complete understanding of how video playback works.

---

### 2. **PLAYBACK_FILES_REFERENCE.md** (348 lines)
**Detailed file-by-file implementation guide**

**Contents:**
- All 18 key implementation files with descriptions
- Swift files:
  - VideoPlayerView.swift (1,100+ lines) - Main orchestrator
  - VideoCodecConverter.swift (288 lines) - Conversion logic
  - FFmpegConverter.swift (167 lines) - FFmpeg fallback
  - VLCPlayerWrapper_tvOS.swift (254 lines) - VLC integration
  - PlayerWrapper.swift (124 lines) - Simple wrapper
- Kotlin files:
  - VideoFormat.kt (81 lines) - Format enumeration
  - FormatDetector.kt (71 lines) - Smart detection
  - PlayerInterface.kt (76 lines) - Common contract
  - AVPlayerWrapper.kt / VLCPlayerWrapper.kt - Platform stubs
- Configuration files (Podfile, build.gradle.kts, Info.plist)
- File dependencies and relationships
- Quick navigation table ("To modify X → Go to Y")

**When to read:** When you need to find or modify specific implementation details.

---

### 3. **PLAYBACK_ARCHITECTURE_DIAGRAM.md** (592 lines)
**Visual reference with 10 detailed ASCII diagrams**

**Diagrams included:**
1. Overall application flow (tvOSApp → VideoPlayerView → Playback)
2. Format detection pipeline (4 detection methods)
3. Video codec conversion pipeline (4 conversion methods)
4. Playback state machine (IDLE → LOADING → READY → PLAYING)
5. Smart buffer caching strategy (30-second lookahead + backward seek)
6. Framework stack (SwiftUI → AVKit → AVFoundation/VLCKit → FFmpeg)
7. Kotlin multiplatform architecture (Common → Platform-specific)
8. Error recovery flow (graceful degradation)
9. Key decision points (branching logic)
10. Data flow from URL to playback (end-to-end)

**When to use:** When you want to visualize how components interact.

---

## Key System Components

### Primary Frameworks

| Framework | Version | Purpose | Formats |
|-----------|---------|---------|---------|
| AVPlayer | Built-in | Main playback engine | MP4, MOV, M4V, HLS |
| MobileVLCKit-tvOS | ~3.5.0 | Format/codec fallback | MKV, AVI, FLV, WebM + many legacy |
| FFmpeg | Latest | Codec conversion | All formats → H.264/AAC |
| AVFoundation | Built-in | Asset processing & export | All |

### Supported Formats

**Native (AVPlayer):**
- MP4 (MPEG-4)
- MOV (QuickTime)
- M4V (iTunes)
- HLS (HTTP Live Streaming/M3U8)

**Via VLCKit:**
- MKV (Matroska)
- AVI (Audio Video Interleave)
- FLV (Flash Video)
- WebM

**All others:** Converted on-device to MP4 (H.264 + AAC)

### Key Classes & Objects

**Swift (tvOS specific):**
- `VideoPlayerView` - Main SwiftUI view with preparation logic
- `PlayerView` - UIViewControllerRepresentable wrapping AVPlayerViewController
- `AdvancedPlayerCoordinator` - Event handling, caching, time observation
- `VideoCodecChecker` - Codec detection and compatibility checking
- `VideoCodecConverter` - Multi-method conversion orchestrator
- `FFmpegConverter` - FFmpeg command-line execution
- `VLCPlayerWrapper_tvOS` - VLC media player wrapper
- `VideoBufferCacheManager` - Intelligent segment caching

**Kotlin (Multiplatform):**
- `VideoFormat` - Enum of supported formats
- `FormatDetector` - Intelligent format detection from URLs
- `PlayerInterface` - Common player contract
- `AVPlayerWrapper` / `VLCPlayerWrapper` - Platform implementations

---

## Quick Navigation Guide

### Understanding a specific feature:

**Format Detection:**
- Theory: See ARCHITECTURE.md section "2. Format Detection Logic"
- Implementation: PLAYBACK_FILES_REFERENCE.md → FormatDetector.kt
- Visualization: DIAGRAM.md → "2. Format Detection Pipeline"

**Codec Conversion:**
- Theory: ARCHITECTURE.md section "3. Codec Checking & Conversion System"
- Implementation: PLAYBACK_FILES_REFERENCE.md → VideoCodecConverter.swift
- Visualization: DIAGRAM.md → "3. Codec Conversion Pipeline"

**Smart Caching:**
- Theory: ARCHITECTURE.md section "4. Buffer Management System"
- Implementation: PLAYBACK_FILES_REFERENCE.md → VideoBufferCacheManager
- Visualization: DIAGRAM.md → "5. Smart Buffer Caching Strategy"

**tvOS Features:**
- Theory: ARCHITECTURE.md section "5. tvOS-Specific Implementation"
- Implementation: PLAYBACK_FILES_REFERENCE.md → VideoPlayerView.swift
- Remote Control: Look for `pressesBegan()` in VideoPlayerView

**Error Handling:**
- Theory: ARCHITECTURE.md section "9. Error Handling & Fallback Strategy"
- Implementation: VideoPlayerView.swift (error state + conversion fallbacks)
- Visualization: DIAGRAM.md → "8. Error Recovery Flow"

---

## Modification Guide

### To add support for a new format:
1. Add to `VideoFormat.kt` enum
2. Update `FormatDetector.kt` detection logic
3. Update platform-specific player (AVPlayer/VLCKit compatibility)
4. Test with new video URL in DetailView.swift

### To change codec conversion method:
1. Edit `VideoCodecConverter.swift`
2. Modify conversion priority order (primary/secondary/tertiary)
3. Update progress callback handling
4. Test with MKV/AVI files

### To modify caching strategy:
1. Edit `VideoBufferCacheManager` in VideoPlayerView.swift
2. Change `maxCacheSizeMB`, buffer intervals, or cache location
3. Update JSON index persistence logic
4. Test with long video and seek operations

### To change error messages:
1. Modify `error` state in VideoPlayerView.swift
2. Update `formatInfo()` method for user-facing descriptions
3. Check `checkAndConvertIfNeeded()` for error scenarios

### To update dependencies:
1. CocoaPods: Edit `/appleApp/Podfile`
2. Gradle: Edit `/player/build.gradle.kts`
3. Run pod install / gradle build
4. Test all video formats

---

## Testing the Implementation

### Test Formats Available
The app has test videos configured in `MainContentView.swift`:
- **HLS**: https://dogus-live.daioncdn.net/kralpoptv/playlist.m3u8
- **MP4**: http://smartiptv.dnsco.xyz:8080/movie/1mbasir320/dgWG72X/16875.mp4
- **MKV**: http://smartiptv.dnsco.xyz:8080/movie/1mbasir320/dgWG72X/185889.mkv
- **AVI**: http://smartiptv.dnsco.xyz:8080/movie/1mbasir320/dgWG72X/185883.avi

### Testing Steps
1. Build and run on tvOS simulator/device
2. Navigate to: MainContentView → VideoView
3. Select a format tile to test
4. Observe:
   - Format detection working correctly
   - Playability check succeeding/failing as expected
   - Conversion progress (for MKV/AVI)
   - Playback starting and controls functioning
   - Smart caching during playback
   - Error handling when applicable

### Debugging
- Check Xcode console for print statements (📥, 🔍, ✅, ❌, 🎬, etc.)
- Look at cache directory: `~/.caches/VideoBufferCache/`
- Enable network debugging in Xcode
- Monitor FFmpeg/VLC process output

---

## Architecture Highlights

### Strengths
1. **Multi-framework approach** - AVPlayer + VLCKit + FFmpeg = maximum compatibility
2. **On-device conversion** - No server overhead, works offline
3. **Intelligent caching** - Smart segment caching reduces redundant conversions
4. **Progress tracking** - User sees conversion progress with UI updates
5. **Graceful fallbacks** - Multiple conversion strategies ensure high success
6. **tvOS optimized** - Remote control, focus management, TV UI patterns

### Limitations
1. **Conversion overhead** - Large files take time to convert
2. **Storage overhead** - 500 MB cache limit may be restrictive
3. **Battery impact** - Conversion is CPU/GPU intensive
4. **Format specificity** - Only MKV/AVI/FLV/WebM are auto-handled
5. **Client-side only** - No server-side proxy for streaming optimization

---

## Performance Considerations

### Conversion Time
- **AVFoundation**: 1-5 minutes (fastest, quality varies)
- **VLCKit**: 5-15 minutes (reliable, consistent quality)
- **FFmpeg**: 10-30 minutes (slowest, most compatible)

### Caching Benefits
- First playback of MKV: Wait for conversion
- Subsequent playbacks: Instant from cache
- Backward seek (>30s): Use cache if available
- Forward buffering: Automatic 30-second lookahead

### Network Considerations
- All HTTP connections allowed for configured domains
- HTTPS required for other domains
- HLS streams use adaptive bitrate (automatic)
- No proxy implementation yet (future enhancement)

---

## Related Documentation

**Also available in `/docs/`:**
- `TVOS_INTEGRATION_COMPLETE.md` - Integration status
- `TVOS_VLCKIT_STRATEGY.md` - VLC-specific strategies
- `TVOS_PLAYER_INTEGRATION.md` - Player integration details
- `SMART_BUFFERING.md` - Advanced buffering documentation

---

## Summary

The ZebraIPTV video playback system is a sophisticated, production-ready implementation that combines three major frameworks (AVPlayer, VLCKit, FFmpeg) to support playback of virtually any video format on tvOS. The architecture emphasizes:

- **Reliability** through multi-method fallback chains
- **Performance** through intelligent caching and format detection
- **User Experience** through progress tracking and error handling
- **Compatibility** by supporting 8+ formats natively and converting others

This documentation suite provides comprehensive coverage from high-level architecture to implementation details, making it suitable for both new team members and ongoing development.

---

**Last Updated:** November 9, 2025
**Documentation Version:** 1.0
**Scope:** Complete tvOS video playback implementation
