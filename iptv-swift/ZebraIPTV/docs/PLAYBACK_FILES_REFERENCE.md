# Video Playback Implementation - File Reference Guide

## Quick File Lookup

### Core Player Implementation Files

#### 1. VideoPlayerView.swift (1,100+ lines)
**Location**: `/appleApp/appleApp-tvOS/VideoPlayerView.swift`
**Purpose**: Main video player SwiftUI view and player coordination
**Key Classes**:
- `VideoPlayerView`: SwiftUI view managing playback preparation and error handling
- `PlayerView`: UIViewControllerRepresentable wrapping AVPlayerViewController
- `PlayerViewControllerWrapper`: UIViewController managing player and menu button handling
- `AdvancedPlayerCoordinator`: Handles playback events, caching, and buffer management
- `VideoCodecChecker`: Checks video codec compatibility
- `VideoBufferCacheManager`: Manages intelligent segment-based caching

**Key Methods**:
- `prepareVideoInBackground()`: Async preparation pipeline
- `checkAndConvertIfNeeded()`: Determines if conversion is needed
- `needsCodecCheck()`: Returns true for MKV/AVI formats
- `formatInfo()`: User-friendly format descriptions

**State Variables**:
```swift
@State private var showPlayer: Bool
@State private var error: String?
@State private var isLoading: Bool
@State private var isConverting: Bool
@State private var conversionProgress: Double
@State private var convertedAsset: AVURLAsset?
@State private var readyToPlay: Bool
```

#### 2. VideoCodecConverter.swift (288 lines)
**Location**: `/appleApp/appleApp-tvOS/VideoCodecConverter.swift`
**Purpose**: Multi-method video codec conversion with fallback strategy
**Key Classes**:
- `VideoCodecConverter`: Main converter orchestrating fallback chain
- `FFmpegKitConverter`: Wrapper for FFmpegKit library conversion
- (FFmpegConverter: See separate file below)

**Conversion Methods** (in priority order):
1. `convertWithAVFoundation()`: Uses AVAssetExportSession
2. `convertWithVLCKit()`: Uses MobileVLCKit-tvOS transcoding
3. `convertWithFFmpeg()`: Uses FFmpeg as last resort

**Key Method**:
```swift
static func convertToH264(
    asset: AVURLAsset,
    outputURL: URL,
    progressCallback: ((Double) -> Void)? = nil
) async throws -> URL
```

#### 3. FFmpegConverter.swift (167 lines)
**Location**: `/appleApp/appleApp-tvOS/FFmpegConverter.swift`
**Purpose**: FFmpeg-based video conversion fallback
**Key Classes**:
- `FFmpegConverter`: Command-line FFmpeg wrapper
- `FFmpegKitConverter`: FFmpegKit library wrapper (conditional)

**Key Features**:
- Finds FFmpeg binary in bundle or frameworks
- Builds FFmpeg command arguments
- Executes FFmpeg via Process (async)
- Parses progress from FFmpeg output

**Key Command**:
```
ffmpeg -i input -c:v libx264 -preset medium -crf 23 -c:a aac -b:a 128k -movflags +faststart output.mp4
```

#### 4. VLCPlayerWrapper_tvOS.swift (254 lines)
**Location**: `/appleApp/appleApp-tvOS/VLCPlayerWrapper_tvOS.swift`
**Purpose**: VLCKit integration for direct playback and transcoding
**Key Classes**:
- `VLCPlayerWrapper_tvOS`: ObservableObject for VLC player state
- `VLCPlayerView_tvOS`: UIViewRepresentable for VLC rendering
- `VideoPlayerStrategy`: Strategy pattern for player selection

**Key Features**:
- Wraps VLCMediaPlayer from MobileVLCKit
- Observes player state changes via notifications
- Provides play/pause/seek controls
- Fallback for unsupported formats

**Player Selection Logic** (VideoPlayerStrategy):
```swift
static func selectPlayer(for url: String, format: VideoFormat) -> PlayerType {
    switch format {
    case .mp4, .mov, .m4v, .hls:
        return .avPlayer
    case .mkv, .flv, .webm, .avi:
        return .vlcKit (if available, else .avPlayer)
    default:
        return .avPlayer
    }
}
```

#### 5. BufferCacheManager.swift (separate or in VideoPlayerView.swift)
**Location**: Integrated in `/appleApp/appleApp-tvOS/VideoPlayerView.swift` (lines 220-384)
**Purpose**: Intelligent segment-based cache management
**Key Class**:
- `VideoBufferCacheManager`: Singleton managing video segment cache

**Key Features**:
- Max cache size: 500 MB
- JSON index persistence
- Auto-cleanup when threshold exceeded
- Segment tracking by start/end times

**Key Methods**:
```swift
func cacheSegment(videoURL: String, asset: AVURLAsset, 
                  startTime: TimeInterval, endTime: TimeInterval) async throws -> URL
func getCachedURL(for videoURL: String, seekTime: TimeInterval) -> URL?
func shouldCache(currentTime: TimeInterval, previousTime: TimeInterval) -> Bool
```

#### 6. CodecChecker.swift (separate or in VideoPlayerView.swift)
**Location**: Integrated in `/appleApp/appleApp-tvOS/VideoPlayerView.swift` (lines 153-217)
**Purpose**: Codec detection and compatibility checking
**Key Class**:
- `VideoCodecChecker`: Static codec analysis

**Key Features**:
- Extracts video/audio track format descriptions
- Maps FourCharCode to codec names
- Detects H.264/AAC compatibility

**Key Method**:
```swift
static func checkCodecs(asset: AVURLAsset) async -> 
    (videoCodec: String?, audioCodec: String?, isH264Compatible: Bool)
```

#### 7. PlayerWrapper.swift (124 lines)
**Location**: `/appleApp/appleApp-tvOS/PlayerWrapper.swift`
**Purpose**: Simple AVPlayer wrapper (backup/legacy)
**Key Class**:
- `PlayerWrapper`: ObservableObject with basic player controls

**Key Features**:
- Basic play/pause/seek
- Duration tracking
- Loading state management
- Error handling

### Kotlin Multiplatform Files

#### 8. VideoFormat.kt
**Location**: `/player/src/commonMain/kotlin/ir/zebraiptv/zebraiptv/VideoFormat.kt`
**Purpose**: Shared video format enumeration across all platforms
**Key Enum**:
```kotlin
enum class VideoFormat(
    val extension: String,
    val mimeTypes: List<String>,
    val isStreamingProtocol: Boolean = false
)
```

**Formats**:
- MP4, MOV, M4V, HLS, MKV, FLV, WEBM, AVI, UNKNOWN

**Key Methods**:
- `fromUrl(url: String)`: Detect format from URL
- `fromMimeType(mimeType: String)`: Detect from MIME type
- `needsSpecialHandling(format: VideoFormat)`: Check if conversion needed

#### 9. FormatDetector.kt
**Location**: `/player/src/commonMain/kotlin/ir/zebraiptv/zebraiptv/FormatDetector.kt`
**Purpose**: Intelligent format detection with multiple strategies
**Key Object**:
- `FormatDetector`: Singleton with detection methods

**Detection Methods**:
1. URL extension (.mp4, .mkv, etc.)
2. Query parameters (format=mp4)
3. MIME type matching
4. URL content inspection (m3u8, .mp4 strings)

**Key Methods**:
```kotlin
fun detect(url: String): VideoFormat
fun detect(url: String, mimeType: String?): VideoFormat
fun isUniversallySupported(format: VideoFormat): Boolean
fun needsAlternativePlayer(format: VideoFormat): Boolean
```

#### 10. PlayerInterface.kt
**Location**: `/player/src/commonMain/kotlin/ir/zebraiptv/zebraiptv/PlayerInterface.kt`
**Purpose**: Common player contract across platforms
**Key Interface**:
- `PlayerInterface`: Common API all players must implement

**Key Methods**:
```kotlin
interface PlayerInterface {
    suspend fun prepare(url: String, format: VideoFormat = VideoFormat.fromUrl(url))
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

#### 11. AVPlayerWrapper.kt
**Location**: `/player/src/appleMain/kotlin/ir/zebraiptv/zebraiptv/AVPlayerWrapper.kt`
**Purpose**: Kotlin wrapper for AVPlayer (mostly stub - Swift implementation preferred)
**Key Class**:
- `AVPlayerWrapper`: Implements PlayerInterface

**Status**: Partially implemented - main logic is in Swift

#### 12. VLCPlayerWrapper.kt
**Location**: `/player/src/appleMain/kotlin/ir/zebraiptv/zebraiptv/VLCPlayerWrapper.kt`
**Purpose**: Kotlin wrapper for VLC (mostly stub - Swift implementation preferred)
**Key Class**:
- `VLCPlayerWrapper`: Implements PlayerInterface

**Status**: Partially implemented - main logic is in Swift

### Configuration & Build Files

#### 13. Podfile
**Location**: `/appleApp/Podfile`
**Purpose**: CocoaPods dependencies for tvOS
**Key Pods**:
```ruby
pod 'MobileVLCKit-tvOS', '~> 3.5.0'  # Installed
# pod 'mobile-ffmpeg-full', '~> 4.4.0'  # Optional
# pod 'GoogleAds-IMA-tvOS-SDK', '~> 4.9.0'  # Optional
```

#### 14. player/build.gradle.kts
**Location**: `/player/build.gradle.kts`
**Purpose**: Gradle build configuration for player module
**Key Features**:
- Kotlin Multiplatform setup
- tvOS target configuration
- Dependency management

#### 15. Info.plist
**Location**: `/appleApp/appleApp-tvOS/Info.plist`
**Purpose**: tvOS app configuration
**Key Settings**:
- NSAppTransportSecurity: Allows HTTP loads
- Whitelisted domains: smartiptv.dnsco.xyz, dogus-live.daioncdn.net

### Integration & Navigation Files

#### 16. DetailView.swift
**Location**: `/appleApp/appleApp-tvOS/DetailView.swift`
**Purpose**: Content detail view that launches video player
**Key Features**:
- Format selection tiles
- Video URL test endpoints
- Navigation to VideoPlayerView

#### 17. MainContentView.swift
**Location**: `/appleApp/appleApp-tvOS/MainContentView.swift`
**Purpose**: Main navigation and content routing
**Key Features**:
- Video test player integration
- Player test view with multiple formats
- Format information display

#### 18. tvOSApp.swift
**Location**: `/appleApp/appleApp-tvOS/tvOSApp.swift`
**Purpose**: App entry point and dependency initialization
**Key Features**:
- Accessibility config setup
- DI/Koin initialization
- Root scene configuration

## File Dependencies

### Core Player Flow
```
tvOSApp.swift
    ↓
ContentView.swift
    ↓
MainContentView.swift
    ↓
DetailView.swift
    ↓
VideoPlayerView.swift
    ├─→ VideoCodecChecker (check codecs)
    ├─→ VideoCodecConverter (convert if needed)
    │   ├─→ AVFoundation (primary)
    │   ├─→ VLCPlayerWrapper_tvOS (secondary)
    │   └─→ FFmpegConverter (tertiary)
    ├─→ PlayerView (AVPlayer UI)
    ├─→ VLCPlayerView_tvOS (if VLC used)
    └─→ AdvancedPlayerCoordinator (playback events)
        └─→ VideoBufferCacheManager (caching)
```

### Kotlin Layer
```
VideoFormat.kt
    ↓
FormatDetector.kt
    ↓
PlayerInterface.kt
    ↓
AVPlayerWrapper.kt / VLCPlayerWrapper.kt (stubs)
    ↓
[Swift implementations]
```

## Key File Locations Summary

| Component | File | Type | Size |
|-----------|------|------|------|
| Main Player | VideoPlayerView.swift | Swift | 1100+ lines |
| Conversion | VideoCodecConverter.swift | Swift | 288 lines |
| FFmpeg Fallback | FFmpegConverter.swift | Swift | 167 lines |
| VLC Playback | VLCPlayerWrapper_tvOS.swift | Swift | 254 lines |
| Format Detection | FormatDetector.kt | Kotlin | 71 lines |
| Format Enum | VideoFormat.kt | Kotlin | 81 lines |
| Player Interface | PlayerInterface.kt | Kotlin | 76 lines |
| Config | Podfile | Ruby | 15 lines |
| Config | Info.plist | XML | 62 lines |

## Quick Navigation

### To modify...

**Video playback behavior** → `VideoPlayerView.swift`
**Format support** → `VideoFormat.kt` or `FormatDetector.kt`
**Codec conversion** → `VideoCodecConverter.swift`
**VLC fallback** → `VLCPlayerWrapper_tvOS.swift`
**FFmpeg fallback** → `FFmpegConverter.swift`
**Error messages** → `VideoPlayerView.swift` (error property)
**Caching strategy** → `VideoBufferCacheManager` in `VideoPlayerView.swift`
**Dependencies** → `Podfile` or `player/build.gradle.kts`
**Network settings** → `Info.plist`
**tvOS controls** → `VideoPlayerView.swift` (remote handling)
