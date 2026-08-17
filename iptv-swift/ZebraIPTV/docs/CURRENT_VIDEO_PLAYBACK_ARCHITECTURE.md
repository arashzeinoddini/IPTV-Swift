# ZebraIPTV tvOS Video Playback Implementation Summary

## Project Overview
This is a **Kotlin Multiplatform (KMP)** IPTV/Video Streaming application with native tvOS support. The project uses Kotlin for backend logic shared across platforms (Android, iOS, tvOS, Web) with native Swift/SwiftUI implementations for the Apple TV interface.

## Current Video Playback Architecture

### 1. Primary Video Playback Frameworks

#### AVPlayer (Apple's Native Framework)
- **Primary Framework**: AVKit with AVPlayer for tvOS
- **Location**: Embedded within VideoPlayerView.swift
- **Supported Formats**: 
  - MP4, MOV, M4V (natively supported)
  - HLS (HTTP Live Streaming/M3U8)
- **Implementation**: UIViewControllerRepresentable wrapper around AVPlayerViewController
- **Status**: Fully implemented and functional

#### VLCKit for tvOS (Conditional)
- **Framework**: MobileVLCKit-tvOS ~3.5.0 (via CocoaPods)
- **Conditional Import**: `#if canImport(MobileVLCKit)`
- **Location**: 
  - VLCPlayerWrapper_tvOS.swift (ObservableObject wrapper)
  - VideoPlayerView.swift (UIViewRepresentable integration)
- **Supported Formats**: MKV, FLV, WebM, AVI (formats not natively supported by AVPlayer)
- **Status**: Integrated with fallback mechanism
- **Usage**: Activated when file format detection indicates unsupported codec

### 2. Format Detection Logic

#### Format Detection System
**File**: `/player/src/commonMain/kotlin/ir/zebraiptv/zebraiptv/FormatDetector.kt`

```kotlin
VideoFormat Enum (Shared Across Platforms):
- MP4: "video/mp4", "application/mp4"
- MOV: "video/quicktime", "video/mov"
- M4V: "video/x-m4v"
- HLS: "application/x-mpegURL", "application/vnd.apple.mpegurl" (streaming)
- MKV: "video/x-matroska", "video/mkv"
- FLV: "video/x-flv", "video/flv"
- WEBM: "video/webm"
- AVI: "video/x-msvideo", "video/avi"
- UNKNOWN: fallback format
```

**Detection Methods**:
1. Extension-based detection (.mp4, .mkv, etc.)
2. Query parameter detection (format=mp4)
3. MIME type detection
4. URL content inspection (m3u8, .mp4 in URL strings)

**Classification**:
- **Universally Supported**: MP4, MOV, M4V, HLS
- **Requires Special Handling**: MKV, FLV, WEBM, AVI

### 3. Codec Checking & Conversion System

#### VideoCodecChecker Class
**Location**: VideoPlayerView.swift (lines 153-217)

**Functionality**:
- Loads video and audio tracks asynchronously
- Extracts codec information (H.264, AAC, etc.)
- Determines H.264/AAC compatibility
- Returns: (videoCodec, audioCodec, isH264Compatible)

**Codec Detection**:
- Uses AVAssetTrack.formatDescriptions
- Extracts FourCharCode codec types
- Maps to human-readable codec names (e.g., "avc1" → H.264)

#### VideoCodecConverter Class
**Location**: VideoCodecConverter.swift (288 lines)

**Conversion Strategy** (Multi-level Fallback):
1. **Primary**: AVFoundation (AVAssetExportSession)
   - Uses "HighestQuality" or compatible preset
   - Output: MP4 with H.264 video + AAC audio
   - Progress tracking via export session

2. **Secondary**: VLCKit-tvOS (if available)
   - Transcode command: `vcodec=h264,acodec=aac`
   - Detects completion via notification center
   - Progress tracking via player position

3. **Tertiary**: FFmpeg (as last resort)
   - Via FFmpegKit library or command-line FFmpeg
   - Command: `ffmpeg -i input -c:v libx264 -preset medium -c:a aac output.mp4`
   - Progress parsing from FFmpeg output timestamps

**Output Format**: Always MP4 with H.264/AAC (tvOS standard)

### 4. Video Player Implementation

#### Main Components

**VideoPlayerView (SwiftUI View)**
- **Location**: VideoPlayerView.swift (~1,100 lines)
- **State Management**:
  - showPlayer: bool (toggle between preparation and playback)
  - isLoading: bool
  - isConverting: bool (conversion in progress)
  - conversionProgress: Double (0.0-1.0)
  - readyToPlay: bool
  - error: String? (error messages)
- **Preparation Pipeline**:
  1. Determine if format needs codec checking (MKV/AVI)
  2. Load asset and check playability
  3. If not playable, attempt conversion
  4. If conversion fails, try VLCKit fallback
  5. Otherwise, prepare for direct playback

**PlayerView (UIViewControllerRepresentable)**
- **Location**: VideoPlayerView.swift (lines 402-517)
- **Wraps**: AVPlayerViewController
- **Coordinator**: AdvancedPlayerCoordinator (handles events and caching)
- **Event Handling**:
  - .AVPlayerItemFailedToPlayToEndTime
  - .AVPlayerItemNewErrorLogEntry
  - Menu button (tvOS) for dismiss

**AdvancedPlayerCoordinator (NSObject)**
- **Location**: VideoPlayerView.swift (lines 8-151)
- **Features**:
  - Periodic time observer (1-second intervals)
  - Active segment caching during playback
  - Proactive buffer-ahead (30 seconds forward)
  - Cache validation for seek operations
  - Error handling and logging

#### Buffer Management System

**VideoBufferCacheManager**
- **Location**: VideoPlayerView.swift (lines 220-384)
- **Purpose**: Intelligent segment-based caching
- **Cache Location**: `.cachesDirectory/VideoBufferCache`
- **Max Cache Size**: 500 MB
- **Operations**:
  - Segment caching with start/end times
  - Cache index persistence (JSON)
  - Automatic cleanup when size exceeded
  - Seek-time based cache retrieval

**Caching Strategy**:
- **During Playback**: Cache 5+ second segments while watching
- **Proactive**: Buffer 30 seconds ahead automatically
- **On Seek**: Only cache if seeking backward >30 seconds
- **Export**: Uses AVAssetExportSession to create MP4 cache files

### 5. tvOS-Specific Implementation

#### tvOS Integration Points
**Location**: appleApp/appleApp-tvOS directory

**Files**:
- VideoPlayerView.swift (primary player)
- VideoCodecConverter.swift (conversion logic)
- FFmpegConverter.swift (fallback conversion)
- VLCPlayerWrapper_tvOS.swift (VLC integration)
- BufferCacheManager.swift (caching)
- CodecChecker.swift (codec detection)

**tvOS-Specific Features**:
- Focus management (tvOS navigation)
- Remote control handling (menu button for dismiss)
- Layout optimization for TV screens
- Fallback UI when formats unsupported
- Progress UI during conversion

#### Remote Control Handling
**Location**: VideoPlayerView.swift (lines 540-570)

```swift
// Menu button handling
press.type == .menu → dismiss video, return to content list
```

#### Focus Management
- Play button focus on preparation screen
- Auto-focus transitions on state changes
- Button scaling effects on focus
- tvOS FocusSection for better navigation

### 6. Multiplatform Architecture

#### Kotlin Shared Module
**Location**: `/player/src/commonMain/kotlin/`

**Core Interfaces**:
- `PlayerInterface`: Common player contract
- `VideoFormat`: Enum of all supported formats
- `FormatDetector`: Format detection logic
- `PlaybackState`, `PlayerEvent`, `PlayerState`: State management

**Supported Methods**:
```kotlin
interface PlayerInterface {
  suspend fun prepare(url: String, format: VideoFormat)
  suspend fun play(url: String? = null, format: VideoFormat? = null)
  fun pause() / fun resume()
  fun seekTo(positionMs: Long)
  fun setPlaybackSpeed(speed: Float)
  fun setVolume(volume: Float)
  fun getSubtitleTracks() / fun setSubtitleTrack(trackId: String?)
  fun getAudioTracks() / fun setAudioTrack(trackId: String)
  fun getQualityLevels() / fun setQualityLevel(levelId: String?)
}
```

#### Platform-Specific Implementations

**tvOS** (`/player/src/appleMain/kotlin/`):
- AVPlayerWrapper.kt (stub - mainly Swift implementation)
- VLCPlayerWrapper.kt (stub - mainly Swift implementation)

**Android** (`/player/src/androidMain/kotlin/`):
- ExoPlayerWrapper.kt (main implementation)
- ExoPlayerImaAds.kt (ad support)

### 7. Dependencies & Frameworks

#### iOS/tvOS Specific (Podfile)
```
platform :tvos, '14.0'
pod 'MobileVLCKit-tvOS', '~> 3.5.0' (installed)
pod 'mobile-ffmpeg-full', '~> 4.4.0' (optional)
pod 'GoogleAds-IMA-tvOS-SDK', '~> 4.9.0' (optional)
```

#### Native Frameworks (Built-in)
- AVKit (video playback UI)
- AVFoundation (video processing)
- Foundation (core utilities)

#### Kotlin Multiplatform Dependencies
- kotlinx.coroutines
- kotlinx.serialization
- Koin (dependency injection)

### 8. Current Video Format Support

#### Natively Supported (AVPlayer)
- MP4 (MPEG-4)
- MOV (QuickTime)
- M4V (iTunes video)
- HLS (HTTP Live Streaming)

#### Supported via VLCKit
- MKV (Matroska)
- AVI (Audio Video Interleave)
- FLV (Flash Video)
- WebM
- + Many legacy formats

#### Conversion Pipeline
- All unsupported formats can be converted to MP4 (H.264/AAC)
- Conversion happens on-device before playback
- Cached for future use

### 9. Error Handling & Fallback Strategy

#### Multi-Level Fallback Chain
1. **Try Direct Playback** (AVPlayer)
   - Success → Play immediately
   - Failure → Check codec compatibility

2. **Codec Compatibility Check**
   - H.264/AAC → Direct playback with AVPlayer
   - Other codecs → Attempt conversion

3. **Format Conversion** (Priority order)
   - AVFoundation export (fastest)
   - VLCKit transcoding (if available)
   - FFmpeg conversion (most compatible)

4. **VLCKit Direct Playback** (if conversion fails)
   - Bypasses conversion entirely
   - Handles unsupported codecs natively

#### Error Messages
- "Video format may not be supported"
- "Failed to check video codecs"
- "Cannot convert this video file"
- "AVFoundation cannot read the file format"

### 10. Streaming & Playback Features

#### HLS Support
- Native AVPlayer HLS playback
- Automatic quality selection
- Progressive streaming

#### Playback Controls
- Play/Pause
- Seek (forward/backward)
- Playback speed control
- Volume control (via PlayerInterface)

#### Adaptive Features
- Smart buffering strategies
- Network-aware quality selection
- Segment caching during playback
- Proactive pre-buffering

## Key Implementation Characteristics

### Strengths
1. **Multi-framework approach**: Combines AVPlayer + VLCKit + FFmpeg for maximum format support
2. **On-device conversion**: No server-side transcoding required
3. **Intelligent caching**: Smart segment caching reduces repeated conversions
4. **Progress tracking**: User feedback during long conversions
5. **Graceful fallbacks**: Multiple conversion strategies ensure high success rate
6. **tvOS optimized**: Remote control handling, focus management, TV UI patterns

### Limitations
1. **Conversion overhead**: Large/complex files take time to convert
2. **Storage overhead**: Caching requires disk space (500 MB limit)
3. **Battery impact**: Conversion is CPU/GPU intensive
4. **Format specificity**: Only MKV/AVI/FLV/WebM are auto-converted; others may fail
5. **No server-side proxying**: All conversion happens client-side

## Architecture Diagram

```
VideoPlayerView (SwiftUI)
    ↓
    ├─→ Format Detection (URL → VideoFormat)
    ├─→ Asset Loading (AVURLAsset)
    ├─→ Playability Check
    │   ├─→ Yes: Direct AVPlayer
    │   └─→ No: Enter Codec Check
    │
    ├─→ Codec Checking (if MKV/AVI)
    │   ├─→ H.264/AAC: Direct playback
    │   └─→ Other codecs: Attempt conversion
    │
    └─→ Conversion Pipeline
        ├─→ AVFoundation (Primary)
        ├─→ VLCKit (Secondary)
        ├─→ FFmpeg (Tertiary)
        └─→ VLCKit direct play (Fallback)

        ↓ Result
        
    AVPlayerViewController + AdvancedPlayerCoordinator
        ├─→ Playback controls
        ├─→ Time observer
        ├─→ Error handling
        └─→ Smart buffering + caching
```

## Video URL Handling

### Supported URL Schemes
- HTTP/HTTPS (streaming)
- Local file paths
- M3U8 playlists (HLS)

### Example Test URLs
```swift
HLS: "https://dogus-live.daioncdn.net/kralpoptv/playlist.m3u8"
MP4: "http://smartiptv.dnsco.xyz:8080/movie/1mbasir320/dgWG72X/16875.mp4"
MKV: "http://smartiptv.dnsco.xyz:8080/movie/1mbasir320/dgWG72X/185889.mkv"
AVI: "http://smartiptv.dnsco.xyz:8080/movie/1mbasir320/dgWG72X/185883.avi"
```

## Security Considerations

### Network Security
- App allows arbitrary HTTP loads (NSAppTransportSecurity)
- Specific domains whitelisted for insecure HTTP:
  - smartiptv.dnsco.xyz
  - dogus-live.daioncdn.net

### File Access
- Cache directory in system caches (safe cleanup)
- No persistent storage of converted videos outside app
- Temporary FFmpeg process execution

## Future Enhancements / Gaps

1. **Ad Support Framework**: IMA SDK references present but not fully implemented
2. **Proxy Server**: References to LocalProxyServer.kt suggest future proxy implementation
3. **Quality Selection**: Quality level tracking but not fully exposed in UI
4. **Subtitle Support**: SubtitleTrack interface present but no UI implementation
5. **Audio Track Selection**: AudioTrack support present but limited UI
6. **Server-side Conversion**: Could reduce client-side load via proxy
7. **Hardware Acceleration**: Could utilize tvOS GPU for conversion

