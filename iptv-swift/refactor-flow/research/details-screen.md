# Research digest — Details (movie / series), feeds S7

Captured 2026-08-06. **REACT** = `apps/zebra_webos/src` (behavior source of truth; every path below is
relative to that directory unless it starts with `ZebraIPTV/`). **APP** = `ZebraIPTV/appleApp/appleApp-tvOS`
(implementation source per ground rule 4; `Player/**` excluded). Every claim carries `file:line`.
Where two sources disagree, the disagreement is *stated*, not resolved.

> Read this before the spec. The half that matters is §2 (the merge) and §3 (versions) — everything
> else on this screen is ordinary.

---

## 0. The screen in one paragraph

`app/details/Details.screen.tsx:35-108` renders a **single, non-scrolling two-column screen** under a
hero: the hero + selected-version title at the top (`:81-84`), a left column with the action buttons and
a vertical **tab list** (`:89-97`), and a right column whose content is whatever the *focused* tab says
(`:100-103`). Tabs are switched by **focus, not by Enter** (`components/DetailsTabs.tsx:159-173`). All
data is fetched by one orchestrator hook, `hooks/useDetailsContent.ts:26-261`, which writes into a global
Zustand store (`lib/stores/useContentDetails.store.ts`); every child component reads the store, not props.
The screen blocks on exactly one request — the TMDB static payload — and everything else loads
progressively behind its own shimmer (`Details.screen.tsx:30-34, 63-65`).

Entry parameters (`Details.screen.tsx:21-28, 36-37`): `itemId` (string **or** number), `type`
(`'movie' | 'series'`, defaulting to `'movie'`), `isFavorites`, `isPlayable` — the last two as
`boolean | string`.

Push sites: feed card `components/shared/feed-grid/FeedGridItem.tsx:130-135` (sends all four params,
`itemId` stringified, `isPlayable: item?.isPlayable ?? true`); search
`app/search/components/hooks/useGridItemNavigation.ts:58-63` (only `itemId`+`type`); the player's
info bar `app/player/components/InfoBar.tsx:163`; **More Like This on Details itself**
`app/details/components/MoreLikeThis.tsx:48-57`; and the player's back handler, which *replaces* itself
with Details when the previous screen was not Details (`app/player/Player.screen.tsx:111-145`).

Only the top of the stack is mounted (`components/shared/Router.tsx:133-146`), so **pushing the Player
unmounts Details and popping back remounts it from scratch**. The store is *not* reset on that remount,
because the reset is keyed on the item changing (`hooks/useDetailsContent.ts:39-45`) — that is the
mechanism by which the chosen version and season survive a playback round-trip.

---

## 1. The two data sources, request by request

### 1.1 Our backend (TMDB-derived), all on `axiosClient` (base `https://staging.zebraiptv.com/api`, `lib/constants/index.ts:23-27`)

| # | Called from | Method + path | Enabled when | Cache key | staleTime / gcTime / refetch |
|---|---|---|---|---|---|
| 1 | `useDetailsContent.ts:55-72` → `useGetContentDetailsQuery` | `GET /v2/contents/{movies\|series}/{tmdbId}/static` (`useGetContentDetailsQuery.ts:47,55`) | `type` matches && `!!tmdbId` (`:97,102`) | `[CONTENT_STATIC, 'movie'\|'series', parseInt(tmdbId)]` — **numeric** (`:68,82`) | 24 h / 24 h, no refetch on mount, focus or reconnect (`useDetailsContent.ts:61-71`) |
| 2 | `useDetailsContent.ts:77-88` and again `Versions.tsx:67-74` → `useGetContentAvailableVersionsQuery` | `GET /v2/contents/{movies\|series}/{tmdbId}/versions-with-report` (`useGetContentAvailableVersionsQuery.ts:38,43`) | `!!itemId && !isGuest` (`:81`) | `[CONTENT_VERSIONS, 'movie'\|'series', String(tmdbId)]` — **string** (`:32-35,55,67`) | 24 h / 24 h, no refetch (both call sites use the same options, so React Query dedupes them into one request — `Versions.tsx:41-47,66`) |
| 3 | `useDetailsContent.ts:109-116` → `useGetSeriesSeasonsVersionsQuery` | `GET /v2/contents/series/{tmdbId}/seasons` (`useGetSeriesSeasonsVersionsQuery.ts:73`) | `type === 'series' && !!activeSeriesId && !isGuest` (`useDetailsContent.ts:115`) | `[SERIES_SEASONS_VERSIONS, tmdbId, xtreamSeriesId, playlistUrl]` (`:387`) | 24 h / 24 h, no refetch (`:426-430`) |
| 4 | `components/CastCrew.tsx:22` (mounted only when the Cast & Crew tab is focused) | `GET /v2/contents/{movies\|series}/{tmdbId}/cast-crew` (`useGetCastCrewQuery.ts:41,53`) | type matches && `!!tmdbId` (`:106,111`) | `[CAST_CREW, type, id, posterSize]` (`:70,88`) | TanStack defaults (5 min / 24 h — `lib/queryClient.ts`) |
| 5 | `components/MoreLikeThis.tsx:35` (More Like This tab) | `GET /v2/contents/{movies\|series}/{tmdbId}/similar` (`useGetSimilarContentQuery.ts:48,59`) | type matches && `!!tmdbId` (`:112,117`) | `[CONTENT_DETAILS, 'similar', type, id, params]` (`:76,94`) | defaults |
| 6 | `components/DetailsActionButtons.tsx:326` (favourite toggle) | `POST /v1/favorites/toggle`, body `{tmdbId, type}` (`lib/services/favorites/useToggleFavoriteMutation.ts:49`) | — | — | — |
| 7 | `Versions.tsx:127` (version re-selection) | `POST /v2/contents/select-version`, body `{tmdbId, type, streamId?, seriesId?, reset_watch:false}` (`useSelectVersionMutation.ts:62-64`, body assembled `Versions.tsx:107-123`) | — | — | — |
| 8 | `components/Trailers.tsx:230` per visible trailer | YouTube oEmbed via `useGetYouTubeMetadataQuery` (title, author, thumbnail) | — | `[YOUTUBE_METADATA, …]` | defaults |

**Note on `trailers`:** they are *not* a request — `MovieStaticData.trailers: string[]` /
`SeriesStaticData.trailers: string[]` arrive inside request #1 (`content.types.ts:36,61`) and are passed
straight through (`components/DetailsContentDisplay.tsx:47`).

### 1.2 The user's own provider (Xtream Codes), called **directly from the client**, not through our API

Exactly **one** provider request exists on this screen:

```
GET {providerUrl}/player_api.php
    ?username={username}&password={password}&action=get_series_info&series_id={seriesId}
```
`useGetSeriesSeasonsVersionsQuery.ts:80-98`. It uses a **bare `axios`**, not `axiosClient`
(`:2,88`) — no auth header, no base URL, no interceptors.

Credentials come from the session's selected playlist (`:378-384`), i.e. from `GET /v1/me`'s
`selectedPlaylist` object, which carries `providerUrl`, `username`, `password`
(`lib/services/auth/useGetCurrentUserQuery.ts:32-59`). A playlist counts as real only when
`id`, `providerUrl` and `username` are all non-blank (`lib/utils/selected-playlist.ts:7-16`) — but the
seasons query does **not** use that helper; it does its own truthiness check (`:400`).

**Retry policy** (`:111-180`): up to **3 attempts**, exponential backoff **1 s → 2 s → 4 s** (`:140,164`).
A *successful HTTP response with zero seasons* counts as a failure and is retried (`:127-145`) — a
provider that legitimately does not carry the series therefore costs 3 requests and ~3 s before the
screen settles. All attempts exhausted → `null` (`:179`), which the merge treats as "show nothing"
(see §2.1).

**Movies never touch the provider from this screen.** A movie's `playbackUrl` arrives ready-made
from our backend (`MovieVersion.playbackUrl`, `content.types.ts:145`). Only **series episode URLs are
constructed on the client** (§2.3).

### 1.3 What is read from cache instead of fetched

| Value | Source | Site |
|---|---|---|
| `isPlayable`, `isFavorite` | the cached **favorites** and **continue-watching feed rows** | `CacheManager.checkIsPlayableOrIsFavorite`, `lib/cache/cache-manager.ts:704-732`; called `useDetailsContent.ts:134` |
| `watchProgress` | `[WATCH_PROGRESS, type, tmdbId]` cache entry, else the **continue-watching feed row's** `item.watchProgress` | `cache-manager.ts:745-759`; called `useDetailsContent.ts:90` |
| hero's "Not available in your current playlist" flag | same `checkIsPlayableOrIsFavorite` | `components/shared/hero/HeroCommonUi.tsx:127-128` |
| resume position (layer 1, beats the API value) | in-memory / `localStorage` watch-progress store | `lib/watching/resume.ts:19-26` |

> ### 1.3a Corrected 2026-08-06 — the hero, and where its progress bar really comes from
>
> **An earlier draft of this section claimed that resume on Details "only works if you arrive from
> Home". That was wrong, and it was wrong because it was drawn from the screen's request list instead
> of from the component that renders the bar.** The corrected account:
>
> **The Details hero is literally the same component as the feed hero.** `DetailsHero.tsx:87` renders
> `HeroCommonUi`; `ActiveHero.tsx:110` — the hero Home, Movies and Series use — renders the *same*
> `HeroCommonUi`, with the same `HeroContentData` shape and the same `showProgress` prop
> (`HeroCommonUi.tsx:54-70`). So the progress bar, the `S{ss} , E{ee}` line, the "… Left" remainder and
> the swap to the episode still are on Details by construction, not by a Details-specific code path.
>
> **The hero does its own cache read.** Independently of anything the Details screen passes it:
> ```js
> const cachedProgress = getWatchProgressFromCache(contentData.tmdbId, isMovie ? 'movie' : 'series')
> const watchProgress  = contentData.watchProgress || cachedProgress
> ```
> `HeroCommonUi.tsx:83-90`. So even if the Details store held nothing, the hero would still find the
> value. `DetailsHero.tsx:48-55` passes the store's copy as the first choice; the cache is the floor
> under it, shared with every feed screen.
>
> **Four writers populate that floor, and only one of them is Home:**
> 1. **`useSessionListsPrefetch`** — mounted in `App.tsx:49`, once per session for every authenticated
>    non-guest. It warms the `continue_watching` and `favorites` feed rows with the **exact** key shape
>    the row query uses (`useSessionListsPrefetch.ts:88-95`, `perPage: 50`, `type: undefined`). Its own
>    doc comment states the purpose in as many words: *"makes status lookups reliable on screens that
>    never load the home rows (e.g. deep link into Search)"* (`:29-33`). **This is the writer the
>    earlier draft missed, and it is the one that makes resume path-independent.**
> 2. **The persisted query cache** — the whole cache is dehydrated to IndexedDB with a 24 h `maxAge`
>    (`CustomPersistClientProviderIDB.tsx:19-22,171-172`), so on a cold launch the collections list and
>    the continue-watching row rehydrate from disk before any screen renders.
> 3. **The player, through `CacheManager.updateContinueWatching`** (`cache-manager.ts:548-639`), which
>    writes *both* the per-title `[WATCH_PROGRESS, type, tmdbId]` entry — **creating it when absent**
>    (`:587-595`) — and every `continue_watching` feed row.
> 4. **The player, writing the Details store directly.** `syncDetailsUiOnExit`
>    (`watchProgress.store.ts:106-148`) reaches into `useContentDetailsStore` on exit and sets
>    `watchProgress` + `showProgress` synchronously when the ids match, with the comment *"Details UI
>    reads `useContentDetailsStore.watchProgress` … so Resume % / hero bar refresh when popping back"*
>    (`:102-105`). It is called before the API round-trip (`:326`) and again after it (`:333`).
>
> **So "React never fetches watch progress" is true only about the HTTP layer.** There is no
> `/watch-progress` request from Details (`useGetWatchProgressQuery.ts:41,60` is mounted nowhere), and
> `/counts` is likewise unused — but the *value* is present on Home, Search, More Like This, Person and
> a cold deep link alike, because it is prefetched at session start and persisted to disk, not fetched
> per screen. **The design is a session-level prefetch, not a per-title request, and the port must
> copy the prefetch.**
>
> **The one path where it genuinely is absent**, stated precisely rather than generalised: the prefetch
> resolves the row keys out of the cached `[FEED_COLLECTIONS]` entry and *"otherwise skip[s] quietly"*
> (`useSessionListsPrefetch.ts:65-86`), retrying once after 5 s (`:117`). On a **first-ever launch with
> an empty IndexedDB store**, where the user reaches Details before the collections list has ever been
> fetched, both retries can miss and the continue-watching row is never warmed for that session — so a
> half-watched title opened in those first seconds shows no bar. Every later launch rehydrates from
> disk and the window closes. This is a startup race, not a per-entry-path rule.
>
> `resolveResumeTime`'s first layer is a different thing again and should not be confused with it:
> `lastExitPosition` in memory plus the single `watchProgress_current` localStorage key
> (`lib/watching/storage.ts:4`), which holds **only the most recent title** and is *cleared* on a
> successful sync (`watchProgress.store.ts:329`). It is a crash-recovery buffer, not a store.

### 1.4 Endpoints that exist but this screen does not call

All four have a written hook and **zero mount sites**: `/counts`
(`useGetContentDetailsCountsQuery.ts:26,31`), `/playable-favorite`
(`useGetPlayableFavoriteQuery.ts:23,28`), `/default-version`
(`useGetDefaultVersionOfContentQuery.ts:24,31`), `/watch-progress`
(`useGetWatchProgressQuery.ts:23,28`). The comment block in `useDetailsContent.ts:20-22` still describes a
five-request Phase 1 including "counts, playable-favorite, default-version, watch-progress" — that
comment is stale; the code makes **two** Phase-1 requests. `versionsCount` is now derived from the
versions array instead (`useDetailsContent.ts:218-229`).

`hooks/useDetailsNavigation.ts` (242 lines) and `hooks/usePlaybackActions.ts` (108 lines) are likewise
**dead** — referenced only by each other and by the barrel `hooks/index.ts:7-8`. `Details.screen.tsx:19`
imports only `useDetailsContentInitialize`. They contain a *different* and in places contradictory
implementation of play (see §7.5).

---

## 2. The merge — TMDB seasons × provider episodes

All of it is `mergeWithXtreamCodeData`, `useGetSeriesSeasonsVersionsQuery.ts:189-359`, run inside the
query function (`:410`) so **the merged result is what gets cached**, for 24 h, under
`[SERIES_SEASONS_VERSIONS, tmdbId, seriesId, playlistUrl]` (`:387,426-427`).

### 2.1 The gate: the provider decides which seasons exist

```
xtreamSeasonNumbers = Object.keys(xtreamData.episodes).map(k => parseInt(k,10)).sort(asc)   :218-220
for (const seasonNumber of xtreamSeasonNumbers) { … }                                        :229
```

- **No provider data at all** (`null`, or no `episodes` key) → `seasons: []`, unconditionally
  (`:198-205`). Not an error state — an empty one. The TMDB seasons are thrown away.
- **A season the provider has but TMDB does not** → kept, built entirely from provider metadata
  (`:312-349`), named `"Season {n}"` (`:343`), cover = the first episode's `movie_image` (`:347`).
- **A season TMDB has but the provider does not** → silently dropped; it is never iterated.
- **A provider season with an empty episode array** → skipped with `continue` (`:234-237`).

### 2.2 The merge key

**Season level: `seasonNumber` (int) vs. the provider's `episodes` object key parsed with `parseInt`**
(`:211-220,232`). **Episode level: TMDB `episodeNumber` vs. provider `episode_num`** (`:241-249`).
The TMDB `tmdbId` of the episode is *not* used as a key anywhere; neither is the title.

Per-episode outcomes (`:247-302`):

| Case | Result |
|---|---|
| in both | TMDB metadata spread first, then `streamId`, `playbackUrl`, `isAvailable: true` overwritten on top (`:258-263`) — **TMDB wins on metadata, the provider wins on playability** |
| TMDB only | marked `isAvailable: false` (`:269-272`) and then **removed** by `.filter(ep => ep.isAvailable)` (`:274`) |
| provider only | appended, built from provider fields with `''`/`0` defaults, title falling back to `"Episode {n}"` (`:277-302`) |

Then the merged episode list is sorted by `episodeNumber` (`:305`), `episodeCount` is **recomputed from
the merged length** rather than trusted from TMDB (`:310`), and the seasons are sorted by `seasonNumber`
(`:353`).

**When the key fails to match**, which is the interesting case: a provider that numbers its episodes
differently from TMDB (off-by-one specials, absolute numbering, `episode_num` starting at 0) produces
**two disjoint sets** — every TMDB episode is filtered out as unavailable and every provider episode is
appended as a stranger. The season still renders, with the right episode count, but with **provider-only
metadata**: no plot, no air date, rating `0`, title `"Episode 3"`. There is no diagnostic and no
fallback. This is the failure mode the owner should expect to see in the field.

### 2.3 What is fabricated on the client

```
playbackUrl = `${playlistUrl}/series/${username}/${password}/${streamId}.${extension}`
```
built identically at three sites (`:256`, `:285`, `:318`), where `streamId = parseInt(xtreamEpisode.id, 10)`
and `extension = xtreamEpisode.container_extension || 'mp4'`. `parseInt` of a non-numeric provider id
yields `NaN`, which stringifies into the URL as `"NaN.mp4"` — unguarded.

### 2.4 Where the merge does **not** happen

- **Guests skip it entirely** (`:389-392`): the raw TMDB seasons are returned, with no `streamId`,
  no `playbackUrl` and no `isAvailable`. **This branch is unreachable from Details**, because the
  caller disables the query for guests (`useDetailsContent.ts:115`). See §7.
- **Missing credentials or missing `seriesId`** (`:400-406`): the provider promise resolves `null` and
  the merge returns `seasons: []` — so a signed-in user whose playlist has no username/password sees a
  series with **zero seasons and no explanation**.
- **Versions are never merged.** The version list (`/versions-with-report`) is served by our backend
  and rendered as-is; the provider is not consulted about it (§3).

### 2.5 Movies have no merge

A movie's playable version *is* the backend row: `{streamId, title, playbackUrl, isDefault, isSelected,
report}` (`content.types.ts:142-156`). The backend has evidently already reconciled the user's provider
with TMDB to produce that list — nothing on the client does.

---

## 3. Versions

### 3.1 What a version is

A **version = one copy of this title in one of the user's provider sources**. For movies it is a
stream: `MovieVersion {streamId, title, playbackUrl, isDefault, isSelected, report?}`
(`content.types.ts:142-156`). For series it is a *series id* on the provider —
`SeriesVersion {seriesId, title, isDefault, isSelected, report}` (`:158-171`) — with **no `playbackUrl`**,
because a series version resolves to episodes only after the merge in §2.

`report` is the quality summary shown on the card: `{healthy: number|null, audios[], codecs[],
languages[], subtitles[], videoQualities[]}` (`:148-155,163-170`). `title` is the provider's own name
for the copy — that is what makes two versions distinguishable to the user, and it is also what the
"Version switched to: …" toast prints (`Versions.tsx:132`).

`isDefault` is **never read anywhere** in the React app (grep: declared in `content.types.ts:146,160`,
used nowhere). Only `isSelected` is.

### 3.2 How the list is built

One request, `/versions-with-report` (§1.1 #2), disabled for guests. No pagination, no filtering, no
sorting on the client — the array order from the server is the display order (`Versions.tsx:89`).
The list is split into exactly two groups for rendering (`Versions.tsx:92-98`):

- `resolvedSelectedVersion` = the one whose id `String`-equals `store.selectedVersionId`
- `otherVersions` = everything else

and rendered as "Current Version" (a non-focusable card, `MediaOptionCard` with `isActive: true`,
`VersionCardItem.tsx:69`) + a divider + "Other Versions (n)" (`Versions.tsx:161,186-193`).
`versionsToDisplay.length === 0` renders `null` (`:154-158`).

### 3.3 How the default is chosen — the priority ladder

`useDetailsContent.ts:177-215`, and the ordering here is deliberate and documented in the code:

1. **Guard:** if `store.selectedVersionId` is already set, **do nothing** (`:188-191`). This is what
   preserves the user's choice across a Player round-trip and across a re-render.
2. **Empty list → `isPlayable = false`** and return (`:181-186`). "Versions loaded but empty: content
   has no playable version in the user's playlists, so it must not present a Play state."
3. **Last-watched version wins** (`:193-200`): the version whose `streamId` equals
   `watchProgress.streamId` (movies) or whose `seriesId` equals `watchProgress.seriesId` (series).
   Comment: *"continue watching must resume on it"*.
4. else the version with `isSelected` (`:202`) — the server's memory of the last explicit choice.
5. else `versions[0]`.

The chosen row is written to the store as both `defaultVersion` (the object) and `selectedVersionId`
(its `seriesId` or `streamId`, `:204-214`).

`versionsCount` is written by a second effect (`:218-229`) purely so the tab list can print
"N versions" without another request.

### 3.4 What re-selection does

`Versions.tsx:100-136`, in this order:
1. `store.setSelectedVersion(item)` — which sets `selectedVersionId` + `defaultVersion` and **clears
   `seasons: undefined`, `selectedSeasonNumber: 1`, `selectedEpisodeId: null`**
   (`useContentDetails.store.ts:78-95`). Clearing `seasons` is what makes the season tabs fall back to
   their shimmer while the new version's episodes load.
2. Moves focus to the Play button **synchronously, before the request** (`Versions.tsx:125`).
3. Fires `POST /v2/contents/select-version` (`:127-129`).
4. Shows a toast, `"Version switched to: " + item.title` (`:130-135`).

There is **no pending state, no error path and no rollback**: `useSelectVersionMutation`'s `onError`
only `console.error`s (`useSelectVersionMutation.ts:113-120`). A failed re-selection is invisible; the
local UI keeps the new version and the server keeps the old one.

Because `selectedVersionId` changes, `activeSeriesId` changes (`useDetailsContent.ts:106`), the seasons
query key changes (`:387`) and the whole merge in §2 re-runs against the new provider `seriesId`.
For movies nothing refetches — the new `playbackUrl` was already in the versions payload.

### 3.5 The optimistic cache patch that never lands — **KI-43**

`useSelectVersionMutation.ts:92-110` writes `[CONTENT_VERSIONS, type, tmdbId]` where `tmdbId` is a
**number** (`SelectVersionRequest.tmdbId: number`, `:16`; supplied from `contentDetails.tmdbId`,
`Versions.tsx:57,114`). The query that reads it is keyed `[CONTENT_VERSIONS, type, String(tmdbId)]`
(`useGetContentAvailableVersionsQuery.ts:32-35,55,67`). React Query compares keys structurally, so
`550 ≠ "550"` and **the `isSelected` patch is applied to nothing**.

It is invisible while the store holds `selectedVersionId`. It becomes visible on the path
*Details A → (switch version) → Details B → Details A*: the store resets on the item change
(`useDetailsContent.ts:39-45`), the versions query serves the 24-hour-stale cached array with the **old**
`isSelected`, and step 4 of the ladder in §3.3 re-selects the **previous** version. Same class as KI-7.

### 3.6 Two versions with the same quality or the same name

Nothing de-duplicates and nothing disambiguates. Cards are keyed by id
(`Versions.tsx:164,228`) so React is fine, but two provider sources with identical `title` are
indistinguishable to the user apart from the `report` badges — and the toast then reads
"Version switched to: <the same name>". The `format` badge (movies only) is derived by taking the
**file extension off the playback URL**: `item.playbackUrl.split('.').pop()?.toUpperCase()`
(`Versions.tsx:239`) — a URL with a query string or no extension yields nonsense.

---

## 4. Seasons and episodes

### 4.1 When the list is fetched, and what re-triggers it

Phase 2, dependent (`useDetailsContent.ts:92-116`). `activeSeriesId = selectedVersionId ?? defaultSeriesId`
(`:106`) where `defaultSeriesId` is the `seriesId` of the version carrying `isSelected` (`:97-104`).
Enabled only when `type === 'series' && !!activeSeriesId && !isGuest` (`:115`).

Refetch triggers: **the query key changing** — `(tmdbId, seriesId, playlistUrl)` (`:387`). In practice
that means (a) switching version, (b) switching playlist. Nothing else: `refetchOnMount`,
`refetchOnWindowFocus` and `refetchOnReconnect` are all `false` (`:428-430`), and `staleTime` is 24 h.
**So a provider that gains episodes during the day will not show them until the entry ages out** —
including after a return from the Player.

Note the seasons endpoint takes **only `tmdbId`** (`:73`); `seriesId` never reaches our backend. The
TMDB half of the merge is therefore identical for every version of a series — only the provider half
differs.

### 4.2 Keying, caching, pagination

Cache key `[SERIES_SEASONS_VERSIONS, parseInt(tmdbId), parseInt(seriesId), playlistUrl]` (`:379-387`),
24 h / 24 h. Everything is **one request** — all seasons, all episodes, no pagination, no lazy loading,
no per-season fetch. The whole merged `seasons: Season[]` lands in the store in one write
(`useDetailsContent.ts:248-250`). The only lazy loading anywhere on this screen is the **Trailers** tab
(§5.3).

Within the store, the season in view is `selectedSeasonNumber` (an `Int`, default `1`) and the episode
is `selectedEpisodeId` (`useContentDetails.store.ts:33-35`).

### 4.3 Which episode Play will play

`components/DetailsActionButtons.tsx:64-86`:
1. If there is watch progress with `current > 0` and both `season` and `episode`, find that season, then
   that `episodeNumber` inside it; if found, that episode wins (`:68-74`).
2. else the season matching `selectedSeasonNumber`; if it has no episodes → `null` (`:77-78`).
3. inside it: if `selectedEpisodeId` is set, `season.episodes.find(e => e.streamId === selectedEpisodeId)`
   **falling back to `episodes[0]`** (`:80-82`).
4. else `episodes[0]` (`:85`).

Note step 3 compares against **`streamId`** — a provider id. Two writers disagree about what
`selectedEpisodeId` holds; see §7.2 (**KI-44**).

### 4.4 Playability of an episode

After the merge every surviving episode has `isAvailable: true` and a `playbackUrl` — unplayable ones
were filtered out (`:274`). So there is no per-episode "unavailable" state in the UI at all; an episode
the provider lacks simply is not in the list. The only per-episode gate left is
`if (episode?.playbackUrl && storeContentDetails)` before pushing the player
(`components/EpisodesList.tsx:182`) and the guest short-circuit at `:61-64`.

Screen-level playability is a different thing entirely and is resolved from three sources, in order
(`useDetailsContent.ts:133-172`):
1. **cache** — the item's `isPlayable` from the cached favorites / continue-watching rows
   (`cache-manager.ts:704-732`); when the item is found there, this also supplies `isFavorite`;
2. **route params** — `isPlayable` / `isFavorites`, each accepted as a real boolean *or* the strings
   `'true'`/`'false'` (`:147-155`); an unparseable `isPlayable` becomes `undefined`, an unparseable
   `isFavorites` becomes `false`;
3. **default** — `isPlayable = true`, except guests, who get `false` (`:158-162`).

and then possibly **overridden to `false`** by the empty-versions rule in §3.3 step 2.

### 4.5 Watch progress and the auto-selected episode

`useDetailsContent.ts:231-246`: when watch progress exists it is stored, and for a series with both
`season` and `episode` set, `selectedSeasonNumber = wp.season` and **`selectedEpisodeId = wp.streamId`**.
When it does not exist, the store is reset to `{watchProgress: null, selectedSeasonNumber: 1,
selectedEpisodeId: 1}` — note the literal **`1`**, not `null`, which is what the store's own
initial state uses (`useContentDetails.store.ts:64`). Harmless in practice (nothing has
`streamId === 1`, so step 3 of §4.3 falls through to `episodes[0]`), but it is a third meaning for the
same field.

The resume *position* is resolved separately by `lib/watching/resume.ts:11-43`: local store /
`localStorage` first, then the API/details `watchProgress` — and for a **movie** the position is
title-scoped on purpose, so switching version keeps the position (`:30-34`); for a **series** it is only
used when the season and episode both match (`:35-39`).

### 4.6 Empty and partial states, enumerated

| Situation | What the user sees |
|---|---|
| Series, provider carries nothing (or all 3 retries fail) | `seasons: []` → **no season tabs at all**; the tab list shows only Versions/Trailers/Cast/More Like This (`DetailsTabs.tsx:95-131`). Play says `"No episodes available"` (`DetailsActionButtons.tsx:151`) and the sub-line `"Episode not available in this version. Choose another version."` appears (`:382-386`) |
| Same, but before the query settles | three shimmer pills where the season tabs will be (`DetailsTabs.tsx:106-130`), Play says `"Loading Seasons..."` (`:137-139`) |
| A season with no episodes after the merge | it is never emitted (`:234-237`), so it cannot be selected. The `"No episodes available for Season {n}."` copy at `EpisodesList.tsx:251-257` is therefore **unreachable through the tab list** |
| Episode in the provider but not in TMDB | shown, with provider metadata and a `"Episode {n}"` fallback title (`:287-300`) |
| Episode in TMDB but not in the provider | **removed** (`:274`) — the user cannot tell it exists |
| No playable version at all | `isPlayable=false` (§3.3 step 2) → right panel reads `"This content is not available for playback."` (`DetailsContentDisplay.tsx:35-41`), Play reads `"Manage your playlists"` and routes to `playlists` (`DetailsActionButtons.tsx:120-122, 306-311`) |
| Guest | no versions request, no seasons request; Play reads `"Add your first playlist"` → `playlists` (`:112-114, 297-301`); the Favourite button is **not rendered** (`:389`); the "Play from Beginning" button is not rendered (`:405`); the right panel shows the not-available copy |
| Movie | no seasons at all; the tab list has Versions + the three static tabs |

---

## 5. Everything else the screen does

### 5.1 The action column — `components/DetailsActionButtons.tsx`

One button whose **label, icon and action all change with state**, plus two conditional buttons.

Play label ladder (`:110-152`), evaluated top-down:

| Condition | Label |
|---|---|
| `isGuest` | `Add your first playlist` |
| `!subscriptionActive` | `Subscribe to watch` |
| `!storeIsPlayable` | `Manage your playlists` |
| `!defaultVersion` | `Loading...` |
| movie + progress | `Resume ({durationLeft} Left)` |
| movie | `Play` |
| series + seasons loading | `Loading Seasons...` |
| series + progress | `Resume S{ss} • E{ee} ({durationLeft} Left)` — zero-padded to 2, `•` bullet (`:142-144`) |
| series + an episode resolved | `Play Season {selectedSeasonNumber}, Episode {n}` |
| otherwise | `No episodes available` |

`durationLeft` (`:97-107`): `max(0, duration - current)` seconds → `"{h}h {m}m"` when the whole thing
exceeds 60 minutes, else `"{m}m"`. Note the boundary is `minutes > 60`, so 60 minutes exactly prints
`"60m"`.

Icon: `PlayIcon` when `isPlayable && !isGuest`, else `PlusIcon` (`:353-357`), where `isPlayable` here is
the *conjunction* `store.isPlayable && store.defaultVersion` (`:40`).

Click routing (`:297-315`): guest → `playlists`; no subscription → `subscription`; not playable →
`playlists`; else play. `subscriptionActive` comes from `useAuthSnapshot()`
(`lib/auth/useAuthSnapshot.ts:11-30`) — the same normalized snapshot already ported in T1.3, and
deliberately *not* a raw status check, because trial users would be misclassified (`:50-51`).
**There is no playlist-expiry gate on this screen** — expiry only reaches Details indirectly, as an
item that is no longer `isPlayable`.

Favourite button (`:389-402`): hidden for guests; label `Add to Favorites` / `Remove from Favorites`,
icons `StarIcon` / `X`; **optimistic** — the store flips immediately (`:324`), the response's
`isFavorite` overwrites it (`:339-343`), and an error rolls back to the value captured at closure
creation (`:344-346`).

"Play from Beginning" (`:405-418`): rendered only when there is watch progress and the user is not a
guest; pushes the player with `initialTime: 0` and, for movies, **without** `subtitle`, `backdrop` or
`streamId` (`:263-274`) — an asymmetry with `onPlay`.

`showProgress`: set `true` on Play-button focus, `false` on blur (`:370-375`), plus a one-shot effect
that sets it `true` if the Play button already holds focus when progress arrives (`:90-95`). It is what
makes the hero swap to the episode still + progress bar (§5.2).

### 5.2 The hero — `components/DetailsHero.tsx` + `components/shared/hero/HeroCommonUi.tsx`

Two layers: `BackgroundFader` — the same backdrop, downscaled to 256 px and blurred (radius 24) in a
worker, drawn full-bleed at **opacity 0.4** with a 300 ms ease-out fade, falling back to a
main-thread CSS `blur(12.5rem)` (`components/shared/BackgroundFader.tsx:6,73,104-107,120-146`) — and
`FadeHeroImage`, the same image again at the **right half**, `h-[34rem]`, masked by **four intersecting
linear gradients** (left/bottom/right/top) so all four edges fade
(`components/shared/hero/FadeHeroImage.tsx:2-33,40-56`). Container is `h-[27rem]`, `sticky top-0`
(`DetailsHero.tsx:91`).

Left half (`HeroCommonUi.tsx:139-315`): title at **4.75 rem / 6 rem line-height, shrinking to
3.5 rem / 4.125 rem past 25 characters**, `line-clamp-2` (`:150-160`); an optional episode-name subtitle;
a meta row (year — or `"{start} - {end}"` for series — - `TV Series`/`Movie` - runtime or
`"{n} Seasons({m} Episodes)"` - uppercase language, separated by 1×1 dots, `:174-226`); genres +
`⭐ {voteAverage}` (`:271-289`); a 3-line-clamped overview (`:294-302`); and the yellow
`⚠ Not available in your current playlist` line when the cache says the item is unplayable
(`:305-310`).

When `showProgress` **and** there is progress **and** it is a series, the layout **changes**: the meta
row, genres and overview are replaced by the episode name, the episode's overview, and a progress row
reading `S{ss} , E{ee}` + a bar + `"{formatRuntime(remaining,'seconds')} Left"`
(`:96, 163-168, 233-266, 290-301`), and the hero image swaps to the episode's `stillPath` (`:322`).
Both zero-pads use `> 10` rather than `>= 10`, so **season/episode 10 renders as `010`** (`:239-247`) —
the same off-by-one appears in `EpisodesList.tsx:137-138`.

The hero is **not focusable** (`DetailsHero.tsx:27-32`) and reuses the Home hero's focus key
`HOME_SCREEN.HERO.ACTIVE_HERO` (`:28`).

### 5.3 The tabs and the right panel

Tab list (`components/DetailsTabs.tsx:78-156`), in order:
`Available Versions ({n} version[s])` — only when `isPlayable && defaultVersion && !isGuest &&
versionsCount > 0` (`:82-92`) — then one tab per season, `Season {n}` / `{episodeCount} episodes`
(`:97-105`), or three shimmer pills while loading (`:106-130`), then the three static tabs
`Trailers`, `Cast & Crew`, `More Like This`, all with **empty subtitles** (`:134-153`).

Switching is **on focus** (`:159-173`) — moving the remote down the list changes the right panel as you
go. `Up` on the first tab sets `activeTab = null` (`:200-208`), which returns the right panel to its
default. There is no Enter handler on a tab at all.

Right panel (`components/DetailsContentDisplay.tsx:20-76`): default (no tab) → `Versions` if playable
and not a guest (`:30-31`), else the not-available copy (`:35-41`); then `TRAILERS` / `CAST_CREW` /
`MORE_LIKE_THIS` / `SEASON` → `EpisodesList` (`:44-73`).

- **Trailers** (`components/Trailers.tsx`): the only lazily-loaded list on the screen — 3 initially,
  +3 at a time via an `IntersectionObserver` with `rootMargin: 6.25rem, threshold: 0.1`, and a
  scroll-listener fallback (100 ms throttle, ±200 px) for Chrome < 58 i.e. webOS 3/4
  (`:31-54, 56-57, 81-158`). Each card fetches YouTube oEmbed metadata for its title/author/thumbnail
  (`:230`). Enter opens a modal with a **poster + "Play Trailer"** button that only then mounts the
  iframe with `autoplay=1&rel=0` (`:355-421`); closing restores focus to the Trailers tab after 50 ms
  (`:164-170`). Empty → `No trailers available.` (`:196`).
- **Cast & Crew** (`components/CastCrew.tsx`): cast then crew in one scroller; 5+5 shimmers while
  loading (`:52-53,78-79`); avatar 176×176 circle, `scale-125` on focus (`:205-206`); crew role reads
  `"{job} · {department}"` (`:90`); Enter → `person` route with `tmdbId` (`:165-170`). Empty copy
  `No cast or crew information available.` — but its condition includes `!castCrewData` (`:106-113`),
  so a **successful response with two empty arrays shows nothing at all** rather than the copy.
- **More Like This** (`components/MoreLikeThis.tsx`): 10 shimmers while loading (`:66-71`); each card
  navigates to Details for the similar title **with the current screen's `contentType`, not the
  item's own** (`:48-57`, comment at `:54` admits it); long-press-Enter 500 ms opens the same card
  dropdown as the feed (details / toggle favourite / remove from continue-watching), non-guests only
  (`:121, 164-172, 203-244`). Empty → `No similar content available.` (`:87`).
- **Episodes** (`components/EpisodesList.tsx`): 384×208 still with the season cover as fallback
  (`:103,114`), `scale(1.15)` on focus over 0.2 s (`:121-123`), an `S{ss}:E{ee}` badge (`:136-139`),
  title falling back to `"Season {s} Episode {e}"` (`:143`), `brief || plot` clamped to 2 lines
  (`:145`), air date and `⭐ averageVote` (`:147-154`). Enter plays immediately — there is no
  "select without playing" path in the shipped UI.

### 5.4 Focus map

Root `DETAILS_SCREEN` is focusable only once loading is done and content exists
(`Details.screen.tsx:51-60`). Entry focus is a **one-shot policy keyed on the item**:
`useScreenFocusPolicy({screen: 'details:{tmdbId}:{type}', enter: {type:'key', key: DETAILS_PLAY_BUTTON},
deferToPlayerRestore: true})` (`DetailsActionButtons.tsx:54-58`), which requests focus after **50 ms**
(`lib/focus/useScreenFocusPolicy.ts:90-98`). While the screen is still shimmering, focus goes to
`DETAILS_SHIMMER` after **100 ms** instead (`components/DetailsShimmer.tsx:9-19`).

Every list on the right panel implements the same directional contract in `onArrowPress`: `up` on the
first item and `down` on the last both return `false` (stay put); `right` returns `false`; **`left`
jumps to `useLastFocusStore.lastFocusKey` or a per-list fallback** and returns `false`
(`EpisodesList.tsx:84-100`, `CastCrew.tsx:171-186`, `MoreLikeThis.tsx:143-161`, `Trailers.tsx:251-266`,
`VersionCardItem.tsx:71-83`). Fallbacks differ per list: `DETAILS_CONTENT` for episodes and cast,
`DETAILS_MORE_LIKE_THIS` / `DETAILS_TRAILERS` for those two, `DETAILS_PLAY_BUTTON` for version cards.
`DETAILS_CONTENT` is **declared** (`lib/constants/focus-keys.ts:77`) but assigned to no element — so the
episode/cast `left` fallback resolves to nothing whenever `lastFocusKey` is null.

The episodes container is a `isFocusBoundary: true` scope (`EpisodesList.tsx:230-235`); the version
list, cast, trailers and more-like-this are not.

Every list also scrolls its own container on focus, via `scrollIntoViewCentered(container, layout,
{isFirst, isLast})`, and drives a top/bottom fade mask computed from the **real `scrollTop`**
(`lib/hooks/useMaskedOverflow.ts:29-62`, ±4 px epsilon, rAF-coalesced, with `ResizeObserver` +
`MutationObserver`). ⚠️ On tvOS this is the construction that caused **KI-40** (a scroll-observing mask
made the focus engine navigate by itself) — do not port it literally.

Details registers **no Back handler of its own**; Back is the global input intent
(`platforms/webos/keymap.ts:42-53`) resolved by the navigation engine.

### 5.5 The Player hand-off (the slice boundary)

Three distinct push sites build the player params, and they do not agree:

| From | Params |
|---|---|
| Play, movie (`DetailsActionButtons.tsx:197-216`) | `videoUrl, title, subtitle(version title), poster, backdrop, type:'movie', tmdbId, streamId, initialTime` |
| Play, series (`:228-251`) | `videoUrl, title, subtitle:"S{s} . E{e} - \"{title}\"", poster, backdrop, type:'series', tmdbId, seriesId, season, episode, episodeName, initialTime` — **no `streamId`** |
| Play from Beginning, movie (`:263-274`) | `videoUrl, title, poster, type, tmdbId, streamId, initialTime:0` — no subtitle, no backdrop |
| Play from Beginning, series (`:281-293`) | `videoUrl, title, poster, type, tmdbId, season, episode, initialTime:0` — no backdrop, no seriesId, no episodeName |
| An episode row (`EpisodesList.tsx:203-218`) | `videoUrl, title, poster, backdrop, type, subtitle, tmdbId, season, episode, episodeName, initialTime: 0` — **no `seriesId`, no `streamId`, and always from the beginning even if that episode has progress** |

Before pushing, series playback populates `usePlayerEpisodesStore` with the whole `seasons` array, the
selected version, title, poster, backdrop and `tmdbId` (`DetailsActionButtons.tsx:163-183`,
`EpisodesList.tsx:183-201`) — that is how the player finds the next episode
(`lib/stores/playerEpisodes.store.ts:16-52`).

---

## 6. Loading, error and empty states, per region

| Region | Loading | Error | Empty |
|---|---|---|---|
| **Whole screen** | `DetailsShimmer` while `isStaticLoading \|\| !contentDetails` (`Details.screen.tsx:63-65`) — hero shimmer + 2 pills (h-20) + 4 pills (h-16) on the left, 3 cards (h-28, r-3xl) on the right (`DetailsShimmer.tsx:20-51`) | after that gate: a bare centred `Failed to load content details` at `text-4xl`, no retry, no Back affordance (`Details.screen.tsx:67-73`) | — |
| **Hero** | `HeroCommonShimmer` — five stacked prose bars + a 22.5 rem block, **all `no-animate`** (`HeroCommonUi.tsx:330-359`) | none — a failed static payload is the screen error | — |
| **Version title line** | none; renders `null` until `defaultVersion` exists (`DetailsVersionTitle.tsx:11`) | — | `null` |
| **Action buttons** | expressed as *labels*, not skeletons: `Loading...` / `Loading Seasons...` (`DetailsActionButtons.tsx:126-139`) | none | — |
| **Tab list** | 3 shimmer pills for the seasons, staggered `index * 0.1s` (`DetailsTabs.tsx:27-32, 106-130`) | none | the seasons block is simply absent |
| **Versions panel** | 3 grey placeholder cards, `min-h-[7.625rem]`, `rounded-[2rem]`, with 1 title bar + 5 chips (`Versions.tsx:195-213`) — **note these are `bg-gray-500`, not `bg-shimmer`** | none | renders `null` (`:154-158`) |
| **Episodes** | none of its own — it is gated by the tab list's shimmer | none | `No episodes available for Season {n}.` (unreachable, §4.6) |
| **Trailers** | `TrailerItemShimmer` per card while its oEmbed loads (`Trailers.tsx:269-270, 312-323`) | none | `No trailers available.` |
| **Cast & Crew** | 5 + 5 `CastCrewShimmer` (`CastCrew.tsx:52-53, 78-79, 237-250`) | none | copy exists but is unreachable on a successful empty response |
| **More Like This** | 10 `TrailerItemShimmer` (`MoreLikeThis.tsx:66-71`) | none | `No similar content available.` |

**No region on this screen has an error state except the whole-screen one**, and that one is
unreachable in practice: `isError` is only checked *after* the `isMainLoading || !contentDetails`
early-return, and a failed static query leaves `contentDetails` undefined forever — so a static-endpoint
failure shows the **shimmer, permanently**. See **KI-45**.

Every shimmer that belongs to the hero carries `no-animate` (`HeroCommonUi.tsx:334-345`) — per ground
rule 3 that is a webOS compositing workaround and is **restored** on tvOS.

---

## 7. Things that look wrong — for the owner to classify

Per `skills/react-quirk-triage.md`, these are **not** classified here. Numbered `Q-n`; the ones I am
confident are bugs are also drafted as `KI-43…KI-48` for `KNOWN_ISSUES.md`.

**Q-1 — WITHDRAWN, 2026-08-06.** The question asked whether Details should start requesting watch
progress, on the premise that resume only worked when you arrived from Home. **The premise was wrong**
— see §1.3a. The Details hero is the shared `HeroCommonUi`, it reads the cache itself, and the cache is
warmed by a session-level prefetch plus a persisted store, so the progress bar and continue-watching
layout are present on every entry path for a signed-in user. There is no request to add: **port the
prefetch, not a per-title endpoint.** Owner ruling 2026-08-06: *"the hero on the details page is the
same as the hero on Home or Series or Movies — so we do have a progress bar and continue watching."*
Recorded here rather than deleted because the mistake is instructive: the request list is the wrong
layer to answer a question about a shared component.

**Q-2 — The merge deletes TMDB episodes the provider lacks (`useGetSeriesSeasonsVersionsQuery.ts:274`)
and deletes whole TMDB seasons the provider lacks (`:229`).** My guess: **deliberate design** — "only
show what the user can actually watch" is stated three times in the comments (`:184-188, 199-203`).
Confirming matters because the alternative (show them greyed out, like the feed's "Unavailable" ribbon)
is a materially different screen, and the code already computes `isAvailable: false` before throwing it
away.

**Q-3 — A provider outage and a provider that does not carry the series are the same state:
zero seasons, no message** (`:198-205`). After 3 retries over ~3 s the user sees a series page with no
seasons and Play reading `"No episodes available"`. Guess: **bug** (missing error state), but it may be
deliberate simplicity. → *KI-46*

**Q-4 — The select-version cache patch is keyed with a number against a string key (§3.5).** Guess:
**bug**, same class as KI-7. Low doubt. → *KI-43*

**Q-5 — `selectedEpisodeId` holds three different kinds of value.** `useDetailsContent.ts:240` writes a
**streamId**; `EpisodesList.tsx:179` and `usePlaybackActions.ts:70,80` write an **episode number**;
`useDetailsContent.ts:244` writes the literal **`1`**. The single reader compares it to `streamId`
(`DetailsActionButtons.tsx:81`), so two of the three writers can never match and silently fall back to
`episodes[0]`. Guess: **bug**. → *KI-44*

**Q-6 — Zero-padding uses `> 10` instead of `>= 10`,** so season/episode 10 renders `010`
(`HeroCommonUi.tsx:239-247`, `EpisodesList.tsx:137-138`; the Play button's `padStart(2,'0')` at
`DetailsActionButtons.tsx:142-143` is correct, so the same title can show `S10` and `S010` in two places
at once). Guess: **bug**, trivial. → *KI-45*

**Q-7 — A static-endpoint failure shows the shimmer forever (§6).** The error branch is unreachable.
Guess: **bug**. → *KI-45*

**Q-8 — A failed version switch is completely silent** (`useSelectVersionMutation.ts:113-120`) and the
success toast fires before the request resolves (`Versions.tsx:127-135`). Same shape as KI-42. Guess:
**bug**. → *KI-47*

**Q-9 — `MoreLikeThis` navigates to the similar title using the *current* screen's type**
(`MoreLikeThis.tsx:54`). A series recommended from a movie page opens as a movie. Guess: **bug** — but
it may be that `/similar` only ever returns same-type items, in which case it is harmless. → *KI-48*

**Q-10 — Cast & Crew's empty copy is unreachable** on a successful empty response (`CastCrew.tsx:106-113`).
Guess: **bug**, trivial.

**Q-11 — `EpisodesList`'s two focus keys can never match:** the container computes
`episode(seasonNumber, Number(firstEpisode.streamId))` (`:225`) while the rows are registered as
`episode(seasonNumber, index * 1000)` (`:59, 283`). The computed key is used only as a boolean
(`focusable: !!firstEpisodeFocusKey`, `:232`), so nothing breaks today — but nothing can ever focus a
specific episode by key either. Guess: **dead code**. Also: playing an episode from the list always
passes `initialTime: 0` (`:216`), so **an episode with progress restarts** when played from the list but
resumes when played from the Play button.

**Q-12 — Two sibling components disagree about what `isPlayable` means.**
`DetailsTabs.tsx:73` and `DetailsActionButtons.tsx:40` use `isPlayable && defaultVersion`;
`DetailsContentDisplay.tsx:24` uses the raw flag. So between "versions loaded, none playable" and
"versions still loading", the right panel can show the Versions list while the tab that opens it is
absent. Guess: **bug**, cosmetic.

**Q-13 — Version cards use `backdrop-filter: blur(1rem) saturate(200%)` plus a rotated gradient
"glass shine"** (`VersionCardItem.tsx:113-124`). Per ground rule 5 this is the CSS approximation of
Liquid Glass; on tvOS it becomes `.glassEffect(...)`. Recording it as a **declared deviation**, not a
question — flagging only because the shine layer is a second, separate effect that `.glassEffect`
does not reproduce.

**Q-14 — The Versions loading placeholders are `bg-gray-500`, not `bg-shimmer`** (`Versions.tsx:200-209`),
i.e. the one skeleton on this screen that does not shimmer. Guess: oversight; the owner cares about
skeleton fidelity specifically, so worth one line of confirmation.

**Q-15 — Dead code to *not* port:** `hooks/useDetailsNavigation.ts` and `hooks/usePlaybackActions.ts`
(§1.4) — 350 lines implementing a *second*, subtly different play path, including a
`handleVersionChange` that calls `setSelectedVersion(id)` with a **number** where the store expects a
**version object** (`usePlaybackActions.ts:59-60` vs `useContentDetails.store.ts:78`), and a
`notPlayableModal` (`:12, 86-95`) with focus keys reserved for it
(`focus-keys.ts:96-99`) that is **never rendered**. I intend to port none of it. Confirming because the
modal copy ("This movie is not available for playback at the moment.") may be wanted.

---

## 8. The shipped tvOS Details screen — and where its merge disagrees with React's

Paths below are relative to `ZebraIPTV/appleApp/appleApp-tvOS/`.

### 8.1 Structure (this is the UI we start from, per ground rule 4)

`Views/Detail/DetailContentViewRefactored.swift`, **1887 lines**, one stored input:
`let collectionItem: Shared.CollectionContentItem` (`:113`). Layout (`:524-683`):
full-bleed `BackgroundImageView` (`:689`) under a `VStack(spacing: 20)` at `.padding(.leading, 124)`
(`:552`) — hero text block at `.padding(.top, 70)` (`:545`), then a two-column
`HStack(spacing: 32)` (`:769`): a left button column at `UIScreen.main.bounds.width * 0.38` (`:831`),
a 1 pt `DetailPanelDivider` at `white.opacity(0.08)` (`:88-108`), and the right panel (`:846-854`).

The right panel is the **same five-tab idea as React** (`enum DetailRightPanel`,
`Views/Detail/Models/DetailRightPanel.swift:10-16`): `.serverSelection` (`:882-980`), `.trailers`
(`:983-1024`), `.castAndCrew` (`:1027-1054`), `.moreLikeThis` (`:1057-1086`), `.episodes`
(`:1089-1131`) — and it too is driven by **focus**, not by Enter (`handleFocusChange`, `:1569-1676`,
panel switch under `.spring(response: 0.4, dampingFraction: 0.8)`, `:1635`). The two screens are the
same screen. That is the good news for this slice.

The hero is not a poster: it is `FocusedItemDetailsView` (`Views/Home/Components/`, 538 L) or, when
there is watch progress, `CurrentlyPlayingFocusedItemView` (370 L) — **the same two views Home uses**,
already reconciled in S2. Both animate `.easeInOut(0.25)` on change; `containerMinHeight 360`.

Reusable numbers: episode / similar / trailer rows all share `380×214` → `444×254` on focus,
`cornerRadius 20`, glow stroke `lineWidth 10` `blur 8` `opacity 0.65`,
`.spring(response: 0.3, dampingFraction: 0.7)` (`Components/DetailEpisodeItemView.swift:15-19,59-74`,
`DetailSimilarItemView.swift:13-17,44-60`, `DetailTrailerItemView.swift:14-18,40-56`). Cast avatar
`214`/`184` circle (`Components/CastCrewItemView.swift:14-21`). Version card
`DetailInfoGlassyView.swift`: `height 132`, `cornerRadius 20`, `stroke lineWidth 3`, bg
`surface.opacity(0.45)` → white on focus, health dot `12×12` red ≤33 / orange ≤66 / green
(`:124-131,177-201,213-221`), quality/audio/subtitle chips `prefix(3)` then `+N` (`:142-173`) — the
same `+N` rule as React's `BadgeList` (`VersionCardItem.tsx:37-55`). The version list is
`CenteredServerList` (`Components/DetailServerSelectionView.swift:68`): `itemHeight 126`,
`itemSpacing 24`, scroll-to-centre `.easeInOut(0.3)`, 200 pt mask fades top and bottom
(`:78-79,144-146,158-184`).

Skeletons exist and are good: a whole-page one gated on `!initialLoadComplete`
(`:531-540`, `Components/DetailSkeletonViews.swift:5-54`), a per-tab one for trailers / cast / similar /
episodes (`:985-987, 1028-1030, 1058-1060, 1091-1092`), a 4-pill season shimmer
(`Components/DetailActionButtonsView.swift:356-370`), and a per-row trailer shimmer
(`DetailTrailerItemView.swift:59-67`). The right panel is suppressed entirely until loading completes
(`:846-854`) and the whole screen is `.allowsHitTesting(!isAnyAPILoading)` (`:512`).

### 8.2 **The shipped tvOS app already does an Xtream merge — and it is a different merge**

`Views/Detail/Handlers/DetailSeriesInfoLoader.swift` (297 L) calls the same provider endpoint —
`GET {baseUrl}/player_api.php?username&password&action=get_series_info&series_id` (`:84-100`) — with a
bare `URLSession.shared` (`:100`), and merges in `mergeWithVersionData` (`:200-273`). Every substantive
rule is the opposite of React's:

| | React (`useGetSeriesSeasonsVersionsQuery.ts`) | tvOS (`DetailSeriesInfoLoader.swift`) |
|---|---|---|
| TMDB half comes from | a separate call, `GET /v2/contents/series/{tmdbId}/seasons` (`:73`) | the **version object's own nested `seasons`**, `Shared.SeriesVersion.seasons` (`:224`) — no second call |
| Which side gates the list | **the provider**: iterate provider seasons (`:229`) | **the backend**: iterate `version.seasons` (`:225`) |
| Episode in TMDB but not the provider | **deleted** (`:274`) | **kept**, with `playbackUrl = nil` (`:240`) |
| Episode in the provider but not TMDB | **appended** (`:277-302`) | **dropped** — never iterated |
| Provider episode number | `episode_num` from the payload (`:249`) | **the array index + 1** (`:180`) — `episode_num` is never read |
| Metadata conflict | **TMDB wins** (spread first, `:259`) | **the version wins when non-empty, else the provider** (`:236-238`) |
| Playback URL | **constructed**, `{url}/series/{u}/{p}/{streamId}.{ext\|\|mp4}` (`:256`) | provider's `info.movie_data ?? info.playback_url` if present (`:171`), else constructed at play time as `{base}/series/{u}/{p}/{episodeId}.{ext\|\|"ts"}` (`Handlers/DetailActionHandler.swift:341-348`) |
| No version matched | n/a | **falls back to a provider-only list**, `buildFromEpisodesDict` (`:69-77,275-295`) |
| No credentials | merge returns `seasons: []` (`:198-205`) | clears everything and returns (`:26-33`) |
| No provider data | `seasons: []` | version seasons still render, unplayable |
| Retry | **3 attempts, 1/2/4 s backoff** (`:111-180`) | **none** — one request, failure clears the list (`:148-152`) |
| Cache | query cache, 24 h, keyed `(tmdbId, seriesId, playlistUrl)` (`:387,426`) | **on disk**, `Managers/SeriesInfoCache.swift`, keyed `(seriesId, baseUrl, username)` (`:46`) |

Two shipped-side defects fall straight out of that table: an episode the provider does not carry gets
`episodeId = "\(verEp.tmdbId)"` (`:239`), so the URL built at `DetailActionHandler.swift:347` is a
**TMDB id pretending to be a stream id** — a guaranteed 404; and ignoring `episode_num` in favour of the
array index (`:180`) mis-numbers any provider whose episode array is not already dense and in order.

**This is the single biggest decision in the slice** and it is why the owner is right that the merge is
sensitive: the two apps disagree about *which catalogue is authoritative*, and either answer is
defensible. React's answer ("the provider decides what exists") produces a shorter, always-playable
list. tvOS's answer ("TMDB decides what exists") produces a complete list with dead rows. → **Q-16**.

### 8.3 The rest of the tvOS data path

`ViewModels/DetailViewModelWrapper.swift` (241 L) over Kotlin `Shared.DetailViewModel`;
`Shared.DetailState` (`features/detail/.../DetailState.kt:7-35`) is a **flat** struct of 19 booleans and
four payloads, with **six separate loading flags** for the V2 endpoints
(`isLoadingStaticData`, `isLoadingVersionsWithReport`, `isLoadingCounts`, `isLoadingSeriesSeasons`,
`isLoadingMovieWatchProgress`, `isLoadingMovieVersions`) that `completeInitialLoadIfReady()` ANDs
together (`DetailContentViewRefactored.swift:1698-1705`). So the shipped app **does** call `/counts` and
**does** call `/watch-progress` for movies — the two endpoints React implemented and abandoned (§1.4).
It needs to: it has no session-level prefetch and no persisted query cache, so per-title requests are
the only way it can know. React solves the same problem one layer up (§1.3a) and we follow React.

Local view state is `Views/Detail/ViewModels/DetailContentState.swift` (117 L, ~35 `@Published`
properties).

### 8.4 Where tvOS is better than React

A real error message in the model · disk cache for `get_series_info` · `/counts` and movie
`/watch-progress` actually called · a `DetailNoPlaylistView` empty state (`:975-977`) · a version-switch
toast with a 4 s duration and a checkmark (`:960`) · per-panel focus-index memoisation so returning to a
tab restores the row you were on (`:1588-1596`) · a next-episode hand-off to the player (`:1324-1365`) ·
a playlist-change poll every 2 s (`:1876-1881`) · `submitReport` after playback (`:1312-1319`).

### 8.5 Where tvOS is worse than React

No provider retry (§8.2) · the error message is written but **never rendered** — the only consumer of
`showDetailError` is `.disabled(...)` at `:554`, so the screen just goes inert
(`Handlers/DetailDataSyncHandler.swift:122-123`) · no "Play from Beginning" separation as clean as
React's · and a large amount of dead weight: `PlayerWrapperView` (defined, never instantiated),
`DetailActiveServerButtonStyle`, `ExitCaptureViewRepresentable`, `Models/DetailModels.swift` (empty),
two files not even in the Xcode target (`Components/DetailButtonStyles.swift`,
`Components/DetailExitCaptureView.swift`), `shouldShowServerSelectionPanel` / `shouldShowServerList`
byte-identical (`:372-404`), `handleExitToRootFromLeft()` with an empty body still wired to
`.onExitCommand` (`:1871-1874`, `DetailActionButtonsView.swift:437-439`), an `.onMoveCommand` whose
every branch is a no-op (`:494-508`), six props threaded into `DetailActionButtonsView` and never read
(`:31,33,34,35,42,49,59`) — including `onSeasonSelect`, so **season buttons have `action: {}`** and the
season only changes on *focus* (`DetailActionButtonsView.swift:328`,
`DetailContentViewRefactored.swift:1653-1662`) — plus ~40 unconditional `print`s and a `didSet` that
prints a 6-frame call stack on every focus change (`DetailContentState.swift:56-63`).

**Q-16 — which catalogue is authoritative for a series' episode list?** React says the provider,
tvOS says our backend (§8.2). My guess: **React's rule is the better product** — a list where every row
plays is worth more on a TV than a complete list with dead rows, and it is also the newer code. But this
is a product decision with a visible consequence in every series page, so I will not make it.
Sub-question: if React's rule wins, do we keep React's *silent* deletion, or show the TMDB-only episodes
greyed out and unfocusable (which the feed already does for unplayable cards, per `home-screen.md` §
"Empty/error")? That is **Q-2** restated with the tvOS evidence in hand.

**Q-17 — CLOSED with Q-1.** Neither `/counts` nor `/watch-progress` is called: `versionsCount` is
derivable from the versions array (`useDetailsContent.ts:218-229`) and watch progress comes from the
prefetched cache (§1.3a). The shipped tvOS app calls both only because it lacks that cache.

---

## 7a. Owner rulings, 2026-08-06

| Ruling | Effect |
|---|---|
| **Exactly React's logic** | the merge gate is the provider (Q-2/Q-16 closed in React's favour); TMDB-only episodes are dropped silently |
| **The Details hero is the feed hero, and it has the progress bar and continue-watching** | Q-1 withdrawn (§1.3a); the port copies the session prefetch |
| **Reproduce React's oddities, do not fix them** | Q-3, Q-5, Q-6, Q-7, Q-8, Q-9, Q-10/Q-14 are ported as written and recorded in `KNOWN_ISSUES.md` as **KI-43 … KI-50**, so the two apps stay comparable and the owner can sweep them in one pass later. A defect that crashes or loses data would be escalated instead — none of these do; the worst, KI-49, is a wrong-looking list, not a loss |
| **The slice is S7** | `S3` is spent on the card menu (commits `50f9805`, `8cf6fc8`); `MASTER_PLAN.md` updated to match |

---

## 9. Contract summary for the spec

**Types we need in `ZebraCore`** (from `content.types.ts`, exact field lists at
`:20-41` movie static, `:43-66` series static, `:92-101` watch progress, `:118-138` cast/crew,
`:142-171` versions, `:195-222` seasons/episodes, `:226-232` similar):

`MovieStaticData`, `SeriesStaticData`, `MovieVersion`, `SeriesVersion`, `VersionReport`,
`Season`, `SeasonEpisode`, `WatchProgress`, `CastMember`, `CrewMember`, `SimilarContent`,
`SelectVersionRequest/Response`, plus the provider shapes `XtreamCodeEpisode` /
`XtreamCodeSeriesInfoResponse` (`useGetSeriesSeasonsVersionsQuery.ts:30-57`).

Note the type sloppiness to normalize at the boundary: `SeasonEpisode.tmdbId` is a **string** while
`SeriesStaticData.tmdbId` is a number (`:196, 44`); `SeasonEpisode.duration` is a **string** (`:199`);
`XtreamCodeEpisode.id` is a string that is `parseInt`-ed into a numeric `streamId`
(`:31, 254`); `episode_num` is a number but the object key of `episodes` is a string (`:54-56, 218-219`).

**Pure decision functions this slice should own** (the `CardMenu` / `FeedFocusRestore` pattern):
`mergeSeasons(tmdb:provider:credentials:)`, `resolveDefaultVersion(versions:watchProgress:existingSelection:)`,
`resolveCurrentEpisode(seasons:selectedSeason:selectedEpisode:watchProgress:)`,
`resolvePlayButton(gate:isPlayable:defaultVersion:type:seasonsLoading:watchProgress:episode:)`
→ (label, icon, action), `resolveDetailsTabs(...)`, `resolvePlayerHandoff(...)`. Every one of them is a
pure function of values already listed above and every one of them has an interesting edge case in §2,
§3.3, §4.3, §5.1 that a test can pin.
