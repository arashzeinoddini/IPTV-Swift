# Research digest — Live TV, slice S6

Captured 2026-08-06. **REACT** = `apps/zebra_webos/src` (behavior source of truth; every path below is
relative to that directory unless it starts with `ZebraIPTV/`). **APP** = `ZebraIPTV/appleApp/appleApp-tvOS`
(implementation source per ground rule 4; `Player/**` excluded). **KOTLIN** =
`ZebraIPTV/features/livetv/src/commonMain/kotlin`. Every claim carries `file:line`. Where two sources
disagree, the disagreement is *stated*, not resolved.

> **Read §7 first if you are short on time.** The owner's framing is right: the shipped Swift Live TV is
> the most complete screen in the app after the Player, and this slice is a *repair and reconcile* job,
> not a port. §7.1 is the list of things that must survive the slice unchanged. §7.3 is the list of
> things that are actually broken. §9 is the one genuinely new thing S6 inherits: a second VLC
> integration living outside the frozen `Player/**`.

---

## 0. The screen in one paragraph

`app/lives/Lives.screen.tsx:83-112` renders **three sibling columns in one flex row** under three
early-return gates: a categories list (`max-w-sm`, `:86-92`), a channels list (`max-w-[36.8rem]`,
`:94-101`) and a details column (`flex-1`, `:102-109`). The screen owns exactly two pieces of state —
`selectedCategory` (`:19-23`) and `selectedChannel` (`:25`) — as plain `useState`; **there is no Zustand
store for Live TV at all**, which is what makes this screen structurally different from Details (§1.3).
Selecting a category loads its channels; selecting a channel mounts a **muted, controls-less mini player**
in the third column plus an EPG list under it (`components/LiveChannelDetails.tsx:71-104`). Pressing
Enter on the mini player expands the *same* player element to fullscreen in place — Live TV **never
pushes a route** (§4). All three lists are windowed (§6.4), all three are infinite-scrolled, and the EPG
is the only request on the screen that bypasses our backend and talks to the user's Xtream provider
directly (§2.3).

Entry: the sidebar item `lives` (`lib/routes.tsx:124-126`). No parameters — the screen takes none.

---

## 1. React's three columns

### 1.1 Component tree

```
LivesScreen                                    Lives.screen.tsx:16
├─ IsGuestUser            (gate 1)             :56-63    → components/shared/IsGuestUser.tsx
├─ IsNotHaveSubscribe     (gate 2)             :65-72    → components/shared/isNotHaveSubscribe.tsx
├─ IsEmptyPage            (gate 3)             :74-81    → components/shared/IsEmptyPage.tsx
└─ FocusContext(LIVES_SCREEN)                  :84
   ├─ LiveCategoriesList                       :87-91    components/LiveCategoriesList.tsx:40
   │  └─ LiveCategoryItem × n  (memo)          :167-177  components/LiveCategoryItem.tsx:22
   │     └─ Marquee(active=focused, speed 50)  :104-110
   ├─ LiveChannelsList                         :95-100   components/LiveChannelsList.tsx:35
   │  └─ LiveChannelItem × n   (memo)          :198-210  components/LiveChannelItem.tsx:36
   │     ├─ LiveChannelItemDropdown            :199-209  components/LiveChannelItemDropdown.tsx:24
   │     ├─ LazyImage / MonitorPlay fallback   :222-232
   │     ├─ Badge(index+1)                     :236
   │     └─ Marquee(active=isSelected||focused):238-244
   └─ LiveChannelDetails                       :103-108  components/LiveChannelDetails.tsx:26
      ├─ LiveChannelEmptyState  (no channel)   :67-69    components/LiveChannelEmptyState.tsx:6
      ├─ MinorPlayerInstance                   :75-89    app/player/components/MinorPlayerInstance.tsx:34
      │  └─ VideoPlayer(controls = !isMini)    :130-141
      └─ EpgList                               :94-101   components/EpgList.tsx:25
         ├─ EpgChannelHeader                   :80-87    components/EpgChannelHeader.tsx:24
         │  └─ Button(favourite)               :64-73
         ├─ EpgProgramsList                    :90-97    components/EpgProgramsList.tsx:29
         │  └─ EpgItem × n                     :104-112  components/EpgItem.tsx:27
         └─ EpgDetailsModal                    :100      components/EpgDetailsModal.tsx:26
```

`components/index.ts` (20 L) is the barrel; nothing else in the app imports from `app/lives/`.

### 1.2 Hooks, per component

| Component | Hooks it owns |
|---|---|
| `LivesScreen` | `useAuthStore()` → `isGuest`, `selectedPlaylist` (`:17`); `useAuthSnapshot()` → `subscriptionActive` (`:18`); two `useState`s (`:19-25`); `useFocusable({focusable:false, trackChildren:true, saveLastFocusedChild:true})` (`:35-40`); three `useCallback`s kept stable *specifically* so the memoized row components do not lose memoization when the screen re-renders (`:42-54`, comment at `:42-44`) |
| `LiveCategoriesList` | `useGetLiveCategoriesInfiniteQuery(20, 1)` (`:45-46`); `useInfiniteScroll({threshold: 0.85, rootMargin: '25rem'})` (`:48-54`); `useFocusable({isFocusBoundary:false})` (`:61-64`); `useScreenFocusPolicy({screen:'lives:categories', enter:{type:'firstReady'}, deferToPlayerRestore:true})` (`:66-70`); `usePlatform()` (`:72`); `useFocusWindow` (`:77-82`); `useScrollWindowSync` (`:86-92`) |
| `LiveChannelsList` | `useGetLiveCategoryChannelsInfiniteQuery(selectedCategory?.id?.toString(), 20, 1)` (`:41-42`); same `useInfiniteScroll` (`:44-50`); `useFocusable({focusable:true})` (`:65-69`); `useFocusWindow` (`:76-81`); `useScrollWindowSync` (`:86-92`) — **no `useScreenFocusPolicy`** |
| `LiveChannelItem` | `usePlatform()` (`:47`); `useCacheManager()` (`:48`); `useToggleFavoriteMutation({onSettled: close})` (`:50-52`); `useDeleteWatchProgressMutation({onSettled: close})` (`:53-55`); `useFocusable({focusable:isActive})` (`:86-90`); `usePressAndHoldEnter({holdDuration:500})` (`:92-99`) |
| `LiveChannelDetails` | `useFocusable({focusable:false})` (`:31-35`); `useAuthStore()` (`:37`); `useGetEpgQuery(...)` (`:49-61`); one `useEffect` that force-focuses the mini player 10 ms after the channel changes (`:40-46`) |
| `EpgList` | `useLastFocusStore()` (`:37`); `useEpgPrograms(programs)` (`:40`); `useBase64Decoder` (`:43`); `useChannelFavorite({...})` (`:46-54`); `useFocusable({isFocusBoundary: true, focusable:false})` (`:57-61`) |
| `EpgProgramsList` | `useFocusWindow({windowSize:10, enabled: programs.length > 16, edgeBuffer:2})` (`:39-45`); `useScrollWindowSync` (`:48-54`) |
| `EpgDetailsModal` | `useBase64Decoder ×2` (`:29-30`); `useFocusable({isFocusBoundary:true, trackChildren:true, focusable:false})` (`:32-37`); auto-focus after 50 ms (`:40-46`); a **global `keydown` listener** that turns Up/Down into ±150 px scrolls of the description (`:49-71`) |

### 1.3 Stores — and the one that does not exist

There is **no** `useLivesStore`. The screen's own two `useState`s are the whole model. Everything else it
needs comes from four shared stores:

| Store | Read where | For |
|---|---|---|
| `lib/stores/auth.store.ts` | `Lives.screen.tsx:17`, `LiveChannelDetails.tsx:37` | `isGuest`, `selectedPlaylist` (the EPG credentials) |
| `lib/stores/lastFocus.store.ts` | `EpgList.tsx:37`, `EpgItem.tsx:36` | restore focus after the EPG modal closes |
| `lib/stores/sidebar.store.ts` | `MinorPlayerInstance.tsx:42` | `setHideSidebar(true)` while the player is fullscreen |
| `lib/stores/player.store.ts` | `MinorPlayerInstance.tsx:43` | `hasError` — flips the mini player into an error-hosting container |

Plus the **TanStack query cache itself**, used as a store through `useCacheManager()`
(`lib/cache/useCacheManager.ts:17`) — that is where "is this channel recently watched", "is it
favourited" and "what is its watchId" are answered (§3).

### 1.4 The logic tree, in order of what happens

1. **Mount → three gates** (`Lives.screen.tsx:56-81`, §5). If any fires, nothing below runs.
2. **Categories load** — one infinite query, `perPage 20`, page 1 (`LiveCategoriesList.tsx:45-46`).
   Pages are flattened with `data?.pages.flatMap(p => p.results.data) ?? []` (`:56-59`).
3. **Auto-select the first category** — `useEffect` fires whenever `categories.length > 0 &&
   !selectedCategory` and calls `onCategorySelect({categoryId, id, name})` with `categories[0]`
   (`:94-103`). It does **not** move focus.
4. **Report entry focus** — a second `useEffect` calls
   `enterPolicy.reportReady(LIVES_CATEGORY_ITEM_{categories[0].id}, 0)` (`:105-110`), which the focus
   orchestrator turns into a `requestFocus` (`lib/focus/useScreenFocusPolicy.ts:43-56`), with a 3 s
   fallback (`:110-123`).
5. **Channels load** — the channels query is keyed on `selectedCategory?.id?.toString()`
   (`LiveChannelsList.tsx:42`), `enabled: !!categoryId` (`useGetLiveCategoryChannelsQuery.ts:172`).
   Note it sends the category's **`id`** (our table id), not its provider **`categoryId`**.
6. **Category change resets the channel window** — guarded by `prevCategoryIdRef` so that a *new page
   arriving* (which changes `setWindowFocusedIndex`'s identity) does not yank the user back to the top
   (`LiveChannelsList.tsx:94-104`, comment at `:94-96`).
7. **Channel selection** — `LiveChannelItem`'s short Enter press calls `onSelect(channel)`
   (`:82-84`) → `setSelectedChannel` (`Lives.screen.tsx:52-54`).
8. **Details column reacts** — `LiveChannelDetails` force-focuses `LIVES_MINOR_PLAYER` 10 ms later
   (`:40-46`) and enables the EPG query (`:49-61`).
9. **A late-arriving favourite flag is pushed back up** — `LiveChannelsList.tsx:57-63` watches the
   channel array; if the entry matching `selectedChannel.streamId` now has a different `isFavorite`, it
   calls `onChannelSelect(updated)` to replace the selected channel object. The reverse direction is
   `Lives.screen.tsx:27-33` (`updateChannelFavorite`), which the details column calls after a favourite
   toggle. **These two are a deliberate two-way sync of one boolean across three components** — the port
   needs one source of truth instead.

---

## 2. Every API call

All Zebra-API calls go through `lib/services/axiosClient.tsx`, base `https://staging.zebraiptv.com/api`
(`lib/constants/index.ts:23-27`), `Bearer` token injected. Query-key constants:
`QUERY_KEYS.LIVE_CATEGORIES = ['live-categories']`, `QUERY_KEYS.EPG = ['epg']`
(`lib/constants/index.ts:42-43`).

### 2.1 Categories

```
GET /v1/lives/categories?page={n}&perPage={m}
```
`useGetLiveCategoriesQuery.ts:76-84`. Two hooks exist over the same endpoint; **Live TV uses the
infinite one** (`useGetLiveCategoriesInfiniteQuery`, `:122-153`), called with `perPage = 20`,
`initialPage = 1` (`LiveCategoriesList.tsx:46`). The plain `useQuery` variant (`:106-120`) has **no
mount site** — dead.

Cache key `[ 'live-categories', 'infinite', 20 ]` (`:127`). `staleTime` **1 h**, `gcTime` **24 h**,
`refetchOnMount` / `refetchOnWindowFocus` / `refetchOnReconnect` all **false** (`:147-151`).

Verbatim response shape (`:25-39`):

```ts
{
  status: number
  success: boolean
  message: string
  results: {
    data: Array<{
      id: number
      categoryId: number
      categoryName: string
      channelCount: number
      isRecentlyWatched?: boolean
    }>
    pagination: { page: number; perPage: number; totalItems: number; total: number; hasNext: boolean }
  }
}
```

### 2.2 Channels of a category

```
GET /v1/lives/categories/{categoryId}/channels?page={n}&perPage={m}[&posterSize=][&backdropSize=]
```
`useGetLiveCategoryChannelsQuery.ts:84-96`. Live TV uses the infinite hook (`:150-193`) with
`perPage = 20`, `initialPage = 1`, and **`posterSize` / `backdropSize` left `undefined`**
(`LiveChannelsList.tsx:42`) — so those two params are absent from the wire request but still present in
the cache key (`:158-166`). The plain `useQuery` variant (`:124-140`) again has no mount site — dead.

Cache key `[ 'live-categories', 'channels', categoryId, 'infinite', 20, undefined, undefined ]`
(`:158-166`). `enabled: !!categoryId` (`:172`). Same 1 h / 24 h / no-refetch policy (`:187-191`).

Verbatim response shape (`:14-47`):

```ts
{
  status: number; success: boolean; message: string
  results: {
    data: Array<{
      streamId: number
      name: string
      isPlayable: boolean
      categoryId: string          // note: string here, number on the category object
      poster: string
      image: string
      categoryName: string
      type: 'live'
      posterPath: string
      isFavorite: boolean
      playbackUrl?: string
      streamLink?: string
    }>
    pagination: { page; perPage; totalItems; total; hasNext }
  }
}
```

### 2.3 EPG — straight to the Xtream provider

**Exact action and params** (`lib/services/xtream-code/useGetEpgQuery.ts:79-96`):

```
GET {selectedPlaylist.providerUrl}/player_api.php
    ?username={selectedPlaylist.username}
    &password={selectedPlaylist.password}
    &action=get_short_epg
    &stream_id={channel.streamId}
```

- The URL is built as `` `${url}/player_api.php` `` (`:84`) and the four params are passed as an axios
  `params` object (`:87-92`).
- It uses a **bare `axios`**, not `axiosClient` (`:1, :86`) — no `Bearer`, no base URL, no interceptors.
- There is **no `limit` parameter** — whatever the provider's `get_short_epg` default is, that is what
  arrives. (The shipped tvOS app sends `limit=7`; see §7.2.)
- Credentials come from `useAuthStore().selectedPlaylist` (`LiveChannelDetails.tsx:37, :49-57`), i.e.
  from `GET /v1/me`.

Response (`:29-31`), each element (`:12-24`):

```ts
{ epg_listings: Array<{
    id: string; epg_id: string; title: string;    // title/description are base64
    lang: string; start: string; end: string;     // ISO strings
    description: string; channel_id: string;
    start_timestamp: number; stop_timestamp: number;   // UNIX seconds
    has_archive?: number
}> }
```

Cache key **`['epg', url, username, streamId, password]`** (`:140`) — the provider password is part of
the key. `enabled: !!(username && password && url && streamId)` (`:142`); `staleTime` **5 min**,
`gcTime` **10 min** (`:143-144`); `refetchOnMount` / `-WindowFocus` / `-Reconnect` are **not overridden**,
so they keep TanStack's defaults (`true`) — unlike every other query on this screen. The whole cache is
dehydrated to IndexedDB with no `dehydrateOptions` filter
(`lib/providers/CustomPersistClientProviderIDB.tsx:223-228`), so **the provider password is written to
disk as part of a cache key**. → **Q-8**.

Consumption: `LiveChannelDetails.tsx:64` (`epgData?.epg_listings || []`) → `EpgList` → `useEpgPrograms`
(§2.6).

### 2.4 Favourite toggle

```
POST /v1/favorites/toggle       body: { streamId, type: 'live' }
```
`lib/services/favorites/useToggleFavoriteMutation.ts:42-55`; body type `{streamId?, tmdbId?, type}`
(`:11-15`). Response (`:17-26`): `{status, success, message, results?: {data: {isFavorite: boolean}}}`.

Two call sites on this screen, with **different reconciliation**:

| Site | Behaviour |
|---|---|
| The row dropdown (`LiveChannelItem.tsx:136-144`) | passes `meta: {poster, name, streamId, streamLink}`; no `onSuccess` of its own — only `onSettled: () => handleCloseDropdown()` (`:51`). The **cache** is patched by the mutation's own `onSuccess` (`useToggleFavoriteMutation.ts:67-81` → `CacheManager.toggleFavorite`), which is the *only* thing that updates the row's star |
| The EPG header button (`useChannelFavorite.ts:34-40`) | keeps a local `isFavorite` seeded from the prop and re-synced by an effect (`:28-32`); on success it **reads `response.results?.data?.isFavorite ?? false` back into local state and calls `onFavoriteChange(streamId, newIsFavorite)`** (`:35-39`), which bubbles to `Lives.screen.tsx:27-33` |

Neither site is optimistic, and **neither has an error rollback** — `onError` only `console.error`s
(`useToggleFavoriteMutation.ts:83-86`). The star simply does not move until the response lands.

Cache fan-out on success — `CacheManager.toggleFavorite` (`lib/cache/cache-manager.ts:536-542`) →
`addFavorite`/`removeFavorite`, whose live branches call
`toggleLiveChannelFavorite(qc, streamId, true|false, …)` (`:466-475`, `:530-533`). That function
(`:838-954`):
1. flips `isFavorite` on the channel in **every** `['live-categories','channels', …]` cache, handling
   both infinite and plain shapes (`:844-884`);
2. inserts/removes the channel in the **Favorites category's** channel cache, matched by
   `String(query.queryKey[2]) === '1'` (`:887-950`);
3. adjusts the Favorites category's `channelCount` by ±1 via `updateLiveCategoryCount(qc, '1', ±1,
   'Favorites')` (`:953`), which matches by `String(cat.categoryId) === '1'` (`:288`).

Note step 2 matches on the **query key's category id** and step 3 on the category object's
**`categoryId`** — two different fields both assumed to be `1`. → **Q-6**.

### 2.5 Watch-progress delete ("remove from recently watched")

```
DELETE /v1/watching/{watchId}
```
`lib/watching/watching.api.ts:105-111`, wrapped by
`lib/watching/useDeleteWatchProgressMutation.ts:40-45`, `retry: false` (`:57`). Response
`{status, success, message}` (`:19-23`).

The mutation's own `onSuccess` **skips live entirely** — `if (tmdbId && type && type !== 'live')`
(`:60-62`) — so for a live channel the mutation patches no cache at all. The caller does it instead
(§3.2). `onError` only `console.warn`s (`:65-70`).

### 2.6 "Has more" — lives derives it differently from search, and this is the one to get right

Both live queries use **`pagination.total` as a page count** and ignore `hasNext`:

```ts
getNextPageParam: lastPage => {
  const pagination = lastPage.results?.pagination
  if (!pagination) return undefined
  const currentPage = pagination.page
  const totalPages  = pagination.total          // ← total, not hasNext
  if (totalPages <= 1 || currentPage >= totalPages) return undefined
  return currentPage + 1
}
```
`useGetLiveCategoriesQuery.ts:134-146` and `useGetLiveCategoryChannelsQuery.ts:174-186` — byte-identical.

Every other infinite query in the app uses **`hasNext`**:

| Query | Rule | Site |
|---|---|---|
| Live categories | `total <= 1 \|\| page >= total` → stop | `useGetLiveCategoriesQuery.ts:141-145` |
| Live channels | same | `useGetLiveCategoryChannelsQuery.ts:181-185` |
| **Search collection** | `if (!pagination.hasNext) return undefined; return page + 1` | `useSearchCollectionQuery.ts:96-107` |
| Feed collection items | same as search | `useGetFeedCollectionItemsQuery.ts:120-131` |
| Feed collections | — | `useGetFeedCollectionsQuery.ts:60` |
| Person collection items | — | `useGetPersonCollectionItemsQuery.ts:88` |

This is the concrete instance of **KI-18** (two contradictory `getNextPageParam` rules over the same
`pagination` object). The wire object carries **both** `totalItems` **and** `total`
(`useGetLiveCategoriesQuery.ts:31-37`), and the Kotlin DTO declares the same five fields
(`KOTLIN data/model/LiveTVResponseDto.kt:107-119`). **The shipped tvOS app takes the other branch**:
`LiveTVMapper.kt:25` and `:43` both set `hasMore = pagination.hasNext`, and `totalPages =
pagination.total` is stored but only ever written to cache, never used for a decision. So React and
tvOS can genuinely disagree about whether another page exists. → **Q-1**.

### 2.7 What Live TV does *not* call

No `/v1/lives/watching`. No `/watch-progress`. No `/counts`. No provider `get_live_streams`,
`get_live_categories` or `get_simple_data_table` — the doc-comment at `useGetEpgQuery.ts:83` still names
`get_simple_data_table` but the code sends `get_short_epg` (`:90`).

---

## 3. Recently Watched as a first-class category

### 3.1 What it is

It is a **server-supplied category** carrying `isRecentlyWatched: true`
(`useGetLiveCategoriesQuery.ts:19`), and by convention its ids are `0`. Two facts follow:

- **The React UI never reads `isRecentlyWatched`.** Grep: it is declared on the type (`:19`), written by
  the cache patcher (`cache-manager.ts:264, :307`) and read **nowhere**. The UI identifies the category
  by id instead.
- **The id it compares against differs by call site.** `LiveChannelItem.tsx:57-60` decides a row is
  recently-watched with `selectedCategoryId === 0`, where `selectedCategoryId` is the category's
  **`categoryId`** (passed at `LiveChannelsList.tsx:208`). The cache patcher finds the Recently Watched
  channel caches with `String(query.queryKey[2]) === '0'` (`cache-manager.ts:982, :1053`), where key
  slot 2 is the category's **`id`** (`LiveChannelsList.tsx:42` → `useGetLiveCategoryChannelsQuery.ts:161`).
  Both happen to be `0` for the synthetic category the patcher creates (`cache-manager.ts:302-308`), but
  they are different fields. → **Q-6**.

`LiveChannelItem.tsx:57-60` also short-circuits: if the *selected category* is Recently Watched, **every**
row in it is treated as recently-watched without consulting the cache; otherwise it asks
`cache.isLiveChannelRecentlyWatched(streamId)` (`cache-manager.ts:1108-1118`), which scans the
`continue_watching` feed rows for an item with `type === 'live'` and a matching `streamId`.

### 3.2 The "Remove from Recently Watched" action

Menu item exists only when `isRecentlyWatched` is true, and it is then the **first** button and the
dropdown's autofocus target (`LiveChannelItemDropdown.tsx:41, :107-118`; focus set 100 ms after open,
`:50-55`). Copy: `"Remove from Recently Watched"` with a `Trash` icon (`:115-116`).

The handler, `LiveChannelItem.tsx:145-158`, in order:

```ts
const feedCaches = cache.findLiveWatchId(channel.streamId)   // :147
if (feedCaches) {
  deleteWatchProgressMutation.mutate({
    data: { watchId: feedCaches, tmdbId: 0, type: 'live' }   // :149-155
  })
}
cache.removeContinueWatching(0, 'live', channel.streamId)    // :157
```

**How the `watchId` is resolved** — `CacheManager.findLiveWatchId` (`cache-manager.ts:1120-1135`), two
layers:
1. **`_liveWatchIdMap`**, a module-level `Map<streamId, watchId>` (`:243`). It is written in exactly one
   place — `addLiveRecentlyWatched` (`:976-978`) — from the id the `POST /v1/watching` response returned
   (`lib/stores/watchProgress.store.ts:79-82, :154-155`). It is deleted per-stream by
   `removeLiveRecentlyWatched` (`:1049`) and wholesale by `clearLiveWatchIdMap`, whose only caller is
   `lib/utils/clear-react-query-cache.ts:113`. **It is in-memory only** — a relaunch loses it.
2. Fall back to the `continue_watching` feed rows: the first item with `type === 'live'` and a matching
   `streamId`, returning `item.watchProgress.watchId` (`:1126-1134`).

If both miss, `findLiveWatchId` returns `undefined`, **the DELETE is never sent**, and only the local
cache patch (line `:157`) runs. The row disappears and comes back on the next server fetch. → **Q-3**.

**What caches get patched** — `removeContinueWatching(qc, 0, 'live', streamId)`
(`cache-manager.ts:643-676`):
1. the per-title watch-progress entry is **skipped** for live (`:650-658`);
2. every `continue_watching` feed row is filtered by `removeItemFromFeedPage(old, 0, streamId)`
   (`:661-667`), whose live branch matches on `streamId` and whose non-live branch would match
   `tmdbId !== 0` (`:220-223`) — passing `tmdbId: 0` is safe only because no real item has tmdbId 0;
3. when no `continue_watching` cache exists at all, it falls back to
   `invalidateFeedCollections(qc)` (`:668-670`);
4. `type === 'live' && streamId` → `removeLiveRecentlyWatched(qc, streamId)` (`:673-675`), which
   deletes the `_liveWatchIdMap` entry (`:1049`), filters the channel out of every Recently Watched
   channel cache (`:1051-1076`) and decrements the category count with
   `updateLiveCategoryCount(qc, '0', -1)` (`:1077`).

Note the ordering: `removeContinueWatching` runs **synchronously, before the DELETE resolves**
(`LiveChannelItem.tsx:149-157`), and there is no rollback if the DELETE fails — `onError` only warns
(`useDeleteWatchProgressMutation.ts:65-70`). The dropdown stays open until `onSettled`
(`LiveChannelItem.tsx:53-55, :159`).

### 3.3 The other half — how a channel *gets into* Recently Watched

`CacheManager.addLiveRecentlyWatched` (`cache-manager.ts:960-1046`), called once per playback session
from `watchProgress.store.ts:75-84`:
- enriches sparse payloads by scanning every live channel cache for the streamId
  (`:962-973`, `findLiveChannelInCaches` `:245-257`);
- stores the `watchId` in `_liveWatchIdMap` (`:976-978`);
- **moves an existing entry to the front** of page 0 or **unshifts a new one** (`:1000-1041`),
  defaulting `categoryName` to `'Recently Watched'` and `categoryId` to `'0'` (`:991-992`);
- when it inserts, bumps the count with `updateLiveCategoryCount(qc, '0', +1, 'Recently Watched', true)`
  (`:1039`) — which **creates the category if it is missing** (`:299-321`), `{id: 0, categoryId: 0,
  channelCount: 1, isRecentlyWatched: true}`;
- when no Recently Watched cache exists at all, it invalidates the whole `['live-categories']` prefix so
  the category reappears from the server (`:1042-1045`).

**The Favorites category (`'1'`) is the same pattern** with a different id and no watchId map (§2.4).
Neither category is special-cased anywhere in the *view* layer — both are just rows in the list.

---

## 4. Playing a channel

### 4.1 There is no route push

`app/player-live/LivePlayer.screen.tsx` (42 L) exists and is registered (`lib/routes.tsx:144`), but the
**only** pusher is the *feed's* live card, `components/shared/feed-grid/FeedLiveItem.tsx:123-133`. The
Lives screen never pushes it. Grep for `'player-live'` returns five sites, none of them under
`app/lives/`.

So on Live TV, playback happens **inside the third column**.

### 4.2 The mini player

`LiveChannelDetails.tsx:74-90` mounts `MinorPlayerInstance` in a `max-h-[31.25rem] aspect-video` box,
**keyed by `channel.streamId`** (`:76`) so a channel change remounts the whole player. Params (`:77-87`):

```ts
{
  src: channel?.playbackUrl || channel?.streamLink || '',
  poster: channel.poster,
  details: { title: channel.name, channelLogo: channel.posterPath,
             subtitle: channel.categoryName, isFavorite: channel.isFavorite },
  watchProgressMeta: { type: 'live', streamId: channel.streamId }
}
```

`MinorPlayerInstance` (`app/player/components/MinorPlayerInstance.tsx:34-146`):
- one `isMini` boolean, default `true` (`:39`);
- renders the **same** `VideoPlayer` in both states with `controls={!isMini}` (`:130-132`) — controls
  only exist in fullscreen;
- focus: `useFocusable({focusKey: LIVES_MINOR_PLAYER, isFocusBoundary: !isMini, focusable: isMini})`
  (`:45-54`) — i.e. **fullscreen turns the player into a focus boundary and makes the tile itself
  non-focusable**, so arrows cannot escape;
- when the player store reports an error, the tile keeps `trackChildren`,
  `preferredChildFocusKey: PLAYER_SCREEN.ERROR_MODAL.RETRY`, `saveLastFocusedChild`, `autoRestoreFocus`
  (`:51-54`) and an `onFocus` that re-routes to Retry on the next frame (`:55-63`);
- the focus ring is an **inset box-shadow**, `inset 0 0 1.25rem 0.125rem rgba(255,255,255,0.8)`, faded
  over 100 ms (`:106-117`).

### 4.3 Expanding to fullscreen

Enter (`:64-68`) or click (`:94-97`): `setIsMini(false)` + `setHideSidebar(true)`.
Layout swaps from `w-full h-full aspect-video rounded-2xl` to
`w-screen h-screen absolute inset-0 z-[999999]` (`:101-103`). A two-`requestAnimationFrame` dance
(`:72-82`) drives a **scale 0.3 → 1 spring**, `transform 0.35s cubic-bezier(0.34,1.56,0.64,1)`
(`:118-128`). `setHideSidebar(true)` makes `components/shared/Sidebar.tsx:78` return `null`.

### 4.4 Back

`VideoPlayer`'s `onBack` (`MinorPlayerInstance.tsx:134-140`): `setIsMini(true)`,
`setHideSidebar(false)`, then `SpatialNavigation.setFocus(LIVES_MINOR_PLAYER)` after **10 ms**.
`VideoPlayer` routes Back through `usePlayerEngine`'s `onBack`, which first calls the platform's
`player.fullscreen.off` and marks the store as exiting either way
(`app/player/components/VideoPlayer.tsx:61-88`).

**But the global Back handler is not suppressed on this screen.** `lib/engines/input/useInputHandler.ts`
returns early only for `currentScreen.name === 'player'` (`:56-60`) and `'player-live'` (`:61-65`). On
`lives` it proceeds: `lives` is a root sidebar screen, so Back moves focus to
`SIDEBAR.item('lives')` (`:83-96`) — **while the sidebar is unmounted** by `hideSidebar`. → **Q-4**.

### 4.5 What is reported while playing

The player's watch-progress store treats `'live'` as a special, near-inert case
(`lib/stores/watchProgress.store.ts`):

| Event | Live behaviour |
|---|---|
| `startTracking` | the "flush the previous title" branch is skipped for live (`:171`) |
| `updatePosition` | **returns immediately** (`:189`) — no position is ever recorded |
| `onPlay`, first time only | `_hasInitialSynced = true`, no localStorage write (`:228`), then `doApiSyncAndUpdate(meta, 'Initial')` (`:233`) |
| `onPlay`, later | returns (`:237`) |
| `onPause` | no localStorage (`:252`), returns before the API sync (`:257`) |
| `onSeekEnd` | both branches skip live (`:270, :277`) |
| `onExit` | clears tracking state and **returns without any sync** (`:296-300`) |

So exactly **one** request per playback session, fired on first play:

```
POST /v1/watching    body: { type: 'live', streamId, extension }
```
`lib/watching/watching.api.ts:20-30` (`extension` from `extractExtension(meta.videoUrl)`, `:5-18`;
`buildWatchingApiPayload` returns `null` and the POST is skipped when `streamId` is falsy, `:28`).
Response id → `updateCacheAfterSync` → `CacheManager.addLiveRecentlyWatched({streamId, watchId})`
(`watchProgress.store.ts:75-84, :148-158`). §3.3.

`lib/watching/subtitle-prefs.ts:39` also bails on live.

### 4.6 The standalone live-player route, for completeness

`app/player-live/LivePlayer.screen.tsx:23-40` reads `{streamId, title, poster, videoUrl}` from route
params, resolves `isFavorite` from the cache with `isLiveChannelFavorited(Number(streamId)) ?? false`
(`:21-22`), and renders a full `VideoPlayer` with `controls`, `watchProgressMeta: {type:'live',
streamId}` and `onBack: () => back()`. It is the *feed's* live path, not Live TV's, but S6 should know
it exists because the tvOS app routes Search's live results through the same player (§9).

---

## 5. Screen states

### 5.1 The three gates, in order

All three are **early returns** at the top of `LivesScreen`, evaluated before any query mounts
(`Lives.screen.tsx:56-81`) — so a guest makes **zero** network calls on this screen.

| # | Condition | Renders | Copy | Button | Button action |
|---|---|---|---|---|---|
| 1 | `isGuest` (`:56`) | `IsGuestUser` | title `"No channels available yet"`, description `"login and Add a playlist to unlock live channels and content."` (`:59-60`, note the lowercase `login`) | `"Login"` (`IsGuestUser.tsx:73`) | opens `LoginModal` (`:26-28`); on success `replace({name:'playlists'})` (`:30-33`) |
| 2 | `!subscriptionActive` (`:65`) | `IsNotHaveSubscribe` | title `"Your subscription has ended"`, description `"Choose a plan to continue watching live channels and content."` (`:68-69`) | `"Renew Plan"` (`isNotHaveSubscribe.tsx:57`) | `setIsSubscriptionEndModalOpen(true)` (`:24-26`) |
| 3 | `!selectedPlaylist` (`:74`) | `IsEmptyPage` | title `"No channels available yet"`, description `"Add or renew a playlist to start watching again"` (`:77-78`) | `"Manage Playlists"` (`IsEmptyPage.tsx:49`) | `replace({name:'playlists'})` (`:24-27`) |

`subscriptionActive` comes from `useAuthSnapshot()` (`Lives.screen.tsx:18`) — the normalized snapshot
already ported in T1.3, deliberately not a raw status check so trial users are not misclassified.

Each gate autofocuses its own button: gate 1 after **100 ms** (`IsGuestUser.tsx:54-58`), gate 2 after
**100 ms** (`isNotHaveSubscribe.tsx:38-42`), gate 3 **synchronously in an effect, no delay**
(`IsEmptyPage.tsx:29-33`).

### 5.2 Per-region loading / error / empty

| Region | Loading | Error | Empty |
|---|---|---|---|
| **Categories** | 12 rows of `h-4` shimmer bar + `w-8 h-4` shimmer pill, `space-y-6 p-4` (`LiveCategoriesList.tsx:120-131`) | centred `"Failed to load categories"` at `text-white/60`, **no retry, no Back affordance** (`:133-141`) | not handled — an empty array renders an empty scroller |
| **Categories, next page** | one `h-12` pulsing `bg-white/5` bar under the list (`:185-189`) | none | — |
| **Channels** | 12 rows: a `w-36 h-20` grey box with a `MonitorPlay` glyph + an `h-8 w-8` pill + a full-width `h-8` bar (`LiveChannelsList.tsx:114-131`). **The same branch also covers "no category selected yet"** — the condition is `isLoading \|\| !selectedCategory?.id?.toString()` (`:114`) | centred `"Failed to load channels"` (`:133-141`) | a **fake focusable row** — a real `LiveChannelItem` built from a synthetic channel `{streamId: 0, name: 'No channel available', isPlayable: false, isFavorite: false, …}` with `isActive: false` (`:143-170`). `isActive:false` makes it non-focusable (`LiveChannelItem.tsx:88`) and renders `'...'` instead of the index badge (`:236`) |
| **Channels, next page** | one `h-16` pulsing bar (`:218-222`) | none | — |
| **Details, no channel** | — | — | `LiveChannelEmptyState` (`LiveChannelDetails.tsx:67-69`): a `MonitorPlay` + `"No Channel Selected"` inside a `bg-white/10` 16:9 box, then `"NO CHANNEL SELECTED"` and `"Recent Watched Channels"` (`LiveChannelEmptyState.tsx:10-19`) |
| **EPG list** | header `"Now Playing"` + 4 shimmer bars `h-16`, the first with `mb-5` (`EpgProgramsList.tsx:64-81`) | none | never reached — `useEpgPrograms` substitutes dummies (§5.3), so `programs.length > 0` is always true and the `"No programs available"` copy at `:115-119` is **unreachable** |
| **EPG description** | — | — | `"No EPG available"` in bold when the decoded description is empty (`EpgChannelHeader.tsx:82-84`) |
| **Mini player** | the player's own | the player store's error overlay, hosted by the tile (`MinorPlayerInstance.tsx:43, :51-54, :84-88`) | — |

### 5.3 The dummy-programme substitution

`app/lives/hooks/useEpgPrograms.ts:24-31`: when `programs.length === 0`, `sortedPrograms` becomes
`generateDummyPrograms()` (`:91-121`) — **4 entries**, one per hour starting at the top of the current
hour, `title: btoa('EPG not available')`, empty description, ids `dummy-0…3`. They are rendered as real
rows but `EpgProgramsList` passes `isEnabled={hasPrograms}` (`:109`) where `hasPrograms` is the *raw*
`programs.length > 0` (`EpgList.tsx:96`), so `EpgItem`'s `useFocusable({focusable: isEnabled})`
(`EpgItem.tsx:40-42`) makes them **unfocusable**.

---

## 6. Focus behaviour

### 6.1 Focus keys

`lib/constants/focus-keys.ts:265-286`:

```
LIVES_SCREEN.ROOT                      'LIVES_SCREEN'
LIVES_SCREEN.SELECT_PLAYLIST_BUTTON    'LIVES_SELECT_PLAYLIST_BUTTON'   ← declared, never assigned
LIVES_SCREEN.CATEGORIES.ROOT           'LIVES_CATEGORIES'
LIVES_SCREEN.CATEGORIES.item(id)       `LIVES_CATEGORY_ITEM_${id}`
LIVES_SCREEN.CHANNELS.ROOT             'LIVES_CHANNELS'
LIVES_SCREEN.CHANNELS.item(id)         `LIVES_CHANNEL_ITEM_${id}`
LIVES_SCREEN.DETAILS.ROOT              'LIVES_DETAILS'
LIVES_SCREEN.DETAILS.item(id)          `LIVES_DETAIL_ITEM_${id}`        ← declared, never assigned
LIVES_SCREEN.EPG_MODAL.ROOT            'LIVES_EPG_MODAL'
LIVES_SCREEN.EPG_MODAL.OKAY            'LIVES_EPG_MODAL_OKAY'
LIVES_SCREEN.MINOR_PLAYER              'LIVES_MINOR_PLAYER'
```

EPG rows are **not** in this table — they are `` `${focusKey}-item-${index}` `` where `focusKey` is
`LIVES_DETAILS-epg-list` (`EpgProgramsList.tsx:108`, `LiveChannelDetails.tsx:99`), and the EPG favourite
button is `` `${focusKey}-add-to-favorites` `` (`EpgChannelHeader.tsx:67`). Dropdown keys are
`live-channel-dropdown-{streamId}{-recently-watched|-favorite|-cancel}`
(`LiveChannelItemDropdown.tsx:35-38`).

### 6.2 Entry focus

Only the **categories** column declares a policy:
`useScreenFocusPolicy({screen: 'lives:categories', enter: {type: 'firstReady'},
deferToPlayerRestore: true})` (`LiveCategoriesList.tsx:66-70`). It resolves when `reportReady` is called
with the first category's key at row index 0 (`:105-110`), i.e. as soon as the first page lands; the
orchestrator then issues `requestFocus({reason: 'screen-enter'})`
(`lib/focus/useScreenFocusPolicy.ts:43-56`), with a 3 s fallback that focuses the lowest-index ready row
(`:110-123`). While loading, the shimmer branch returns before any focusable exists (`:120-131`), so
focus stays wherever it was — the sidebar.

The channels and details columns declare **no** entry policy. Focus reaches them only by arrow, or
programmatically: `LiveChannelDetails.tsx:40-46` force-focuses `LIVES_MINOR_PLAYER` **10 ms** after
`channel` changes, which is what makes selecting a channel jump to the player.

### 6.3 Moving between the three columns

There is **no explicit right/left wiring between columns**. Only two `onArrowPress` handlers exist on the
whole screen, both on the category row (`LiveCategoryItem.tsx:69-78`):

```ts
if (direction === 'left') { SpatialNavigation.setFocus(SIDEBAR.item('lives')); return false }
if (direction === 'right' && category.channelCount === 0) { return false }
return true
```

- **Left from a category → the sidebar's `lives` item**, and `return false` blocks the default move
  (`:70-73`). This is the only Left handler on the screen.
- **Right from a category with `channelCount === 0` is blocked** (`:74-76`) — the guard is the *count on
  the category object*, not the loaded channel list.
- Everything else — right into channels, right into the details column, left back out of them — is
  **plain norigin geometry**. `LiveChannelItem` has no `onArrowPress` at all (`:86-90`), and
  `LiveChannelDetails`'s container is `focusable: false` (`:31-35`).

**The EPG list is a focus boundary.** `EpgList` wraps the channel header (including its favourite
button) *and* the programme rows in `useFocusable({focusKey, isFocusBoundary: true, focusable: false})`
(`EpgList.tsx:57-61, :78-101`). The mini player sits **outside** it (`LiveChannelDetails.tsx:74-90`).
norigin's boundary blocks focus from *leaving* the container, so once the user arrows down from the mini
player into the EPG, no arrow returns them to it. → **Q-5**.

`Lives.screen.tsx:35-40` sets `saveLastFocusedChild: true` on the screen root, so returning to Live TV
from another sidebar screen restores the last focused element.

### 6.4 The sticky selected item

Both lists keep the *selected* row pinned so it stays visible while the user scrolls:

- **Category**: `sticky top-0 -bottom-3 z-10 bg-gray-800` on the row itself when `isSelected`
  (`LiveCategoryItem.tsx:88`), i.e. it sticks to the top *and* the bottom of the scroller and never
  leaves the viewport.
- **Channel**: the same trick one level up, on the wrapper — `sticky top-0 -bottom-4 z-10`
  (`LiveChannelItem.tsx:182-185`) — with `bg-gray-800` on the inner container (`:187-195`).
- Focus wins over selection in both: `focused` forces `!bg-white text-black`
  (`LiveCategoryItem.tsx:89`, `LiveChannelItem.tsx:191`) and adds a `ring-2 ring-white/30` inset outline
  (`LiveCategoryItem.tsx:120-122`, `LiveChannelItem.tsx:261-263`).
- Sticky rows are **exempt from unmounting** by the render window (§6.5).
- The **EPG list has no sticky item**; the currently-playing programme is only styled
  (`mb-5 bg-white/20 border-2 border-white/30`, `EpgItem.tsx:70`) plus a 4×4 red dot
  (`:83-85`).

Scroll-into-view is per-row and manual: each row's `onFocus` measures itself against the scroll
container and calls `element.scrollIntoView({behavior:'smooth', block:'center'})` **only when it is
actually out of view** (`LiveCategoryItem.tsx:38-54`, `LiveChannelItem.tsx:69-80`). EPG rows use the
shared `scrollIntoView(node, layout)` helper instead (`EpgItem.tsx:43-48`).

### 6.5 Render windowing — both lists, and the third

All three lists mount only a window of rows around the focused index. The shared machinery is
`useFocusWindow`, which is `useHorizontalWindow` re-exported (`lib/hooks/useFocusWindow.ts:5-8`, doc
comment `:1-4`: *"Index window for long focusable lists (Lives categories/channels/EPG). … only index
coverage matters."*).

`computeWindowBounds(focused, total, windowSize, enabled)` returns
`[max(0, f - windowSize), min(total, f + windowSize + 1))`
(`lib/hooks/useHorizontalWindow.ts:69-81`), and `isInWindow` widens that by `edgeBuffer` on both sides
(`:122-136`), reading a **ref** rather than state so an edge hand-off sees the new index before the
re-render (`:126-131`).

| List | `windowSize` | Enabled when | `edgeBuffer` | Rows mounted (TV) | Placeholder height |
|---|---|---|---|---|---|
| Categories | **12 desktop / 8 TV** (`LiveCategoriesList.tsx:17-18, :73`) | `categories.length > 20` (`:76`) | 2 (`:81`) | ≤ **21** | `ITEM_ESTIMATE_PX = 76` (64 box + 12 `mb-3`, `:19-20`) |
| Channels | **12 desktop / 8 TV** (`LiveChannelsList.tsx:18-19, :72`) | `channels.length > 20` (`:75`) | 2 (`:80`) | ≤ **21** | `ITEM_ESTIMATE_PX = 104`, plus a `mb-8` class on the placeholder so total scroll height is stable (`:20, :188-195`) |
| EPG programmes | **10** (`EpgProgramsList.tsx:10`) | `programs.length > 16` (`:39`) | 2 (`:44`) | ≤ **25** | `ITEM_ESTIMATE_PX = 64` (box only — the `space-y-2` container supplies the gap to placeholders too, comment `:11-13`) |

**Why the two sizes.** The comment is identical at the top of both list files
(`LiveCategoriesList.tsx:15-16`, `LiveChannelsList.tsx:16-17`):

> *"Smaller render window on TV platforms (webOS/Tizen/Android) — fewer concurrently-mounted
> focusables/observers on weaker CPUs/GPUs."*

`isDesktop` comes from `usePlatform()` (`LiveCategoriesList.tsx:72`, `LiveChannelsList.tsx:71`). Per
ground rule 3 this is a **webOS performance workaround**, not a design decision — the tvOS port should
not copy the 8/12 split. The *concept* (don't mount 900 focusables) is still real, but `LazyVStack`
already does it. → recorded as a declared deviation, not a question.

**The exemptions matter more than the window.** Both lists keep two extra rows mounted:

```ts
if (!isInWindow(index) && focusedIndex !== index && !isSelectedCategory) → placeholder
```
`LiveCategoriesList.tsx:157`; the channel version adds `!isSelectedChannel`
(`LiveChannelsList.tsx:186`). That is what lets the **sticky selected row** (§6.4) keep rendering while
the user scrolls hundreds of rows away. The EPG list has **no** selected-row exemption
(`EpgProgramsList.tsx:94`).

**`useScrollWindowSync`** (`lib/hooks/useScrollWindowSync.ts:26-61`) exists because focus events only
move the window on remote input; a mouse-wheel scroll would otherwise fill the viewport with
placeholders (comment `:14-24`). It maps `scrollTop + clientHeight/2` to an index using a fixed
`rowAdvancePx` — **76** for categories (`LiveCategoriesList.tsx:88`), **136** for channels (104 + `mb-8`
32, `LiveChannelsList.tsx:21, :88`), **72** for EPG (64 + `space-y-2` 8, `EpgProgramsList.tsx:15, :50`) —
rAF-throttled and skipping unchanged indices (`:43-53`). **This is mouse-only machinery; tvOS does not
need it.**

**Infinite scroll** is a separate mechanism: `useInfiniteScroll({threshold: 0.85, rootMargin: '25rem'})`
on both lists (`LiveCategoriesList.tsx:48-54`, `LiveChannelsList.tsx:44-50`). It prefers an
`IntersectionObserver` on a hidden 4 px trigger div rendered only while `hasNextPage`
(`lib/hooks/useInfiniteScroll.ts:45-73`, `LiveCategoriesList.tsx:181-183`), and falls back to a
100 ms-throttled scroll listener for Chrome 53/webOS 4 that fires at 85 % or within 300 px of the bottom
(`useInfiniteScroll.ts:75-133`). The EPG list is **not** paginated.

### 6.6 The row dropdown

`usePressAndHoldEnter({focused, focusKey, onShortPress, holdDuration: 500, enabled: true})`
(`LiveChannelItem.tsx:92-99`): a short Enter selects the channel, a 500 ms hold opens the dropdown. A
module-level `_activeDropdownClose` guarantees **one open dropdown at a time across all rows**
(`:21, :110-117`), cleaned up on unmount (`:120-126`). The dropdown is
`isFocusBoundary: true, trackChildren: true, focusable: false` (`LiveChannelItemDropdown.tsx:43-48`),
autofocuses its first button after 100 ms (`:50-55`), installs its **own capture-phase Back handler**
for `Backspace` / `Escape` / `GoBack` / `XF86Back` / keyCode 10009 / 461 (`:57-78`), and closes on
outside click after a 50 ms arm delay (`:81-97`). Closing refocuses the row after 100 ms
(`LiveChannelItem.tsx:107`).

Items, in order (`LiveChannelItemDropdown.tsx:106-146`): **Remove from Recently Watched** (conditional,
§3.2), **Add to Favorites / Remove from Favorites** with `Star`/`X` icons (`:120-135`), **Cancel**
(`:137-145`). Both action buttons show a spinner while their mutation is pending (`:112, :124`).

### 6.7 The EPG modal

`EpgDetailsModal` (`components/EpgDetailsModal.tsx:26-151`) is a fixed overlay, autofocuses
`LIVES_EPG_MODAL_OKAY` after **50 ms** (`:40-46`), and hijacks the global `keydown` so Up/Down scroll the
description by ±150 px instead of moving focus (`:49-71`). Its single button reads **`"Close"`**
(`:144`) and is wrapped in an `isFocusBoundary` container (`:32-37, :133-146`). Closing restores
`useLastFocusStore.lastFocusKey` (`EpgList.tsx:69-75`), which `EpgItem` writes on click (`:56`).

It does **not** call `useModalBackButton` — grep shows six users, none of them here — so Back with the
modal open falls to the global handler and moves focus to the sidebar while the modal stays up
(`lib/engines/input/useInputHandler.ts:83-96`). → **Q-4**.

### 6.8 What "current programme" means in React — and it is not what it looks like

`app/lives/hooks/useEpgPrograms.ts:34-37`:

```ts
const currentProgram = useMemo(() => {
  const now = new Date().getTime()
  return sortedPrograms.find(program => program.start_timestamp <= now) || sortedPrograms[0]
}, [sortedPrograms])
```

Two independent defects stack here:

1. **`.find` on an ascending list returns the *first* match, not the last.** `sortedPrograms` is sorted
   ascending by `start_timestamp` (`:30`), so even with a correct comparison this returns the
   **earliest** programme that has started, not the latest.
2. **The units do not match.** `new Date().getTime()` is **milliseconds**; `start_timestamp` is
   **seconds** (`useGetEpgQuery.ts:21`). So the predicate is true for every programme in any plausible
   EPG window.

Net effect: **`currentProgram === sortedPrograms[0]`, always.** The red "live" dot
(`EpgItem.tsx:83-85`, driven by `program.id === currentProgram?.id`, `EpgProgramsList.tsx:107`) and the
`EpgChannelHeader` description (`EpgList.tsx:43`, `EpgChannelHeader.tsx:82-84`) therefore always point at
the earliest programme the provider returned.

The sibling `programProgress` in the same file gets it right —
`Math.floor(new Date().getTime() / 1000)` (`:70`) — which is what makes this readable as a slip rather
than a convention. → **Q-2**. (This is the honest version of "React takes the last programme that has
started": that is the apparent *intent*, and it is not what the code does. See §8, claim 3.)

---

## 7. The Swift side, honestly

Paths relative to `ZebraIPTV/appleApp/appleApp-tvOS/`.

`LiveTVPageView.swift` is **2239 lines** and contains eight types: five `ButtonStyle`s (`:12, :35, :59,
:79, :104`), `ColumnDivider` (`:130`), `ScrollingLabelView` (`:174`), the screen (`:301`),
`CategoryListPanel` (`:1335`), `ChannelListPanel` (`:1467`), `CategoryRowLabel` (`:1688`),
`ChannelRowLabel` (`:1709`), `DetailPanel` (`:1780`), `NoFocusEffectButtonStyle` (`:2203`) and the two
EPG wire models `EPGEntry` / `EPGResponse` (`:2210, :2231`). It is wired at
`Views/Navigation/SidebarNavigationView.swift:626-627`, over a single
`@StateObject LiveTVViewModelWrapper` held by the sidebar (`:14`).

### 7.1 What is already right — preserve verbatim

1. **The three-column layout is React's, and the paddings match.**
   `HStack(alignment:.top, spacing:0) { categoryPanel; categoryDivider; channelsPanel; channelDivider;
   detailPanel }` (`:511-517`), `.padding(.leading, 100) .padding(.trailing, 64) .padding(.top, 64)`
   (`:518-520`) against React's `pt-16` = 64 px (`Lives.screen.tsx:85`). Column widths 460 / 560 / 720
   (`:885, :956, :1811`) vs React's 384 / 588.8 / 768 — different, but tvOS is the visual reference
   under ground rule 4 and Figma agrees with tvOS.
2. **`ColumnDivider` (`:130-151`) is a genuinely good idea that React does not have.** It is the 1 pt
   `white.opacity(0.08)` rule *and* a focusable gateway: `prefersDefaultFocus` makes tvOS route
   cross-column moves onto it, `onChange(of: isFocused)` fires `onFocused()`, and the handler redirects
   to the correct row based on `activeColumn` (`:988-1027`). The doc comment explains why
   (`:126-129`): without it, focus lands on a random visible row and then jumps, producing a visible
   flash. **Keep this construction.** It is the tvOS answer to norigin's per-item `onArrowPress`, and it
   is why this screen navigates cleanly with a touchpad remote.
3. **The single stable player layer.** `playerLayer` is a computed `var` that appears **exactly once**
   in the tree regardless of fullscreen state; only its frame and corner radius animate
   (`:534-537, :548-564`), using a `frame(globalRect:containerBounds:)` helper (`:157-164`) and the
   measured tile frame (`:1844`). That is the correct way to do React's in-place expand without
   remounting VLC, and re-deriving it would cost a day.
4. **Metadata-only updates do not restart playback.** `onChange(of: viewModel.selectedChannel)` guards
   the reset on `newChannel.streamId != oldChannel?.streamId` (`:484-490`), with a comment stating
   exactly why (`:477-483`). Without it a favourite toggle would flash the spinner.
5. **Sticky selected row, done as an overlay rather than CSS `sticky`.** `CategoryListPanel` and
   `ChannelListPanel` render a floating copy of the selected row over a background-to-transparent
   gradient at the top or bottom edge (`:1387-1420`, `:1606-1641`), shown only when the selected index
   is more than `stickyThresholdRows` away from the focused one — **7** for categories (`:1350`), **5**
   for channels (`:1482`) — and animated `.easeInOut(0.2)` (`:1446-1461, :1668-1681`). This reads better
   than React's `sticky top-0 -bottom-3` and it also feeds `selectedCategoryIsOffScreen`, which the
   left-arrow handler uses to decide whether to land on the selected or the last-focused category
   (`:963-966, :994-998`).
6. **Skeletons.** Categories 16 × 64 pt (`:825-841`), channels 16 × 112 pt (`:845-861`), both with
   `.shimmer()` and the real row metrics — better than React's 12 fixed bars.
7. **The empty-channel placeholder row** (`:1499-1559`) reproduces React's fake-row idea
   (`LiveChannelsList.tsx:143-170`) including the `#...` badge, and is focusable so the column is never
   a dead end.
8. **The fullscreen control strip** (`:585-773`): EPG title at 48 pt bold with a start–progress–stop row
   (`:659-695`), a favourite `PlayerMetaButton` (`:698-728`), the Player's own `VLCSeekBar` (`:731-758`),
   a `"LIVE"` badge (`:761-773`), a 7 s auto-hide (`:1103-1115`) and reveal-on-any-input (`:599-600,
   :622, :1117-1125`). React has no equivalent — the fullscreen mini player just shows the standard
   `VideoPlayer` controls.
9. **`ScrollingLabelView`** (`:174-296`) is the Marquee: dual-text loop, 30 pt/s, gap = 10 % of text
   width, and a four-stop fade mask at both edges (`:272-295`). Only active when truncated **and**
   `isActive` — which is `isSelected && isFocused` for channel rows (`:1754`) and
   `isCurrentlyPlaying` for EPG rows (`:2150`). React's `Marquee` is `active={focused}` for categories
   (`LiveCategoryItem.tsx:105`) and `active={isSelected || focused}` for channels
   (`LiveChannelItem.tsx:239`). The gating-on-focus rule is deliberate design (`skills/react-quirk-triage.md`).
10. **Kotlin's Recently Watched merge** (`KOTLIN viewmodel/LiveTVViewModel.kt:658-741`) is real work
    with no React counterpart: it merges the local continue-watching rows with a fresh API page, keeps
    local-only streams, enriches matches from the API while **preserving the local `watchId` /
    `playbackUrl` / `watchTime`** (`:686-698`), appends API-only streams, and recomputes the category
    count in three places (`:369-383, :446-464, :610-652`). It also has an offline path: if the network
    fails and the category is Recently Watched, it renders from the continue-watching cache instead of
    erroring (`:316-345`). Whatever S6 does, this behaviour must survive.
11. **`forceRefresh` for Recently Watched.** `LiveTVRepositoryImpl.getChannels` serves page 1 from disk
    cache unless `forceRefresh` (`data/repository/LiveTVRepositoryImpl.kt:46-52`), and every Recently
    Watched fetch passes `forceRefresh = category.isRecentlyWatched`
    (`viewmodel/LiveTVViewModel.kt:173, :314`). Correct — a merged, cache-only list must never be reused.

### 7.2 What diverges from React

| # | Subject | React | tvOS |
|---|---|---|---|
| D-1 | **"Has more"** | `total` treated as a page count (`useGetLiveCategoriesQuery.ts:141-145`) | `hasNext` (`KOTLIN data/model/LiveTVMapper.kt:25, :43`) |
| D-2 | **Watch reporting** | `POST /v1/watching` `{type:'live', streamId, extension}` once on first play (`lib/watching/watching.api.ts:27-30`, `watchProgress.store.ts:233`) | `POST /api/v1/lives/watching` `{streamId}` (`KOTLIN data/config/LiveTVApi.kt:29, :145-168`), fired from `onChange(of: isPlayerActive)` (`LiveTVPageView.swift:496-500`). **A different endpoint and a different body** |
| D-3 | **Recently Watched identity** | `categoryId === 0` (`LiveChannelItem.tsx:58`) / query-key id `'0'` (`cache-manager.ts:982`) | the server flag `isRecentlyWatched` (`KOTLIN viewmodel/LiveTVViewModel.kt:173, :314, :366`) — arguably better, and it is the field React declares but never reads |
| D-4 | **Favorites category identity** | id `'1'` (`cache-manager.ts:889, :953`) | `categoryName.lowercase().contains("favorite")` (`KOTLIN viewmodel/LiveTVViewModel.kt:876, :883, :897`) — the same **display-name substring** class of bug as **KI-40** |
| D-5 | **EPG trigger** | a query enabled on `channel?.streamId` — refires whenever the selected channel changes, including a re-render (`LiveChannelDetails.tsx:49-61`) | only from the channel row's tap handler (`LiveTVPageView.swift:950`), with a comment explaining that the `onChange` path is unreliable under the polling wrapper (`:946-949`) |
| D-6 | **EPG request** | no `limit` param (`useGetEpgQuery.ts:87-92`) | `limit=7` (`LiveTVPageView.swift:1135, :1146`) |
| D-7 | **EPG cache** | 5 min stale / 10 min gc, persisted (`useGetEpgQuery.ts:143-144`) | **none** — a raw `URLSession.shared.dataTask` per tap (`LiveTVPageView.swift:1152-1163`) |
| D-8 | **EPG sort** | ascending by `start_timestamp` (`useEpgPrograms.ts:30`) | **unsorted** — `epgEntries = epgResponse.epgListings` (`LiveTVPageView.swift:1160`) |
| D-9 | **"Current" programme** | `sortedPrograms[0]`, always (§6.8) | `now ∈ [start, stop]` (`LiveTVPageView.swift:1166-1175` fullscreen, `:1984-1991` detail panel), re-evaluated every 10 s by a `Timer.publish` into `epgCurrentTime` (`:501-503`) |
| D-10 | **Empty-EPG dummies** | 4 hourly entries, title `btoa('EPG not available')`, non-focusable (`useEpgPrograms.ts:91-121`, `EpgProgramsList.tsx:109`) | 4 hourly entries, title plain `"EPG Not Available"`, `.disabled(true).allowsHitTesting(false)` (`LiveTVPageView.swift:2043-2061, :2067-2072`). Plain text survives because `decodeBase64` returns its input on failure (`:2188-2192`) |
| D-11 | **Row context menu** | press-and-hold 500 ms → a custom card with **three** items including *Remove from Recently Watched* (`LiveChannelItem.tsx:92-99`, `LiveChannelItemDropdown.tsx:106-146`) | the **system** `Menu` with a `primaryAction` (`LiveTVPageView.swift:1570-1584`) offering only *Add/Remove from Favorites* and *Cancel* (`:913-921`). **There is no way to remove a live channel from Recently Watched anywhere in the tvOS app** |
| D-12 | **Favourite reconciliation** | the EPG header reads `results.data.isFavorite` back into local state (`useChannelFavorite.ts:35-39`); the row waits for the cache patch and is never optimistic | optimistic local flip, no direct read-back (§8, claim 5) |
| D-13 | **Left from a category** | `SpatialNavigation.setFocus(SIDEBAR.item('lives'))`, `return false` (`LiveCategoryItem.tsx:70-73`) | `expandSidebar()` then `isSidebarFocused = true` after **50 ms** (`LiveTVPageView.swift:886-895`) |
| D-14 | **Right from a category** | blocked when `category.channelCount === 0` (`LiveCategoryItem.tsx:74-76`) | blocked when `channels.isEmpty \|\| isLoadingChannels` (`LiveTVPageView.swift:897`) — the loaded list, not the advertised count |
| D-15 | **EPG focus containment** | `isFocusBoundary: true` around header + rows (`EpgList.tsx:57-61`) | no boundary; every EPG row has `.onMoveCommand(.left) → navigateLeft()` (`:2115-2127`) and the first row's Up returns to the favourite button (`:2118-2123`). **tvOS is right and React is a trap** (§10, Q-5) |
| D-16 | **Entry focus** | `firstReady` on the first category (`LiveCategoriesList.tsx:66-70, :105-110`) | `CategoryListPanel.onAppear` + **150 ms** `asyncAfter` focuses the first category, explicitly *without* selecting it (`:1431-1442`) |
| D-17 | **Categories cache** | TanStack, 1 h stale / 24 h gc, no refetch (`useGetLiveCategoriesQuery.ts:147-151`) | disk cache via `OfflineCacheManager`, keys `livetv_categories_v1` and `livetv_channels_{id}_v1` (`KOTLIN data/local/LiveTVLocalDataSource.kt:65-69`), with a session flag `LiveTVSessionSync` that forces one API hit per app session (`KOTLIN viewmodel/LiveTVViewModel.kt:44-49, :102-108`) |
| D-18 | **Pagination trigger** | `IntersectionObserver` on a hidden trigger, `rootMargin: 25rem` (`useInfiniteScroll.ts:45-62`) | `.onAppear` on any row with `idx >= count - 3` (`LiveTVPageView.swift:1372-1375, :1581-1584, :1590-1593`) |
| D-19 | **Windowing** | explicit index windows, 8/12 + edgeBuffer 2 (§6.5) | `LazyVStack` (`:1361, :1564`) — the platform's own laziness. Correct for tvOS; no port needed |
| D-20 | **Mini-player focus after channel change** | 10 ms (`LiveChannelDetails.tsx:42-44`) | synchronous `isDetailPlayerFocused = true` inside `onSelect` (`:945`) |
| D-21 | **Channel poster** | `channel.poster` in the row, `channel.posterPath` as the player's `channelLogo` (`LiveChannelItem.tsx:230`, `LiveChannelDetails.tsx:82`) | `channel.poster` everywhere (`:1727, :641, :1919`). `posterPath` is not on the Kotlin model at all (`KOTLIN data/model/LiveTVResponseDto.kt:71-102`) |
| D-22 | **Gates** | three (§5.1) | **one** — `authGate.isAuthenticated` → `GuestLoginView` (`:373-393, :1209-1214`). No subscription gate, no no-playlist gate (§7.3) |

### 7.3 What is outright broken

| # | Defect | Evidence |
|---|---|---|
| **B-1** | **`Views/LiveTV/LiveTVContentView.swift` contains literal source corruption.** Line 137 reads `HStack(spaOSearchableList.swift` and line 138 continues `cing: 16) {` — a filename was pasted into the middle of the `spacing:` label. It compiles only because the file has **zero** references in `project.pbxproj` (verified by grep: 0 hits for `LiveTVContentView.swift`, against 6 each for every live file that *is* in the target). It also calls `LiveTVChannelDetail(channel:)` (`:174`), a type whose file is empty (see B-2) | `Views/LiveTV/LiveTVContentView.swift:137-138`, `:174` |
| **B-2** | **`Components/LiveTVChannelDetail.swift` is 8 lines of nothing** — two imports and blank lines, no declaration — yet it is compiled into the target (6 pbxproj refs) | `Views/LiveTVChannels/Components/LiveTVChannelDetail.swift:1-9` |
| **B-3** | **Three more files under `Views/LiveTVChannels/` are reachable only from the dead file.** `LiveTVCategoryList` (81 L) is referenced at `LiveTVContentView.swift:140` and nowhere else. `LiveTVChannelGrid` (215 L) — the *view* — at `:163` and nowhere else; only its `static let placeholderChannelId` escapes (§11). `LiveTVChannelDetail` at `:174`. All three are in the build | grep over `appleApp-tvOS/**/*.swift` |
| **B-4** | **`ViewModels/LiveTVState.swift` and `Models/LiveTVModels.swift` are dead.** The local `LiveTVState` `ObservableObject` (40 L) is never instantiated — grep for `LiveTVState()` returns nothing; every `LiveTVState` reference in the app is `Shared.LiveTVState`. `LiveTVModels.swift` declares `struct LiveTVCategory {id: String; name: String}` (10 L) which is never constructed and shadows nothing useful | `Views/LiveTVChannels/ViewModels/LiveTVState.swift:7`, `Views/LiveTVChannels/Models/LiveTVModels.swift:7-10` |
| **B-5** | **The EPG modal's only button navigates to the Account screen.** `CustomButton(style:.normal, action: { navigationViewModel.selectItem(.account) }, title: "Cancel", …)`. `dismissEPGModal()` (`:1314-1324`) exists and is wired **only** to `.onExitCommand` (`:1311`), so pressing the visible button leaves the user on Account with `navigationViewModel.isModalPresented` still `true` (set at `:1058`, cleared only in `dismissEPGModal`). React's equivalent button reads `"Close"` and closes (`EpgDetailsModal.tsx:135-144`) | `LiveTVPageView.swift:1288-1297` |
| **B-6** | **No subscription gate and no no-playlist gate.** The screen's only branch is `isAuthenticated` (`:378`). React blocks both cases before any query runs (`Lives.screen.tsx:65-81`). A signed-in user with an expired subscription or no selected playlist reaches the full three-column screen; the EPG then silently no-ops because `getSelectedPlaylistCredentials()` returns `nil` (`:1129`, `Managers/PlaylistManager.swift:193-198`) | `LiveTVPageView.swift:373-393` |
| **B-7** | **~10 unconditional `print`s on the focus hot path.** `focusObservers` prints on **every** category-focus change with a formatted timestamp (`:418-422`), plus prints on detail-player, favourite and EPG focus (`:435, :439, :443`), and every column transition (`:889, :898, :960, :969, :1065, :1818`). These run in release builds | `LiveTVPageView.swift:418-443, :889, :898, :960, :969, :1065, :1818` |
| **B-8** | **`DetailViewModelWrapper` is instantiated inside Live TV solely to toggle favourites.** `@StateObject private var detailViewModel = DetailViewModelWrapper()` (`:362`), used at `:708`, `:916` and `:1052`. That drags the whole Details KMP view model — and its own `Timer`-based state polling — into the Live TV screen for one API call | `LiveTVPageView.swift:362, :708, :916, :1052` |
| **B-9** | **`Shared.LiveTVChannel` is re-constructed field-by-field on every state application.** `enrichedChannel` (`LiveTVViewModelWrapper.swift:196-224`) rebuilds a 14-field Kotlin object, and `applyState` runs it plus a full `channels.map` **ten times a second** (`:90-94`, driven by the timer at `:105-121`) | `ViewModels/LiveTVViewModelWrapper.swift:83-121, :196-224` |
| **B-10** | **`refresh()`, `loadCategories()`, `playChannel()` and `getChannelFromPool()` on the wrapper have no callers.** `playChannel()` in particular is the Kotlin path that emits `LiveTVEvent.PlayChannel` (`KOTLIN viewmodel/LiveTVViewModel.kt:492-507`) — and **nothing in the Swift app collects `LiveTVViewModel.events` at all**, so `LiveTVEvent.ShowError` (emitted on every load failure, `:219, :255, :353, :422`) is silently discarded | `ViewModels/LiveTVViewModelWrapper.swift:130-132, :153-159, :171-173`; grep for `.events` under `appleApp-tvOS` |
| **B-11** | **`viewModel.error` is published and never rendered.** The wrapper maps `LiveTVError` to a `String` (`:97-101`) and `showEmptyState`/`showChannelsEmptyState` are computed (`:30-36`), but grep shows no reader in `LiveTVPageView.swift`. A failed category load shows an empty column, exactly the shape of **KI-46** on Details | `ViewModels/LiveTVViewModelWrapper.swift:18, :30-36, :97-101` |
| **B-12** | **`epgEntries` is cleared before the request and never restored on failure.** `isLoadingEPG = true; epgEntries = []` (`:1133-1134`), then every failure path is a bare `return` inside the completion handler — transport error (`:1155`), nil data (`:1156`), decode throw (`:1161`, comment `/* ignore decode errors */`). The user sees the dummy-EPG placeholders with no indication anything failed | `LiveTVPageView.swift:1127-1164` |
| **B-13** | **`LiveTVViewModelWrapper` is owned by the sidebar, so its `Timer` runs for the whole app session.** `@StateObject private var liveTVViewModel = LiveTVViewModelWrapper()` at `Views/Navigation/SidebarNavigationView.swift:14` — the wrapper's `init` starts the 0.1 s timer via `initialize()` and `deinit` is the only thing that invalidates it (`:228-237`). Live TV therefore polls Kotlin ten times a second while the user is on Home | `Views/Navigation/SidebarNavigationView.swift:14`; `ViewModels/LiveTVViewModelWrapper.swift:47-51, :104-121, :228-237` |

---

## 8. The eight named claims, verified

Each was checked against the code rather than taken on trust. One is **wrong as stated** (claim 3) and
one needs a **qualification** (claim 5).

**1. The wrapper polls Kotlin state with a `Timer` every 0.1 s instead of collecting a Flow — CONFIRMED.**
`ViewModels/LiveTVViewModelWrapper.swift:104-121`:
```swift
private func observeKotlinStateFlows(viewModel: Shared.LiveTVViewModel) {
    let timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
        …
        Task { @MainActor [weak self] in
            let state = vm.state.value
            if let liveTVState = state as? Shared.LiveTVState { self.applyState(from: liveTVState) }
        }
    }
    timer.fire()
    flowCollectors.append(timer)
}
```
The method is *named* `observeKotlinStateFlows` and the array it appends to is *named* `flowCollectors`
(`:41`), but it reads `vm.state.value` — the `StateFlow`'s current value — and never subscribes.
`deinit` invalidates it (`:228-234`). The consequence is not just cost: it is a **correctness** problem
that the code itself documents. `LiveTVPageView.swift:946-949` explains that EPG is fetched in the tap
handler rather than in `onChange(of: selectedChannel)` because *"the timer-polling race where SwiftUI may
batch consecutive `selectedChannel` reassignments and skip the streamId-change guard"*. A dropped
intermediate state is invisible to a poller and impossible with a Flow. See also B-9 and B-13.

**2. The EPG fetch is a raw `URLSession` inside the view, uncached, errors swallowed, only on explicit tap — CONFIRMED, all four.**
`LiveTVPageView.swift:1127-1164`. *In the view*: `fetchEPG(for:)` is a private method on the `View`
struct, building `URLComponents` inline (`:1136-1147`). *Raw `URLSession`*: `URLSession.shared.dataTask`
(`:1152`) — no `APIClient`, no Kotlin repository, no `QueryClient`. *Uncached*: nothing is written or
read; every tap is a network round-trip (contrast React's 5 min `staleTime`,
`useGetEpgQuery.ts:143`). *Errors swallowed*: three bare returns and a `catch { /* ignore decode errors */ }`
(`:1155, :1156, :1161`). *Only on tap*: the sole caller is the channel row's `onSelect` closure
(`:950`), with the comment at `:946-949` explaining the choice. The request itself matches React's
action (`get_short_epg`, `:1144`) but adds `limit=7` (`:1146`).

**3. "Current programme" is chosen differently — CONFIRMED, but the React half of the statement is wrong.**
- *Swift*: `now ∈ [start, stop]`, exactly as described —
  `currentTimestamp >= start && currentTimestamp <= stop` at `LiveTVPageView.swift:1173` (fullscreen,
  `:1166-1175`) and `:1989` (detail panel, `:1984-1991`), where `currentTimestamp` comes from
  `epgCurrentTime`, refreshed every 10 s (`:501-503`). If no programme covers now, the result is `nil`
  and the panel shows `"NO EPG Available"` (`:2015`).
- *React*: **not** "the last programme that has started". `useEpgPrograms.ts:36` is
  `sortedPrograms.find(p => p.start_timestamp <= now) || sortedPrograms[0]` over an **ascending** list,
  so `.find` returns the **first** match — and `now` is `new Date().getTime()`, **milliseconds** against
  a **seconds** timestamp, so the predicate is true for everything. The result is `sortedPrograms[0]`
  unconditionally (§6.8).

  So the real difference is: **Swift picks the programme airing now; React picks the earliest programme
  in the payload.** Swift's behaviour is what the user wants, React's is a two-bug accident. This is
  precisely the case ground rule 2 and `skills/react-quirk-triage.md` say to raise rather than resolve
  → **Q-2**.

**4. The EPG list is not sorted — CONFIRMED.**
`LiveTVPageView.swift:1160`: `epgEntries = epgResponse.epgListings` — assigned straight from the decoded
payload. `epgList` iterates it in that order (`:2074-2076`), as does `fullscreenCurrentEPGEntry`'s
`first { … }` (`:1168`). React sorts ascending by `start_timestamp` before anything else
(`useEpgPrograms.ts:24-31`). Providers usually return `get_short_epg` in order, so this is latent rather
than visible — but the "currently playing" lookup is a `first { }` over an unsorted array, so with an
out-of-order payload two programmes could both match and the wrong one wins.

**5. Favourite toggles are fire-and-forget with no reconciliation from the response — CONFIRMED for the
view, with one qualification.**
There are three toggle sites, all identical in shape:
`LiveTVPageView.swift:705-711` (fullscreen), `:1050-1054` + `:1955-1964` (detail panel), `:915-919`
(context menu). The first two flip the local `@State isChannelFavorited` **before** the call and then
call `detailViewModel.toggleFavorite(tmdbId: nil, streamId:, type: "live")` (`:708, :1052`), whose return
value is `Void` (`ViewModels/DetailViewModelWrapper.swift:163-172`). Nothing in the view reads the
response.

The qualification: the response is *not* discarded further down. Kotlin's `DetailViewModel.toggleFavorite`
reads `results.data.isFavorite` (`features/detail/.../data/config/DetailApi.kt:319-320`), writes the
favourites cache (`features/detail/.../viewmodel/DetailViewModel.kt:620-648`), which emits
`CacheEvent.Updated("favorites_v1")`, which `LiveTVViewModel.observeCacheEvents` turns into
`syncFavoritesFromCache()` (`KOTLIN viewmodel/LiveTVViewModel.kt:806-808, :861-912`), which updates
`selectedChannel.isFavorite` (`:906-911`), which the 0.1 s poller eventually applies, which
`onChange(of: viewModel.selectedChannel)` writes back into `isChannelFavorited`
(`LiveTVPageView.swift:491`).

So the happy path *does* converge — through five layers and a poll. **The failure path does not.** On
error Kotlin only clears `isTogglingFavorite` (`DetailViewModel.kt:650-652`); no cache write, no event,
no state change, therefore no `onChange`, therefore **the optimistic flip is never rolled back**. React
never has this problem because it is not optimistic at all (§2.4). The context-menu site (`:915-919`)
does not even flip locally — it relies entirely on the round trip, so the label
(`isStreamIdInFavorites`, `:914` → `KOTLIN :928`) updates only after the cache event.

**6. `Views/LiveTV/LiveTVContentView.swift` contains literal source corruption and only compiles because
it is absent from the pbxproj — CONFIRMED.** See B-1. The corruption is at `:137-138`; `grep -c
'LiveTVContentView.swift' appleApp.xcodeproj/project.pbxproj` returns **0**, while the same grep for
`LiveTVPageView.swift`, `LiveTVCategoryList.swift`, `LiveTVChannelGrid.swift`, `LiveTVChannelDetail.swift`,
`LiveTVModels.swift`, `LiveTVState.swift`, `SimpleLiveTVPlayer.swift` and `LiveTVViewModelWrapper.swift`
each returns **6**.

**7. Several files under `Views/LiveTVChannels/Components/` are reachable only from that dead file —
CONFIRMED, and the list is longer than "Components".** Reachable only from `LiveTVContentView.swift`:
`Components/LiveTVCategoryList.swift` (81 L, `:140`), `Components/LiveTVChannelGrid.swift` (215 L,
`:163` — except the constant, §11), `Components/LiveTVChannelDetail.swift` (8 L, empty, `:174`).
Reachable from nothing at all: `ViewModels/LiveTVState.swift` (40 L) and `Models/LiveTVModels.swift`
(10 L). Total dead weight under `Views/LiveTVChannels/` + `Views/LiveTV/`: **557 lines**, all of it in
the build except the 203-line corrupt file.

**8. (Numbering note.)** The brief listed seven bullets; the eighth verified item is the wrapper's
unread error/event surface — B-10 and B-11 above.

---

## 9. `SimpleLiveTVPlayer` — the second VLC integration

`Views/LiveTVChannels/Components/SimpleLiveTVPlayer.swift`, **348 lines**, a `UIViewRepresentable` over
`VLCMediaPlayer` from `TVVLCKit` (`:1-3, :15, :30`). **It lives outside `Player/**`, so it is not covered
by ground rule 1 and S6 owns it.**

### 9.1 Who uses it

Two call sites, both outside `Player/`:
1. **Live TV** — `LiveTVPageView.swift:783-790`, inside the single stable `playerLayer` (§7.1.3).
2. **Search's live results** — `Views/Search/SearchableList.swift:598-605`, inside
   `SearchLivePlayerOverlayView` (`:585-657`), presented as a `fullScreenCover` when a live search result
   is opened (`:562-577`). That overlay re-implements the retry spinner, the first-frame spinner, the
   error text and a Back button from scratch (`:609-654`) — a near-duplicate of
   `LiveTVPageView.swift:792-811`.

### 9.2 The public surface

```swift
struct SimpleLiveTVPlayer: UIViewRepresentable {
    let streamURL: URL
    let channelName: String
    @Binding var isPlaying: Bool
    @Binding var errorMessage: String?
    @Binding var hasRenderedFirstFrame: Bool
    @Binding var retryAttempt: Int?         // 1...3 while retrying, nil otherwise
}
```
`:15-22`. Four out-bound bindings and no in-bound control at all — **there is no pause, no seek, no
volume, no track selection, no stop**. Playback starts when `updateUIView` notices
`coordinator.currentURL != streamURL` (`:69-81`) and ends when SwiftUI dismantles the view (`:88-91`).

`NonFocusableView` (`:10-13`) is a `UIView` subclass that overrides `canBecomeFocused` to `false` and
`preferredFocusEnvironments` to `[]`. The doc comment (`:6-9`) records why: *"VLC's active video layer
causes tvOS to keep snapping focus back to the nearest focusable … even with `.focusable(false)` on the
SwiftUI side."* That is a real, hard-won fix — keep it.

### 9.3 VLC media options

`:168-176`, applied per attempt:
```
--network-caching=2000     --live-caching=2000
--http-user-agent=Mozilla/5.0 (AppleTV; CPU OS 15_0 like Mac OS X) AppleWebKit/605.1.15
--http-reconnect           --http-continuous
--http-referrer=           --no-http-forward-cookies
```
plus `player.videoAspectRatio = nil` and `player.scaleFactor = 0` (`:178-179`).

### 9.4 The retry ladder

- `maxRetries = 3` (`:95`), doc-commented *"retry up to 3 times (M3U8 and MPEG-TS)"*.
- Backoff `retryDelayForAttempt(n) = 2 * n` seconds → **2 s, 4 s, 6 s** (`:97-99`). The `@Binding`
  comment at `:21` still says `"Retrying X/5"` and `(1...5)` — stale by two.
- `scheduleRetryOrShowError(reason:)` (`:221-250`) is guarded by `failureAlreadyScheduled` (`:222-223`)
  so the 1 s poll and the delegate callback cannot both count the same failure; the flag is cleared
  inside the retry work item (`:237`).
- On each retry: `retryAttempt = n`, `hasRenderedFirstFrame = false` (`:230-233`), then `playMedia`
  again after the delay (`:235-241`).
- After 3: `retryAttempt = nil` and
  `errorMessage = "Connection error: The stream could not be loaded. Please try again or select a
  different channel."` (`:244-248`).

Three things can trigger it: `player.state == .error` at the 1 s poll (`:205-206`), `.stopped` at the
1 s poll (`:215-216`), and the delegate reporting `.error` (`:302-305`) or `.stopped` **only when
`didReachPlayingOnce == false`** (`:313-320`). That last guard is why a mid-stream drop after successful
playback does **not** retry — it just stops. → **Q-9**.

### 9.5 The watchdogs — there are three, and they overlap

| # | What | Delay | Site |
|---|---|---|---|
| 1 | **Start poll.** One-shot check of `player.state` / `player.isPlaying`; branches into confirmed-playing, retry-on-error or retry-on-stopped | **1.0 s** after `play()` | `:201-218` |
| 2 | **`playbackStartedFallbackWorkItem`.** Unconditional: if the state is neither `.error` nor `.stopped` and the first frame flag is still false, set it true so the spinner clears | **2.0 s** after `play()` | `:186-199` |
| 3 | **`firstFrameTimer` + `firstFrameFallbackWorkItem`.** A `0.1 s` repeating `Timer` on `RunLoop.main` in `.common` mode polling `player.hasVideoOut && player.isPlaying` (`:257-270`), plus a fallback that clears the spinner anyway if `player.isPlaying` (`:273-289`) | timer immediate, fallback **1.2 s** | `:252-291`, started at `:214` and `:312` |

The doc comments explain #2 and #3 as compensation for streams that never set `hasVideoOut`
(`:109-112, :183-185, :272`). All three are cancelled on success, on restart and in `stop()`
(`:262-266, :281-285, :131-136, :326-331`).

### 9.6 Delegate

`mediaPlayerStateChanged` (`:295-323`), `nonisolated`, hopping to `@MainActor`:
`.error` → `isPlaying = false` + retry; `.playing` → clear `retryAttempt` and `errorMessage`, set
`isPlaying`, mark `didReachPlayingOnce`, start the first-frame watchdog; `.stopped` →
`isPlaying = false`, `hasRenderedFirstFrame = false`, retry only if never played.
`mediaPlayerTimeChanged` is **not** implemented, which is why nothing knows the playback position.

`stop()` (`:325-346`) cancels all work items, invalidates the timer, nils the delegate, stops the
player and nils every binding — called from `dismantleUIView` (`:88-91`).

### 9.7 What it lacks versus `Player/**`

`Player/` is 7391 lines across 22 files. `SimpleLiveTVPlayer` is 348 in one. Missing, all of it present
in `Player/Implementations/VLC/VLCPlayerWrapper.swift` (1999 L) and its neighbours:

- **the Rust stream-cache core and the local caching proxy** —
  `Player/Implementations/Proxy/ZebraProxyCacheCore.swift` (438 L),
  `LocalHTTPCachingProxy.swift` (454 L), `LocalSegmentServer.swift` (496 L),
  `Implementations/Downloader/StreamFileDownloader.swift` (273 L);
- **transport controls** — no pause, seek, rate, or stop; `Player/Models/PlayerTypes.swift` and the
  `PlayerProtocol` (`Player/Core/Protocols/PlayerProtocol.swift`, 59 L) are not adopted;
- **track selection** — no audio/subtitle enumeration or switching
  (`Player/Implementations/VLC/Components/VLCTrackSelectionModal.swift`, 273 L;
  `Player/Models/MediaTrackInfo.swift`, 284 L);
- **the info panel and meta buttons** (`Player/Views/PlayerInfoPanel.swift`,
  `Components/VLCMetaButtons.swift`) — Live TV hand-rolls its own strip instead (§7.1.8);
- **the seek bar's data** — Live TV *reuses* `VLCSeekBar` (`LiveTVPageView.swift:731-758`) but every
  callback is empty and `bufferProgress` is hard-coded to `1.0` (`:735-741`), so it is a decoration;
- **the view-model layer** (`Player/ViewModels/VLCPlayerViewModelWrapper.swift`, 727 L) — no state
  machine, no reporting hooks, no `PerformanceSessionTracker`;
- **format analysis** (`Player/Core/Analyzer/StreamFormatAnalyzer.swift`) and the factory
  (`Player/Core/Factory/PlayerFactory.swift`);
- **playback-position reporting** — no `mediaPlayerTimeChanged`, so nothing can post progress.

For a live stream most of that is genuinely unnecessary, which is why the file exists. The two questions
it raises for the owner are whether the Search duplicate should collapse into one component, and whether
a mid-stream drop should reconnect (§10, Q-9, Q-10).

---

## 10. Things that look wrong — for the owner to classify

Per `skills/react-quirk-triage.md`, these are **not** classified here. Numbered `Q-n`. Where I am
confident, my guess is stated with its reason.

**Q-1 — Live TV derives "has more" from `pagination.total` while every other list uses
`pagination.hasNext`** (`useGetLiveCategoriesQuery.ts:141-145` and
`useGetLiveCategoryChannelsQuery.ts:181-185` vs `useSearchCollectionQuery.ts:96-107`), and the shipped
tvOS app already uses `hasNext` (`KOTLIN data/model/LiveTVMapper.kt:25, :43`). The payload carries
**both** `totalItems` and `total` (`useGetLiveCategoriesQuery.ts:31-37`), so `total` is ambiguous: if it
is a page count, React is merely inconsistent; if it is an item count, React's `page >= total` never
fires and Live TV paginates until the server returns an empty page. Guess: **bug** (this is KI-18's
concrete instance), and the port should keep tvOS's `hasNext`. The question is really *what does the
server mean by `total`* — one answer settles both apps.

**Q-2 — React's "currently playing" EPG programme is always `sortedPrograms[0]`** (§6.8,
`useEpgPrograms.ts:34-37`): `.find` on an ascending list returns the earliest match, and the comparison
is milliseconds against seconds. The sibling `programProgress` in the same file converts correctly
(`:70`). The tvOS app already does the right thing (`LiveTVPageView.swift:1173, :1989`). Guess: **bug**
in React, and this is one to *not* port bug-for-bug — but that is the owner's call, because it changes
which row shows the red dot on both apps.

**Q-3 — "Remove from Recently Watched" silently does nothing to the server when the `watchId` cannot be
resolved.** `LiveChannelItem.tsx:147-156` sends the DELETE only `if (feedCaches)`, but calls
`cache.removeContinueWatching(...)` unconditionally at `:157`. The primary `watchId` source is an
in-memory `Map` populated only by a playback in *this* session (`cache-manager.ts:243, :976-978`); the
fallback is the `continue_watching` feed row's `watchProgress.watchId` (`:1126-1134`). After a relaunch,
for a channel watched yesterday whose feed row carries no `watchId`, the row vanishes locally and returns
on the next server fetch. Guess: **bug**. Relevant because tvOS has **no** remove action at all (D-11),
so the port is writing this from scratch and should know what "correct" means.

**Q-4 — The global Back handler is not suppressed on the Lives screen**, so it fires in two situations
where a local handler should own it: (a) with the mini player fullscreen, Back moves focus to
`SIDEBAR.item('lives')` while the sidebar is unmounted by `hideSidebar`
(`lib/engines/input/useInputHandler.ts:56-65, :83-96`; `MinorPlayerInstance.tsx:96`;
`components/shared/Sidebar.tsx:78`); (b) with the EPG modal open, which unlike every other modal in the
app does not call `useModalBackButton` (`EpgDetailsModal.tsx` — grep shows six users, none here), so Back
leaves the modal up and moves focus behind it. Guess: **bug**, both. The tvOS app has the mirror-image
version of (b) — B-5.

**Q-5 — React's EPG list is a focus boundary that contains the favourite button, so arrows cannot get
back to the mini player.** `EpgList.tsx:57-61` wraps `EpgChannelHeader` (with its favourite `Button` at
`EpgChannelHeader.tsx:64-73`) and `EpgProgramsList` in `isFocusBoundary: true`; the mini player is
outside it (`LiveChannelDetails.tsx:74-90`). The tvOS app deliberately does the opposite — every EPG row
routes Left out of the column and the first row's Up returns to the favourite button
(`LiveTVPageView.swift:2115-2127, :1966-1979`). Guess: **bug** in React (a focus trap; the focus
playbook's back-key row says tvOS review rejects these — `skills/focus-playbook.md:20`), and tvOS is
already correct. Confirming because if it is
*deliberate* — "once you are reading the guide, stay in the guide" — the tvOS port should acquire the
boundary rather than lose it.

**Q-6 — Recently Watched and Favorites are each identified by two different fields.** Recently Watched:
the row component checks `category.categoryId === 0` (`LiveChannelItem.tsx:57-60`, via
`LiveChannelsList.tsx:208`) while the cache patcher matches the query key's category **`id`**
(`cache-manager.ts:982, :1053`, keyed from `LiveChannelsList.tsx:42`). Favorites: the channel cache is
found by key id `'1'` (`cache-manager.ts:889`) while the count is adjusted by matching
`String(cat.categoryId) === '1'` (`:288, :953`). And the server sends a purpose-built
`isRecentlyWatched` flag that **the React UI never reads** (grep: declared
`useGetLiveCategoriesQuery.ts:19`, written `cache-manager.ts:264, :307`, read nowhere). Meanwhile the
tvOS app uses `isRecentlyWatched` for Recently Watched (correct) but a **display-name substring** for
Favorites — `categoryName.lowercase().contains("favorite")`
(`KOTLIN viewmodel/LiveTVViewModel.kt:876, :883, :897`), the same class as **KI-40**. Guess: **bug** on
both sides; the port should use `isRecentlyWatched` and a server-supplied favorites flag or a single
declared id constant. Confirming because a translated category name breaks the tvOS version today.

**Q-7 — tvOS reports live watching to a different endpoint with a different body than React.**
React: `POST /v1/watching` `{type:'live', streamId, extension}` (`lib/watching/watching.api.ts:27-30`).
tvOS: `POST /api/v1/lives/watching` `{streamId}`
(`KOTLIN data/config/LiveTVApi.kt:29, :145-168`), whose response carries
`{id, streamId, updatedAt}` (`data/model/LiveTVResponseDto.kt:141-146`). Both exist on the server. Which
one is authoritative decides whether Live TV's "recently watched" and the feed's continue-watching row
stay in one list. Not a bug I can classify — a **backend contract question**.

**Q-8 — The provider password is part of a persisted cache key.** `useGetEpgQuery.ts:140` keys the EPG
query `['epg', url, username, streamId, password]`, and the whole query cache is dehydrated to IndexedDB
under `REACT_QUERY_CACHE` with no `dehydrateOptions` filter
(`lib/providers/CustomPersistClientProviderIDB.tsx:223-228`). Guess: **bug** (the password contributes
nothing to key identity that `username + url` does not), and the tvOS port has no reason to copy it.

**Q-9 — `SimpleLiveTVPlayer` does not reconnect after a mid-stream drop.** The `.stopped` branch retries
only when `didReachPlayingOnce == false` (`:313-320`); once a stream has played, a drop leaves
`isPlaying = false`, the spinner hidden and no error shown. For live TV over a flaky provider this is the
common failure. Guess: **deliberate** as written (the flag is explicit and commented at `:317`) but
**wrong for the product**. Worth one line.

**Q-10 — Search re-implements Live TV's player chrome.** `Views/Search/SearchableList.swift:585-657`
duplicates the retry overlay, first-frame spinner, error text and dismiss button that
`LiveTVPageView.swift:792-811` and `:1234-1246` already have, and hard-codes `"Retrying \(attempt)/3"`
in both places (`SearchableList.swift:616`, `LiveTVPageView.swift:799`). S6 owns `SimpleLiveTVPlayer`;
whether it also owns collapsing these two chromes into one component is a scope call for the owner,
since the other half of the file belongs to **S4**.

**Q-11 — React's channel-list loading branch also covers "no category selected".** The condition is
`isLoading || !selectedCategory?.id?.toString()` (`LiveChannelsList.tsx:114`), so before the first
category auto-selects, the user sees twelve shimmer rows rather than an empty column. tvOS renders
`Color.clear` in that window instead (`LiveTVPageView.swift:927-929`). Guess: **deliberate** in React
(the shimmer is honest — channels *are* about to load) and tvOS's blank column is the worse of the two.
Low stakes, one line.

**Q-12 — React's "no channels" state is a fake, non-focusable channel row rather than an empty state.**
`LiveChannelsList.tsx:143-170` constructs `{streamId: 0, name: 'No channel available', …}` and renders a
real `LiveChannelItem` with `isActive: false`, which renders `'...'` for the index badge
(`LiveChannelItem.tsx:236`). The tvOS app copies the idea but makes the row **focusable**
(`LiveTVPageView.swift:1499-1559`, `placeholderChannelId = -1`) so the column is not a dead end. Guess:
tvOS is right; React's non-focusable version is a focus dead-end reachable by Right from a category with
a non-zero advertised count. Confirming only because it interacts with Q-13.

**Q-13 — React blocks Right out of a category using the *advertised* count, tvOS using the *loaded*
list.** React: `if (direction === 'right' && category.channelCount === 0) return false`
(`LiveCategoryItem.tsx:74-76`). tvOS: `guard !viewModel.channels.isEmpty && !viewModel.isLoadingChannels`
(`LiveTVPageView.swift:897`). They differ whenever the count is stale, or while a fetch is in flight.
Guess: **deliberate** on both sides, solving different problems (React guards a known-empty category;
tvOS guards a not-yet-loaded one). The port probably wants both conditions.

**Q-14 — React's EPG modal has no Back handler and tvOS's has no working Close button.** Mirror-image
defects: `EpgDetailsModal.tsx` never calls `useModalBackButton` (Q-4b), and
`LiveTVPageView.swift:1288-1297` wires the visible button to `navigationViewModel.selectItem(.account)`
while `dismissEPGModal()` (`:1314-1324`) hangs off `.onExitCommand` only. Guess: **bug**, both, and
whoever writes the spec should say the modal needs *both* affordances.

**Q-15 — The 8/12 render-window split is a webOS performance workaround, not design.** The comment says
so in as many words (`LiveCategoriesList.tsx:15-16`, `LiveChannelsList.tsx:16-17`): *"fewer
concurrently-mounted focusables/observers on weaker CPUs/GPUs."* Per ground rule 3 the tvOS port
restores the intent (don't mount 900 focusables) with `LazyVStack`, which it already does
(`LiveTVPageView.swift:1361, :1564`), and drops `useScrollWindowSync` entirely (mouse-only, §6.5).
Recording this as a **declared deviation**, not a question — flagged only so the spec does not
accidentally reintroduce index windows.

**Q-16 — A `DetailViewModelWrapper` inside Live TV.** `LiveTVPageView.swift:362` instantiates the
**Details** KMP view model purely to call `toggleFavorite` (`:708, :916, :1052`), which also drags in
that wrapper's own polling. The Kotlin Live TV view model has no favourites mutation of its own — it only
*observes* the favourites cache (`KOTLIN viewmodel/LiveTVViewModel.kt:806-808`). Guess: **expedient
shortcut, not design**. The pure-Swift slice should own a `FavoritesService.toggle(streamId:type:)`; this
is a note for the spec, not a question, unless the owner wants the KMP path kept until S12.

---

## 11. Closing — the deletion list

Everything here is dead by grep, verified against `project.pbxproj` and against every `.swift` file under
`appleApp-tvOS/`. **One constant must be relocated before any of it is removed.**

### 11.1 Relocate first — `LiveTVChannelGrid.placeholderChannelId`

`Views/LiveTVChannels/Components/LiveTVChannelGrid.swift:19`:

```swift
static let placeholderChannelId: Int64 = -1
```

It is the sentinel `streamId` the empty-channel placeholder row is focused by, and `LiveTVPageView.swift`
reads it in **five** places — `:1509` (focus it on appear), `:1516` (style it), `:1550`
(`.focused($focusedChannelID, equals:)`), `:1654` and `:1658` (do not treat it as a real channel when the
list fills). The rest of `LiveTVChannelGrid` (215 L) is reachable only from the corrupt dead file.

**Move it into the S6-owned code first** — as a `ChannelListPanel`-local or feature-level constant with
the same value `-1` — in the commit *before* the file is deleted, so the deletion diff shows only
deletions. Deleting `LiveTVChannelGrid.swift` without this step breaks the build in five places.

### 11.2 Delete

| File | Lines | In pbxproj? | Why |
|---|---|---|---|
| `Views/LiveTV/LiveTVContentView.swift` | 203 | **no** (0 refs) | corrupt at `:137-138`; the only referrer of the three files below; would not compile if added |
| `Views/LiveTVChannels/Components/LiveTVCategoryList.swift` | 81 | yes | referenced only from the file above (`:140`) |
| `Views/LiveTVChannels/Components/LiveTVChannelGrid.swift` | 215 | yes | referenced only from the file above (`:163`) — **after §11.1** |
| `Views/LiveTVChannels/Components/LiveTVChannelDetail.swift` | 8 | yes | empty file; the symbol it should declare does not exist |
| `Views/LiveTVChannels/ViewModels/LiveTVState.swift` | 40 | yes | never instantiated; shadows `Shared.LiveTVState` in reading |
| `Views/LiveTVChannels/Models/LiveTVModels.swift` | 10 | yes | `struct LiveTVCategory` never constructed |
| **Total** | **557** | | five deletion-only `project.pbxproj` edits (the sixth file is not registered) |

After that, `Views/LiveTV/` is empty and can go, and `Views/LiveTVChannels/` holds exactly three files:
`LiveTVPageView.swift`, `Components/SimpleLiveTVPlayer.swift`, and whatever S6 adds.

### 11.3 Delete with the slice, not before

- `ViewModels/LiveTVViewModelWrapper.swift` (238 L) — dies with the KMP data path; its `Timer` is claim 1.
- `KOTLIN features/livetv/**` (~1400 L of source, excluding `build/`) — dies at P-FINAL-2, not in S6.
  Its Recently Watched merge (§7.1.10) must be **translated**, not dropped.
- `@StateObject liveTVViewModel` at `Views/Navigation/SidebarNavigationView.swift:14` — B-13; goes when
  the wrapper does.
- `DetailViewModelWrapper` usage in Live TV (`LiveTVPageView.swift:362`) — Q-16; goes when a Swift
  favourites service exists.
- `Views/Search/SearchableList.swift:585-657` (`SearchLivePlayerOverlayView`) — **S4's file**, S6's
  component. Coordinate; do not edit it from this slice without an owner ruling (Q-10).

### 11.4 Keep, and keep exactly

`Views/LiveTVChannels/Components/SimpleLiveTVPlayer.swift` — S6 owns it (§9). The two constructions that
must not be re-derived are `NonFocusableView` (`:10-13`, the focus-snapping fix) and the three-watchdog
first-frame ladder (`:186-199, :201-218, :252-291`). Its stale `"Retrying X/5"` binding comment (`:21`
vs `maxRetries = 3` at `:95`) is a one-line correction, not a behaviour change.
