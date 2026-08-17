# Target Swift Architecture — ZebraIPTV tvOS

The post-refactor app is a **pure Swift, SwiftUI-first tvOS app** with all reusable code in a single local Swift Package. This document is the law for every new file. `skills/swift-conventions.md` is its executive summary for implementer agents.

---

## 0. tvOS only

**This repo builds one app: `appleApp-tvOS`.** Owner, 2026-08-10: *"Swift is only for tvOS for
now."*

That was not obvious from the outside, and three things actively said otherwise. All three are gone:

- **`appleApp-macOS.xcscheme` was a lie.** Its `BuildableName` was `appleApp-tvOS.app`, so the
  scheme named "macOS" built the tvOS app. `xcodebuild -showdestinations` for it offered nothing but
  tvOS devices and simulators — which is how it was caught. Deleted.
- **The Podfile declared `appleApp-macOS` and `appleApp-iOS`** at `platform :macos, '10.9'` and
  `platform :ios, '8.4'`, and **neither declared a pod**. They produced a `Pods-appleApp-*`
  aggregate each, a `[CP] Check Pods Manifest.lock` phase on a target nobody builds, and two more
  entries in `xcodebuild -list`. Removed, and `pod install` re-integrated: `xcodebuild -list` now
  reports `appleApp-tvOS`, `GCDWebServer`, `Pods-appleApp-tvOS` and nothing else.
- **Scheme autocreation is off** (`IDEWorkspaceSharedSettings_AutocreateContextsIfNeeded = NO`).
  Without it the deletion buys nothing: the surviving targets make Xcode invent replacements on the
  next launch.

  ⚠️ **Only half of this is shareable, and it is worth knowing which half.** `.gitignore` carries
  `*.xcworkspace`, so `appleApp.xcworkspace` — the one CocoaPods generates, and the one every build
  and `verify.sh` passes to `-workspace` — is **untracked**. A setting placed there works on one
  machine and dies with the next `git clean` (which `npm run init` runs). The committed copy is
  therefore the **project** container's, at
  `appleApp.xcodeproj/project.xcworkspace/xcshareddata/`. Expect a fresh clone to show autocreated
  `appleApp-macOS` / `appleApp-iOS` entries again under `-workspace` until the targets themselves are
  gone. That is the only durable fix, and it is the one deliberately not taken below.

### What was left, and why

The `appleApp-macOS` and `appleApp-iOS` **targets are still in `project.pbxproj`**. Removing a
`PBXNativeTarget` by hand means removing its build phases, its configuration list and configs, its
product reference, its package product dependencies and its entry in the project's target list — and
getting any one of them wrong breaks the build of the target you *do* ship. Nothing selects them any
more, so they cost a few hundred lines of dead plist and nothing else. If they are ever removed, do
it in Xcode, alone, in its own commit, with a tvOS build either side of it.

### If macOS is ever revived

The `ZebraKit` package is already written to compile there — deliberately, and it is why several
choices in it look indirect (`fullScreenCover` avoided, the hero's blur re-derived rather than using
`UIVisualEffectView`). The app target is the work: `Player/**` is VLCKit + MPVKit, `ZebraWindow` is
`UIWindow`/`UIPress`, and the shell is built on the tvOS focus engine. The `appleApp-macOS` target
also carries an **empty `DEVELOPMENT_TEAM`** and a bundle id in a different domain from tvOS's
(`ir.zebraiptv.appleApp.iOS` against `com.zebraiptv.tvOS`), so it could not be signed for
distribution as it stands.

One measurement, for whoever picks this up: building that target directly fails immediately at
`[CP] Check Pods Manifest.lock` → `Kingfisher_Kingfisher.bundle` missing. That is a package-wiring
failure **before any Swift is compiled**, so whether this codebase compiles for macOS is still an
open question, not a known cost.

---

## 1. Module layout

```
ZebraIPTV/
├── Packages/
│   └── ZebraKit/                     # ONE local SPM package, many targets
│       ├── Package.swift             # the only "project file" agents may edit
│       └── Sources/
│           ├── ZebraCore/            # no UI. Foundation-only.
│           │   ├── Networking/       # APIClient, endpoints, interceptors
│           │   ├── Models/           # Codable domain models
│           │   ├── Session/          # keychain session store, token lifecycle
│           │   └── Utilities/        # logging, formatters, extensions
│           ├── ZebraDesignSystem/    # tokens + reusable SwiftUI components
│           │   ├── Tokens/           # Colors, Typography, Spacing, CornerRadius
│           │   └── Components/       # Card, PosterRow, FocusableButton, ...
│           ├── ZebraFocusKit/        # focus helpers (see focus-playbook)
│           └── Features/
│               ├── Auth/             # one target per slice
│               ├── Home/
│               ├── Details/
│               ├── Search/
│               ├── LiveTV/
│               ├── Favorites/
│               ├── Playlists/
│               ├── Account/
│               └── Settings/
│       └── Tests/
│           ├── ZebraCoreTests/       # host-runnable (macOS) — fast gate
│           └── <Feature>Tests/
└── appleApp/
    ├── appleApp-tvOS/                # shrinking app target:
    │   ├── tvOSApp.swift             #   entry point, DI wiring
    │   ├── Assets.xcassets           #   assets
    │   └── Player/                   #   FROZEN — do not touch
    └── (Pods: TVVLCKit, GCDWebServer — player deps, kept)
```

**Why one package, many targets:** adding a new feature = editing `Package.swift` (plain Swift, agent-safe, mergeable) — never `project.pbxproj`. The app target links the umbrella `ZebraKit` product once; new library targets become visible automatically.

### Dependency rules (enforced by Package.swift target dependencies)

```
Features/*  →  ZebraCore, ZebraDesignSystem, ZebraFocusKit
ZebraDesignSystem  →  (nothing internal)
ZebraFocusKit      →  (nothing internal)
ZebraCore          →  (nothing internal)
Features/* may NOT depend on other Features/*.
Cross-feature flows go through the app-level router (navigation shell slice).
```

Anything that two features need lives in `ZebraCore` or `ZebraDesignSystem`, not in a sibling feature.

---

## 2. In-module architecture: MV + ViewModel (pragmatic MVVM)

Per feature target:

```
Features/Home/
├── HomeScreen.swift          # SwiftUI view; layout + focus only
├── HomeViewModel.swift       # @MainActor @Observable; state + intents
├── Components/               # feature-private views
├── HomeService.swift         # thin API layer: endpoints → domain models
└── Models.swift              # feature-private view-state types (if any)
```

- **ViewModels** are `@MainActor @Observable` (Observation framework, tvOS 18+ — deployment target is already 18). No Combine unless bridging an existing callback API.
- **Async**: async/await everywhere. No completion handlers in new code. Long-lived streams (Centrifugo) are `AsyncSequence`s.
- **State shape mirrors React**: where the React screen has `isLoading / error / data` + pagination state, the Swift ViewModel has the same states with the same transitions. This keeps specs mechanical.
- **Services** are structs/final classes taking `APIClient` via init. No singletons in `ZebraCore` except the shared `APIClient` and `SessionStore`, injected from the app entry.

### Dependency injection

Plain initializer injection, composed in `tvOSApp.swift` (composition root). A lightweight `AppEnvironment` struct carries `apiClient`, `sessionStore`, `imageLoader`, etc. into feature root views via SwiftUI `.environment`. **No DI framework** (Koin is one of the things we are deleting; we do not re-import that complexity).

### Persistence / caching

- Session/tokens → Keychain (`ZebraCore/Session`).
- Lightweight prefs → `@AppStorage` / `UserDefaults`.
- Response caching (React's TanStack Query + IDB role) → in-memory per-ViewModel cache first; if a slice's spec proves disk caching is needed (e.g. home feed for cold start), a small `URLCache`/file cache in `ZebraCore` — decided per spec, not speculatively.

---

## 3. Naming & style

- Swift API Design Guidelines; `swiftformat`-compatible layout (4-space indent, 120 col soft limit).
- Files: one primary type per file, file named after it.
- Feature screens end in `Screen` (`HomeScreen`), reusable views end in `View`, ViewModels in `ViewModel`.
- No `Wrapper` suffix in new code — that suffix marks legacy KMP bridges scheduled for deletion.
- No force-unwrap `!`, no `try!` outside tests. `guard let` early-exit style.
- Strings shown to users go through `ZebraCore/Localization` (translated from React copy; localization keys mirror React's where practical).

---

## 4. Testing strategy

| Layer | How | Gate |
|-------|-----|------|
| `ZebraCore` (networking, models, session) | `swift test` on host with JSON fixtures + `URLProtocol` stubs | blocks task completion |
| Feature ViewModels | `swift test` with stubbed services | blocks task completion |
| Views / focus | acceptance checklist on simulator (human/vision agent) | blocks slice completion |
| Regression | all checklists re-run in P-FINAL-3 | blocks KMP deletion |

Fixtures live in `Tests/<Target>Tests/Fixtures/*.json` and are captured from the real API (the spec provides them).

---

## 5. Interop rules during the transition

1. New code **never imports `Shared`**. If a needed type still only exists in KMP, the spec must include its pure-Swift replacement in `ZebraCore/Models`.
2. Old (KMP-backed) screens and new screens coexist behind the navigation shell; a screen is switched to its new implementation in the same commit that its slice completes.
3. A KMP wrapper file (`*Wrapper.swift`, `AuthManagerWrapper`, …) is deleted in the same commit as the last screen that used it — never earlier, never "later".
4. The Player consumes `videoURL: String`, `sourceURL: String?`, `contentTitle: String`, `startPositionMs: Int?` (see `PlayerWrapperView` / `VLCPlayerWrapperView`). New callers keep this exact contract. The Player's internals are frozen (see MASTER_PLAN ground rule 1).
