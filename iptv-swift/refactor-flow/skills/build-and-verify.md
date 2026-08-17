# Skill: Build and Verify

Every task ends with a green `verify.sh`. Never hand off a red build.

## Run it

```bash
cd <repo-root>/apps/iptv-swift
bash refactor-flow/scripts/verify.sh          # package tests + tvOS build
bash refactor-flow/scripts/verify.sh --fast   # package tests only (quick inner loop)
```

What it does:

1. `swift test` for `Packages/ZebraKit` (host-runnable targets) — fast, run this often.
2. `xcodebuild build` of scheme `appleApp-tvOS` via `ZebraIPTV/appleApp/appleApp.xcworkspace` for the tvOS Simulator — slower, run before finishing.

## Reading failures

- Full xcodebuild output goes to `apps/iptv-swift/xcodebuild-verify.log`. **Do not paste or scroll the raw log** — the script prints a de-duplicated summary of `error:` lines at the end; work from that.
- `swift test` failures print normally; fix test-first.
- Common causes, in order of likelihood:
  1. New target/product not declared in `Package.swift`.
  2. A type your spec says exists in `ZebraCore` isn't there yet → check spelling, then report spec gap.
  3. You accidentally referenced a KMP (`Shared`) type.
- If the build fails inside `Pods/`, Player code, or Kotlin — **you broke a hard rule or the baseline is broken**. Do not attempt to fix those; stop and report.

## Environment notes

- Requires macOS + Xcode with the tvOS platform installed. If `xcodebuild` reports no tvOS destinations, report it — do not try to download platforms yourself.
- First build after a clean can take several minutes (Pods). Subsequent builds are incremental.
