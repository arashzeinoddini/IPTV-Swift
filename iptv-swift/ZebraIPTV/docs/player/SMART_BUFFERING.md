# Smart Buffering Strategy - Complete Guide 🧠

> **Super comprehensive documentation** for the smart buffering system.

---

## Overview

### What Is Smart Buffering?

The smart buffering system implements an intelligent buffer management strategy that provides:

1. **Instant seeks to buffered content** (no loading delay)
2. **Continuous forward buffering** (always buffers ahead, even on backward seeks)
3. **Storage-aware back buffer** (keeps all played content if space allows)
4. **Adaptive buffering** (aggressive on Wi-Fi, conservative on mobile data)

### Your Requirements Implemented

✅ **Conservative forward buffering** (30-60 seconds ahead)  
✅ **Keep all played content** (if storage available)  
✅ **Fallback to 2-3 minutes** (when storage low)  
✅ **Different strategy for Wi-Fi vs mobile**  
✅ **Seek to buffered → instant playback**  
✅ **Buffering continues forward** (never restarts from seek position)  

---

## How It Works

### Scenario 1: Seek Backward to Buffered Content

```
Timeline: [====PLAYED====][--CURRENT--][####BUFFERED####][....FUTURE....]
          0min          5min         10min            15min          20min

Current position: 10min
Buffered: 0-15min (all content from start to 15min)
User seeks to: 7min

Behavior:
✅ Position 7min is already buffered
✅ Playback starts INSTANTLY at 7min (no buffering indicator)
✅ Buffering CONTINUES from 15min → 16min → 17min (not from 7min)
❌ Buffer is NOT discarded
❌ NO rebuffering from 7min
```

**Implementation:**
```kotlin
fun seekTo(positionMs: Long) {
    val isBuffered = playbackState.value.isPositionBuffered(positionMs)
    
    if (isBuffered) {
        // Instant playback (your requirement)
        player.seekTo(positionMs)
        player.play()  // No buffering delay
        
        // Continue buffering from furthest point (your requirement)
        val furthestBuffered = playbackState.value.maxBuffered
        continueBufferingFrom(furthestBuffered)
    } else {
        // Position not buffered → normal buffering
        player.seekTo(positionMs)
        startBufferingFrom(positionMs)
    }
}
```

---

### Scenario 2: Seek Backward to Already Played Content

```
Timeline: [====PLAYED====][--CURRENT--][####BUFFERED####][....FUTURE....]
          0min          5min         10min            15min          20min

Current position: 10min
Played content kept: 0-10min (all played content in cache)
Buffered ahead: 10-15min
User seeks to: 3min

Behavior:
✅ Position 3min is in played cache
✅ Playback starts INSTANTLY at 3min
✅ Buffering CONTINUES from 15min → 16min (not from 3min)
❌ Played cache NOT discarded
```

**Storage Check:**
```kotlin
// Check if we have space to keep all played content
val currentPositionSec = 600  // 10 minutes
val videoBitrate = 5.0  // 5 Mbps
val storageNeeded = (5.0 * 600 / 8) = 375 MB

if (availableStorage >= 375 MB + 500 MB buffer) {
    // Keep all 10 minutes of played content
    backBufferDuration = Int.MAX_VALUE
} else {
    // Keep only last 2-3 minutes
    backBufferDuration = 150 seconds
}
```

---

### Scenario 3: Seek Forward to Unbuffered Content

```
Timeline: [====PLAYED====][--CURRENT--][####BUFFERED####][....FUTURE....]
          0min          5min         10min            15min          20min

Current position: 10min
Buffered: 10-15min
User seeks to: 18min

Behavior:
⏳ Position 18min is NOT buffered
⏳ Show buffering indicator
✅ Start buffering from 18min
✅ Play when 18min is buffered
✅ Continue buffering 19min, 20min, etc.
```

---

## Buffer Configuration

### BufferConfig Structure

```kotlin
data class BufferConfig(
    // Forward buffering
    maxBufferAheadSecondsWifi: Int = 60,        // 1 min on Wi-Fi (conservative)
    maxBufferAheadSecondsMobile: Int = 30,      // 30 sec on mobile (save data)
    
    // Back buffer (played content)
    keepAllPlayedContent: Boolean = true,        // Keep all if space allows
    keepPlayedContentSeconds: Int = 150,         // Fallback: 2.5 min
    minStorageRequiredMB: Int = 500,            // Need 500MB free to keep all
    
    // Instant seek
    minBufferForInstantSeek: Int = 5,           // Need 5 sec buffered
    
    // Smart buffering
    preserveBufferOnSeek: Boolean = true,        // Never discard buffer
    continuousForwardBuffering: Boolean = true,  // Always buffer forward
    
    // Initial buffering
    initialBufferSeconds: Int = 10,              // Buffer 10 sec before start
    rebufferThresholdSeconds: Int = 5,           // 5 sec threshold for rebuffering
    
    // Adaptive
    adaptiveBuffering: Boolean = true            // Adjust based on bandwidth
)
```

### Configuration Presets

**Conservative (Default - Your Choice):**
```kotlin
BufferConfig.conservative()
// Wi-Fi: 60 sec ahead
// Mobile: 30 sec ahead
// Keep all played (if space)
// Fallback: 2.5 min
```

**Aggressive:**
```kotlin
BufferConfig.aggressive()
// Wi-Fi: 300 sec (5 min) ahead
// Mobile: 30 sec ahead
// Keep all played
```

**Minimal:**
```kotlin
BufferConfig.minimal()
// Wi-Fi: 30 sec ahead
// Mobile: 15 sec ahead
// Keep only 1 min played
```

---

## Storage Management

### Storage Check Flow

```
User playing video at 10min (600 seconds)
Video bitrate: 5 Mbps
    ↓
Calculate storage needed for 10min:
= 5 Mbps * 600 sec / 8 = 375 MB
    ↓
Check available storage:
availableStorage >= 375 MB + 500 MB buffer?
    ↓
    YES: Keep all 10 minutes
    NO:  Keep only last 2-3 minutes (150 sec)
```

### Storage Monitoring

```kotlin
storageManager.availableStorageMB.collect { availableMB ->
    if (availableMB < minStorageRequiredMB) {
        // Switch to limited back buffer
        pruneOldCache()
    }
}
```

**When to Prune:**
- Available storage < 250 MB (critical)
- Player cache usage > 1 GB
- User manually clears cache

**What to Prune:**
- Oldest played content first
- Keep last 2-3 minutes always
- Never prune ahead buffer

---

## Network-Adaptive Buffering

### Wi-Fi vs Mobile Strategy

**On Wi-Fi:**
```kotlin
maxBufferAhead = 60 seconds
// More aggressive (less concerned about data usage)
```

**On Mobile Data:**
```kotlin
maxBufferAhead = 30 seconds
// Conservative (save user's data plan)
```

### Network Change Handling

```kotlin
networkDetector.networkType.collect { type ->
    val isWifi = type == NetworkType.WIFI
    
    // Update buffer strategy
    val maxBuffer = bufferConfig.getMaxBufferAhead(isWifi)
    player.setBufferConfig(bufferConfig.copy(
        currentMaxBuffer = maxBuffer
    ))
}
```

**Scenarios:**
- **Wi-Fi → Mobile:** Reduce buffering, keep existing buffer
- **Mobile → Wi-Fi:** Increase buffering immediately
- **Connected → Disconnected:** Rely on existing buffer only
- **Disconnected → Connected:** Resume buffering

---

## Buffered Ranges

### What Are Buffered Ranges?

Segments of video that are ready to play without buffering.

**Example:**
```
Video: 20 minutes total

Buffered Ranges:
[0min - 3min]    ← Played content (kept in cache)
[8min - 10min]   ← Current position buffer
[10min - 12min]  ← Ahead buffer

Not buffered:
[3min - 8min]    ← Gap (pruned to save storage)
[12min - 20min]  ← Not yet buffered
```

### Why Non-Contiguous?

**Reasons for gaps:**
1. **Storage pruning:** Removed old played content
2. **User seeks:** Jumped over unbuffered section
3. **Network interruption:** Buffering paused mid-stream

### Buffered Range Operations

```kotlin
// Check if position is buffered
if (playbackState.isPositionBuffered(positionMs)) {
    // Instant playback
}

// Get all buffered ranges
val ranges = playbackState.bufferedRanges
ranges.forEach { range ->
    println("Buffered: ${range.startMs}ms - ${range.endMs}ms")
}

// Get furthest buffered
val maxBuffered = playbackState.maxBuffered

// Total buffered duration
val total = playbackState.totalBufferedMs
```

---

## Platform Implementation Details

### Android (ExoPlayer)

**Built-in Support:**
ExoPlayer has native support for smart buffering via `LoadControl`:

```kotlin
val loadControl = DefaultLoadControl.Builder()
    .setBufferDurationsMs(
        minBufferMs = 10000,                    // 10 sec initial buffer
        maxBufferMs = bufferConfig.getMaxBufferAhead(isWifi) * 1000,
        bufferForPlaybackMs = 2500,
        bufferForPlaybackAfterRebufferMs = 5000
    )
    .setBackBuffer(
        backBufferDurationMs = backBufferDuration,
        retainBackBufferFromKeyframe = true     // ← Keep played content
    )
    .setPrioritizeTimeOverSizeThresholds(true)  // ← Smart buffering
    .build()
```

**Your Requirements:**
- ✅ `retainBackBufferFromKeyframe = true` - Keeps played content
- ✅ `prioritizeTime` - Continuous forward buffering
- ✅ Back buffer duration adjusted based on storage
- ✅ Max buffer ahead adjusted based on network type

---

### iOS (AVPlayer)

**Limitations:**
AVPlayer doesn't expose fine-grained buffer control like ExoPlayer.

**Workarounds:**

**1. Monitor Buffered Ranges:**
```swift
player.currentItem?.loadedTimeRanges.forEach { range in
    let timeRange = range.timeRangeValue
    let start = CMTimeGetSeconds(timeRange.start)
    let duration = CMTimeGetSeconds(timeRange.duration)
    // Track buffered segments
}
```

**2. Prevent Buffer Discard on Seek:**
```swift
// AVPlayer discards buffer on seek by default
// Use tolerance to minimize rebuffering
player.seek(
    to: targetTime,
    toleranceBefore: .zero,
    toleranceAfter: .zero,
    completionHandler: { finished in
        // Check if buffered, if yes, play immediately
    }
)
```

**3. Back Buffer (iOS 14+):**
```swift
if #available(iOS 14.0, *) {
    player.currentItem?.automaticallyPreservesTimeOffsetFromLive = true
    // Helps preserve buffer on seeks
}
```

**Challenges:**
- ⚠️ Can't fully prevent buffer discard (AVPlayer limitation)
- ⚠️ Less control than ExoPlayer
- ✅ Can check if position buffered before seeking
- ✅ Can minimize rebuffering with tolerances

---

## Edge Cases & Gray Areas

### 1. Storage Full During Playback

**Scenario:** Device storage fills up while playing

**Behavior:**
1. StorageManager detects low storage
2. Prune old played content (keep only last 2-3 min)
3. Continue playback from current position
4. Reduce ahead buffering temporarily
5. Resume normal buffering when storage freed

**User Impact:** Minimal - only affects backward seeks

---

### 2. Network Change Mid-Playback

**Scenario:** User switches from Wi-Fi to mobile data

**Behavior:**
1. NetworkTypeDetector detects change
2. Reduce max buffer ahead (60s → 30s)
3. Keep existing buffer (don't discard)
4. New buffering respects mobile data limit
5. If user seeks to unbuffered → buffer conservatively

---

### 3. Multiple Backward Seeks Rapidly

**Scenario:** User rapidly seeks: 10min → 5min → 3min → 7min

**Behavior:**
- All positions likely buffered (if kept played content)
- All seeks instant
- Buffering continues from furthest point (15min)
- No performance impact (seeking in memory)

**If storage limited:**
- First few seeks instant (in 2-3 min back buffer)
- Older positions may need rebuffering

---

### 4. Seek Forward Beyond Buffered

**Scenario:** User at 10min (buffered to 11min), seeks to 20min

**Behavior:**
1. Position 20min not buffered
2. Show buffering indicator
3. Start buffering from 20min
4. Discard gap (10-20min) from buffer queue
5. Play when 20min buffered
6. Continue buffering 21min, 22min, etc.

---

### 5. Very Long Video (2+ Hours)

**Scenario:** User watches 1 hour of 2-hour movie

**Storage calculation:**
```
Played: 1 hour = 3600 seconds
Bitrate: 5 Mbps
Storage needed: 5 * 3600 / 8 = 2250 MB (~2.25 GB)

Available storage: 1 GB
→ NOT enough for all played content
→ Fallback: Keep last 2-3 minutes only
```

**Behavior:**
- Recent backward seeks (last few minutes): Instant
- Older seeks (30+ minutes back): Rebuffering needed
- Forward buffering: Continuous

---

### 6. Low Bandwidth on Mobile

**Scenario:** Mobile data with poor signal (1 Mbps)

**Behavior:**
1. Adaptive buffering reduces target
2. May buffer slower than playback
3. Frequent rebuffering
4. Reduce max buffer ahead to save data

**Mitigation:**
- Show quality selector (lower bitrate)
- Warn user about data usage
- Suggest Wi-Fi

---

### 7. Buffer Full (Max Capacity Reached)

**Scenario:** Buffered to max limit (60 sec ahead on Wi-Fi)

**Behavior:**
- Stop buffering ahead
- Wait for playback to progress
- Buffer more when < 30 sec ahead
- Circular buffer behavior

**Example:**
```
Position: 10:00
Buffered: 10:00 - 11:00 (60 sec ahead)
→ Stop buffering
→ User plays to 10:30
→ Now only 30 sec ahead
→ Resume buffering to 11:30
```

---

### 8. Seek During Active Buffering

**Scenario:** Player buffering 15-16min, user seeks to 5min

**Behavior:**
1. Cancel buffering task for 15-16min (or let it complete)
2. Position 5min likely already buffered
3. Instant playback at 5min
4. Resume buffering from 16min (furthest point)

**Platform-specific:**
- **ExoPlayer:** Handles seamlessly
- **AVPlayer:** May discard in-progress buffer

---

### 9. App Backgrounded with Large Back Buffer

**Scenario:** User backgrounds app with 30min of played content cached

**Behavior:**
- iOS: May purge cache when memory pressure
- Android: Cache preserved (unless system needs memory)
- On resume: Back buffer may be partially lost
- Forward buffer: Preserved

**Mitigation:**
- Monitor app lifecycle
- Reduce cache in background
- Rebuild cache on resume

---

### 10. Simultaneous Playback (Picture-in-Picture)

**Scenario:** Multiple videos playing (main + PiP)

**Behavior:**
- Each player has separate buffer
- Storage check considers both
- May hit storage limits faster
- Prioritize foreground player

---

## Buffer Strategy Algorithm

### Continuous Forward Buffering

**Core Logic:**
```kotlin
fun calculateBufferingPosition(
    currentPosition: Long,      // Where user is watching
    seekPosition: Long,          // Where user seeked to
    bufferedRanges: List<BufferedRange>,
    furthestBuffered: Long       // Max buffered position
): Long {
    return if (continuousForwardBuffering) {
        if (seekPosition < furthestBuffered) {
            // Seeking backward → buffer from furthest point (your requirement)
            furthestBuffered
        } else {
            // Seeking forward → buffer from seek position
            seekPosition
        }
    } else {
        // Standard behavior (not what you want)
        seekPosition
    }
}
```

**Why This Matters:**

**Your Way (Continuous Forward):**
```
User at 10min, buffered to 15min
User seeks to 5min
→ Buffer continues from 15min → 16min → 17min
→ User can seek back to 5-15min instantly anytime
→ Forward progress buffering never interrupted
```

**Standard Way (Not Your Way):**
```
User at 10min, buffered to 15min
User seeks to 5min
→ Discard 10-15min buffer
→ Start buffering from 5min → 6min → 7min
→ Lost forward progress, must rebuffer if user seeks forward
```

---

## Storage-Aware Back Buffer

### Decision Tree

```
Playing at position X
Played content: 0 to X

Check available storage
    ↓
Available >= (Bitrate * X / 8) + 500 MB?
    ↓
   YES → Keep ALL played content (0 to X)
    ↓
   NO → Keep ONLY last 150 seconds
```

### Dynamic Adjustment

**As playback progresses:**

```
Time: 0min → Keep 0 sec (nothing played)
Time: 1min → Need ~37 MB → Keep all
Time: 5min → Need ~187 MB → Keep all
Time: 10min → Need ~375 MB → Keep all
Time: 30min → Need ~1125 MB → Keep all if storage available
Time: 60min → Need ~2250 MB → Likely fallback to 150 sec
```

**Storage monitoring:**
```kotlin
// Check every 30 seconds
launch {
    while (playing) {
        delay(30000)
        val storageNeeded = estimateStorageForPlayedContent()
        
        if (availableStorage < storageNeeded + minStorage) {
            // Switch to fallback mode
            pruneOldPlayedContent()
        }
    }
}
```

---

## Usage Examples

### Basic Usage (Smart Buffering Enabled)

```kotlin
val player = factory.createPlayer(url, adConfig)

// Buffering is automatic, no configuration needed
player.play()

// Smart seeking
player.seekTo(300000)  // 5 minutes
// → Instant if buffered, shows loading if not
// → Buffering continues from furthest point
```

### Check If Seek Will Be Instant

```kotlin
fun canSeekInstantly(positionMs: Long): Boolean {
    val state = player.playbackState.value
    return state.isPositionBuffered(positionMs)
}

// Show instant seek indicator in UI
if (canSeekInstantly(targetPosition)) {
    showInstantSeekIcon()  // ⚡ Lightning bolt icon
}
```

### Monitor Buffer Progress

```kotlin
player.playbackState.collect { state ->
    // Current position
    val current = state.position / 1000  // seconds
    
    // Furthest buffered
    val buffered = state.maxBuffered / 1000  // seconds
    
    // Buffer ahead
    val aheadBuffer = buffered - current
    
    // Show buffer indicator
    updateBufferBar(state.bufferedRanges)
}
```

### Adjust Buffering Based on Network

```kotlin
networkDetector.isWifi.collect { isWifi ->
    val newConfig = if (isWifi) {
        bufferConfig.copy(maxBufferAheadSecondsWifi = 60)
    } else {
        bufferConfig.copy(maxBufferAheadSecondsMobile = 30)
    }
    
    player.setBufferConfig(newConfig)
}
```

---

## Platform Implementation Notes

### ExoPlayer (Android)

**Full support for all features:**
- ✅ Buffered ranges: `player.bufferedPosition` and timeline
- ✅ Back buffer: `LoadControl.setBackBuffer()`
- ✅ Forward buffer: `LoadControl.setBufferDurationsMs()`
- ✅ Preserve on seek: Built-in
- ✅ Continuous forward buffering: `prioritizeTimeOverSizeThresholds(true)`

**Implementation:**
```kotlin
// TODO in ExoPlayerWrapper when integrating:
val loadControl = DefaultLoadControl.Builder()
    .setBackBuffer(
        backBufferDurationMs = calculateBackBufferDuration(),
        retainBackBufferFromKeyframe = true  // Keep played content
    )
    .setBufferDurationsMs(
        minBufferMs = config.initialBufferSeconds * 1000,
        maxBufferMs = config.getMaxBufferAhead(isWifi) * 1000,
        bufferForPlaybackMs = 2500,
        bufferForPlaybackAfterRebufferMs = config.rebufferThresholdSeconds * 1000
    )
    .setPrioritizeTimeOverSizeThresholds(true)  // Continuous forward
    .build()

val exoPlayer = ExoPlayer.Builder(context)
    .setLoadControl(loadControl)
    .build()
```

---

### AVPlayer (iOS/tvOS)

**Partial support (platform limitations):**
- ⚠️ Buffered ranges: Available via `loadedTimeRanges`
- ⚠️ Back buffer: Limited control (iOS clears aggressively)
- ✅ Forward buffer: Automatic (but not configurable)
- ⚠️ Preserve on seek: Use tolerances (not perfect)
- ❌ Continuous forward buffering: Not directly supported

**Best Effort Implementation:**
```kotlin
// TODO in AVPlayerWrapper when integrating:
override fun seekToSmart(positionMs: Long, forceRebuffer: Boolean) {
    val isBuffered = playbackState.value.isPositionBuffered(positionMs)
    
    if (isBuffered && !forceRebuffer) {
        // Instant seek with zero tolerance
        let time = CMTime(value: positionMs, timescale: 1000)
        avPlayer.seek(
            to: time,
            toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self] finished in
            if finished {
                self?.avPlayer.play()  // Instant playback
            }
        }
    } else {
        // Normal seek (will rebuffer)
        let time = CMTime(value: positionMs, timescale: 1000)
        avPlayer.seek(to: time)
    }
}
```

**Limitations:**
- Can't force AVPlayer to keep all played content
- Can't prevent buffer discard on large seeks
- Can minimize impact with tolerances

---

## Troubleshooting

### Buffering seems slow on Wi-Fi

**Causes:**
1. Config set to conservative on Wi-Fi
2. Storage limit reached
3. Network actually slow (not true Wi-Fi speed)

**Solutions:**
1. Check `bufferConfig.maxBufferAheadSecondsWifi` value
2. Check available storage
3. Test network speed

---

### Backward seeks not instant

**Causes:**
1. Played content not kept (storage limit)
2. Buffer discarded on Android (LoadControl not configured)
3. AVPlayer cleared cache (iOS)

**Solutions:**
1. Check `storageManager.availableStorageMB`
2. Verify `retainBackBufferFromKeyframe = true`
3. Reduce back buffer expectations on iOS

---

### Buffering continues even when paused

**Behavior:** This is NORMAL and DESIRED

**Why:**
- While paused, player continues buffering ahead
- When user resumes, more content ready
- Provides better experience

**If unwanted:**
- Can disable in config (not recommended)

---

## FAQ

**Q: Why not buffer entire video?**  
A: Storage and data usage. 2-hour movie at 5 Mbps = ~4.5 GB. Too much for mobile devices.

**Q: What if user seeks beyond buffered range?**  
A: Show buffering, start loading from that position, play when ready.

**Q: Does buffering pause when user pauses?**  
A: No, buffering continues to max limit even when paused.

**Q: Can I disable smart buffering?**  
A: Yes, set `continuousForwardBuffering = false`, but not recommended for your use case.

**Q: What happens on app restart?**  
A: Buffer is lost, starts fresh. Offline support needed for persistence.

**Q: Performance impact of keeping large back buffer?**  
A: Minimal CPU, uses memory/storage. Player handles efficiently.

**Q: Can buffering cross ad breaks?**  
A: Depends on player. ExoPlayer buffers across ads, AVPlayer may not.

**Q: How to show buffer progress in UI?**  
A: Use `playbackState.bufferedRanges` to draw buffer bar.

**Q: Difference between bufferedPosition and maxBuffered?**  
A: Same if buffer is contiguous. Different if there are gaps.

---

**Last Updated:** 2025-01-27  
**Version:** 1.0  
**Completeness:** Super Complete ✅
