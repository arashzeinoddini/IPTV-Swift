# Progress Bar Port (Flutter → Apple)

Ports the Flutter native player's progress-bar UI (`apps/zebra_flutter/lib/player/components/progress_bar.dart`, in the
`zebra-crossplatform` monorepo) — including the "cached ranges" visualization — to the Apple apps, so the tvOS and
iOS players look and behave the same way. See `docs/bridge/PLAYER_DESIGN_TOKENS.md` in that repo for the shared
sizing tokens.

## Components

| Platform | File | Interaction model |
|---|---|---|
| tvOS + macOS ("Designed for tvOS") | `appleApp/appleApp-tvOS/Player/Implementations/VLC/Components/VLCSeekBar.swift` | Siri Remote: `onMoveCommand` (left/right seek, up/down focus), `onPlayPauseCommand` (commit seek), `onExitCommand` (back), plus a touch-passthrough overlay for direct trackpad taps (`onJumpToProgress`) |
| iOS | `appleApp/appleApp-iOS/Components/Player/PlayerProgressBar.swift` | `DragGesture` — tap or drag to seek |

Both were rewritten in place (same type name, same required parameters) so no call site needed to change to pick up
the new visuals — only the two parameters below are new/optional.

## Visual spec (ported from Flutter)

Pill-shaped track (fully rounded, anti-aliased clip so a tiny played-fill sliver never renders as a square blob).
Layers, bottom → top, all clipped to the same pill:

1. Background track
2. Cached-range segments (detached, 35%-white)
3. Buffered progress (single scalar, hidden when `streamCacheActive` is true)
4. Played fill (solid white)
5. Cached-range **inset marks** — the cached segments that fall *behind* the playhead would be invisible under the
   opaque white played fill, so they're redrawn as a thin (⅓-height), translucent-black strip on top of the fill
   instead. This is what lets already-cached parts of the timeline stay visible even after the playhead passes them.
6. Thumb (plain circle, dark border, no shadow) — visible only while actively focused/dragging, never permanently

Track height: 16pt normal, 20pt while focused/dragging. Thumb diameter: 20pt.

## API

Both components gained the same two new parameters (with backward-compatible defaults, so this is additive):

```swift
/// Stream-cache coverage as fractions (0...1) of the timeline — detached
/// segments, NOT one contiguous bar. Empty (default) → same look as before.
var cachedRanges: [ClosedRange<Double>] = []

/// True when `cachedRanges` should replace the plain buffered layer as the
/// single source of buffering truth.
var streamCacheActive: Bool = false
```

`cachedRanges` is a list of `start...end` fractions (0…1 of total duration), matching the Flutter
`CachedRangeFraction` shape conceptually — deliberately simple/decoupled so it can be fed from different sources.

## Where `cachedRanges` comes from today

- **tvOS**: `VLCPlayerViewModelWrapper.cachedRangeFractions()` now sources from the native Rust stream-cache core
  (`zebra-proxy-cache-core`) **whenever a session is active** — see `ZEBRA_PROXY_CACHE_CORE.md` for the full wiring.
  When no session is active (native library not linked, upstream not http(s), or the core fell back to direct
  playback), it falls back to re-projecting VLC's own `PlaybackState.bufferedRanges` (`[ClosedRange<Int64>]`,
  milliseconds) as timeline fractions, same as before. Wired in at both real call sites (`VLCPlayerWrapperView`,
  `SimpleVLCPlayerView`) with `streamCacheActive: true` either way.
- **iOS**: `PlayerControlsView.cachedRangeFractions` does the equivalent conversion from the KMP `Shared.PlaybackState`'s
  `bufferedRanges` (`[SharedBufferedRange]`) — no native core integration yet. **Note:** `PlayerControlsView`/
  `PlayerProgressBar` on iOS are not currently wired into any live screen — `iOSApp.swift` just shows a bare
  `ContentView()`. They were still ported so the two platforms' player UIs don't drift apart, and so the intended
  data-flow pattern is demonstrated end-to-end; they're ready to use once the iOS app grows a real player screen.

VLC's own buffer (the tvOS fallback path) is usually a single contiguous range, so in practice you won't see multiple
detached segments there until either (a) the download/segment logic starts producing genuine gaps, or (b) the native
core (see below) is linked and active.

## Future integration point (iOS)

iOS has no native-core wiring yet. When it does, replace the body of `PlayerControlsView.cachedRangeFractions` the
same way `VLCPlayerViewModelWrapper.cachedRangeFractions()` was updated for tvOS — `PlayerProgressBar` itself needs
no changes, `cachedRanges: [ClosedRange<Double>]` is already its integration point.

## Legacy parameters kept for compatibility

`VLCSeekBar.downloadGaps` / `expectedBytes` predate this port and are always `nil` at every current call site. They
were left in place (unused today, still functional) to avoid touching every call site's argument list unnecessarily —
`cachedRanges` supersedes what they were for.
