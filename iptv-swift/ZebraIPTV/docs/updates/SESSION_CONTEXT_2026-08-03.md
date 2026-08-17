# Session context — tvOS stream-cache integration (2026-08-03)

Paste-able summary for continuing work in a fresh chat.

## Project layout
- Monorepo: `/Users/fariborz/projects/zebra/iptv-crossplatform` (its own git repo, branch `master`)
- Swift app: `apps/iptv-swift` — **separate git repo** (`Farhad33/iptv-swift`, branch `main`)
- Rust core: `core/zebra-proxy-cache-core` — separate clone (via `npm run init`, not a submodule)
- Flutter desktop app: `apps/zebra_flutter` (uses the same Rust core via dart:ffi + mpv/media_kit)

## What the Rust core is
`zebra-proxy-cache-core`: localhost HTTP proxy + sparse disk cache + single-upstream pump + byte↔time map.
Player plays `http://127.0.0.1:PORT/...` while ONE upstream connection fills the cache; seeks steer the pump.
C ABI in `include/zebra_proxy_cache_core.h` (ABI v1). Desktop Flutter consumes it via
`zebra_proxy_cache_core_ffi.dart` + `mediakit_impl.dart`; tvOS via dlsym wrapper
`ZebraProxyCacheCore.swift` + `VLCPlayerViewModelWrapper.swift`.

## What was done today (all committed & pushed: iptv-swift `2888396`)
1. **Linked** `ZebraProxyCacheCore.xcframework` into both tvOS-SDK targets (pbxproj: SDK-conditional
   `ZSC_SLICE` + `-force_load`). Before this the core was NEVER active on tvOS → app used sequential
   `StreamFileDownloader` → seeks waited for download to reach target (the original bug).
2. **Fixed zombie-retry loop**: stale STOPPED from the previous player armed a 3s retry that killed healthy
   playback every ~2s (`hasSeenStateForCurrentMedia` guard + cancel retry on health signals + 15s opening
   watchdog on direct path) — all in `VLCPlayerWrapper.swift`.
3. **Fixed seek spinner**: now decided from the core's real coverage (`streamCacheCachedRanges`) instead of
   empty `bufferedRanges` + position+30s heuristic.
4. **Podfile**: legacy git Specs source → `cdn.cocoapods.org`.
5. **Docs**: full story in `ZebraIPTV/docs/player/ZEBRA_PROXY_CACHE_CORE.md` (field-debugging history).
6. Verified on tvOS Simulator AND physical Apple TV 4K ("Main Bedroom",
   devicectl `B341FBD0-ECA7-5797-B429-094048BE3AAF`). All working: instant seeks, coverage on seek bar.

## Key gotchas (also in memory file `iptv-swift-tvos-player-gotchas`)
- This TVVLCKit never delivers `.opening`/`.playing` typed states on tvOS — only buffering/stopped/ended.
- Provider `smartiptv.tvdns.net` has **max_connections=1**; busy slot → **HTTP 458**; the core's probe then
  fails SILENTLY and playback falls back to the old downloader. Check 458 before blaming the core.
- Xcode debug builds put app code in `appleApp-tvOS.debug.dylib` (nm that for `zsc_*` symbols, expect 13).
- Device signing: user's Personal Team `4BY6PGRRR9`; bundle id `com.zebraiptv.tvOS` is registered to team
  `RK2V9478GB` (not accessible), so device builds need a temporary bundle-id change
  (`com.fariborz.zebraiptv.tvOS`) — already reverted in git.
- The app currently ON the Apple TV carries the temp bundle id and its 7-day personal-team signature
  expires ~2026-08-10; redeploy needs: temp bundle-id change + build with `DEVELOPMENT_TEAM=4BY6PGRRR9` +
  `devicectl device install/launch`.

## Earlier in the session (other platforms, unrelated but done)
- Flutter macOS build was failing: `flutter_inappwebview_macos` needs macOS 10.15 API but SPM ignored the
  Podfile override — recommended fix `flutter config --no-enable-swift-package-manager` (NOT yet applied).
- Gradle AGP 8.11.2 "not found" was a transient network blip — resolved.

## Possible next steps
- Log the core probe-failure reason instead of silent fallback; back off retries on 458.
- Apply the SPM-disable fix for the Flutter macOS build.
- Wire tvOS resume flow to `setSeekHint` (exposed but unused).
