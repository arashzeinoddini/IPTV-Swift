# Native Stream-Cache Core (tvOS)

Wires the shared Rust stream-cache core (`core/zebra-proxy-cache-core` in the `zebra-crossplatform` monorepo) into
the tvOS VLC player, mirroring what `apps/zebra_flutter/lib/player/platform/mediakit_impl.dart` does for the
Windows/macOS/Linux desktop player. See `PROGRESS_BAR_PORT.md` for the progress-bar / `cachedRanges` UI this feeds.

> **Status: LINKED AND VERIFIED** — the xcframework is linked into both tvOS-SDK targets (see "How the linking is
> wired" below), and the full pipeline was verified on the tvOS Simulator **and a physical Apple TV 4K (3rd gen)**:
> `session active → http://127.0.0.1:PORT/…`, pump steering on seeks, cache-served range reads, coverage on the
> seek bar. The war stories from getting there are in "Field-debugging history" at the bottom — read that before
> touching the player's retry machinery.

## Why the dlsym design (works with or without the framework linked)

The native core ships as `ZebraProxyCacheCore.xcframework` (built by
`core/zebra-proxy-cache-core/scripts/build-apple.sh`). Every `zsc_*` symbol is resolved at **runtime** via
`dlsym(dlopen(nil, RTLD_NOW), "zsc_...")` instead of a compile-time `import`:

- **Not linked** (any machine/CI lane without the xcframework built): every `dlsym` lookup returns
  `nil`, `ZebraProxyCacheCore.isAvailable` is `false`, and the player falls back to the legacy
  `StreamFileDownloader` path — no crash, no missing-symbol link error.
- **Linked** (current state): every lookup succeeds, `isAvailable` becomes `true`, and the player routes VOD
  http(s) playback through the native cache.

This is the same reasoning as the Dart FFI wrapper (`zebra_proxy_cache_core_ffi.dart`), which dynamically loads the
shared library for the exact same "app must run with or without the native lib" reason.

## Files

| File | Purpose |
|---|---|
| `appleApp/appleApp-tvOS/Player/Implementations/Proxy/ZebraProxyCacheCore.swift` | dlsym symbol table, `ZebraProxyCacheCore.isAvailable`, `ZebraProxyCacheCoreSession` (start/seek/frontier/duration/coverage/stats/stop/clearCache/drainLogs) |
| `appleApp/appleApp-tvOS/Player/ViewModels/VLCPlayerViewModelWrapper.swift` | Session lifecycle, 1 Hz coverage/stats poll, seek/duration notifications, one-shot fatal fallback, `cachedRangeFractions()` override |
| `appleApp/appleApp-tvOS/Player/Implementations/VLC/VLCPlayerWrapper.swift` | One added condition (`isStreamCoreLocalURL`) so a session's local URL is handed to VLC directly instead of being re-wrapped by the existing disk-download path |

Added to both tvOS-SDK targets (`appleApp-tvOS` and `appleApp-macOS`, i.e. the "Designed for tvOS" build) in
`appleApp.xcodeproj/project.pbxproj` next to `LocalHTTPCachingProxy.swift` — this project uses the classic
(non-file-system-synchronized) group format, so the `PBXBuildFile`/`PBXFileReference`/`PBXGroup`/`PBXSourcesBuildPhase`
entries were added by hand, following the exact existing pattern for that file. The iOS target does not build any
VLC player code and was left untouched.

## dlsym design

`ZebraProxyCacheCore.swift` defines `@convention(c)` typealiases for every function in
`zebra_proxy_cache_core.h`, plus two Swift structs (`ZscCoverageSpanRaw`, `ZscStatsRaw`) that mirror
`zsc_coverage_span_t` / `zsc_stats_t` field-for-field so their pointers can be passed straight to the native calls.
`SymbolTable` resolves all of them once via `dlopen(nil, RTLD_NOW)` (the running process's own image) +
`dlsym`; if even one symbol is missing, the whole table is `nil` and `isAvailable` is `false`. `opts`/`cbs` in
`zsc_session_start` are always `NULL` — like the Dart wrapper, this integration polls `coverage()`/`stats()`/drains
logs once a second instead of wiring push callbacks (simpler to keep thread-safe across the dlsym boundary).

## Player-side wiring (`VLCPlayerViewModelWrapper`)

All of the following only runs when `ZebraProxyCacheCore.isAvailable` is `true` **and** the URL being prepared is
`http`/`https` (not `file://`) **and** it hasn't already gone fatal earlier in this screen (see fallback below):

- **Session start** — top of `prepare(url:sourceURL:startPositionMs:)`. Cache directory is
  `Library/Caches/zebra_stream_cache` (via `FileManager.urls(for: .cachesDirectory, ...)`). The (potentially
  multi-second) native probe runs on a `.utility` background queue; `prepare()` awaits it via
  `withCheckedContinuation` before handing VLC a URL. On success, `session.localUrl`
  (`http://127.0.0.1:PORT/stream`) replaces the upstream URL passed down to `VLCPlayerWrapper.prepare()` — but
  `sourceURL` is always pinned to the **real** upstream URL, so `VLCPlayerWrapper`'s own token/resume-key logic
  (`canonicalSourceKey`, `isTokenizedStreamURL`) keeps working against the CDN URL, not the ephemeral local one.
- **VLC-side bypass** — `VLCPlayerWrapper.prepare()` always runs playback through its own disk-download path
  (`StreamFileDownloader`) today. A session's local URL is itself already a local caching proxy, so wrapping it in a
  second disk-download layer would just double-cache for no benefit — `isStreamCoreLocalURL` (loopback host) skips
  both that path and the (currently disabled) `LocalHTTPCachingProxy` path for it, so VLC opens
  `http://127.0.0.1:PORT/stream` directly via `VLCMedia(url:)`, exactly like Flutter hands mpv the core's local URL.
- **Seek** — `noteSeek(timeMs:)` is called right before both `playerWrapper.seekTo(...)` call sites (the initial
  resume seek in `performInitialSeekIfNeeded()`, and the interactive seek in `handleSeekDownloadIfNeeded()`).
- **Duration** — the `playerWrapper.$playbackState` sink calls `session.setDuration(state.duration)` the first time
  (and every time) `state.duration` changes to a new positive value.
- **1 Hz poll** (`startStreamCachePolling()`) — drains `[StreamCore]` logs, reads `stats()`, and on success maps
  `coverage()` spans with a known time range (`timeStartMs >= 0 && timeEndMs >= 0`) to timeline fractions, stored in
  `streamCacheCachedRanges`. `cachedRangeFractions()` (the `VLCSeekBar.cachedRanges` data source) returns this
  directly whenever a session is active — the single source of truth, same as the Flutter player — and falls back to
  VLC's own `bufferedRanges` otherwise.
- **Fatal fallback** — if `stats().fatal` is ever `true`, `handleStreamCacheFatal()` stops the session, latches the
  failed upstream URL (`streamCacheDisabledForURL`, so it's never retried through the native core again on this
  screen), and calls `prepare()` again with the **original upstream URL** and the current playback position — a
  one-shot fallback to direct playback, mirroring `_onRustStreamCoreFatal` in `mediakit_impl.dart`.
- **Teardown** — `stopStreamCacheSession()` runs at the top of every `prepare()` call (retry / new item) and inside
  `stop()` (called from every exit/dismiss/error path in `VLCPlayerWrapperView` / `SimpleVLCPlayerView`), plus as a
  `deinit` safety net. `ZebraProxyCacheCoreSession.stop()` is idempotent and always hops to a background queue
  itself (the native call can block up to ~2 s), so none of these call sites ever block the caller.

## How the linking is wired (done — kept here for reference)

The linking lives directly in `appleApp.xcodeproj/project.pbxproj`, in all four tvOS-SDK build configurations
(`appleApp-tvOS` Debug/Release and `appleApp-macOS` Debug/Release — the latter is the "Designed for tvOS" build;
both compile the VLC player code, both have `SDKROOT = appletvos`). Each config carries:

```
ZSC_XCFRAMEWORK_DIR = "$(SRCROOT)/../../../../core/zebra-proxy-cache-core/dist/ZebraProxyCacheCore.xcframework";
"ZSC_SLICE[sdk=appletvos*]" = "tvos-arm64";
"ZSC_SLICE[sdk=appletvsimulator*]" = "tvos-arm64_x86_64-simulator";
OTHER_LDFLAGS = (
    "$(inherited)",
    "-framework", Shared,
    "-force_load", "$(ZSC_XCFRAMEWORK_DIR)/$(ZSC_SLICE)/libzebra_proxy_cache_core.a",
);
```

Notes:

- The SDK-conditional `ZSC_SLICE` custom setting picks the right xcframework slice per destination (device vs
  simulator) with a single `OTHER_LDFLAGS` line — no per-destination flag juggling.
- `SRCROOT` is `apps/iptv-swift/ZebraIPTV/appleApp`, so the monorepo root is **4** levels up (`../../../../`),
  not the 3 an earlier draft of this doc suggested.
- `-force_load` (not a plain `-l`/`-framework` link) is required because nothing in the Swift code references any
  `zsc_*` symbol at compile time — they're all resolved via `dlsym` — so the linker would otherwise dead-strip the
  entire static archive as unused. Verify with:
  `nm -g <app>/appleApp-tvOS.debug.dylib | grep zsc_` → 13 symbols (Xcode debug builds put app code in the
  `.debug.dylib`, not the stub executable).
- The xcframework must exist before building: `npm run dev:swift` (repo root) builds it automatically, or run
  `core/zebra-proxy-cache-core/scripts/build-apple.sh` directly. The iOS target does not link it (no iOS slices
  are built).

## Field-debugging history — the three bugs that made tvOS "not work like desktop"

All three were found and fixed in one debugging session (2026-08-03) using verbose libvlc logs
(`VLCLibrary.shared().debugLogging`) plus the core's own `[StreamCore]` log drain. Desktop (mpv) never hit any of
them. Keep this section — the failure modes are subtle and WILL look like "the Rust core is broken" when they are
not.

### Bug 1 — the core was never linked, so seeks waited for a sequential download

**Symptom:** seeking forward on Apple TV stalled until the movie had downloaded all the way up to the seek point.

**Cause:** the xcframework link step had never been done, so `dlsym` found nothing, `isAvailable` was `false`, and
playback silently used the legacy `StreamFileDownloader` path — a strictly sequential from-byte-0 file download.
A seek beyond the downloaded frontier has no choice but to wait. On desktop the (equivalent) Rust core was linked
from day one, hence "works on mac, broken on tvOS".

**Fix:** the pbxproj linking described above. With the core active, a seek makes the pump restart at the target
byte offset (`⛽ pump restart requested @<offset>` in the logs) — near-instant regardless of what has been
downloaded so far.

### Bug 2 — a stale STOPPED notification armed a zombie retry that killed healthy playback every ~2s

**Symptom:** cold start played the first ~2 seconds, restarted, played the same 2 seconds again — looping until the
retry counter exhausted and the error modal appeared. Tapping Retry then played fine (cache warm by then).

**Cause:** `prepare()` stops the previous player. That old player's queued `STOPPED` state notification arrives
*after* `prepare()` has already set `lastLoadedURL` for the NEW session (visible in logs as `STOPPED …
elapsed=0.00s`). `handleStoppedStateForRetry` mistook it for a failure of the new stream and scheduled `retry in
3s`. VLC meanwhile opened the stream fine and rendered frames — but nothing cancelled the timer, so at t=3s it
re-`prepare()`d, killing healthy playback… and the new `prepare()` queued the next stale STOPPED. The downloader
and legacy-proxy paths had guards against exactly this race; the stream-core (direct URL) path did not.

**Fix (all in `VLCPlayerWrapper.swift`):**
- `hasSeenStateForCurrentMedia` — stop/ended events are ignored until the new media reports its first live state
  (`.opening/.buffering/.playing/.paused`). Reset in `prepare()`, set in `handleVLCStateTransition`.
- Any pending retry is cancelled the moment playback proves healthy: on first rendered frame, on `.playing`
  (including the `rawValue == 3` fallback — **this VLCKit build never delivers `.opening`/`.playing` as typed
  states on tvOS**, only buffering/stopped/ended, so multiple signals are hooked), and on `.buffering` with
  `player.isPlaying == true`.
- The direct path now arms the 15s opening watchdog after `player.play()` (previously only the never-firing
  `.opening` state armed it), so media that dies without reporting any state still recovers.

### Bug 3 — the seek loading spinner ignored the core's cache coverage

**Symptom:** seeking forward into an area the seek bar showed as cached still flashed the center loading spinner;
seeking backward never showed it — even into never-cached areas.

**Cause:** `handleSeekDownloadIfNeeded` decided "is this seek buffered?" from `playbackState.bufferedRanges`, which
only the legacy downloader populates — on the stream-core path it is always empty, so the code fell back to
"target ≤ position + 30s counts as buffered". Backward → always "buffered" (never a spinner), forward beyond 30s →
always "unbuffered" (always a spinner). Both directions wrong.

**Fix (in `VLCPlayerViewModelWrapper.swift`):** when a stream-core session is active, the decision now checks the
target's timeline fraction against `streamCacheCachedRanges` — the same 1 Hz core-coverage poll that draws the
cached segments on the seek bar — so the spinner and the bar can never disagree.

### Operational gotcha — provider `max_connections=1` and HTTP 458

If the upstream probe fails (e.g. the provider returns 458 because the single connection slot is busy — easy to
trip during rapid test cycles or when another device is playing), the session start returns `nil` **silently** and
playback falls back to `StreamFileDownloader`, which will also get 458 and burn 10 fast retries. If tvOS suddenly
"feels like the old days", check for 458 in the logs first — that's the provider, not the core. Wait a few minutes
for the slot to free and ensure no other device is playing.

## Verification checklist (on Mac, after linking)

- [x] Launch the tvOS app (or the "Designed for tvOS" macOS build) and play any VOD item served over `http(s)`.
- [x] Console shows `🦀 [StreamCore] session active → http://127.0.0.1:PORT/stream`.
- [x] Console shows `[StreamCore] ...` lines (the drained native log output) appearing roughly once a second.
- [x] The seek bar shows **multiple detached cached segments** (not one contiguous buffered bar) as playback and/or
      seeking progresses — this is the core's real byte→time coverage, not VLC's own single buffered range.
- [x] Seeking (remote left/right, or a direct jump) is reflected quickly in the cached-range display and playback
      resumes promptly (the core is fed `noteSeek` on every commit).
- [x] Backgrounding/exiting the player, or picking a new item, doesn't leak a running local server — no repeated
      `session active` logs for a URL that's no longer playing.
- [x] If a stream is deliberately broken mid-playback (or the core reports `fatal`), console shows the fatal log,
      then a fresh `prepare()` for the **original upstream URL** — playback recovers via direct (non-cached)
      streaming instead of getting stuck.
- [x] With the framework **not** linked, behavior is unchanged: no `[StreamCore]` output, seek bar still shows
      VLC's own single buffered range.
- [x] Verified on physical hardware: Apple TV 4K (3rd generation), installed via `devicectl`, full playback +
      seek behavior matching the simulator (2026-08-03).
