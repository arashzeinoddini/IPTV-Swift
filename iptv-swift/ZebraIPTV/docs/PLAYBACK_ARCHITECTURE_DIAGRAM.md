# Video Playback Architecture - Visual Diagrams

## 1. Overall Application Flow

```
┌─────────────────────────────────────────────────────────────────┐
│                        tvOS App Entry                           │
│                       tvOSApp.swift                             │
└────────────────────────┬────────────────────────────────────────┘
                         │
                         ↓
        ┌────────────────────────────────┐
        │       ContentView.swift          │
        │   (Navigation Root)              │
        └────────────┬───────────────────┘
                     │
                     ↓
        ┌────────────────────────────────┐
        │    MainContentView.swift        │
        │  (Navigation Router)             │
        └────────────┬───────────────────┘
                     │
        ┌────────────┴────────────────────────────┐
        │                                         │
        ↓                                         ↓
┌──────────────────┐                    ┌──────────────────┐
│   DetailView     │                    │   VideoView      │
│  (Content list)  │                    │ (Test videos)    │
└────────┬─────────┘                    └────────┬─────────┘
         │                                       │
         └───────────────┬───────────────────────┘
                         │
                         ↓
                ┌─────────────────────┐
                │ VideoPlayerView.swift │  ← Main Player Logic
                │  (SwiftUI View)       │
                └──────────┬────────────┘
                           │
                ┌──────────┴──────────┐
                │                     │
                ↓                     ↓
        ┌──────────────┐      ┌──────────────┐
        │ Format Check │      │ Asset Load   │
        │ & Detect     │      │ & Validate   │
        └──────┬───────┘      └──────┬───────┘
               │                     │
               └──────────┬──────────┘
                          ↓
                    Is Playable?
                    /          \
                YES/             \NO
               /                   \
              ↓                     ↓
        Direct Play         Check Codecs
        ┌─────────┐          ┌─────────────┐
        │AVPlayer │          │VideoCodec   │
        │         │          │Checker      │
        └────┬────┘          └──────┬──────┘
             │                      │
             │                 Is H.264/AAC?
             │                 /          \
             │             YES/             \NO
             │            /                  \
             │           ↓                    ↓
             │       Direct Play         Convert Video
             │       ┌─────────┐         ┌──────────────┐
             │       │AVPlayer │         │Conversion    │
             │       │         │         │Pipeline      │
             │       └────┬────┘         └──────┬───────┘
             │            │                     │
             │            └──────────┬──────────┘
             │                       │
             └───────────┬───────────┘
                         │
                         ↓
        ┌────────────────────────────────┐
        │  PlayerView / AVPlayerViewController│
        │         + Coordinator           │
        └──────────────┬─────────────────┘
                       │
        ┌──────────────┴──────────────┐
        │                             │
        ↓                             ↓
┌──────────────┐            ┌─────────────────────┐
│Playback      │            │AdvancedPlayerCoord  │
│Controls      │            │ - Time Observer     │
│              │            │ - Error Handling    │
│              │            │ - Smart Caching     │
└──────────────┘            └─────────────────────┘
                                     │
                                     ↓
                            ┌─────────────────────┐
                            │VideoBufferCacheMgr  │
                            │ - Segment Caching   │
                            │ - Cache Index       │
                            │ - Auto Cleanup      │
                            └─────────────────────┘
```

## 2. Format Detection Pipeline

```
┌──────────────────────────────────┐
│  Video URL Provided              │
│  "http://example.com/video.mkv"  │
└────────────────┬─────────────────┘
                 │
                 ↓
    ┌────────────────────────────┐
    │  FormatDetector.detect()   │
    │  (Kotlin Multiplatform)    │
    └────────────┬───────────────┘
                 │
        ┌────────┴────────┬──────────┬──────────┐
        │                 │          │          │
        ↓                 ↓          ↓          ↓
    Extension         Query Param   MIME Type  URL Content
    Check             Check         Check      Inspection
    (.mkv → MKV)      (format=mp4)  (video/*)  (contains "m3u8"?)
        │                 │          │          │
        └────────┬────────┴──────────┴──────────┘
                 │
                 ↓
    ┌─────────────────────────────┐
    │  VideoFormat Enum           │
    │  (MP4 | MOV | M4V | HLS |   │
    │   MKV | FLV | WEBM | AVI)   │
    └────────────┬────────────────┘
                 │
        ┌────────┴────────┐
        │                 │
        ↓                 ↓
    Universally         Special
    Supported           Handling
    (MP4, HLS)          (MKV, AVI)
        │                 │
        │                 ↓
        │      ┌────────────────────┐
        │      │ Needs Codec Check  │
        │      │ & Conversion Path  │
        │      └────────────────────┘
        │
        ↓
    Ready for Playback
```

## 3. Video Codec Conversion Pipeline

```
┌────────────────────────────────────────┐
│  VideoCodecConverter.convertToH264()   │
│  Input: AVURLAsset                     │
│  Output: MP4 with H.264/AAC            │
└──────────────┬───────────────────────┘
               │
    ┌──────────┴──────────┐
    │                     │
    ↓                     ↓
METHOD 1:           METHOD 2:
AVFoundation        VLCKit
┌──────────────┐  ┌──────────────┐
│AVAssetExport │  │VLCMediaPlayer│
│Session       │  │(if available)│
│              │  │              │
│• Fastest     │  │• Reliable    │
│• High Quality│  │• Fallback    │
│• Direct iOS  │  │• Transcode   │
└──────┬───────┘  └──────┬───────┘
       │                 │
       └────────┬────────┘
                │
          FAILED? 
            │
            ↓
METHOD 3:
FFmpeg
┌──────────────────┐
│FFmpegKit or      │
│Command-line      │
│ffmpeg -i input   │
│  -c:v libx264    │
│  -c:a aac        │
│  output.mp4      │
│                  │
│• Last Resort     │
│• Most Compatible │
│• Slowest         │
└──────┬───────────┘
       │
       STILL FAILED?
       │
       ↓
METHOD 4:
Direct VLC Playback
┌──────────────────┐
│VLCPlayerView     │
│VLCMediaPlayer    │
│(bypass convert)  │
│                  │
│• Works w/ any    │
│  codec           │
│• Native support  │
└──────────────────┘
```

## 4. Playback State Machine

```
                    ┌─────────────┐
                    │   IDLE      │
                    │ (No Video)  │
                    └──────┬──────┘
                           │
                   User selects video
                           │
                           ↓
                    ┌─────────────┐
                    │  LOADING    │◄────────┐
                    │  (Checking  │         │
                    │   format)   │         │
                    └──────┬──────┘    Error/Retry
                           │
                ┌──────────┴──────────┐
                │                     │
                ↓                     ↓
        Is playable?          Check codec
        /         \           compatibility
       YES         NO              │
      /             \             │
     ↓               ↓            ↓
  READY         CONVERTING   H.264/AAC?
 (AVPlayer)    (Progress UI) /       \
  PLAYING       ┌──────┐     YES      NO
                │ 0%.. │     │         │
                │ 50%  │     │      CONVERTING
                │ 100% │     │      (H.264 codec)
                └──┬───┘     │         │
                   │         │         ↓
              Conversion     │    FAILED?
              Complete?      │      /    \
                │            │    YES    NO
                ↓            │    /       │
            READY            ↓   ↓       ↓
          (Use Converted)  ERROR RETRYING...
              │            (Show   or
              │             Message) VLC Fallback
              │
              └────────┬────────┘
                       │
                       ↓
                   ┌───────────┐
                   │  PLAYING  │◄──────────┐
                   │(AVPlayer) │           │
                   └─────┬─────┘   Seek/Resume
                         │
                    ┌────┴────┐
                    │          │
                 PAUSE      END
                    │          │
                    ↓          ↓
                 PAUSED    FINISHED
                    │          │
                    └─────┬────┘
                          │
                          ↓
                      IDLE
```

## 5. Smart Buffer Caching Strategy

```
┌───────────────────────────────────────────────┐
│         During Playback                       │
│         Current Position: ▶ 2:30              │
└───────────────────────┬───────────────────────┘
                        │
              Time Observer (every 1s)
                        │
        ┌───────────────┼───────────────┐
        │               │               │
        ↓               ↓               ↓
   Time advance    Check buffer   Update position
   > 0 & < 2s?     every 5s       tracking
        │               │               │
        YES             │               │
        │               ↓               │
        │         Time to buffer?       │
        │         (every 5s)            │
        │              │                │
        │              YES              │
        │              │                │
        │              ↓                │
        ├─→ Cache played segment    ◄──┤
        │   (current ± 2.5s)            │
        │                               │
        │   ├─ Only if >5s long         │
        │   ├─ Storage to disk          │
        │   └─ Index in JSON            │
        │                               │
        └───────────────┬───────────────┘
                        │
                        ↓
            ┌──────────────────────┐
            │ Proactive Buffering  │
            │ (30 seconds ahead)   │
            │                      │
            │ targetTime =         │
            │   currentTime + 30s  │
            │                      │
            │ if not cached:       │
            │  ├─ Export segment   │
            │  ├─ Save to disk     │
            │  └─ Update index     │
            └──────────────────────┘
                        │
                        ↓
            ┌──────────────────────┐
            │ On Seek Backward     │
            │ > 30 seconds         │
            │                      │
            │ Check cache for      │
            │ target position      │
            │                      │
            │ if found:            │
            │  └─ Use cached file  │
            │                      │
            │ if not:              │
            │  └─ Fetch live stream│
            └──────────────────────┘
                        │
                        ↓
            ┌──────────────────────┐
            │ Cache Management     │
            │                      │
            │ Max Size: 500 MB     │
            │                      │
            │ When exceeded:       │
            │  ├─ Delete oldest    │
            │  ├─ segments first   │
            │  └─ Update index     │
            └──────────────────────┘
```

## 6. Framework Stack

```
                     ┌─────────────────────┐
                     │   SwiftUI Layer     │
                     │   (VideoPlayerView) │
                     └──────────┬──────────┘
                                │
                    ┌───────────┴──────────┐
                    │                      │
                    ↓                      ↓
            ┌──────────────┐      ┌───────────────┐
            │  AVKit       │      │  UIKit        │
            │  AVPlayer    │      │  UIViewController
            │              │      │                
            │• Native video│      │• Remote control
            │• MP4, HLS    │      │• TV UI patterns
            └──────┬───────┘      └────────┬───────┘
                   │                       │
                   └───────────┬───────────┘
                               │
                ┌──────────────┴──────────────┐
                │                             │
                ↓                             ↓
        ┌──────────────┐          ┌─────────────────┐
        │ AVFoundation │          │ MobileVLCKit    │
        │              │          │ (Conditional)   │
        │• Conversion  │          │                 │
        │• Codec check │          │• All formats    │
        │• Caching     │          │• Transcoding    │
        │• Asset ops   │          │• Fallback       │
        └──────┬───────┘          └────────┬────────┘
               │                          │
               └────────────┬─────────────┘
                            │
                            ↓
        ┌────────────────────────────────┐
        │      FFmpeg (Last Resort)      │
        │                                │
        │  Command-line or FFmpegKit     │
        │                                │
        │  • Codec conversion            │
        │  • Video encoding (libx264)    │
        │  • Audio encoding (aac)        │
        │  • Final fallback              │
        └────────────────────────────────┘
```

## 7. Kotlin Multiplatform Architecture

```
┌────────────────────────────────────────┐
│      Kotlin Common (All Platforms)     │
│                                        │
│  • VideoFormat enum                    │
│  • FormatDetector                      │
│  • PlayerInterface contract            │
│  • PlaybackState/PlayerEvent           │
└─┬──────────┬──────────────────┬───────┘
  │          │                  │
  ↓          ↓                  ↓
Android    iOS/tvOS           Web
  │          │                  │
  ├─→ ├─→ ├─→
  │   │   │
  ↓   ↓   ↓
ExoPlayer AVPlayer VLCKit JS Player
  │       │   │
  └───┬───┘   │
      │       │
      └───┬───┘
          │
          ↓
    ┌─────────────┐
    │Swift UI / UI│
    │  Layer      │
    │ (Native)    │
    └─────────────┘
```

## 8. Error Recovery Flow

```
┌──────────────────┐
│  Playback Error  │
│  Encountered     │
└────────┬─────────┘
         │
         ↓
    ┌─────────────────────────────┐
    │ Error Type?                 │
    └────┬────┬────┬────┬────┬───┘
         │    │    │    │    │
    ┌────┴┐  ┌┴─┐ ┌┴──┐┌┴──┐┌┴────┐
    │     │  │  │ │   ││   ││     │
    ↓     ↓  ↓  ↓ ↓   ↓↓   ↓↓     ↓
   Not  Codec Conversion  Buffer Network
 Playable Not    Failed   Fail   Error
           H.264          
           
   │       │     │        │       │
   │       │     │        │       ↓
   │       │     │        │    Retry
   │       │     │        │    Once
   │       │     │        │    then
   │       │     │        │    Error
   │       │     │        │
   │       │     │        ↓
   │       │     │    Still Fail?
   │       │     │        │
   │       │     │        ↓
   │       ↓     │    Show Error
   │    Convert  │    Message
   │       │     │
   │       ↓     ├─→ Try VLC Direct
   │    Try VLC  │   Playback
   │       │     │
   │       ↓     ↓
   │    Failed?  Fallback
   │       │    Exhausted
   │       ↓
   └──→ Error UI
        └─────────────┐
                      │
                      ↓
        ┌──────────────────────┐
        │  Display Error       │
        │  Message             │
        │                      │
        │  "Video format may   │
        │   not be supported"  │
        │                      │
        │  [Go Back Button]    │
        └──────────────────────┘
```

## 9. Key Decision Points

```
START VIDEO PLAYBACK
        │
        ↓
Can AVPlayer play it?
    /         \
  YES         NO
  │           │
  ↓           ↓
Play    Is MKV/AVI?
│       /         \
│      YES        NO
│      │          │
│      ↓          ↓
│   Check     Error:
│   Codec     Format
│   │         Not
│   ↓         Supported
│   Is H.264/AAC?
│   /         \
│  YES        NO
│  │          │
│  ├→Play    ├→Convert
│  │         │  │
│  │         ↓  Try
│  │         AVFoundation
│  │         ├→ Success: Play
│  │         ├→ Fail: Try VLC
│  │         │      ├→ Success: Transcode
│  │         │      ├→ Fail: Try FFmpeg
│  │         │      │      ├→ Success: Convert
│  │         │      │      ├→ Fail: Try VLC Direct
│  │         │      │      │      ├→ Success: Play
│  │         │      │      │      ├→ Fail: Error
│  │         │      │      │      └──→ Show Error Message
│  │         │      │      └─────────→ Error Message
│  │         │      └──────────────→ Error Message
│  │         ├──────────────────→ Error Message
│  └─────────→ PLAY
│             COMPLETE
│
└──────────────────→ READY TO PLAY
```

## 10. Data Flow: URL to Playback

```
User Action                Provider         System              Output
(Select Video)               │                 │                  │
   │                         │                 │                  │
   ├──────────────────────────────→ URL+Format │                  │
   │                         │                 │                  │
   │                         │        FormatDetector.detect()     │
   │                         │                 │                  │
   │                         │    ┌────────────┴─────────┐        │
   │                         │    │ Extension analysis   │        │
   │                         │    │ Query params        │        │
   │                         │    │ MIME type          │        │
   │                         │    │ URL content        │        │
   │                         │    └────────────┬────────┘        │
   │                         │                 │                  │
   │                         │        ┌────────┴──────────┐       │
   │                         │        │ VideoFormat Type   │       │
   │                         │        └────────┬──────────┘       │
   │                         │                 │                  │
   │                         ├─────────────────→ AVURLAsset       │
   │                         │                 │                  │
   │                         │        VideoPlayerView.swift       │
   │                         │                 │                  │
   │                         ├─────────────────→ Check Playable?  │
   │                         │                 │                  │
   │                         │        VideoCodecChecker          │
   │                         │        (if needed)                │
   │                         │                 │                  │
   │                         │        Check H.264/AAC?           │
   │                         │                 │                  │
   │                         │    ┌────────────┴────────────────┐
   │                         │    │                             │
   │            Ready        │    Not Compatible               │
   │              │          │              │                   │
   │              ↓          │              ↓                   │
   │         ┌─────────┐     │    ┌──────────────────┐         │
   │         │AVPlayer │     │    │VideoCodecConverter│        │
   │         │         │     │    │  Fallback Chain:  │        │
   │         └────┬────┘     │    │  1. AVFoundation  │        │
   │              │          │    │  2. VLCKit        │        │
   │              │          │    │  3. FFmpeg        │        │
   │              └──────────┼────│  4. VLC Direct    │        │
   │                         │    └────────┬──────────┘        │
   │                         │             │                    │
   │                         │    ┌────────┴──────────┐         │
   │                         │    │ Converted Asset   │         │
   │                         │    │ (MP4 H.264/AAC)   │         │
   │                         │    └────────┬──────────┘         │
   │                         │             │                    │
   │                         └─────────────┤                    │
   │                                       │                    │
   ├───────────────────────────────────────→ AVPlayerViewController
   │                                       │                    │
   │                                       ├────────────────────→ PLAYBACK
   │                                       │                    │
   ├────────────────────────────────────────→ AdvancedCoordinator
   │                                       │                    │
   │                                       ├─ Smart Caching     │
   │                                       │  - Time Observer   │
   │                                       │  - Error Handling  │
   │                                       │  - Buffer Mgmt     │
   └───────────────────────────────────────→ Happy Watching! ✓

```

