# Removing KMP — what is left, measured

Written 2026-08-08 after the token sweep. Numbers are from the tree, not from memory.

## Where it stands

`Shared` is imported by **98 Swift files** in `appleApp-tvOS`, **29,036 lines** between them. That figure
overstates the work: most of those files are one `import Shared` away from being pure Swift already, and
until tonight 303 of the ~730 `Shared` references were nothing but design tokens.

Done:

- **Design tokens — all 303 references, gone.** `Shared.Spacing` and `Shared.CornerRadius` appear nowhere
  in the app target. Every member mapped 1:1 to `ZebraDesignSystem` at an identical value, checked before
  the rewrite and tallied per-member after it.
- **Two orphans deleted**: `Views/LiveTV/LiveTVContentView.swift` (203 lines) and
  `Views/Search/Components/LiveTVChannelsPage.swift` (274 lines). Neither is in the pbxproj and neither is
  referenced from anything that is — they compiled nowhere and ran never.

## What is genuinely left, and it is behaviour

Five screens still run on Kotlin view models. This is the real remaining work and it is five slices, not a
sweep:

| Area | Files | What has to happen |
|---|---|---|
| **Legacy Details** (`Views/Detail/**`, 23 files) | the largest block | Reachable only from Search and Person-on-KMP. It dies when those two do — no port of its own. |
| **Live TV** (`Views/LiveTVChannels/**` + `LiveTVViewModelWrapper`) | 7 | The Swift is good; the gaps are behavioural. The **10 Hz `StateFlow` poll** is the headline — made idempotent tonight so it stops invalidating the whole tree, but it should be collecting a `Flow`. |
| **Playlists** (`Views/Playlists/**` + wrapper) | 8 | Infrastructure, not a screen: `PlaylistManager` is read by Live TV, Favorites, Account, boot and the login flow. Forces Centrifugo **subscribe** into `ZebraCore` (today it is connect-only). |
| **Search** (`Views/Search/**` + wrapper) | 3 | Consumes Live TV's model, the live player, Details and Person. Cheapest last, most expensive first. |
| **Person (KMP)** (`Views/Person/**`) | 3 | Superseded by `FeaturePerson`, which ships. This is the old `ContentFeedView` path; deleting it is mostly wiring. |

Plus `ContentFeedView.swift` — the 2,000-line shared feed screen the KMP screens drive — and the wrappers
in `ViewModels/` that exist only to bridge Kotlin `StateFlow`s.

## The order, and why

Not the order the areas were listed in. Each earlier item is a file a later one needs:

1. **Playlists** — infrastructure everything else reads.
2. **Live TV** — needs Playlists' credentials; owns the channel model Search's live section consumes.
3. **Person + kill `ContentFeedView`** — last blocker on deleting legacy Details.
4. **Search** — consumes all of the above; deletes `.searchNavigateToDetail` rather than re-plumbing it.
5. **Delete `Shared`**, the Kotlin modules, and the CocoaPods wiring that carries them.

## Two things not to forget

- **`Player/**` stays frozen** (ground rule 1). Its only KMP contact was 47 token references and those are
  gone; the ~350 lines of dead scaffolding inside it (`PlayerFactory`, `PlayerProtocol`,
  `StreamFormatAnalyzer`, `PerformanceSessionTracker`, `SimpleVLCPlayerView`, `PlayerWrapperView`) still
  need the owner to unfreeze before they can go.
- **`HorizontalScrollView.swift` exists twice** — `Components/ScrollViews/` and `ScrollViews/` — and the
  pbxproj has one file reference used by both targets, so which copy compiles is not obvious from the
  project file. Left alone deliberately: resolving it by guess is how a build breaks silently.
