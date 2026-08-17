# Research digest — watch progress and playback reporting (W-PROGRESS)

Captured 2026-08-07. **REACT** = `apps/zebra_webos/src` (behaviour source of truth; every path below is
relative to that directory unless it says otherwise). **APP** = `ZebraIPTV/appleApp/appleApp-tvOS`.
**SWIFT** = `ZebraIPTV/Packages/ZebraKit`. **KMP** = `ZebraIPTV/features/*` (Kotlin).
Every claim carries `file:line`. Where two sources disagree, the disagreement is *stated*, not resolved.

> This document exists because of **KI-55**: since S7 routed Home / Movies / Series / Favorites / Genre
> through `DetailsScreenHost`, playing from any of them reports **nothing** to the server
> (`KNOWN_ISSUES.md:816-836`). The player is not at fault — it emits everything needed. There is simply
> no Swift consumer. Read §1 and §5 first; they are the two halves that have to be joined.

---

## 0. The boundary in one paragraph

React has **exactly one writer** of watch progress — a Zustand store,
`lib/stores/watchProgress.store.ts`, whose own header calls itself the *"single writer for native + web
players"* (`:1-8`). Two emitters feed it and neither is allowed to touch the API or localStorage
directly: the native bridge handler `app/player/hooks/useWatchProgressHandler.ts:28-189`, and the web
player's effects `app/player/components/VideoPlayer.tsx:122-176`. The store owns **timing**, the
`@lib/watching` package owns **transport** (`lib/watching/watching.api.ts`), **persistence**
(`lib/watching/storage.ts`), **resume** (`lib/watching/resume.ts`) and **subtitle memory**
(`lib/watching/subtitle-prefs.ts`). The store POSTs `/v1/watching` and then patches the query cache by
hand — it never invalidates and never refetches. Playback **reporting** (`POST /v1/report`) is a
completely separate concern with its own trigger and its own body, and is the player's telemetry, not
the user's progress. The architecture is written down in the repo:
`docs/bridge/WATCH_PROGRESS.md:30-36` states the five rules as rules.

---

## 1. React's rules, exhaustively

### 1.1 The shape of the store

State (`watchProgress.store.ts:25-30`): `isTracking`, `contentMeta: WatchContentMeta | null`,
`status: 'idle' | 'playing' | 'paused' | 'seeking'`, `lastExitPosition: ResumePosition | null`.

Everything else lives in **module-level mutable variables**, deliberately outside the store so that
writing them does not re-render (`:54-60`):

```
_currentTime, _duration, _lastLSWriteAt, _lastApiSyncAt,
_seekPendingPlay, _hasInitialSynced, _throttleTimeout
```

`resetModuleState()` (`:62-73`) zeroes all seven and cancels the pending throttle timer. It is called
from **exactly one place**: `startTracking` (`:181`). Notably it is *not* called by `onExit`
(`:287-338`) or `stopTracking` (`:340-347`), which reset only `_hasInitialSynced` — so `_currentTime`
and `_duration` survive the exit and are still readable by the deferred POST callback. That is
load-bearing and it is also a race; see **Q-3**.

`WatchContentMeta` (`lib/watching/types.ts:6-14`): `type: 'movie' | 'series' | 'live'`, optional
`tmdbId`, `streamId`, `seriesId`, `season`, `episode`, and a **required** `videoUrl` — required because
`extension` is derived from it (§1.7).

### 1.2 The payload builder

`buildWatchingApiPayload(meta, currentTime, duration)` — `lib/watching/watching.api.ts:20-51`. It is a
pure function and it is the only place the wire shape exists.

```ts
const extension = extractExtension(meta.videoUrl)                       // :25

if (meta.type === 'live') {                                             // :27
  if (!meta.streamId) return null                                       // :28
  return { type: 'live', streamId: meta.streamId, extension }           // :29
}

if (!duration || duration <= 0) return null                             // :32
if (!meta.tmdbId && !meta.streamId) return null                         // :33

const payload = {
  type:      meta.type,                                                 // :36
  tmdbId:    meta.tmdbId,                                               // :37
  streamId:  meta.streamId,                                             // :38
  duration:  Math.round(duration),                                      // :39
  current:   currentTime >= 0 ? Math.round(currentTime) : undefined,    // :40
  extension,                                                            // :41
}

if (meta.type === 'series') {                                           // :44
  payload.seriesId = meta.seriesId                                      // :45
  payload.season   = meta.season                                        // :46
  payload.episode  = meta.episode                                       // :47
}
return payload
```

Three things to carry into Swift:

* **`current` and `duration` are rounded to whole seconds**, not truncated (`:39-40`). The unit
  round-trip is pinned by a test: `12.7 → 13`, `100.2 → 100`
  (`lib/watching/__tests__/watching.api.test.ts:6-25`).
* **A key may be present with the value `undefined`.** `tmdbId` and `streamId` are always written for
  VOD even when the meta has neither one of them; `current` is written as `undefined` when
  `currentTime < 0`. `JSON.stringify` drops those keys, so the wire body has no null — a Swift
  `Encodable` must therefore **omit** the field, not encode `null`.
* **`null` is the "do not send" signal**, and `postWatchingProgress` turns it into `false` without
  touching the network (`:62-63`).

Live is a *different body entirely*: three fields, no position, no duration, no ids other than
`streamId`. Pinned: `{ type: 'live', streamId: 55, extension: 'ts' }`
(`watching.api.test.ts:53-59`).

### 1.3 The two cadences — 1 s to localStorage, 120 s to the API

```ts
const LS_THROTTLE_MS      = 1000              // watchProgress.store.ts:51
const API_SYNC_INTERVAL_MS = 2 * 60 * 1000    // :52  → 120_000 ms = 120 s
```

They are independent clocks over the same tick stream, and both live in `updatePosition`
(`:186-217`):

**localStorage, trailing-edge throttle at 1 s** (`:197-212`). If `now - _lastLSWriteAt >= 1000`, write
immediately and stamp `_lastLSWriteAt`. Otherwise cancel any pending timer and schedule one for the
*remaining* `1000 - elapsed` ms, which re-reads the store on fire and writes the latest values
(`:205-211`). So the local buffer is never more than one second stale while the video plays, and the
final tick before a pause is not lost.

**The API, leading-edge interval at 120 s** (`:214-216`):

```ts
if (_hasInitialSynced && now - _lastApiSyncAt >= API_SYNC_INTERVAL_MS) {
  doApiSyncAndUpdate(contentMeta, 'Periodic')
}
```

`_lastApiSyncAt` is stamped **twice** per sync — once before the request is issued (`:146`) and once in
the success callback (`:150`). The first stamp is what prevents a slow request from producing a burst
of duplicates; the second is what makes the *next* interval start from when the server actually
answered. A failed POST leaves only the first stamp, so a failure still costs a full 120 s before the
next attempt.

`_hasInitialSynced` gates the periodic clock entirely: no periodic sync ever happens before the first
`onPlay` (§1.4).

### 1.4 Every sync trigger, in order

| # | Trigger | Site | Writes LS | POSTs | Label |
|---|---|---|---|---|---|
| 1 | `startTracking` **over an existing session** | `:168-184` | yes, if `_duration > 0` (`:173-175`) | yes (`:176-178`) | — |
| 2 | First `onPlay` of a session | `:225-234` | yes, if not live and `_duration > 0`, with `lastApiSyncAt: 0` (`:228-231`) | yes (`:233`) | `Initial` |
| 3 | Every position tick, throttled | `:200-212` | yes | no | — |
| 4 | Position tick, 120 s since the last sync | `:214-216` | (via 3) | yes | `Periodic` |
| 5 | `onPause` | `:245-259` | yes, if not live and `_duration > 0` (`:252-255`) | yes (`:258`) | `Pause` |
| 6 | `onSeekEnd` | `:266-285` | yes, if not live and `_duration > 0` (`:270-273`) | yes, if `_hasInitialSynced && _duration > 0` (`:277-279`) | `Post-seek` |
| 7 | `onPlay` after a seek that could not sync | `:239-242` | no | yes (`:241`) | `Post-seek` |
| 8 | `onExit` | `:287-338` | yes, if `_duration > 0 && _currentTime >= 0` (`:302-304`) | yes (`:326`) | exit |
| 9 | `syncPending` — leftovers from a previous session | `:388-397` | no (clears on success, `:394`) | yes, via `syncStoredWatchingProgress` (`:392`) | — |

Notes on the rows that are not obvious:

* **Row 1 is the next-episode flush.** `startTracking` is called again with new meta while the old
  session is live; if `isTracking && contentMeta && _hasInitialSynced && contentMeta.type !== 'live'`
  it flushes the *previous* title before resetting (`:171-179`), and clears localStorage on success
  (`:177`). It does **not** call `updateCacheAfterSync` and does **not** call `syncDetailsUiOnExit` —
  so the server learns about the finished episode but the local caches do not. See **Q-4**.
* **Row 5 has a hard precondition:** `if (!isTracking || !contentMeta || !_hasInitialSynced) return`
  (`:248`). A pause before the first play is ignored entirely — status is not even set to `'paused'`.
* **Row 6 exists because of a real bug** and the comment says so: *"Native player often pauses during
  seek; play/pause edge detection can miss onPlay"* (`:275-276`). When the immediate sync is not
  possible (`_hasInitialSynced` false, or duration still 0) it sets `_seekPendingPlay = true`
  (`:281`), which row 7 drains. `docs/bridge/WATCH_PROGRESS.md:88-95` records the whole incident.
* **`onSeekStart`** (`:261-264`) only sets `status: 'seeking'`. That status is then checked at the top
  of `updatePosition` (`:194`): `_currentTime`/`_duration` are still updated (`:191-192`) but nothing
  is written or posted while seeking. Position is applied, persistence is suspended.
* **Row 9 has two callers**: app mount, on a **1000 ms** delay (`App.tsx:69-80`), and the exit-confirm
  path (`lib/stores/navigation.store.ts:253-260`, awaited before the app closes).

The emitters map platform events onto these actions:

* **Native** (`useWatchProgressHandler.ts:110-170`) — `updatePosition` **first**, always (`:128`), then
  seek edges (`:131-149`), then play/pause edges from `data.isPlaying` (`:155-165`). When the payload
  carries no `isPlaying` at all it synthesises one `onPlay` (`:166-169`). `isExiting: true` short-
  circuits: `ensureTracking` → `syncTrackingMeta` → `updatePosition` → `onExit` (`:113-122`), with the
  comment *"Apply final position from the exiting event BEFORE onExit — otherwise Details UI /
  lastExitPosition can stay on a stale tick"* (`:114-115`).
* **Web** (`VideoPlayer.tsx:143-176`) — the same order, enforced by effect declaration order and
  commented as such: *"updatePosition MUST come first so `_currentTime` is fresh before
  onPlay/onPause/onSeekEnd read it"* (`:141-143`).
* **Self-healing meta.** `syncTrackingMeta` (`useWatchProgressHandler.ts:63-89`) compares the event's
  `season`/`episode` against `contentMeta` and restarts tracking with new meta when they differ, so a
  next-episode transition inside the native player is attributed correctly even though the React screen
  still holds the old params (`:83-87`). This is what makes row 1 fire.

### 1.5 What live does differently

Live is not "progress with no bar" — it is a different feature that happens to share the endpoint.

| Concern | Live | Movie / series |
|---|---|---|
| Payload | `{ type, streamId, extension }` only (`watching.api.ts:29`) | full body (`:35-48`) |
| `updatePosition` | **returns immediately** (`store:189`), so `_currentTime`/`_duration` are never even set | tracked |
| localStorage | never written — every LS call is behind `type !== 'live'` (`:171, 228, 252, 270, 302 via 296`) | written |
| First `onPlay` | **does** sync (`:233` runs before the live guard at `:237`) | syncs |
| Later `onPlay` | returns at `:237` | may fire post-seek sync |
| `onPause` | returns at `:257` before the POST | posts |
| `onSeekEnd` | both branches are gated on `type !== 'live'` (`:270, 277`), so nothing happens | posts |
| `onExit` | **returns at `:296-300`** — no LS write, no `lastExitPosition`, no POST, no cache patch | full exit path |
| Cache patch | `CacheManager.addLiveRecentlyWatched` (`store:79-82`), which needs `meta.streamId` or bails (`:78`) | `updateContinueWatching` (`:87-99`) |

**Net effect: a live channel POSTs exactly once, on the first play, and never again.** It is a
"recently watched" ping, not progress. That matches the KMP live path, which calls a *different*
endpoint once when playback becomes active (§4.4, §6.3).

### 1.6 The `duration <= 0` guard, in all five places it appears

This is the single most repeated condition in the module and it is not one guard, it is five:

1. `buildWatchingApiPayload:32` — `if (!duration || duration <= 0) return null`. The transport-level
   refusal: no VOD progress is ever sent without a duration.
2. `updatePosition:195` — `if (duration <= 0 || currentTime < 0) return`, *after* `_currentTime`/
   `_duration` have already been assigned (`:191-192`). So a zero-duration tick still updates the
   module state; it just does not persist or sync.
3. `onPlay:228`, `onPause:252`, `onSeekEnd:270` — `_duration > 0` gates the localStorage write only.
4. `onSeekEnd:277` — `_duration > 0` also gates the immediate POST, which is what routes to the
   `_seekPendingPlay` fallback instead.
5. `onExit:302` — `if (_duration > 0 && _currentTime >= 0)` gates the final LS write. The POST at
   `:326` is *not* gated here; it relies on guard 1 to refuse.

And a sixth, in the Details mirror: `syncDetailsUiOnExit:127-128` computes
`dur = Math.round(duration > 0 ? duration : (prev?.duration ?? 0))` and then `if (current < 0 || dur <= 0) return`
— i.e. an exit with no duration falls back to the duration already on screen, and abandons only if
that is missing too.

**Why it matters for tvOS:** `VLCPlayerWrapperView.reportProgress()` has the identical guard
(`APP/Player/Implementations/VLC/VLCPlayerWrapperView.swift:1093`), but its **dismiss** path does not
(`:910-916`) — it fires the callback with `durationSec == 0` and lets the consumer decide. The KMP
consumer re-adds the guard (`DetailContentViewRefactored.swift:1284`). The Swift writer must too.

### 1.7 How `extension` is derived

`extractExtension(url)` — `lib/watching/watching.api.ts:5-18`:

```ts
if (!url) return ''
try {
  const pathname = new URL(url).pathname     // :7
  const lastDot = pathname.lastIndexOf('.')  // :8
  if (lastDot === -1) return ''              // :9
  return pathname.substring(lastDot + 1).toLowerCase()   // :10
} catch {
  const cleaned = url.split('?')[0].split('#')[0]        // :13
  const lastDot = cleaned.lastIndexOf('.')               // :14
  if (lastDot === -1) return ''                          // :15
  return cleaned.substring(lastDot + 1).toLowerCase()    // :16
}
```

Properties, all observable:

* **Lowercased**, always.
* **`''`, never `undefined`**, when there is no dot — so the wire body always carries an `extension`
  key, possibly empty. `syncStoredWatchingProgress` re-asserts this: `extension: stored.extension || ''`
  (`:78`).
* **The query string is stripped by `new URL().pathname`**, which is the point — the test uses
  `https://x.com/a/file.mkv?token=1` and expects `mkv` (`watching.api.test.ts:13,23`).
* It takes the **last dot in the whole pathname**, not the last path segment's extension. A URL whose
  directory contains a dot and whose file does not (`https://h/v1.2/stream`) yields `"2/stream"`. See
  **Q-1**.
* It is called from **two** places with the same input: the payload builder (`:25`) and the localStorage
  writer (`storage.ts:22`), so the stored copy and the wire copy always agree.

The tvOS shipped app derives it differently: `String.fileExtension` at
`APP/Views/Detail/Handlers/DetailActionHandler.swift:6-12` is `URL(string: self)?.pathExtension`, not
lowercased, returning `nil` (not `""`) when empty and `nil` when the string will not parse as a URL —
no string-splitting fallback. Three behavioural differences from React in twelve lines.

### 1.8 The exit path, step by step

`onExit` — `watchProgress.store.ts:287-338`. Order matters and the comments say why.

1. `if (!isTracking || !contentMeta) return` (`:289`) — idempotent, which is exactly why
   `Player.screen.tsx:188` can call it again as a safety net after the bridge already did.
2. Cancel the pending localStorage throttle timer (`:291-294`), so no write lands after the clear in
   step 8.
3. **Live short-circuits** (`:296-300`): clear state, `_hasInitialSynced = false`, return.
4. Final localStorage write, if `_duration > 0 && _currentTime >= 0` (`:302-304`).
5. `lastExitPosition` is set (`:306-316`) from `contentMeta` plus `Math.round(_currentTime)` /
   `Math.round(_duration)`. This is resume layer 1 (§1.10) and it is **in memory only**.
6. **`syncDetailsUiOnExit(contentMeta, _currentTime, _duration)` — synchronously, before the request**
   (`:319`). This is the piece the S7 research already flagged (`research/details-screen.md:131-135`).
   It reaches into `useContentDetailsStore` and, when the ids match, calls `updateData` with a fully
   populated `watchProgress` and `showProgress: current > 0` (`:130-142`). Field by field
   (`:132-139`): `watchId ?? prev?.watchId ?? 0`, `current`, `dur`, and `streamId`/`seriesId`/`season`/
   `episode` each `meta.X ?? prev?.X ?? 0`, plus `playbackUrl: prev?.playbackUrl ?? ''`. **Zero, not
   `undefined`, is the fallback for every id.** The identity test is lenient on purpose: same `type`,
   and `Number(details.itemId) === meta.tmdbId || String(details.itemId) === String(meta.tmdbId)`
   (`:118-121`) — because `itemId` is a route param that may be either.
7. **`updateCacheAfterSync(contentMeta)` — also before the request, with no `watchId`** (`:321`). The
   optimistic query-cache patch. For non-live it calls `CacheManager.updateContinueWatching`
   (`:87-99`) with `{ watchId: undefined, current: Math.round(_currentTime),
   duration: Math.round(_duration), streamId, seriesId, season, episode }`.
8. The POST (`:326-334`), over captured locals `meta` / `exitCurrent` / `exitDuration` (`:323-325`).
   On any non-`false` result:
   * `clearWatchProgressLs()` (`:328`) — the local buffer's whole purpose is discharged;
   * `watchId = typeof result === 'number' ? result : undefined` (`:329`);
   * `updateCacheAfterSync(meta, watchId)` **again** (`:330`), now with the id, so the card menu's
     *Remove from Continue Watching* has something to DELETE with;
   * `syncDetailsUiOnExit(meta, exitCurrent, exitDuration, watchId)` **again** (`:331`).
9. `set({ isTracking: false, contentMeta: null, status: 'idle' })` and `_hasInitialSynced = false`
   (`:336-337`) — synchronously, i.e. *before* the POST resolves.

Note the asymmetry inside step 8: the second `updateCacheAfterSync` reads the **module globals**
`_currentTime`/`_duration` (`:92-93`), while the second `syncDetailsUiOnExit` uses the **captured**
`exitCurrent`/`exitDuration`. Nothing resets the globals on exit, so they usually agree — but see
**Q-3**.

What `CacheManager.updateContinueWatching` actually patches (`lib/cache/cache-manager.ts:548-639`),
because the Swift port has to reproduce the *set* of entries, not just one:

1. `[WATCH_PROGRESS, type, tmdbId]` — merged over whatever is there, and **created when absent**
   (`:562-594`), with a second belt-and-braces exact-key write (`:587-594`).
2. `[CONTENT_DETAILS, 'minify-{type}', tmdbId]` — the hero's own entry; for a series it also looks up
   the matching episode in the seasons cache and writes `defaultEpisode` (`:600-620`).
3. Every `feed-collection-items` row whose collection key contains `continue_watching`, via
   `upsertItemInFeedPage` (`:623-638`); when there are none, it falls back to
   `invalidateFeedCollections(qc)` (`:637`) — the only refetch in the whole routine.
4. Poster/backdrop are **auto-enriched** from other cached rows when the payload has neither
   (`:551-558`).

### 1.9 The local buffer, and why it is not a store

`lib/watching/storage.ts`. One key: `WATCH_PROGRESS_STORAGE_KEY = 'watchProgress_current'` (`:4`).
One entry — the most recent title only, overwritten each write. `StoredProgress`
(`types.ts:26-38`) is `WatchContentMeta` minus `videoUrl`, plus `current`, `duration`, `extension`,
`lastUpdated: Date.now()` and `lastApiSyncAt` (the value the caller passes, which is `0` on the
initial-play write at `store:229` and `_lastApiSyncAt` everywhere else).

`loadWatchProgressFromLs` (`:32-42`) validates only two things: `data.type` is truthy and
`typeof data.current === 'number'`; anything else parses through. A JSON error yields `null`, never a
throw.

`clearWatchProgressLs` (`:44-50`) runs on **exactly two** successful POSTs: the next-episode flush
(`store:177`) and the exit sync (`store:328`). Not after a periodic sync — `doApiSyncAndUpdate`
*rewrites* the entry instead (`:152`) with the fresh `lastApiSyncAt`.

So the key is a crash-recovery buffer: if the app dies mid-playback, the next launch's `syncPending`
(`App.tsx:69-80`) posts it and clears it. `syncStoredWatchingProgress`
(`watching.api.ts:75-103`) builds a **different, more conservative body** than the live path: every
field is conditional (`if (stored.tmdbId) …`, `:84-92`), `duration` only when `> 0` (`:86`), `current`
only when `>= 0` (`:87`), and the live branch sends `{ type, extension, streamId? }` (`:81-83`).

### 1.10 Resume — the three layers

`resolveResumeTime` — `lib/watching/resume.ts:11-43`:

1. `if (params.fromBeginning) return 0` (`:17`) — an instruction, not a preference.
2. `useWatchProgressStore.getState().getResumePosition({...})` (`:19-26`).
3. The API / details `watchProgress`, `wp.current > 0` required (`:29`): a **movie** returns
   `wp.current` unconditionally, with the comment *"Resume is title-scoped, not version-scoped"*
   (`:30-34`); a **series** returns it only when `wp.season === params.season && wp.episode === params.episode`
   (`:35-39`).
4. `undefined` (`:42`).

`getResumePosition` (`store:349-386`) is itself two layers — `lastExitPosition` in memory first
(`:351-367`), then `loadWatchProgressFromLs()` (`:369-383`) — with the *same* movie/series matching
rule applied twice. Both require `current > 0`.

Callers: `DetailsActionButtons.tsx:209` (Play) and `:243` (Play from Beginning), plus the dead
`useDetailsNavigation.ts:62`.

Already ported: `SWIFT/Sources/ZebraCore/Content/ResumeTime.swift:29-55`, layers 1/3/4 faithfully;
layer 2 is the unused `localPosition` parameter (§7.2).

---

## 2. The report call

### 2.1 The mutation

`lib/services/report/useCreateReportMutation.ts`.

```
POST /v1/report          (:78)
```

Body — `CreateReportRequest` (`:33-38`), **every field optional**:

| Field | Type | Source |
|---|---|---|
| `data` | `ReportData?` (`:12-19`) | technical facts about the stream |
| `error` | `ReportError?` (`:24-28`) | failure description |
| `seriesId` | `number?` | which series copy was played |
| `streamId` | `number?` | which stream copy was played |

`ReportData` (`:12-19`) — `subtitles?: string[]`, `audios?: string[]`, `videoQualities?: string[]`,
`codecs?: string[]`, `languages?: string[]`, `downloadSpeed?: number` (Mbps, per the comment at `:18`).

`ReportError` (`:24-28`) — `text: string`, `error: boolean` (*"Always true for errors"*, `:26`),
`type: 'network' | 'media' | 'decode' | 'format' | 'unknown'`.

Response `CreateReportResponse` (`:43-46`): `{ success: boolean, message?: string }`, taken as
`response.data` verbatim (`:83`) — the mutation does not unwrap a `results` envelope.

Policy, and it is deliberate: **`retry: 0`** (`:105`) and an `onError` that only `console.warn`s, with
the comment *"report submission shouldn't interrupt user experience"* (`:96-98`). The function doc says
*"Each user can submit one report per day per content. All fields are nullable"* (`:68-69`) — the
per-day cap is server-side; the client makes no attempt to respect it.

### 2.2 When it fires — two callers, two shapes

**Native** — `app/player/hooks/useReportHandler.ts:18-99`, mounted unconditionally at
`Player.screen.tsx:162`. It listens for two bridge events and translates them 1:1:

* `player.reportSuccess` (`:33-63`) → `{ data: { subtitles, audios, videoQualities, codecs, languages,
  downloadSpeed }, streamId, seriesId }` (`:36-47`). The doc comment says the event arrives *"after
  5s"* of successful playback (`:15`), i.e. the delay is Flutter's, not React's.
* `player.reportError` (`:66-81`) → `{ error: { text, error, type }, streamId, seriesId }` (`:70-80`).
  **No `data` block** on the error path.

**Web** — `VideoPlayer.tsx`, and here the 5 s is React's own:

* Success (`:316-371`): the effect arms only when `store.isPlaying && !hasReportedSuccess &&
  store.currentTime > 0 && store.duration > 0` (`:325`). The first qualifying render only records
  `playStartTime` and returns (`:327-330`); the next computes `remaining = Math.max(0, 5000 - elapsed)`
  (`:334`) and fires a `setTimeout` for it (`:337`). Body: `{ data: videoData, streamId,
  seriesId: contentType === 'series' ? seriesId : undefined }` (`:346-352`) — **`seriesId` is
  suppressed for movies**. Once per source: `hasReportedSuccess` is reset only when `props.src` changes
  (`:212-219`) or on a manual retry (`:398`).
* Error (`:373-392`): fires on every change of `store.error`, with `{ error: { text:
  store.error.message, error: true, type: store.error.type }, streamId, seriesId? }` (`:378-388`). No
  debounce, no once-guard.

`extractVideoDataForReport` (`:255-314`) is the body builder and it is worth copying by intent:

* `audios` / `subtitles`: track **languages**, lowercased, de-duplicated, with `'Unknown'` and `'und'`
  filtered out (`:260-280`). Not titles.
* `videoQualities`: **one** entry, bucketed from `video.videoHeight` — `>=2160 '4K'`, `>=1440 '1440p'`,
  `>=1080 '1080p'`, `>=720 '720p'`, `>=480 '480p'`, `>=360 '360p'`, else `"{height}p"` (`:283-293`).
* `languages`: audios then subtitles, de-duplicated across both (`:296-302`).
* `downloadSpeed`: `store.performanceMetrics.downloadSpeed` (`:305`).
* Every array is `undefined` when empty (`:308-312`) — never `[]`.

Note there is **no `codecs`** in the web builder even though the type declares one; only the native
path can supply codecs.

---

## 3. Subtitle preference persistence

`lib/watching/subtitle-prefs.ts`. The file's header states the design rule outright: this is
*"intentionally a separate localStorage map and NOT part of `watchProgress_current` — that key is
transient and gets cleared after every successful API sync, which would silently wipe the preference"*
(`:7-9`).

### 3.1 Storage shape

* Key: `SUBTITLE_PREFS_STORAGE_KEY = 'zebra_subtitle_prefs_v1'` (`:17`). One key holding a **map**.
* Cap: `MAX_ENTRIES = 100`, oldest-by-`updatedAt` evicted (`:20, 98-104`).
* Entry key: `buildSubtitlePrefKey` (`:38-47`) —
  * live, or no `type` → `null`, i.e. **not saved at all** (`:39`);
  * series → `` `series:${meta.seriesId ?? meta.tmdbId}` ``, and `null` when both are missing
    (`:40-45`). The comment explains the fallback: *"so episodes launched without a seriesId still
    share one preference per series"* (`:41-42`);
  * movie → `` `movie:${meta.tmdbId}` ``, `null` without one (`:46`).
  * **One preference per series, inherited by every episode** (`:3-5`). Not per episode.
* Value `StoredSubtitlePreference` (`:22-24`) = `SubtitleSelection` + `updatedAt: number`. The stored
  object is built with conditional spreads (`:91-96`), so `{ off: true }` with nothing else is a valid
  and common entry — `off` is the only always-present field.

`saveSubtitlePreference` (`:73-108`) short-circuits when `off`, `language` and `title` all equal the
existing entry (`:82-89`) — *"unchanged — skip the localStorage write"*. `resolveSubtitlePreference`
(`:113-126`) normalises `off` with `stored.off === true`, so a corrupt entry reads as "not off".

### 3.2 Where the write comes from

* **Web**: `lib/stores/player.store.ts:556-577`, inside `setSubtitleTrack`, with the comment
  *"setSubtitleTrack is only invoked from the player controls, so this is a MANUAL user choice"*
  (`:561-563`). `'off'` saves `{ off: true }` (`:567-570`); otherwise it saves
  `{ off: false, language?, title? }` from the chosen track, dropping `language` when it is the literal
  `'Unknown'` (`:574-576`). The meta comes from `useWatchProgressStore.getState().contentMeta`
  (`:565`) — i.e. **the watch-progress store is the identity source for subtitle prefs too**.
  `applyPreferredSubtitleTrack` (`:579-582`) is the auto-apply twin and deliberately does **not** save.
* **Native**: `useWatchProgressHandler.persistSelectedSubtitle` (`:98-108`), called on **every**
  progress event that carries `selectedSubtitle` (`:111`), including the `isExiting` one. The comment
  explains: Flutter only attaches the field after a manual change, and it arrives *"both as an
  immediate edge event and with isExiting"* (`:92-96`).

### 3.3 The matching algorithm on the way back in

`matchPreferredSubtitleTrack<T extends { language?, label? }>(pref, tracks)` — `:222-248`.

```
if (pref.off || tracks.length === 0) return null                                   :226
prefLang  = normalizeSubtitleLanguage(pref.language)                               :228
prefTitle = normalizeTitle(pref.title)                                             :229

if (prefLang) {
  sameLang = tracks.filter(t => normalizeSubtitleLanguage(t.language) === prefLang) :232
  if (sameLang.length > 0) {
    if (prefTitle) {
      titleMatch = sameLang.find(t => normalizeTitle(t.label) === prefTitle)        :235
      if (titleMatch) return titleMatch
    }
    return sameLang[0]                                                              :238
  }
}
if (prefTitle) {
  titleMatch = tracks.find(t => normalizeTitle(t.label) === prefTitle)              :243
  if (titleMatch) return titleMatch
}
return null                                                                         :247
```

So: **language first with title as a tie-break; then a global title match; then nothing.** A remembered
`off` returns `null` and the caller does nothing, because *"tracks start disabled, so there is nothing
to apply"* (`VideoPlayer.tsx:200-201`).

`normalizeSubtitleLanguage` (`:201-206`): trim, lowercase, split on `-` or `_` and take the first
segment (`en-US → en`), map `'und'` and `'unknown'` to `null`, then look the primary code up in
`LANG_ALIASES` (`:137-195`) — a 46-entry ISO 639-2/B + 639-2/T → 639-1 table (`eng→en`, `per/fas→fa`,
`ger/deu→de`, …), pass-through for anything unlisted. `normalizeTitle` (`:208-211`) is trim +
lowercase, with `''` folded to `null`.

The auto-apply site is `VideoPlayer.tsx:186-207`: **once per source**, guarded by a ref reset on
`props.src` (`:190-193`), skipped for live (`:198`), and it fires when `store.subtitleTracks` first
becomes non-empty (`:196`).

The header notes that *"the Flutter player has the same algorithm in Dart — keep the two in sync"*
(`:129-130`), which is a strong hint that this belongs in `ZebraCore` as a pure function with the
alias table as data.

**On tvOS this half currently has nowhere to live** — see §5.4 and **Q-8**.

---

## 4. The API contract, verbatim

Base URLs, which is where the version disagreement starts:

* React: `API_URL.BASE_URL = 'https://staging.zebraiptv.com/api'` (`lib/constants/index.ts:26`).
* Swift `ZebraCore`: `APIConfiguration.stagingBaseURL = "https://staging.zebraiptv.com/api"`
  (`SWIFT/Sources/ZebraCore/Networking/APIConfiguration.swift:23`).
* KMP: `DIHelper.shared.initialize(baseUrl: "https://staging.zebraiptv.com", …)`
  (`APP/tvOSApp.swift:265-266`) — **no `/api`**, which each Kotlin API prepends itself.

### 4.1 `POST /v1/watching` — write progress

`lib/watching/watching.api.ts:57-72`. Absolute URL `https://staging.zebraiptv.com/api/v1/watching`.

Request body, VOD (`:35-48`):

| Field | Type | Notes |
|---|---|---|
| `type` | `"movie" \| "series"` | |
| `tmdbId` | `number?` | key omitted when the meta had none |
| `streamId` | `number?` | omitted when the meta had none — and the Details series push omits it by design (`research/details-screen.md:585`) |
| `duration` | `number` | **whole seconds**, `Math.round` |
| `current` | `number?` | whole seconds; omitted when `currentTime < 0` |
| `extension` | `string` | lowercase, `""` when unknown — never omitted |
| `seriesId` | `number?` | series only |
| `season` | `number?` | series only |
| `episode` | `number?` | series only |

Request body, live (`:29`): `{ type: "live", streamId: number, extension: string }`. Nothing else.

Response, as read by the client: `res.data?.results?.data?.id ?? true` (`:67`). So the envelope is the
standard three-level one — `{ status, success, message, results: { data: { id } } }` — and **`id` is
the `watchId`** that `DELETE /v1/watching/{watchId}` later needs. The client never inspects `success`;
any 2xx that lacks `results.data.id` returns `true`, and only a thrown axios error returns `false`
(`:68-71`).

**Fixture sources.** Request bodies are pinned exactly in
`lib/watching/__tests__/watching.api.test.ts:6-59` (movie, series, live, and the two `null` refusals at
`:61-79`) — copy those three objects verbatim into `Tests/ZebraCoreTests/Fixtures/Watching/`. For the
*response* there is no recorded fixture anywhere in either repo; the shape has to be reconstructed from
`:67` plus its declared sibling, the live tracker's `TrackLiveWatchingDataDto`
(`KMP/features/livetv/.../LiveTVResponseDto.kt:141-146`), which spells the same `results.data` as
`{ id: Long, streamId: Long, updatedAt: String }`. One device capture would settle it.

### 4.2 `DELETE /v1/watching/{watchId}`

`lib/watching/watching.api.ts:105-111`. No body. Response typed
`DeleteWatchProgressResponse { status: number, success: boolean, message: string }`
(`useDeleteWatchProgressMutation.ts:19-23`) — but the mutation **never inspects it** (`:44`), so any
2xx runs `onSuccess`, which calls `CacheManager.removeContinueWatching` when `tmdbId && type &&
type !== 'live'` (`:59-62`). `retry: false` (`:57`).

This one is already implemented and already has a fixture:
`SWIFT/Sources/ZebraCore/Feed/LibraryService.swift:130-160`, pinned by
`SWIFT/Tests/ZebraCoreTests/Feed/LibraryServiceTests.swift:146-175`, including the real-device finding
that a `204 No Content` must be treated as success (`LibraryService.swift:144-159`).

### 4.3 `POST /v1/report`

`lib/services/report/useCreateReportMutation.ts:71-84`, body and response per §2.1. No envelope
unwrapping on the client.

Fixture source: none recorded. The request body can be built from the two callers
(`useReportHandler.ts:36-47` and `:70-80`, `VideoPlayer.tsx:346-352` and `:378-388`) and from the
Kotlin DTO, which is the most complete written statement of the shape:
`KMP/features/detail/.../ReportDto.kt:6-44`.

### 4.4 `POST /api/v1/lives/watching` — the live "recently watched" ping

**This one has no React counterpart at all.** React sends live through the same `/v1/watching` with
`{type:'live', streamId, extension}` (§1.5). The dedicated live endpoint exists only in KMP:

* Constant: `LIVE_WATCHING_ENDPOINT = "/api/v1/lives/watching"`
  (`KMP/features/livetv/src/commonMain/kotlin/data/config/LiveTVApi.kt:29`).
* Interface: `suspend fun trackWatching(streamId: Long)` (`:66-67`).
* Implementation `:145-168` — `POST {baseUrl}/api/v1/lives/watching`, JSON body
  `TrackLiveWatchingRequestDto { streamId: Long }` (`LiveTVResponseDto.kt:123-126`).
* Response `TrackLiveWatchingResponseDto { status: Int, success: Boolean, message: String?,
  results: { data: { id: Long, streamId: Long, updatedAt: String } } }`
  (`LiveTVResponseDto.kt:128-146`). Non-2xx throws (`LiveTVApi.kt:156-165`).

Called from exactly one place: `APP/Views/LiveTVChannels/LiveTVPageView.swift:496-500`, on the
`isPlayerActive` edge, via `LiveTVViewModelWrapper.trackWatching` (`:161-163`).

Fixture source: the DTOs above are exact and typed; that is the best available.

### 4.5 The version disagreement — `/v1/watching` vs `/api/v2/watching`

| Client | Method + absolute URL | Site |
|---|---|---|
| React (web + native) | `POST https://staging.zebraiptv.com/api/v1/watching` | `watching.api.ts:66` + `constants/index.ts:26` |
| React | `DELETE …/api/v1/watching/{id}` | `watching.api.ts:108` |
| Swift `ZebraCore` | `DELETE …/api/v1/watching/{id}` | `LibraryService.swift:135,163` |
| KMP detail | `POST https://staging.zebraiptv.com/api/v2/watching` | `DetailApi.kt:398` + `tvOSApp.swift:266` |
| KMP home | `DELETE …/api/v2/watching/{watchId}` | `HomeApi.kt:363` |

**Which is correct: `/api/v1/watching`.** The evidence, in order of strength:

1. **`/api/v1/watching/{id}` is confirmed live.** `WatchProgressService.deleteProgress` is shipped and
   working, and the fix at `LibraryService.swift:144-159` was written *because a real server answered
   it with a 204* — you cannot get a 204 from a route that does not exist. Its URL is pinned at
   `LibraryServiceTests.swift:156`.
2. **React is the declared source of truth** (`MASTER_PLAN.md:15`, ground rule 3) and is the actively
   maintained client. It uses v1 for both verbs.
3. **The KMP v2 path could have been broken all along and nobody would know.** `DetailApi.updateWatchProgress`
   throws on a non-2xx (`:424-433`), and `DetailViewModel` catches it into two `println`s
   (`DetailViewModel.kt:862-865`) — no UI, no retry, no state change. A 404 there is silent.
4. KMP is inconsistent with *itself* about which version owns the resource only in the sense that both
   its verbs say v2 — but its v2 DELETE and React's v1 DELETE cannot both be the canonical route for
   the same `watchId` unless the server aliases them.

**What this document cannot do is prove v2 is dead**, and it does not claim to. The two clients are
simply pointed at different paths, and the one piece of first-hand evidence available (a real 204 from
v1) points at v1. One HTTP log from a device running the KMP Details screen settles it in thirty
seconds; until then the port targets v1 and records this paragraph as the reason.

---

## 5. What the tvOS player already emits — **read only, `Player/**` is frozen**

`APP/Player/Implementations/VLC/VLCPlayerWrapperView.swift`, 1136 lines. Ground rule 1
(`MASTER_PLAN.md:11-13`): nothing in this directory may change. Everything below is a description of
what is already there, and the solution in §10 is built to need none of it altered.

### 5.1 The two callbacks

```swift
let onDismiss:        ((Int64, Int64, MediaInfo) -> Void)?    // :12
let onProgressUpdate: ((Int64, Int64) -> Void)?               // :13
```

Both optional, both supplied through the initializer (`:24-25, 36-37`). The `Int64` pair is
**(currentPositionSeconds, durationSeconds)** in both cases — already divided down from milliseconds by
the caller, so the writer receives whole seconds, which happens to be exactly what the wire wants.

The full initializer surface, for reference (`:17-41`): `videoURL`, `sourceURL`, `contentTitle`,
`isBuffering`, `thumbnailURL`, `startPositionMs`, `onDismiss`, `onProgressUpdate`, `metadata:
PlayerContentMetadata?`, `onNextEpisode`, `isSeason`. **There is no parameter for a preferred subtitle
and no callback carrying a track selection** — see §5.4.

### 5.2 `onProgressUpdate` — every firing site

All of them go through one private method:

```swift
private func reportProgress() {                                       // :1091
    let durationMs = viewModel.playbackState.duration
    guard durationMs > 0 else { return }                              // :1093
    let currentPositionSec = viewModel.displayedPositionMs / 1000      // :1094
    let durationSec = Int64(durationMs / 1000)                         // :1095
    onProgressUpdate?(currentPositionSec, durationSec)                 // :1096
}
```

| # | Site | Trigger |
|---|---|---|
| 1 | `:172-174` | `.onChange(of: viewModel.playbackState.isPlaying)` — **both** edges, play and pause |
| 2 | `:375-378` | `VLCTrackSelectionModal.onAudioTrackSelect`, right after `viewModel.selectAudioTrack` |
| 3 | `:379-382` | `VLCTrackSelectionModal.onSubtitleTrackSelect`, right after `viewModel.selectSubtitleTrack` |
| 4 | `:732-739` | `handleSeekBarCommit()` — only in the `isScrubbing && hasSeekDelta` branch, i.e. a **committed** seek; the other branch is a play/pause toggle and reaches site 1 instead |
| 5 | `:1099-1106` | **the 30 s timer** |

**The 30 s timer** (`:1099-1106`):

```swift
progressTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { _ in
    Task { @MainActor in self.reportProgress() }
}
```

Started from `handleAppear()` at `:575`, invalidated in `handleDisappear()` at `:687-688`. It is a
plain repeating wall-clock timer: it **keeps firing while paused**, and it does not skip. The only
suppression is `reportProgress`'s own `durationMs > 0` guard.

`displayedPositionMs` (`APP/Player/ViewModels/VLCPlayerViewModelWrapper.swift:549-554`) is
`seekProgress × duration` while scrubbing, otherwise `max(0, playbackState.position + uiStartOffsetMs)`
— the offset that exists because a resumed stream may be served from a byte offset. So the periodic
report is offset-corrected.

### 5.3 `onDismiss` — every firing site

Three, all guarded by the one-shot `@State private var hasCalledDismissCallback` (`:70`):

| # | Site | Reached from |
|---|---|---|
| 1 | `:652-690`, callback at `:667-669` | `handleDisappear()`, wired at `.onDisappear` (`:186`) |
| 2 | `:907-922`, callback at `:914-916` | `dismissPlayer()` — Back with no controls showing (`:904`), background notification (`:168-171`), `dismissError458Modal()` (`:925-930`), `dismissErrorModal()` (`:944`) |
| 3 | `:1108-1125`, callback at `:1119` | `handleMoreInfo()` |

All three read the position the same way and it is **not** the way `reportProgress` does:

```swift
let currentPositionMs = viewModel.playbackState.position   // :659, :910, :1112 — raw, no uiStartOffsetMs
let durationMs        = viewModel.playbackState.duration
onDismiss?(currentPositionMs / 1000, durationMs / 1000, viewModel.getMediaInfo())
```

**There is no `durationMs > 0` guard on any dismiss path.** The consumer receives `(0, 0, …)` when the
player never loaded, and must refuse it itself. See **Q-6** for the offset difference.

`MediaInfo` (`APP/Player/Models/MediaTrackInfo.swift:169-192`): `audioTracks: [AudioTrack]`,
`subtitleTracks: [SubtitleTrack]`, `videoQualities: [VideoQuality]`, `duration: Double?`,
`videoCodec: String?`, `audioCodec: String?`. `AudioTrack` (`:6-49`) and `SubtitleTrack` (`:52-78`)
both carry `id`, `title`, `language: String?`, `codec: String?`, `isDefault` and — the useful one —
**`isSelected: Bool`**.

### 5.4 What the player does *not* offer

* **No subtitle-preference input.** `PlayerConfiguration.preferredSubtitleLanguage` exists
  (`APP/Player/Core/Factory/PlayerFactory.swift:12,19,25`) but is **declared and never read** —
  `PlayerFactory` itself is an empty enum (`:7`) and nothing constructs a `PlayerConfiguration`
  anywhere in the app. So there is no supported way to hand the player a remembered subtitle on the way
  in without touching `Player/**`.
* **No per-selection callback.** Sites 2 and 3 in §5.2 fire `onProgressUpdate`, which carries only two
  integers — the *fact* that a track changed reaches the outside, the *identity* does not.
* **But `onDismiss` does carry it.** `MediaInfo.subtitleTracks[i].isSelected` is the selected track at
  exit. That is a legitimate, Player-untouched hook for the *save* half of §3; the *restore* half has
  no hook at all.
* No progress signal specific to buffering, error or completion; errors surface as
  `playerWrapper.errorMessage` (`:163-167`, currently handled by an empty branch) and modal state.

---

## 6. What the KMP path does today — the thing being replaced

### 6.1 The two handlers

`APP/Views/Detail/DetailContentViewRefactored.swift:1133-1160` presents the player and wires both
callbacks (`:1143-1148`).

```swift
private func handleProgressUpdate(currentPositionSec: Int64, durationSec: Int64) {   // :1250
    guard let tmdbId = state.currentContentTmdbId,
          let type   = state.currentContentType,
          durationSec > 0 else { return }                                            // :1251-1253
    detailViewModel.updateWatchProgress(
        tmdbId: tmdbId, type: type,
        duration: Int32(durationSec), current: Int32(currentPositionSec),
        season: state.currentSeason.map { Int32($0) },
        episode: state.currentEpisode.map { Int32($0) },
        seriesId: state.currentSeriesId,
        streamId: state.currentStreamId,
        _extension: state.currentExtension)                                          // :1255-1265
}
```

`handlePlayerDismiss` (`:1268-1322`) does the **same** `updateWatchProgress` call with the same guard
(`:1282-1305`) and then, additionally, the report (`:1308-1319`):

```swift
let audioLabels    = mediaInfo.audioTracks.map { $0.title }.filter { !$0.isEmpty }    // :1308
let subtitleLabels = mediaInfo.subtitleTracks.map { $0.title }.filter { !$0.isEmpty } // :1309
let videoCodecs    = mediaInfo.videoCodec.map { [$0] }                                // :1310

detailViewModel.submitReport(
    tmdbId: state.currentContentTmdbId,
    streamId: state.currentStreamId,
    seriesId: state.currentSeriesId,
    subtitles: subtitleLabels.isEmpty ? nil : subtitleLabels,
    audios: nil,                       // :1317 — always nil, though audioLabels was just computed
    codecs: videoCodecs)                                                              // :1312-1319
```

Differences from React worth listing, because the port has to choose:

* **No local buffer, no throttle, no interval of its own** — the cadence is entirely the player's 30 s
  timer plus its edges (§5.2). There is no `watchProgress_current` equivalent anywhere on tvOS.
* **No `lastExitPosition`.** Resume comes from `detailContent?.watchProgress?.watchTime × 1000`
  (`DetailActionHandler.swift:237-240`).
* **The report is sent on dismiss**, not 5 s after a successful start — a different event with a
  different meaning. And it reports track **titles** where React reports **languages** (§2.2).
* `audios: nil` at `:1317` while `audioLabels` is computed at `:1308` and discarded — dead line.
* No error report is ever sent from tvOS.

The five `state.current*` fields are set at the two play sites, never cleared:
`DetailActionHandler.swift:223-229` (movie/version play — `currentStreamId` from the version,
`currentSeriesId/Season/Episode` explicitly `nil`, `currentExtension = server.link.fileExtension`) and
`:371-377` (episode play — `currentStreamId = nil`, `currentSeriesId` from the selected version,
season/episode from the episode, `currentExtension = playbackURL.fileExtension`). Declared at
`APP/Views/Detail/ViewModels/DetailContentState.swift:38-44`.

### 6.2 `DetailViewModelWrapper.updateWatchProgress`

`APP/ViewModels/DetailViewModelWrapper.swift:174-211`. Pure boxing: `Int32?`/`Int64?`/`Double?` into
`KotlinInt`/`KotlinLong`/`KotlinDouble` (`:193-196`) and a straight call through to
`kotlinViewModel.updateWatchProgress` (`:198-208`). It returns `Void`, takes no completion, and
**cannot report success or failure to the caller**. `submitReport` (`:127-161`) is the same pattern.

### 6.3 The Kotlin implementation

`KMP/features/detail/src/commonMain/kotlin/viewmodel/DetailViewModel.kt:785-867`:

* fire-and-forget `viewModelScope.launch` (`:802`);
* `detailApi.updateWatchProgress(...)` (`:805-814`);
* **on success** it patches `_state` with a new `WatchProgressDetail` — but it takes `watchId` and
  `playbackUrl` and `extension` from the *previous* state (`:819-826`), because the response body is
  discarded (see below), so a first-ever watch never learns its `watchId`;
* then builds a `CollectionContentItem` and calls `upsertContinueWatchingUseCase.execute` (`:832-861`),
  with `season = null, episode = null` hard-coded into the `WatchProgress` it writes (`:846-847`);
* **on failure**: two `println`s (`:862-865`).

`KMP/features/detail/src/commonMain/kotlin/data/config/DetailApi.kt:376-440`:

* endpoint `"/api/v2/watching"` (`:398`), `POST`, JSON body `UpdateWatchProgressRequestDto`
  (`:401-411`);
* the DTO (`KMP/features/detail/.../WatchProgressDto.kt:6-26`) is
  `{ tmdbId: Long, type: String, duration: Int, current: Int, season: Int?, episode: Int?,
  seriesId: Long?, streamId: Long?, extension: String? }` — **`tmdbId`, `type`, `duration` and
  `current` are non-optional**, which is stricter than React's builder, and there is no live variant at
  all;
* the response is **read as `Unit`** (`:437-438`) — the `watchId` in `results.data.id` is thrown away.
  That single line is why the KMP path can never populate a `watchId`, and therefore why *Remove from
  Continue Watching* on a title first watched on tvOS has nothing to delete with.

`createReport` — `DetailApi.kt:519-...`, endpoint `"/api/v1/report"` (`:534`), body
`CreateReportRequestDto` (`:540-556`). Note the Kotlin DTO carries a **`tmdbId`** field
(`ReportDto.kt:16-17`) that React's `CreateReportRequest` does not declare
(`useCreateReportMutation.ts:33-38`) — and the tvOS caller does send it
(`DetailContentViewRefactored.swift:1313`). A fifth disagreement, recorded not resolved.

---

## 7. What exists on the Swift side already

### 7.1 `WatchProgressService` — delete only

`SWIFT/Sources/ZebraCore/Feed/LibraryService.swift:112-165`. The protocol has **one** member,
`deleteProgress(watchID:)` (`:118`), and its doc comment states the boundary that this task now moves:

> *"Posting progress is the player's business and stays there (React keeps it in `postWatchingProgress`,
> and the comment at the top of `useDeleteWatchProgressMutation.ts` says so explicitly)."* — `:115-117`

Path constant `"/v1/watching"` (`:163`). The 204 handling at `:144-159` is the one piece of
first-hand server evidence in the package (§4.5).

**Missing:** any POST. No payload type, no cadence, no local buffer, no cache patch on write.

### 7.2 `ResumeTime` and its unused `localPosition`

`SWIFT/Sources/ZebraCore/Content/ResumeTime.swift:29-55`. Layers 1, 3 and 4 of §1.10 are implemented
faithfully, including the movie/series asymmetry (`:43-54`).

Layer 2 is the parameter `localPosition: Double? = nil` (`:34`), applied at `:39`
(`if let localPosition, localPosition > 0 { return localPosition }`). The doc comment says exactly what
is missing:

> *"It is a buffer for 'the app died mid-playback', not a store, so it arrives here as a parameter
> rather than as a dependency — the player owns it, and until the player slice hands one over every
> caller passes `nil` and the ladder falls straight through to layer 3."* — `:10-12`

Confirmed: `PlayerHandoff.movie` (`:126-131`) and `.series` (`:162-169`) both accept a `localPosition`
and both are called with the default `nil` from `DetailsViewModel`. **The slot is wired; nothing fills
it.** One difference from React to note when it is filled: React's layer 2 (`getResumePosition`,
`store:349-386`) does its *own* movie/series identity matching before returning a value, whereas
`ResumeTime` applies `localPosition` unconditionally once it is non-nil — so the matching has to happen
in whatever produces the value.

### 7.3 `ContentStatusResolver.watchProgressKey`

`SWIFT/Sources/ZebraCore/Content/ContentStatusResolver.swift:71-74`:

```swift
/// The key the player writes on exit: `["watch-progress", kind, tmdbId]`.
public static func watchProgressKey(tmdbId: Int, kind: ContentKind) -> QueryKey {
    QueryKeys.watchProgress.appending(kind.rawValue, String(tmdbId))
}
```

The comment is aspirational. Grepping the whole package: the key is **read** at `:83` and in three
tests (`ContentStatusResolverTests.swift:77,98`, `DetailsViewModelTests.swift:273`), and **written by
nothing**. The two production writes near it are *invalidations*, not writes —
`HomeViewModel.swift:694` and `:943`, and the comment at `:691-693` is explicit: *"Nothing in Swift
writes that key yet — S3-Details owns it — so marking it stale is the honest equivalent."*

`WatchProgress` (`SWIFT/Sources/ZebraCore/Models/Feed/FeedItem.swift:59-113`) is the model that would
be written: `current`, `duration`, `season`, `episode`, `watchId: String?`, `streamId`, `seriesId`, all
optional, with lenient decoding for three spellings of the elapsed field (`:104-106`). It is
`Codable`, so it can go straight into the cache. `isMeaningful` is what
`ContentStatusResolver.perTitleWatchProgress` uses to treat an emptied entry as absent (`:87-89`).

### 7.4 `PlayerHandoff`

`SWIFT/Sources/FeatureDetails/PlayerHandoff.swift:11-224`. **This is already the value the writer
needs.** Its fields (`:12-28`) are `videoURL`, `title`, `subtitle`, `poster`, `backdrop`, `kind`,
`tmdbId`, `streamId`, `seriesId`, `season`, `episode`, `episodeName`, `initialTimeSeconds` — which
covers every field of `WatchContentMeta` (`types.ts:6-14`) except that `videoURL` here is the URL and
React's `videoUrl` is the same thing. So `extension` is derivable from it, and so is the whole payload.

Two mismatches to be aware of:

* It lives in **`FeatureDetails`**, and a feature may not depend on a feature
  (`MASTER_PLAN.md:106`, D-1). A writer in `ZebraCore` cannot take a `PlayerHandoff` parameter.
* Its `Source` enum encodes React's three push sites (`:61-70`), which the writer does not care about —
  by the time playback starts, all three mean the same thing.

### 7.5 What is missing, precisely

1. A **payload type** and its encoder (React's `buildWatchingApiPayload`, §1.2). Nothing equivalent
   exists in Swift.
2. A **POST** on `WatchProgressServiceProtocol`, and a live variant of the body.
3. The **cadence engine**: the 1 s throttle, the 120 s interval, `_hasInitialSynced`, `_seekPendingPlay`,
   the seeking suspension. None of it exists.
4. The **local buffer** (`watchProgress_current`) and `syncPending`. No `UserDefaults`/file equivalent
   anywhere in the package.
5. The **cache patch on write**. `FeedRowPatch` (`SWIFT/Sources/ZebraCore/Feed/FeedRowPatch.swift`) has
   `prepending` (`:124`), `removing` (`:141`) and `applyingFavorite` (`:156`) — but **no upsert that
   carries a `watchProgress`**, and `favoritesEntry` deliberately strips it (`:99-115`). React's
   `updateContinueWatching` needs an upsert into `continue_watching` rows *plus* a write to the
   per-title key *plus* a patch of the minify entry (§1.8). `HomeQueryKeys.minify`
   (`SWIFT/Sources/FeatureHome/HomeQueryKeys.swift:51-53`) is `content-details/minify/{kind}/{tmdbId}`
   — a **feature-owned** key, which is a wiring problem for a `ZebraCore` writer.
6. The **Details-UI mirror** (`syncDetailsUiOnExit`). The Swift equivalent exists but is a *pull*, not
   a push: `DetailsViewModel.reappear()` (`SWIFT/Sources/FeatureDetails/DetailsViewModel.swift:208-216`)
   re-reads the cache. That is a fine substitute **only if the writer has already patched the cache by
   the time the cover dismisses** — today it has not, because there is no writer (KI-55).
7. **`watchId` capture.** Nothing reads a POST response. Without it, *Remove from Continue Watching* on
   a freshly-watched title has no id (`CardMenu.swift:109`: *"`nil` when nothing in the cache knows one"*).
8. **Subtitle preference**, both halves. Zero occurrences of any subtitle-preference storage in
   `appleApp-tvOS` or in `ZebraKit` (grep: the only hits are the unused
   `PlayerConfiguration.preferredSubtitleLanguage`).
9. **The report call.** No `/v1/report` client in Swift at all.

---

## 8. Every play entry point, present and future

Present, in the app as it stands today:

| # | Site | Player | Progress today | Needs the writer |
|---|---|---|---|---|
| 1 | `DetailsScreenHost.player(for:)` — `APP/Views/Navigation/SidebarNavigationView.swift:1156-1180` | `VLCPlayerWrapperView` | **none.** No `onProgressUpdate`; `onDismiss` is `{ _, _, _ in model?.reappear() }` (`:1164-1168`) | **yes — this is KI-55** |
| 2 | `DetailsScreenHost` trailer cover — `:1124-1133` | `VLCPlayerWrapperView`, no callbacks at all | none | **no** — trailers are not watch progress in React either |
| 3 | `DetailContentViewRefactored.playerView` — `APP/Views/Detail/DetailContentViewRefactored.swift:1133-1160` | `VLCPlayerWrapperView` | full KMP path (§6) | replaced wholesale when Search/Person leave KMP |
| 4 | Trailers **through** site 3 — `DetailTrailerHandler.handleTrailerSelection` (`APP/Views/Detail/Handlers/DetailTrailerHandler.swift:56-76`) | same view as site 3, callbacks still wired | reports the *trailer's* position against the last-played title | see **Q-9** |
| 5 | Live TV inline player — `APP/Views/LiveTVChannels/LiveTVPageView.swift:496-500` | `SimpleLiveTVPlayer`, not `VLCPlayerWrapperView` | `LiveTVViewModelWrapper.trackWatching` → `POST /api/v1/lives/watching` | yes, when S6 lands |
| 6 | Live from Search — `SearchLivePlayerOverlayView`, `APP/Views/Search/SearchableList.swift:562-577, 585-...` | `SimpleLiveTVPlayer` | **none** — no `trackWatching` call on this path | yes, when S4/S6 land |
| 7 | `APP/Views/Detail/PlayerWrapperView.swift:8-27` | `VLCPlayerWrapperView` | n/a | **no** — defined, never instantiated (dead, already noted in `research/details-screen.md:816`) |

Which screens reach site 1 versus site 3 today:

* **Site 1** (pure Swift, silent): Home, Movies, TV Shows, Favorites, Genre — all of them route through
  `SidebarNavigationView.detailsScreen(for:)` (`:698-717`), and the doc comment there says so
  (`:700-703`) — plus **More Like This** and Details-from-Details (`:1114-1120`).
* **Site 3** (KMP, reporting): Person (`APP/Views/Person/PersonContentView.swift:13` →
  `ContentFeedView` → `:1976-1983`), Playlists (`APP/Views/Playlists/PlaylistsContentView.swift:267`),
  Account (`APP/Views/Account/AccountContentView.swift:156`), and the KMP Details' own search-result
  and More-Like-This pushes (`DetailContentViewRefactored.swift:463, 559`). Search itself currently
  cannot open a title from four of the tabs at all (**KI-56**).

Future entry points, from `MASTER_PLAN.md:103-111`:

* **S4 Search** — replaces `SearchViewModelWrapper`; a search result opening Details will route to
  site 1, and S4 also deletes the notification hand-off (KI-56). One more silent path unless the writer
  lands first.
* **S5 Movies + Series catalogs / Person** — Person is the last screen on site 3; when it moves, site 3
  and the whole KMP reporting path disappear together, and with them the *only* code in the app that
  posts progress.
* **S6 Live TV** — sites 5 and 6 become Swift; the live ping has to come with them.
* **S12 Favorites + Continue Watching** — a consumer of what the writer produces, not a new entry point;
  but it is the screen where a missing `watchId` becomes visible.

`KNOWN_ISSUES.md:836` already states the ordering constraint: *"Fixed by W-PROGRESS, which must land
before S4 and S6 — each of those adds a play entry point."*

**Four wiring sites today, three more coming, and one shared player type.** That is the argument for
§10's shape.

---

## 9. Things that look wrong — for the owner to classify

Per `skills/react-quirk-triage.md`, these are **not** classified here. Each is a **bug** (→
`KNOWN_ISSUES.md`), **deliberate design** (→ port faithfully) or a **webOS workaround** (→ restore the
intent on tvOS). Numbered `Q-n`.

**Q-1 — `extractExtension` takes the last dot in the whole pathname, not the file's extension**
(`lib/watching/watching.api.ts:8-10`). `https://host/v1.2/stream` yields `"2/stream"`; a URL with no
dot yields `""`. Both go on the wire. Guess: **bug**, low impact — provider URLs almost always end in
`.mkv`/`.mp4`/`.ts`, and the Details merge builds them that way
(`research/details-screen.md:223-227`). Worth a ruling because tvOS's own helper
(`DetailActionHandler.swift:6-12`) already behaves differently in three ways (§1.7), so the port has to
pick one and it should be the one the owner wants.

**Q-2 — The 120 s API interval only advances on a position tick.** `updatePosition` is the only place
the periodic clock is checked (`store:214-216`). A paused player emits no ticks in React, so a user who
pauses at 00:30 and walks away has their 00:30 synced by `onPause` (`:258`) and nothing after — which
is correct. But **the tvOS player's 30 s timer keeps firing while paused** (§5.2), so a naive port
would POST the same position every 30 s for an hour. Guess: React's behaviour is **deliberate** and
tvOS's timer is just a timer; the writer should suppress a sync when neither position nor duration has
changed since the last one. Confirming because "suppress" is a behaviour React does not have and
therefore needs a ruling.

**Q-3 — The deferred exit callback reads module globals that a new session may already have zeroed.**
`onExit` captures `exitCurrent`/`exitDuration` into locals (`:324-325`) and uses them for
`syncDetailsUiOnExit` (`:331`) — but `updateCacheAfterSync(meta, watchId)` at `:330` reads
`_currentTime`/`_duration` (`:92-93`), which `resetModuleState()` zeroes the moment a new
`startTracking` runs (`:181`). Exit title A → immediately play title B → A's POST resolves → A's
continue-watching row is patched with `current: 0`. Guess: **bug**. Two lines apart, one uses the
capture and the other does not, which reads like an oversight rather than intent.

**Q-4 — The next-episode flush tells the server but not the caches.** `startTracking`'s flush of the
previous session (`:171-179`) POSTs and clears localStorage, but calls neither `updateCacheAfterSync`
nor `syncDetailsUiOnExit`. So finishing S01E01 and rolling into S01E02 leaves Home's continue-watching
row and the Details hero showing the old episode's position until something else refreshes them. Guess:
**bug** — but it may be deliberate, on the theory that the *new* episode's first sync will overwrite
the row within seconds anyway.

**Q-5 — `syncDetailsUiOnExit` writes `0` for every missing id** (`:132-138`:
`streamId: meta.streamId ?? prev?.streamId ?? 0`, same for `seriesId`, `season`, `episode`, `watchId`).
A series played from the Play button carries no `streamId` (`research/details-screen.md:585`), so the
Details store ends up holding `streamId: 0`, and `VersionSelection`'s rung 3 matches versions on
`streamId` (`research/details-screen.md:287-289`). Zero is a value; `undefined` is not. Guess: **bug**,
though it may be invisible because no version has `streamId === 0`. Same class as
**KI-44**'s "`selectedEpisodeId` holds three kinds of value".

**Q-6 — The tvOS player reports two different positions depending on which callback fires.**
`reportProgress` uses `viewModel.displayedPositionMs` = `playbackState.position + uiStartOffsetMs`
(`VLCPlayerWrapperView.swift:1094`, `VLCPlayerViewModelWrapper.swift:549-554`); all three `onDismiss`
sites use the raw `viewModel.playbackState.position` (`:659, :910, :1112`). When a resumed stream is
served from a byte offset, `uiStartOffsetMs` is non-zero and **the exit report is smaller than the
periodic report that preceded it** — i.e. the last write of a session can move the resume point
backwards. Guess: **bug**, and a user-visible one. ⚠️ **Whatever the ruling, it cannot be fixed inside
`Player/**`.** If it is a bug, either the writer compensates (it does not know `uiStartOffsetMs`) or a
future explicitly-assigned Player task fixes it. Flagging it here so the decision is made deliberately
rather than by omission.

**Q-7 — `onDismiss` has no `duration > 0` guard** (`:907-916`, `:652-669`, `:1108-1119`), so the writer
will receive `(0, 0, mediaInfo)` for a player that failed to load. The KMP consumer re-adds the guard
(`DetailContentViewRefactored.swift:1284`) and React's payload builder refuses the same case
(`watching.api.ts:32`). Guess: **deliberate design** — the callback reports facts and the consumer
decides — so the Swift writer simply re-adds the guard. Confirming only because the same `(0,0)` also
means "user pressed Back during the buffering spinner", which arguably *should* clear nothing rather
than write nothing.

**Q-8 — Subtitle preference cannot be restored on tvOS without touching `Player/**`.** React persists
on manual selection and auto-applies once per source (§3). On tvOS: the *save* is possible (the exit
`MediaInfo` carries `SubtitleTrack.isSelected`, `MediaTrackInfo.swift:59`), but the *restore* has no
entry point — `VLCPlayerWrapperView`'s initializer takes no subtitle parameter (`:17-41`) and
`PlayerConfiguration.preferredSubtitleLanguage` is dead (`PlayerFactory.swift:12`). Three options and
none of them is mine to choose: (a) port the storage + matcher into `ZebraCore` now and leave them
unwired until a Player task exists, (b) port nothing and record the gap, (c) treat this as the second
explicitly-assigned Player exception after P-FINAL-1. Guess: **(a)** — the matcher is a pure function
with a 46-entry alias table and it is cheap to have ready — but this is a scope decision.

**Q-9 — Playing a trailer from the KMP Details screen reports the trailer's position as the movie's.**
`DetailTrailerHandler.handleTrailerSelection` (`:56-76`) sets `selectedTrailerURL` and
`state.showPlayer = true` but does **not** touch `state.currentContentTmdbId` / `currentStreamId` /
`currentExtension`, which the two real play paths do set (`DetailActionHandler.swift:223-229, 371-377`)
and nothing ever clears. So: play the movie, come back, play a trailer → `handleProgressUpdate` fires
with the trailer's 90-second position and the movie's ids. Guess: **bug**, tvOS-only (React never
routes a trailer through the watch-progress store — `Trailers.tsx` mounts an iframe). Recording it
because the Swift port must not inherit the shape: sites 1 and 2 in §8 are separate covers precisely
because the trailer cover has no callbacks, and that separation should be kept deliberately, not by
luck.

**Q-10 — React and KMP disagree about what a report's arrays contain.** React sends **languages**,
lowercased and de-duplicated, `'Unknown'`/`'und'` filtered (`VideoPlayer.tsx:260-280`); tvOS sends
track **titles** (`DetailContentViewRefactored.swift:1308-1309`). Guess: React is right (the field is
called `languages` and `subtitles` is a sibling of it in the same object). Confirming because whoever
consumes `/v1/report` server-side has been receiving both.

**Q-11 — The report's trigger differs by platform, and neither matches the other.** React web fires
5 s after playback starts and once per source (`VideoPlayer.tsx:316-371`); React native relays whatever
Flutter decides, also "after 5s" (`useReportHandler.ts:15`); tvOS fires on **dismiss**
(`DetailContentViewRefactored.swift:1312`). These measure different things — "this stream plays" versus
"this stream played to the end of a session". Guess: **deliberate design on the web side** (a report is
a *health probe*, and 5 s of successful decode is the probe) and the tvOS timing is an
approximation made because there was no 5 s hook. The Swift writer *does* have one: the first
`onProgressUpdate` after the play edge. Needs a ruling because it changes what the data means.

**Q-12 — tvOS sends no error reports at all.** React reports every `store.error`
(`VideoPlayer.tsx:373-392`) with a typed `ReportError`; the tvOS path has an error modal
(`VLCPlayerWrapperView.swift:944-951`), a 458/max-connections modal (`:925-930`) and
`playerWrapper.errorMessage` (`:163-167` — an **empty** handler body), and reports none of them. Guess:
**bug / gap**, and the most valuable half of the report feature for a provider-backed product.
Constraint: the error text and type live inside `Player/**`; what escapes to a consumer is only
`onDismiss(0, 0, mediaInfo)`. So "report errors too" may not be implementable without a Player change.

**Q-13 — `POST /api/v2/watching` versus `POST /api/v1/watching`** (§4.5). Guess: **v1**, on the evidence
listed there. Flagging rather than resolving because the consequence of guessing wrong is that every
watch on tvOS silently writes nothing — exactly the class of failure KI-55 already is.

> ✅ **RULED, owner, 2026-08-07: v1.** *"Whatever React does is the right one."* The KMP v2 POST is
> therefore not evidence of anything — it discards its response and swallows failures into two
> `println`s, so a 404 there would never have surfaced. The spec pins `POST /v1/watching`.

**Q-14 — React's 120 s versus the tvOS player's 30 s.** The player fires `onProgressUpdate` every 30 s
(`VLCPlayerWrapperView.swift:1101`) plus on play/pause, seek commit and track change; React POSTs at
most every 120 s (`watchProgress.store.ts:52`) plus on the same edges. Three ways to read it, and this
is a genuine product decision:

* **Port React exactly** — the writer receives ticks at 30 s and syncs at most every 120 s, i.e. it
  drops 3 of every 4. Bug-for-bug parity per ground rule 2, and it is what the "React is the spec" rule
  says by default.
* **Adopt 30 s** — the player already decided the cadence, an Apple TV is not a webOS TV, and a
  four-times-finer resume point after a hard power-off is a real improvement. But it is 4× the write
  traffic per viewer, which is a *server* cost the owner may know something about that this document
  does not.
* **Keep 30 s locally and 120 s remotely** — the closest structural match to React, whose two clocks
  are exactly this (1 s local, 120 s remote). tvOS has no local buffer today (§7.5 item 4), so this
  option is also the one that decides whether to build one.

**My guess: the third**, because it reproduces React's *architecture* rather than either of its two
numbers, and because the local buffer is what makes crash recovery work at all. But the interval is a
number the owner should say out loud, and it belongs in the spec as a constant with his name on it.

> ✅ **RULED, owner, 2026-08-07: React's, i.e. 120 s.** *"Whatever React does is the right one."* So the
> writer takes the player's 30 s ticks and syncs to the API at most every **120 s**, plus on the same
> edges React syncs on. The local clock is React's too — a **1 s** trailing-edge throttle — which settles
> the open half of the third option: the local buffer gets built, because React has one.

**Q-15 — Live TV has two different contracts.** React posts `{type:'live', streamId, extension}` to
`/v1/watching` once, on first play (§1.5); tvOS posts `{streamId}` to `/api/v1/lives/watching` once,
when the player becomes active (`LiveTVPageView.swift:496-500`, `LiveTVApi.kt:145-168`). Same *shape*
of behaviour — a single ping — through two different endpoints, and only the tvOS one returns a
`watchId` the client could keep (`LiveTVResponseDto.kt:141-146`, discarded by
`LiveTVViewModelWrapper.trackWatching:161-163`). Guess: both endpoints are real and the live one is
newer; S6 should use the live endpoint and keep the id. Not mine to decide, and it is coupled to Q-13.

**Q-16 — Live playback from Search pings nothing** (`SearchableList.swift:562-577`; compare
`LiveTVPageView.swift:496-500`). A channel opened from search does not enter Recently Watched. Guess:
**bug**, trivial, and it disappears when S4/S6 route both through one writer.

---

## 10. The shape of the Swift solution

Not a spec — the shape, and the constraints that force it.

### 10.1 Where it lives: `ZebraCore`

Ground rule 8 (`MASTER_PLAN.md:28`) puts new Swift in `Packages/ZebraKit`, and the D-1 rule from S7 —
*"a feature may not depend on a feature"* (`MASTER_PLAN.md:106`) — decides which target. The writer has
to serve `FeatureDetails` (site 1 today), `FeatureHome`'s screens indirectly, and S4/S6's screens
later. Any of those importing another would be the mistake `ZebraHero` was created to avoid
(`Package.swift:54-62`). So: **`ZebraCore`**, alongside the `WatchProgressService` that already owns
half of the endpoint.

Concretely, four pieces, each testable without a view, a network or a player:

1. **`WatchContentMeta` + the payload builder** — the pure translation of §1.2, including the live
   variant, the rounding, the omit-don't-null rule and `extractExtension`. Pinned directly by the three
   objects in `watching.api.test.ts:6-59`.
2. **`WatchProgressServiceProtocol.postProgress(...)`** — added to the existing protocol
   (`LibraryService.swift:112-119`), returning the `watchId` from `results.data.id` or `nil`, and
   mapping every failure to "did not sync" rather than throwing at the caller. React's tri-state
   `number | true | false` (`watching.api.ts:61`) maps cleanly onto `Result`-free
   `Int?`-plus-`Bool` or a small enum.
3. **`WatchProgressTracker`** — a `@MainActor` class holding React's module state (`:54-60`) and
   exposing React's verbs: `startTracking(_:)`, `updatePosition(current:duration:)`, `onPlay()`,
   `onPause()`, `onSeekStart()`, `onSeekEnd()`, `onExit()`, `stopTracking()`, `syncPending()`. One
   class, one state machine, the same seven module variables, the same two clocks. Injected clock and
   injected `sleep` so the 1 s and 120 s behaviours are unit-testable — the pattern
   `SessionListsPrefetch` already uses (`SessionListsPrefetch.swift:53`).
4. **The cache patch** — the Swift `updateContinueWatching`. Two of its three targets are already
   reachable from `ZebraCore` (`ContentStatusResolver.watchProgressKey`, and continue-watching rows via
   `FeedRowPatch.isContinueWatchingRow`); the third, the minify entry, is `FeatureHome`'s key shape
   (`HomeQueryKeys.swift:51-53`). **Use the closure trick `SessionListsPrefetch` already established**
   (`SessionListsPrefetch.swift:18-24`: *"the row query's key shape belongs to the feed feature … so
   handing the builder in keeps the one property that matters testable"*). `FeedRowPatch` needs one new
   member: an upsert that carries a `watchProgress`, which is the gap named in §7.5 item 5.

The subtitle-preference half (§3) is the same story: a pure key builder, a pure matcher with the alias
table as data, and a small persisted map. All four are `ZebraCore` shapes. Whether it ships now is
**Q-8**.

### 10.2 The presentation wrapper, given that no new app-target file is allowed

Ground rule 8 forbids hand-editing `project.pbxproj`, and this project has no file-system-synchronised
groups — which is exactly why `DetailsScreenHost` lives inside `SidebarNavigationView.swift` and says
so in its own doc comment (`SidebarNavigationView.swift:1066-1068`). S1c recorded the corollary: a
lifted view cannot even be *renamed* (`MASTER_PLAN.md:189`).

So the wrapper cannot be a new file in the app target. Two things it can be, and they compose:

* **A SwiftUI `ViewModifier` in `ZebraCore`** — call it `WatchProgressReporting` — that owns a
  `WatchProgressTracker`, starts tracking on appear, stops on disappear, and vends the two closures the
  player's initializer wants. It cannot mention `VLCPlayerWrapperView` (that type is in the app target
  and `Player/**` must not be a package dependency; `PlayerHandoff`'s doc already explains why the
  app-target wiring is the seam — `PlayerHandoff.swift:8-10`). So it vends, rather than presents:

  ```swift
  // ZebraCore — shape only
  @MainActor public struct WatchSession {
      public let onProgressUpdate: (Int64, Int64) -> Void   // matches VLCPlayerWrapperView:13
      public let onDismiss:        (Int64, Int64) -> Void   // the position pair from :12
      public let onExitTracks:     (SelectedSubtitle?) -> Void  // optional, Q-8
  }
  ```

  The two closure signatures are chosen to be *literally* the player's, minus the `MediaInfo` the
  package cannot see — so the app-target call site is `onDismiss: { c, d, info in
  session.onDismiss(c, d); session.onExitTracks(info.selectedSubtitle) }` and nothing more.

* **The existing app-target hosts, extended by a handful of lines each.** `DetailsScreenHost.player(for:)`
  (`SidebarNavigationView.swift:1156-1180`) already builds the player and already knows the
  `PlayerHandoff`; it gains one `@State` session and passes two closures instead of one. That is a
  modification of an existing file, not a new one, and it is the same seam the trailer cover
  deliberately does **not** use (Q-9).

Where the session comes from: `FeedGraph` (`SWIFT/Sources/FeatureHome/HomeEnvironment.swift:48-105`)
already owns the `APIClient`, the `QueryClient` and a `WatchProgressServiceProtocol` (`:57, 94`), and
its doc says what S11 will do with it (`:43-46`). Adding the tracker there is one line and no new
singleton — which matters, because S2 already logged `HomeEnvironment.shared` as debt it does not want
compounded (`MASTER_PLAN.md:198`).

### 10.3 How one writer serves all play sites instead of four copies

The four sites in §8 (plus three more coming) differ in exactly two ways: **what is being played**, and
**which player type shows it**. Neither difference belongs in the writer.

* **What is being played** normalises to one value. `PlayerHandoff` already carries every field of
  `WatchContentMeta` (§7.4); live carries a `streamId` and nothing else. So the writer's entry point is
  `tracker.startTracking(WatchContentMeta(...))` and the *call site* does the one-line projection. Put
  the projection in `ZebraCore` as an initializer taking the primitive fields, so `FeatureDetails`
  writes `WatchContentMeta(from: handoff)` in an extension it owns and `ZebraCore` never learns what a
  `PlayerHandoff` is.
* **Which player type** does not matter, because the writer never sees one. It sees two integers and a
  lifecycle. `VLCPlayerWrapperView` and `SimpleLiveTVPlayer` both fit — the live path just never calls
  `updatePosition` (React's live branch returns at `store:189` anyway, §1.5), so a live session is
  `startTracking` + `onPlay` + `onExit` and the store's own live guards do the rest, unchanged from
  React.

Two properties make this hold rather than merely look tidy:

1. **The tracker is the only thing that talks to the network or the cache**, exactly as
   `docs/bridge/WATCH_PROGRESS.md:32` states for React (*"Only the store POSTs progress and writes
   LS"*). A call site that wants to report something has no API to do it with.
2. **The tracker is a value the compiler forces callers to pass**, not a singleton — the lesson S1c
   wrote down about `AuthGate`: *"that is what makes 'did anyone forget a gate?' a build error"*
   (`MASTER_PLAN.md:189`). A play site that forgets to take a `WatchSession` should not compile, which
   is the only mechanism that stops KI-55 recurring when S4 and S6 add their entry points.

### 10.4 Open questions the spec must answer before implementation

* Q-13 (endpoint version) and Q-14 (cadence) are **blocking** — they are the two numbers in the
  payload's envelope.
* Q-8 (subtitle scope) and Q-11 (report trigger) decide how much of the slice exists at all.
* Q-6 (position offset) decides whether the exit write can be trusted, and is the only one whose honest
  fix may live inside frozen code.
