# Research digest — navigation shell (for S11)

Captured 2026-08-04 from `apps/zebra_webos` at `master` = `9ab4a80`. Facts only; the S11 spec is
written from this when the slice starts. Everything below has been verified against the source.

## Route model

```ts
type Screen = { name: string; params?: Record<string, unknown> }
type NavigationState = { stack: Screen[]; showExitConfirm: boolean }
```

**The browser's `history.state.stack` is the source of truth**; the Zustand store mirrors it
(`src/lib/stores/navigation.store.ts:30-33`). Nothing about navigation is written to localStorage —
`LOCALSTORAGE_KEYS.NAVIGATION_STACK` is dead. On tvOS there is no history object, so **the Swift port
owns the stack outright** and the mirroring disappears; that is the single biggest structural
difference S11 must handle.

| API | Effect | ref |
|---|---|---|
| `push(screen)` | append | `:159` |
| `pop()` | only if `count > 1`; **no exit fallback** | `:178` |
| `back()` | if `count <= 1` → `exitApp()`; else pop | `:191` |
| `replace(screen)` | swap the top | `:214` |
| `reset(stack)` | replace the whole array (what sidebar taps do) | `:233` |
| `exitApp()` | show the exit-confirm modal | `:248` |
| `confirmExit()` | sync watch progress → `clearStorage()` → platform exit | `:252` |

24 routes (`src/lib/routes.tsx:54-151`). Public: `login`, `register`, `splash`, `wizard-login`.
Subscription-exempt: `subscription`, `current-plan`, `qr-payment` (`Router.tsx:58-62`).
Params are untyped `Record<String, Any>`; screens cast (`Details.screen.tsx:22-37`). A Swift port
should make these typed route enums with associated values — record it as a deliberate improvement.

`getInitialScreen()` (`:83-100`): no `splash_shown` → `splash`; else `user && token && !isGuest` →
`home`; else `login`.

## Router guards, in order (`Router.tsx:100-137`)

1. `isLoading` → do nothing.
2. on `splash` → do nothing.
3. `!isAuthenticated && !isPublic` → `replace(login)`.
4. `isAuthenticated && !isGuest && !isPublic && locked && !isSubscriptionRoute` → `replace(wizard-login)`.
5. `isAuthenticated && !isGuest && isPublic && name != wizard-login && !locked` → `replace(home)`.

`locked` = `isChoosePlanLocked(buildAuthSnapshot(...))` — already ported in T1.3.
On every route change: `pauseSpatialNav()` then `resumeSpatialNav()` after **80 ms**.

## Sidebar

Eight items, `id` == route name (`src/lib/constants/index.ts:61-70`): search, home, movies, series,
lives (label "Live TV"), favorites, playlists, account (pinned to the bottom).
**Tapping an item calls `reset([{name: id}])`** — it wipes the stack, it does not push.

| Aspect | Value |
|---|---|
| Expanded / collapsed width | 256 / 96 (Android 80) |
| Expand trigger | any item receiving focus; collapse on blur |
| Animation | `transition-all duration-200` |
| Content response | **none** — the sidebar overlays; content padding is static (`pl-24`) |
| Focus root | `SIDEBAR`, boundary on up/down/left, `saveLastFocusedChild: false` |
| Entry item | first sidebar id present **anywhere in the stack**, else the current route, else `search` |
| Active style | white text, `border-white/40`, `bg-gray-800/70` |
| Focused style | white fill, black text, 4 pt white border, scale 1.10, `shadow-lg` |
| Right → content | `restoreContentFocus({delayMs: 10})` — refocuses the remembered content key |
| Left → sidebar | each row's first item calls `rememberContentFocus(key)` then `focusActiveSidebar(route)` |

## Back / exit decision tree (`src/lib/engines/input/useInputHandler.ts:33-115`)

Bubble-phase, so every capture-phase handler pre-empts it (modals, player, dropdowns, error boundary).

1. Backspace while a text field or the virtual keyboard is active → ignore.
2. On `player` / `player-live` → ignore; the player owns Back.
3. Otherwise, for intent BACK:
   - sidebar visible **and** current route is a sidebar id:
     - focus not in the sidebar → **move focus to the sidebar**, stack untouched;
     - focus already in the sidebar → `exitApp()`.
   - else → `back()` (pop, or exit-confirm at the root).
4. Media keys are logged and otherwise ignored by the shell.

**Exit-confirm modal** (`ExitConfirmModal.tsx`): title `Exit Application`, body
`Are you sure you want to exit the application?`, buttons **Cancel** then **Exit** (Cancel focused
immediately, no delay). Confirm → sync watch progress → clear storage (keeping `splash_shown`) →
platform exit. tvOS has no exit API, so S11 must decide what "Exit" means on Apple TV — likely: no
exit-confirm at all, since tvOS apps are never explicitly quit. **Owner decision.**

## Screen lifecycle

- **No screen state is preserved.** One component renders at a time; popping unmounts it. Continuity
  comes only from the query cache and the Zustand stores.
- **No route transition animation anywhere.** The only shell animation is the 200 ms sidebar width.
- Focus restore uses a priority orchestrator (`src/lib/focus/orchestrator.ts`): `player-restore` 100,
  `screen-enter` 50, `sidebar-exit` 30, `fallback` 10; lower priorities are dropped while a higher one
  is in flight, and everything is blocked while a player restore is pending. Entry policies:
  `key` → 50 ms, `firstInScreen` → 80 ms, `firstReady` → waits for rows to report ready with a
  **3000 ms** fallback. Only Home, Lives and Details declare a policy; every other screen just lets
  spatial nav decide.

## App shell render order (`src/App.tsx`)

`PlatformProvider` → `Toaster` (top-right, 5 s) → `ErrorBoundary` → persist provider (blocks the whole
tree until the IDB cache is restored) → `AuthRefreshHandler` → `SessionListsPrefetchHandler` →
focus root → `{sidebar}` + `SCREEN_ROOT` (contains the router) → `NetworkErrorModal` →
`SubscriptionEndModal` → `ExitConfirmModal`.

Globally mounted behavior a slice must know about: the global Back handler; a capture-phase left/right
throttle (120 ms repeat, 50 ms minimum); `loadAuthState()` on mount gating every guard via `isLoading`;
watch-progress `syncPending()` 1000 ms after mount; a once-per-session cache wipe keyed on
`sessionStorage['zebra_cache_session']`.
