# Research digest — Playlists + Add Playlist, slice S8

Captured 2026-08-06. **REACT** = `apps/zebra_webos/src` (behaviour source of truth; every path below is
relative to that directory unless it starts with `ZebraIPTV/`). **APP** =
`ZebraIPTV/appleApp/appleApp-tvOS` (implementation source per ground rule 4; `Player/**` excluded).
**KOTLIN** = `ZebraIPTV/features/playlists/src/commonMain/kotlin` (what dies with the slice).
Every claim carries `file:line`. Where two sources disagree, the disagreement is *stated*, not resolved.

> Read this before the spec. Three sections carry the weight: **§3** (the asynchronous creation flow —
> it is the only real-time feature outside login), **§8** (`PlaylistManager` is the app's credential
> store and five other features read it, so S8 is not a leaf slice), and **§9** (there are two
> credential stores today and S8 is where they must converge). Everything else on this screen is a
> grid of tiles and four modals.

---

## 0. The two screens in one paragraph

React has **two entry points into the same wizard**. `app/playlists/Playlist.screen.tsx:314-382`
renders a centred title, a 3-column grid whose first cell is always **Add New Playlist**
(`:332-336`) followed by one card per playlist (`:337-347`), and four sibling modals mounted
unconditionally at the bottom (`:352-378`): confirm-select, confirm-delete, details, and
**add-playlist — which is the whole wizard inside a modal** (`components/AddPlaylistModal.tsx:50`).
`app/add-playlist/AddPlaylist.screen.tsx:36-43` renders **the same `AddPlaylistWizard`** full-screen
on the `intro-bg.png` backdrop, with `onComplete`/`onCancel` both `replace({name:'home'})`
(`:26-34`). So the wizard has exactly one implementation
(`app/add-playlist/components/AddPlaylistWizard.tsx`) and two hosts, and its three steps —
`ENTER_PLAYLIST_INFO` → `BUILDING_PLAYLIST` → `PLAYLIST_READY`
(`components/WizardSteps.tsx:5-9`) — are driven by a local `useState`, not by the router.

Routes: `playlists` and `add-playlist` are both registered (`lib/routes.tsx:75-78, 95-98`).
`add-playlist` is on the **sidebar-suppression list** (`App.tsx:89`) — it is a full-screen takeover
like the player and the login wizard; `playlists` is a normal sidebar destination
(`lib/constants/index.ts:68`).

Push sites for `playlists`: Details' Play button when the user is a guest or the title is not
playable (`app/details/components/DetailsActionButtons.tsx:299, 309`), the "Manage Playlist" header
card (`components/shared/hero/PublicHero.tsx:55`), the guest-login success path
(`components/shared/IsGuestUser.tsx:32`) and the no-playlist empty page
(`components/shared/IsEmptyPage.tsx:26`). Push sites for `add-playlist`: the "Add Playlist" header
card (`PublicHero.tsx:47`) and — the important one — **post-payment for a first-ever user**,
`app/login/wizard-login/WizardLogin.screen.tsx:340-346`: `choosePlanVariant === 'free-trial'` →
`replace({name:'add-playlist'})`, everything else → `home`.

---

## 1. The React side, component by component

### 1.1 `PlaylistScreen` — state, hooks, stores

| Thing | Where | Notes |
|---|---|---|
| `useAuthStore()` → `isGuest`, `setSelectedPlaylist` | `Playlist.screen.tsx:62` | the store setter is aliased `updateAuthStorePlaylist` |
| `useAuthSnapshot()` → `subscriptionActive` | `:64` | the T1.3 snapshot; the comment at `:63` says why the raw flag is wrong ("false during trial") |
| `useSubscriptionModalStore()` | `:65` | one boolean, `lib/stores/useSubscriptionModalStore.ts:8-12` |
| `useLastFocusStore()` → `setLastFocusKey` | `:66` | written only by the Add card path (`:155`) and by `AddNewPlaylistCard`'s `onFocus` (`AddNewPlaylistCard.tsx:38`) — **`PlaylistCard` never writes it** (`PlaylistCard.tsx:51-57`) |
| `useFocusable` root, `focusable:false`, `trackChildren`, `saveLastFocusedChild` | `:67-73` | key `PLAYLIST_SCREEN` (`lib/constants/focus-keys.ts:171`) |
| `usePlaylistsQuery({page:1, perPage:100})`, `enabled: !isGuest`, `refetchOnWindowFocus:false` | `:75-81` | comment: "Prevent automatic refetch that causes focus loss" |
| one consolidated modal state object | `:50-55, 86-91` | `{select, delete, details, add}`; `delete` also carries `index` |
| `wasDeleteSuccessfulRef` | `:60` | see **Q-3** — its only reader is unreachable |
| `lastFocusedKeyRef` | `:61` | **never written**; read at `:287` |
| `scrollContainerRef` | `:59` | passed to both card types for manual `scrollTop` maths |

`playlists = data?.results?.data || []` (`:83`). There is **no `isError`, no error UI and no retry** —
the destructure at `:75` takes only `data`, `isLoading`, `refetch`.

### 1.2 The card grid

`AddNewPlaylistCard` (`components/AddNewPlaylistCard.tsx`): `24.5625rem` square (393 px at a 16 px
root), `rounded-3xl`, `bg-gray-700`→`bg-white` and `text-white`→`text-black` on focus (`:61-64`),
`scale(1.05)` (`:67`), plus a `ring-4 ring-white ring-opacity-70` inner ring (`:75`). A `Plus` glyph
`w-16 h-16` over `Add New Playlist` at `text-2xl font-semibold` (`:78-79`). On focus it writes
`lastFocusKey` and hand-scrolls the container so the element sits 100 px below the top (`:21-29, 37-44`).

`PlaylistCard` (`components/PlaylistCard.tsx`): same square and same focus colours (`:119-124`), plus
`bg-gray-900` when **expired and unfocused** (`:121`). Content: the title at `text-4xl
font-extrabold` (`:165`), a `Selected playlist` + `CheckCircle2` row when `isSelected` (`:166-171`),
and the expiry line at the bottom, `text-red-500` when expired (`:126-129, 174`).

Enter is handled by `usePressAndHoldEnter` with **`holdDuration: 300`** (`:75-83`) — note the hook's
own default is 500 (`lib/hooks/usePressAndHoldEnter.ts:79`) and the feed's card menu uses 500. Short
press → `onSelect`, **but only when not expired** (`:68-72`). Long press → the dropdown. Desktop also
gets a `MoreHorizontal` affordance and a right-click handler (`:86-95, 155-162`), both gated on
`usePlatform().isDesktop`.

`PlaylistCardDropdown` (`components/PlaylistCardDropdown.tsx`): a centred `23.75rem` panel,
`bg-black/50 backdrop-blur-xl rounded-2xl border-white/20` (`:130`), rendered **inside the card's
relative wrapper** so it overlays the tile. Four options — Details / Select / Remove / Cancel
(`:51-59`) — with `Select` `disabled` when the playlist is already selected (`:54`) and
**disabled options filtered out entirely** rather than dimmed (`:124`), so the indices shift. It is
an `isFocusBoundary` scope (`:61-66`), auto-focuses `_OPTION_0` (`:91-95`), closes on Back via a
capture-phase key listener (`:98-112`) and on outside click (`:68-71`). `OptionItem` carries a 100 ms
`justFocusedRef` guard so the Enter that opened the menu does not immediately activate the first row
(`:157-171`) — the same double-fire guard the feed's card menu needed.

### 1.3 The four modals

All four call `useModalBackButton(isOpen, onClose)` (`lib/hooks/useModalBackButton.ts:13-37`), which
installs a capture-phase `keydown` handler that maps to `InputIntent.BACK` and **exempts
`INPUT`/`TEXTAREA`/`contenteditable`** (`:20`) — that exemption is what lets the wizard's text fields
keep Back for the keyboard.

| Modal | Root focus key | Autofocus | Delay |
|---|---|---|---|
| `ConfirmSelectPlaylist` | `PLAYLIST_CONFIRM_SELECT_MODAL` | `…_CONFIRM` | 50 ms (`ConfirmSelectPlaylist.tsx:43-49`) |
| `ConfirmDeletePlaylist` | `PLAYLIST_CONFIRM_DELETE_MODAL` | `…_CANCEL` — **the safe one** | 50 ms (`ConfirmDeletePlaylist.tsx:43-49`) |
| `PlaylistDetailsModal` | `PLAYLIST_DETAILS_MODAL` | `…_OK` | 50 ms (`PlaylistDetailsModal.tsx:89-95`) |
| `AddPlaylistModal` | `PLAYLIST_ADD_PLAYLIST_MODAL` | `PLAYLIST_NAME_INPUT` | 100 ms (`AddPlaylistModal.tsx:31-37`) |

Copy, verbatim:
- Select: title `Select Playlist`, body `Are you sure you want to select "{title}" as your active
  playlist?`, buttons `Select` / `Selecting...` and `Cancel` (`ConfirmSelectPlaylist.tsx:58-90`).
- Delete: title `Remove Playlist`, body `Are you sure you want to remove "{title}"? This action
  cannot be undone.`, buttons `Remove` / `Removing...` and `Cancel`
  (`ConfirmDeletePlaylist.tsx:58-90`). Both buttons are `variant="ghost" size="lg"` and stacked
  vertically, not side by side.
- Details: title `Playlist Details`, the playlist title at `text-3xl`, then eleven label/value rows
  and an `Ok` button (`PlaylistDetailsModal.tsx:104-146`).

`PlaylistDetailsModal` carries **its own second `formatExpiration`** (`:24-61`) — days+hours, then
hours, then minutes, then `Less than a minute`, with `'N/A'` for a missing value and `'Expired'` for
a past one. It is a different function from `lib/utils/format-expiration.ts`'s, which the *card*
uses (§5.1). Two formatters, one feature.

### 1.4 The wizard

`AddPlaylistWizard` (`app/add-playlist/components/AddPlaylistWizard.tsx`) holds one
`PlaylistWizardState` (`:57-63`) and one `CentrifugoConnectionData | null` (`:65`), and calls
`usePlaylistProgress(centrifugoData)` (`:68-72`).

**Step 1 — `EnterPlaylistStep`** (`components/EnterPlaylistStep.tsx`). `react-hook-form` +
`zodResolver(playlistFormSchema)` (`:35-43`). Fields: `Playlist Name (Optional)` /
placeholder `e.g. My IPTV Playlist`, `URL` / `http://your-provider-url/get.php`, then **conditionally**
`Username` and `Password` (`:139-185`). The condition (`:59-76`): parse the URL; show the credential
fields when it lacks a `username` **or** a `password` query param; show them when the URL does not
parse; hide them (after a 100 ms delay) when the URL is empty. Buttons: `Create Playlist` /
`Creating...` and `Not now` (`:187-209`), both `rounded-full h-16`. The error line is red
`text-xl font-bold` under the buttons (`:212-216`). Entry focus: `useFocusOnMount(PLAYLIST_NAME_INPUT,
200)` (`:95`) **and** a second 300 ms timer that re-focuses the same element and calls
`showVirtualKeyboard` (`:98-111`).

**Step 2 — `BuildingPlaylistStep`** (`components/BuildingPlaylistStep.tsx`). Title `Preparing Your
Playlist`, subtitle `Getting everything ready for you.` (`:27-30`). A 20 px track with a white fill
at `width: {progress}%`, `transition-all duration-300 ease-out`, plus **two blurred white dots** at
`left: {progress-2}%` as a comet head (`:35-52`). Then `{Math.round(progress)}% completed` (`:54`),
the Centrifugo `message` (`:55`), a red `Connection error: {error}` line (`:56`), and
`Connecting to progress stream...` while `!isConnected && progress === 0` (`:57-59`). Four checklist
rows with **thresholds `>0 / >25 / >50 / >75`** (`:16-21`): `Connecting to your server...`,
`loading playlist data`, `parsing playlist`, `Almost there!`. **Nothing on this step is focusable —
there is no cancel.**

**Step 3 — `PlaylistReadyStep`** (`components/PlaylistReadyStep.tsx`), two entirely different faces.
Success: `Your playlist is ready`, the source name, three stat rows `Movies: / Series: / Live
Channels:`, and an `Explore Content` button that auto-focuses after 100 ms behind a
`doesFocusableExist` guard (`:33-43, 51-84`). Error: a red circle with an X, `Error`, the message, and
`Please check your URL and credentials, then try again.` — **and no button at all** (`:86-114`).

---

## 2. Every API call

All five go through `axiosClient` (base `https://staging.zebraiptv.com/api`,
`lib/constants/index.ts:23-27`), which injects `Authorization: Bearer <token>` and has **no 401
branch** (established in `MASTER_PLAN.md` §6, 2026-08-04).

### 2.1 List — `GET /v1/hybrid-playlist?page&perPage`

`lib/services/playlist/useGetPlaylistsQuery.ts:44-53`. Called with `{page: 1, perPage: 100}`
(`Playlist.screen.tsx:76`). Cache key `[QUERY_KEYS.PLAYLISTS, params]` (`:62`) where
`QUERY_KEYS.PLAYLISTS` is itself the **array** `['playlists']` (`lib/constants/index.ts:40`), so the
real key is `[['playlists'], {page:1,perPage:100}]`. `staleTime` 5 min (`:64`), `gcTime` the global
24 h (`lib/queryClient.ts:9-10`).

```ts
interface PlaylistsResponse {                       // :14-28
  status: number; success: boolean; message: string
  results: {
    data: UserSelectedPlaylist[]
    pagination: { page: number; perPage: number; totalItems: number; total: number; hasNext: boolean }
  }
}
```

`UserSelectedPlaylist` (`lib/services/auth/useGetCurrentUserQuery.ts:32-61`) — **the same type
`/v1/me` returns for `selectedPlaylist`**, which is why the list and the session agree on shape:

```ts
id, userId, providerUrl, title: string
isSelected: boolean
status: string
expireAt: string                 // ISO *or* unix-seconds (KI-20)
vodCount, seriesCount, liveCount: number
sameGroupId: string
errorMessage: string | null
lastSyncAt, createdAt, updatedAt, timezone: string
rtmp_port, https_port: string;  timestamp_now: number;  server_protocol: string
exp_date: string                 // unix seconds as a string; "" occurs
is_trial: boolean
password, username: string       // ← the Xtream credentials, in the clear
created_at, active_cons, max_connections: string
allowed_output_formats: string[]
```

Note there is **no `configUsername`/`configPassword`** here: the list endpoint's credentials arrive as
plain `username` / `password`.

### 2.2 Details — `GET /v1/hybrid-playlist/{id}`

`lib/services/playlist/useGetPlaylistDetailsQuery.ts:71-82`. Key
`[QUERY_KEYS.PLAYLISTS, 'details', playlistId]` (`:91`), `enabled: !!playlistId` (`:93`),
`staleTime` 5 min (`:94`). **A different response shape from the list**
(`:11-58`) — `results.data`, with `configUsername` instead of `username`, and two nested objects:

```ts
results: { data: {
  id, userId, providerUrl, configUsername, title: string
  isSelected: boolean
  status: string
  serverInfo: { url, port: string; process: boolean; time_now, timezone, rtmp_port, https_port: string
                timestamp_now: number; server_protocol: string }
  accountInfo: { auth: number; status, message, exp_date, is_trial, password, username,
                 created_at, active_cons, max_connections: string
                 allowed_output_formats: string[] }
  expireAt: string
  vodCount, seriesCount, liveCount: number
  errorMessage: string | null
  lastSyncAt, createdAt, updatedAt: string
}}
```

The modal reads `providerUrl`, `configUsername`, `accountInfo.password`, `vodCount`, `seriesCount`,
`liveCount`, `accountInfo.is_trial`, `expireAt`, `accountInfo.status`, `accountInfo.max_connections`,
`accountInfo.active_cons` (`PlaylistDetailsModal.tsx:120-130`). `is_trial` is typed `string` and
tested for truthiness (`:126`), so the string `"0"` renders **`Yes`**. Counts use
`toLocaleString()` (`:123-125`). **The provider password is printed in plain text** (`:122`).

### 2.3 Create — `POST /v1/hybrid-playlist`

`lib/services/playlist/useCreatePlaylistMutation.ts:55-73`.

Body: `{ url: string, username: string, password: string, title: string | undefined }` (`:63-68`) —
`title: title || undefined`, i.e. an empty name is omitted rather than sent blank.

Response, verbatim (`:16-32`) — note **`results` is the playlist object directly, not `results.data`**:

```ts
interface CreatePlaylistResponse {
  status: number; success: boolean; message: string
  results: {
    id, userId, providerUrl, configUsername, title: string
    status: 'pending' | 'syncing' | 'success' | 'failed'
    isSelected: boolean
    centrifugoToken: string
    centrifugoChannel: string
    centrifugoWsUrl: string
  }
}
```

`playlistFormDataToVariables` (`:119-146`) fills blank form fields from the URL's own
`?username=`/`?password=` query params, and swallows a parse failure.

**Hook-level `onSuccess`** (`:88-102`), which runs *before* the caller's: `clearReactQueryCache(queryClient)`
— that is `queryClient.clear()` **plus** deleting every `localStorage` key containing `REACT_QUERY`
or `tanstack-query`, preserving only `splash_shown` and the navigation stack
(`lib/utils/clear-react-query-cache.ts:22-96`) — then `invalidateQueries([PLAYLISTS])`.
**`onError`** (`:104-111`) only `console.error`s and forwards.

Error surfacing: the wizard's own `onError` (`AddPlaylistWizard.tsx:100-109`) keeps the user on step 1
and shows `error.message`, falling back to
`'Failed to create playlist. Please check your credentials and try again.'`. `error` is an `AxiosError`,
so `error.message` is Axios's `"Request failed with status code 400"` — **the server's `message` field
is never read**.

### 2.4 Select (activate) — `PUT /v1/hybrid-playlist/{id}`

`lib/services/playlist/useSelectPlaylistMutation.ts:45-57`. **No request body.** Response
(`:15-25`): `{status, success, message, results?: {data: {id, isSelected}}}` — `results` optional, and
the screen never reads it.

Hook-level `onSuccess` (`:72-84`): `resetAllCachesOnPlaylistSwitch(queryClient)` then
`invalidateQueries([PLAYLISTS])`, then the caller's. That reset function
(`clear-react-query-cache.ts:108-128`) is the full flush and is enumerated in §5.4.

### 2.5 Delete — `DELETE /v1/hybrid-playlist/{id}`

`lib/services/playlist/useDeletePlaylistMutation.ts:38-50`. No body. Response
`{status, success, message}` (`:14-18`). Hook-level `onSuccess` invalidates `[PLAYLISTS]` only
(`:65-75`) — **no cache flush**, which is right: deleting a non-active playlist changes no content.
(It is also what happens when you delete the *active* one — see **Q-7**.)

### 2.6 The provider status check — `GET {providerUrl}/player_api.php?username&password`

`lib/services/xtream-code/useGetPlaylistStatusFromProviderQuery.ts:66-84`. A **bare `axios`**
(`:1, 74`) — no base URL, no auth header, no interceptors. Returns `response.data?.user_info ??
response.data` (`:83`), typed `{status, message?, active_cons?, max_connections?, trial?, exp_date?,
is_trial?}` (`:12-21`). The hook form exists (`:121-133`, key `[PLAYLIST_STATUS, url, username,
password]`, 1 min / 5 min) but **the only caller uses the bare function**, see §5.2.

### 2.7 What the playlists feature does *not* call

There is no validation endpoint and no status endpoint on our backend: the URL/credential check is
zod-only on the client (`lib/validations/ValidationsSchemas.ts:25-84`) and then whatever the create
endpoint says. There is no "test connection" step.

---

## 3. The creation flow — asynchronous, over Centrifugo

### 3.1 How it starts

`EnterPlaylistStep`'s submit → `handlePlaylistSubmit` (`AddPlaylistWizard.tsx:160-180`), which clears
the error, copies the four fields into wizard state, and `await`s
`createPlaylistMutation.mutateAsync(playlistFormDataToVariables(data))`.

On success (`:76-99`), in this order: clear `errorMessage`; **set `centrifugoData`** from
`{centrifugoToken, centrifugoChannel, centrifugoWsUrl, playlistId: id}`; then move to
`BUILDING_PLAYLIST`. Two separate `setWizardState` calls, so two renders.

`usePlaylistProgress` (`lib/hooks/usePlaylistProgress.ts:41-172`) reacts to that in a `useEffect`
whose deps are **token, channel and wsUrl — not `playlistId`** (`:161-165`). If any of the three is
missing or empty it returns without connecting (`:55-62`), leaving the state at its initial
`{status:'pending', progress:0, message:'Waiting for sync to start...'}` (`:48-52`) forever.

### 3.2 The channel, the token, and what is actually sent

- **URL**: `centrifugoWsUrl`, used verbatim (`:66`).
- **Token**: `centrifugoToken`, sent inside the one and only frame the client ever sends:
  ```js
  { id: 1, connect: { token: connectionData.centrifugoToken } }   // :73-80
  ```
- **Channel**: `centrifugoChannel` **is read into the hook's props, checked for emptiness at `:59`,
  listed as a dependency at `:163` — and never used for anything else.** No `subscribe` frame is
  ever sent; the client just logs whatever `message.connect.subs` contains (`:97-99`). This is the
  identical finding to the login socket (`MASTER_PLAN.md` §3, S1 note: "the channel is baked into
  the JWT"). The Kotlin client does the same — it builds a `CentrifugoCredentials` carrying
  `channel` (`KOTLIN/data/model/PlaylistDto.kt:292-301`) and never sends it
  (`KOTLIN/data/service/CentrifugoServiceImpl.kt:50-57`).

### 3.3 Message shapes

Handled, in this order (`usePlaylistProgress.ts:83-134`):

1. **Ping** — `Object.keys(message).length === 0`, answered with the literal `'{}'` (`:87-90`).
2. **Connect reply** — any `message.connect`; sets `isConnected = true` (`:93-101`).
3. **Push** — `message.push.pub.data`, accepted only when `data.type === 'playlist_create_status'`
   (`:104-107`):
   ```ts
   interface PlaylistProgressUpdate {                       // :6-19
     type: 'playlist_create_status'
     playlistId: string
     status: 'pending' | 'syncing' | 'success' | 'failed'
     progress: number      // 0-100
     message: string
     timestamp: string     // ISO 8601
     vodCount?: number; seriesCount?: number; liveCount?: number
     totalStored?: number; errorMessage?: string
   }
   ```
   Every field except `type`, `totalStored` and `timestamp` is copied into
   `PlaylistProgressState` (`:110-118`). **`playlistId` is not compared against the one we created**
   — any `playlist_create_status` on the socket is accepted. (The Kotlin client *does* compare,
   `CentrifugoServiceImpl.kt:86`.)
4. **Error frame** — `message.error` → `setError(message.error.message || 'Connection error')`
   (`:130-133`). The socket is left open and the wizard keeps waiting.

`ws.onerror` → `setError('WebSocket connection error')` (`:136-139`). `ws.onclose` → `isConnected =
false`, no error, no reconnect (`:141-145`). The `try/catch` around construction sets
`'Failed to connect'` (`:146-149`).

### 3.4 Progress states and what the UI shows

`status` never drives the bar — `progress` does. The four checklist rows tick at `>0 / >25 / >50 /
>75` (`BuildingPlaylistStep.tsx:16-21`), and the `message` string from the server is printed raw
underneath the percentage (`:55`).

| Condition | What the user sees |
|---|---|
| `centrifugoData` set, socket not yet open | bar at 0 %, `0% completed`, `Waiting for sync to start...`, **and** `Connecting to progress stream...` (`:57-59`) |
| connected, `status: 'pending'/'syncing'`, `progress: n` | bar at `n`%, the comet dots at `n-2`%, `n% completed`, the server's `message`, rows ticked per the thresholds |
| an `error` frame or `onerror` at any point | the red `Connection error: {error}` line appears **and the step stays** — this is not terminal |
| `status: 'success'` | see §3.5 |
| `status: 'failed'` | see §3.6 |

### 3.5 How it finishes

Two independent things happen on `success`.

**In the hook** (`:120-125`): a 1000 ms `setTimeout`, then `ws.close()`. Nothing else.

**In the wizard** (`AddPlaylistWizard.tsx:113-137`), on the effect that watches
`centrifugoProgress.status`: fire a toast reading `Welcome to Zebra \n Your playlist is ready`, then
move to `PLAYLIST_READY` with `status:'success'` and a `playlistData` built from
`vodCount/seriesCount/liveCount` plus **two literals that are never rendered**,
`epgCoverage: 'N/A'` and `lastUpdated: 'Just Now'` (`:132-133`; `PlaylistReadyStep.tsx:51-84` shows
only movies/series/live and `source`). `source` is `wizardState.playlistName || 'IPTV Provider'`.

`Explore Content` → `handleLetsGo` (`:204-251`), in order:
1. `useAuthStore.getState().setIsFirstTimeLogin(false)`;
2. `await getCurrentUser()` and, on `success`, re-`login({user, token: currentToken || '',
   isFirstTimeLogin:false, selectedPlaylist: data.selectedPlaylist})` — **this is how the new
   playlist becomes the active one in the store**; the client never selects it explicitly, the
   backend does;
3. `resetAllCachesOnPlaylistSwitch(queryClient)` (§5.4);
4. `await invalidateQueries([PLAYLISTS])`;
5. reset `centrifugoData` and the wizard to step 1;
6. `onComplete()` — which is `replace({name:'home'})` on the screen
   (`AddPlaylist.screen.tsx:26-29`) or, in the modal, `onComplete?.()` then `onClose()`
   (`AddPlaylistModal.tsx:41-44`), i.e. `refetch()` + the toast `Playlist added successfully`
   (`Playlist.screen.tsx:259-267`) and focus back to the Add card.

A failed `getCurrentUser` is caught and logged (`:230-232`); steps 3-6 still run, so the user reaches
home with a stale `selectedPlaylist`.

### 3.6 Failure and timeout

**`status: 'failed'`** (`AddPlaylistWizard.tsx:138-148`) → `PLAYLIST_READY` with `status:'error'` and
`errorMessage: progressUpdate.errorMessage || progressUpdate.message`. The error face of step 3 has
**no button and nothing focusable** (`PlaylistReadyStep.tsx:86-114`). In the modal host, Back closes
it (`useModalBackButton`); on the **`add-playlist` screen there is no Back handler at all** and the
sidebar is suppressed (`App.tsx:89`) — see **Q-8**.

**Timeout: there is none.** No timer anywhere in `usePlaylistProgress`, no `close` deadline, no
retry, no reconnect. A socket that opens and then goes quiet leaves the user on the progress bar
indefinitely, and the only text that ever changes is `Connecting to progress stream...`, which
disappears as soon as `isConnected` flips regardless of whether any progress ever arrives. A socket
that closes cleanly mid-sync sets `isConnected = false` but `progress > 0`, so **even that line does
not come back**. Identical shape to **KI-26** on the login socket.

---

## 4. Xtream / M3U credentials — what is stored, where, and who reads it

**There is no M3U path.** Every string in this feature is Xtream Codes: the wizard's own copy says
`Enter your Xtream URL to build your playlist and start watching.`
(`EnterPlaylistStep.tsx:134`), and the create body is `{url, username, password}`.

### 4.1 React

| Store | Shape | Written by |
|---|---|---|
| `useAuthStore().selectedPlaylist` | one `UserSelectedPlaylist` (§2.1), credentials as `username`/`password` | `login()` (`lib/stores/auth.store.ts:305-320`), `setSelectedPlaylist` (`:263-274`), `updateSelectedPlaylist` — a shallow merge (`:276-287`) |
| persisted copy | the whole auth blob in IndexedDB | `saveAuthStateToIndexedDB` on every mutator (`:269`, `:256`, …); `updateSelectedPlaylist` at `:276-287` is the **one mutator that does not persist** |
| React Query | `[['playlists'], {…}]` and `[['playlists'],'details',id]`, both persisted to `localStorage` under `REACT_QUERY_CACHE` (`lib/queryClient.ts:15-19`) | the two queries in §2 |

Consumers of `selectedPlaylist`'s **credentials** (`providerUrl` + `username` + `password`), i.e.
every place React talks to the provider directly:

1. `lib/services/content/useGetSeriesSeasonsVersionsQuery.ts:378-384` — Details' `get_series_info`
   (S7 already ported this).
2. `app/lives/components/LiveChannelDetails.tsx:50-59` — EPG (`get_short_epg`).
3. `app/player/components/PlayerControls.tsx:179-192` — EPG again, for the live player's info bar.
4. `lib/providers/PlayListXtreamCodeCheckProvider.tsx:37-70` — the hourly status check (§5.2).

Consumers of its **existence/validity** rather than its credentials:
`lib/auth/auth-flow.ts:67-70` (`hasPlaylist`, `playlistExpired`), `lib/auth/useAuthSnapshot.ts:15-27`,
`app/lives/Lives.screen.tsx:74-81` and `app/favorites/Favorites.screen.tsx:189-196` (both render
`IsEmptyPage` when it is null), `app/splash/Splash.screen.tsx:58-76`,
`lib/hooks/useAuthRefresh.ts:51-69` and `lib/utils/sync-auth-from-current-user.ts:28-29` (both prefer
the server's copy but fall back to the cached one when the server's fails
`hasValidSelectedPlaylist`).

The validity rule, used by all of the above: `id`, `providerUrl` and `username` all non-blank —
`lib/utils/selected-playlist.ts:7-16`. **`password` is not checked**, which is why a playlist with a
blank password still counts as "has a playlist" and then fails silently at the provider.

### 4.2 tvOS

Two stores, described in §9. In short: `PlaylistManager` (in-memory, KMP types, keyed on
`providerUrl` + `configUsername`) and the Keychain session blob read through `PersistedSessionReader`
→ `PlaylistCredentials`.

---

## 5. Expiry, and the "active playlist"

### 5.1 How expiry is detected and displayed

`lib/utils/format-expiration.ts:10-48`, the shared function, on `playlist.expireAt`:

```
!expireAt                 → { days: 0,        text: 'No expiration date',       isExpired: false }
diffDays = floor((expireAt - now) / 86_400_000)
diffDays < 0              → { days: diffDays, text: 'Expired N day(s) ago',     isExpired: true  }
diffDays === 0            → { days: 0,        text: 'Expires today',            isExpired: false }
diffDays > 0              → { days: diffDays, text: 'Expires in N day(s)',      isExpired: false }
```

Singular/plural is handled at `:31` and `:44`. Note `Math.floor` on a negative difference means an
expiry 30 minutes in the past yields `diffDays === -1` → `Expired 1 day ago`. And **`expireAt` may be
unix-seconds-as-a-string** (KI-20), in which case `new Date("1767225600")` is `Invalid Date`,
`diffMs` is `NaN`, every comparison is false, and the card silently prints
`Expires in NaN days`.

Consumers: the card's label and its red colour (`PlaylistCard.tsx:49, 126-129, 174`), the card's
`bg-gray-900` unfocused tint (`:121`), the short-press gate (`:68-72`), and
`buildAuthSnapshot`'s `playlistExpired` (`lib/auth/auth-flow.ts:68-70`) which feeds the Home header
card's `manage-playlist` variant (`:150`, `PublicHero.tsx:49-56`).

### 5.2 How expiry is refreshed

`PlayListXtreamCodeCheckProvider` (`lib/providers/PlayListXtreamCodeCheckProvider.tsx`), an app-level
provider whose effect re-runs on **`[selectedPlaylist, current, updateSelectedPlaylist]`** — i.e. on
every navigation (`:87`). It:

1. returns if there is no `selectedPlaylist` (`:32`);
2. hashes the credentials with `btoa(JSON.stringify({username, password, url}))` (`:37-43`);
3. reads `localStorage[PLAYLIST_STATUS_LAST_CHECK]` (`lib/constants/index.ts:7`) and checks whether
   more than **one hour** has passed or the hash changed (`:53-57`);
4. if so, `getPlaylistStatusFromProvider` (§2.6) and **`updateSelectedPlaylist({expireAt:
   data.exp_date, status: data.status})`** (`:67-70`), then stamps the timestamp.

Two things worth pinning: `updateSelectedPlaylist` is the one auth-store mutator that does **not**
persist to IndexedDB (`auth.store.ts:276-287`), so the refreshed expiry is lost on reload; and
`data.exp_date` is the provider's **unix-seconds string**, written into a field the rest of the app
parses as ISO — this is the mechanism behind the `NaN` above and behind KI-20's "expireAt holds ISO
**or** unix-seconds".

**The tvOS app has no equivalent of this provider.** The only two `player_api.php` callers are
`APP/Views/LiveTVChannels/LiveTVPageView.swift:1140` (EPG) and
`APP/Views/Detail/Handlers/DetailSeriesInfoLoader.swift:85` (`get_series_info`).

### 5.3 How the active playlist is chosen and changed

- **Chosen**: server-side. The client reads `isSelected` off the list rows and
  `selectedPlaylist` off `/v1/me`. Nothing on the client picks a default.
- **Changed, deliberately**: `PUT /v1/hybrid-playlist/{id}` (§2.4), fired from
  `handlers.confirmSelect` (`Playlist.screen.tsx:184-188`) after the confirm modal. The screen's own
  `onSuccess` (`:95-121`) then **re-fetches `/v1/me`** and writes
  `response.results?.data.selectedPlaylist || null` into the auth store (`:99-100`) — so the app's
  idea of the active playlist always comes from the server, never from the mutation's response. Then
  a toast `Playlist selected successfully`, close the modal, `refetch()`, and 100 ms later focus the
  card that was just selected (`:114-120`). A failed `getCurrentUser` is caught and logged (`:107-109`)
  — the toast is skipped but the modal still closes and the list still refetches, so the UI shows a
  new selection the store does not know about.
- **Changed, implicitly**: creating a playlist. The backend marks the new one selected and
  `handleLetsGo`'s `getCurrentUser` picks it up (§3.5).
- `onError` (`:122-130`): a toast `Failed to select playlist` — rendered with the **`CheckIcon`**,
  same as the success toast (`:126`).
- The card only opens the modal `if (!playlist.isSelected)` (`:165-169`), so re-selecting the active
  playlist is a no-op with no feedback.

### 5.4 What changing it invalidates

`resetAllCachesOnPlaylistSwitch(queryClient)` (`lib/utils/clear-react-query-cache.ts:108-128`), the
one function, called from `useSelectPlaylistMutation`'s `onSuccess` (`:74`) and from
`handleLetsGo` (`AddPlaylistWizard.tsx:234`):

1. `clearReactQueryCache` — `queryClient.clear()` **plus** every `localStorage` key containing
   `REACT_QUERY` / `tanstack-query`, preserving `splash_shown` and `navigation_stack`
   (`:22-96`);
2. `CacheManager.clearLiveWatchIdMap()` — the in-memory streamId→watchId map;
3. `useActiveHeroMoviesDetailsStore.clearMovieDetails()`, `useContentDetailsStore.reset()`,
   `usePlayerEpisodesStore.reset()` (which also clears its own localStorage key),
   `useWatchProgressStore.stopTracking()`;
4. `localStorage.removeItem('watchProgress_current')`.

Not touched: the auth blob in IndexedDB, `PLAYLIST_STATUS_LAST_CHECK` (so the hourly check does not
re-run immediately — but the credential hash changed, so it re-runs on the next navigation anyway),
and the navigation stack.

**The tvOS counterpart is one line:** `offlineCacheManager.clearSessionCaches()`
(`KOTLIN/viewmodel/PlaylistsViewModel.kt:156`), whose comment enumerates the prefixes it drops —
`section_, home_, minify_, continue_watching_, favorites_, livetv_, detail_, playlists_` — and which
emits `CacheEvent.SessionCleared` so `HomeViewModel` and `LiveTVViewModel` clear their in-memory
state. The Swift port must reproduce that fan-out against `ZebraCore/Query`'s prefix invalidation
(T1.7a) plus whatever S2/S7 hold in memory.

---

## 6. Screen states, focus, and Back

### 6.1 States

| State | React |
|---|---|
| **Guest** | the whole screen is replaced by `IsGuestUser` with `title="No playlists yet"`, `description="login to access your playlists or create a new one."` (`Playlist.screen.tsx:304-311`), which focuses its own Login button after 100 ms (`IsGuestUser.tsx:54-58`) and opens `LoginModal` |
| **Loading** | three `24.5625rem` `bg-shimmer rounded-3xl` squares in a `flex flex-wrap … justify-center` row — **not the grid**, so they do not line up with the loaded layout (`:39-47, 324-329`) |
| **Empty** (signed in, zero playlists) | the grid with **only** the Add card. There is no dedicated empty copy; the subtitle is the same `Manage Your Connected Sources Or Add A New One Anytime.` in both cases (`:319-321`) |
| **Error** | **none.** `isError` is never destructured (`:75`), so a failed list is indistinguishable from an empty one |
| **Success** | Add card + N playlist cards, 3 columns, `gap-3 gap-y-6 max-w-7xl mx-auto` (`:331`) |

Header: `Your Playlists` at `text-7xl font-bold` and the subtitle at `text-lg text-white/70`
(`:318-321`).

### 6.2 Focus

**On entry**: a `useEffect` on `[isLoading, isGuest]` that, once `!isLoading`, calls
`SpatialNavigation.setFocus(GRID.ADD_NEW)` — **with no delay**, despite the comment on the line above
saying "Small delay to ensure DOM is fully rendered" (`:271-278`). `focus-keys.ts:402` also registers
`playlist → GRID.ADD_NEW` as the screen's default focus key.

**After each action**:

| Action | Focus lands on | Delay | Site |
|---|---|---|---|
| Select confirmed | the selected card | 100 ms, after `refetch()` resolves | `:114-120` |
| Select cancelled / Back | the same card | 100 ms | `:208-218` |
| Delete confirmed | **nothing — the handler never runs**, see **Q-3** | — | `:225-233` |
| Delete cancelled / Back | the same card | 100 ms | `:234-237` |
| Details closed | the same card | 100 ms | `:242-250` |
| Add-modal closed | the **Add** card | 100 ms | `:252-257` |
| Dropdown closed | the card it belongs to | 100 ms | `PlaylistCard.tsx:110-114` |
| Dropdown action chosen | whatever the resulting modal autofocuses | — | `PlaylistCard.tsx:98-108` |
| Wizard step 1 → 2 | nothing is focusable on step 2 | — | `BuildingPlaylistStep.tsx` |
| Wizard step 2 → 3 (success) | `Explore Content` | 100 ms, guarded by `doesFocusableExist` | `PlaylistReadyStep.tsx:33-43` |
| Wizard step 2 → 3 (error) | **nothing is focusable** | — | `PlaylistReadyStep.tsx:86-114` |
| Window regains focus | `lastFocusedKeyRef.current`, which is always `null` | 50 ms | `:284-300` |

The grid scrolls itself: both card types compute
`elRect.top - containerRect.top + scrollTop - 100` and assign `scrollTop` inside a
`requestAnimationFrame` on focus (`AddNewPlaylistCard.tsx:21-29`, `PlaylistCard.tsx:31-39`). Per the
KI-40 lesson (a scroll-observing mask made the tvOS focus engine navigate by itself) **this is not to
be ported literally** — the S2 `StickyScrollList` construction is the tvOS answer.

### 6.3 Back, step by step

Back is a global intent (`platforms/webos/keymap.ts` → the navigation engine); no screen in this
feature registers a handler except through `useModalBackButton`.

| Where | What Back does |
|---|---|
| Grid, nothing open | pops the route — back to whatever pushed `playlists` |
| Card dropdown open | closes the dropdown (its own capture-phase listener, `PlaylistCardDropdown.tsx:98-112`) |
| Confirm-select / confirm-delete / details modal | closes it, and the corresponding `close*` handler restores focus (`useModalBackButton`) |
| Add-playlist **modal**, step 1 | closes the whole wizard (`AddPlaylistModal.tsx:21`) — **but not while a text field has focus**, because `useModalBackButton` exempts `INPUT` (`:20`) |
| Add-playlist **modal**, step 2 (building) | closes the modal. `centrifugoData` is *not* reset by `onClose`, but the hook's cleanup closes the socket on unmount (`usePlaylistProgress.ts:154-160`). The playlist keeps building server-side |
| Add-playlist **modal**, step 3 | closes the modal — and `handleComplete` never runs, so **the "Playlist added successfully" toast and the `refetch()` are skipped** |
| `add-playlist` **screen**, any step | nothing in the feature handles it; the route's own pop applies, and the sidebar is hidden (`App.tsx:89`) |

---

## 7. The Swift side as it stands

### 7.1 `Views/Playlists/PlaylistsContentView.swift` (742 L)

Structure: a `NavigationStack` (`:123`) over `ZebraIPTVTheme.Colors.background`, gated on
`authGate.isAuthenticated` (`:99-101, 128`) with a `guestView` fallback (`:687-724`). Header
(`:336-350`): `Your Playlists` at **SF 51 bold**, and a subtitle that — unlike React — **changes with
emptiness** (`:71-76`): `Manage your connected sources or add a new one anytime.` vs
`Add your first playlist to explore all your channels, movies, and shows`.

Grid (`:354-390`): a `LazyVGrid`, 3 fixed columns of `UIScreen.main.bounds.width / 5` (**384 pt at
1080p — within 9 pt of React's 393 px**), spacing `Spacing.xxLarge * 1.5` = 48 (`:78-91`). The Add
tile is emitted first and separately (`:359-362`), then the real tiles, then **skeleton tiles that
top the row up to five** while loading (`:372-378`) — a better loading state than React's three
free-floating shimmers, because they sit in the grid. `.animation(.easeInOut(0.25))` on both the id
list and `isLoading` (`:380-381`).

`PlaylistTileContent.swift` — the tile. Focus flips the fill to `white100` and the ink to
`background` (`:53-56, 62, 69, 111-112`); unfocused is `white.opacity(0.04)`, or
`white.opacity(0.2)` when expired. Border: `error90` when expired, `white100` when selected, else
none, `lineWidth 2` (`:24-35, 114-116`). Title SF 38 bold, 2 lines, `minimumScaleFactor(0.9)`
(`:67-73`); the Add tile's label is SF 25 bold with an 80×80 `plus` glyph (`:49-64`).
`Selected playlist` + `checkmark.circle.fill` (or `exclamationmark.triangle.fill` when expired) at SF
23 bold (`:77-97`). `PlaylistTileButtonStyle` scales 1.08 over 0.2 s (`PlaylistTileButtonStyle.swift:10-11`).

**The tvOS expiry label is a three-tier scale React does not have** (`PlaylistTileContent.swift:124-138`):
`< 0` → `Expired N day(s) ago` in `error90`; `== 0` → `Expires today` in `error90` (React says
`isExpired: false` here); `<= 3` → `Expires in N days` in `warning`; else green. The threshold and the
colours are shipped UI and are the ones to keep under ground rule 4.

Interaction: the Add tile is a plain `Button` (`:411-417`); a real tile is a **`Menu` with a
`primaryAction`** (`:419-432`) — tvOS's native long-press menu, which is how the app already gets
React's press-and-hold dropdown without a hand-rolled timer. Menu items: `Detail` /
`Remove` / `Cancel` (`:622-653`) — **there is no `Select` item**, because the primary action *is*
select. Tap routing (`:458-476`): Add → the modal; **expired → a toast**
`This playlist has expired.\nPlease update it to watch.` with
`exclamationmark.triangle.fill` in `error90`; otherwise set `pendingSelectionId` and
`selectPlaylist(id:)`.

**There is no confirm-select modal and no confirm-delete-then-focus dance**: selection is immediate,
and the success toast `Playlist selected.\nYou can start watching now.` fires from an
`onReceive($state)` that waits for `!isLoading && error == nil && the id is selected` (`:271-279`).
Delete does have a confirmation (`PlaylistDeleteConfirmationModal.swift`) whose default focus is
**Cancel** (`:51, 107`), matching React.

There is also a second, unused context-menu implementation: `AnchoredContextMenu` driven by
`isContextMenuVisible`/`longPressTarget`/`tileFrames` (`:198-210, 560-619`) — `presentContextMenu` is
**never called** (grep: defined `:560`, zero call sites), so `TileFramePreferenceKey`, the
`playlistArea` coordinate space and `contextMenuItems(for:)` are all dead weight carried by every
render.

### 7.2 `Views/AddPlaylist/AddPlaylistOverlay.swift` (248 L) + `ViewModels/AddPlaylistPresenter.swift` (210 L)

The overlay is a global one — mounted once at `Views/Navigation/SidebarNavigationView.swift:59` and
again inside `FirstPlaylistFlowView` (`Views/Onboarding/Intro/IntroView.swift:51`) — and it shows
whichever of four things applies (`AddPlaylistOverlay.swift:19-112`): the success modal, an error
branch, the progress modal, or the form. **Two of those four branches compute an `errorMsg` string
and then render nothing at all** (`:39-54` and `:59-77`): the `let errorMsg = …` is followed by a
closing brace. So a creation error shows an empty black scrim, and after 3 s
`handleProgressStatusChange` dismisses it (`:191-198`).

`AddPlaylistPresenter` is the form model and it is genuinely good — it is React's zod schema plus
React's URL-credential extraction in one place, and it is already pure and testable:
`resolvedUsername`/`resolvedPassword` prefer the URL's query params over the typed fields
(`:51-65`), `shouldShowCredentialFields` mirrors React's visibility rule (`:42-44`),
`createButtonEnabled` is `validURL && username != nil && password != nil` (`:46-49`),
`normalizedUrl` **prepends `http://` when no scheme is present** (`:166-174`) — React does not, it
just fails zod's `.url()` — and `sanitizedCredential` accepts **`pass` as well as `password`**
(`:185`), which React does not.

`AddPlaylistModal.swift`: title `Add Your First Playlist` / `Add Playlist` (`:67`), subtitle
`Enter your Xtream URL to build your playlist and start watching.` (`:73`) — verbatim React. Four
`CustomTextField`s (`:80-119`), then `Create Playlist` (disabled / spinner / enabled) and `Cancel`
(`:123-143`). Entry focus is **URL, after 100 ms** (`:194-196`) — React focuses the *name* field.
It then auto-advances focus: username → password when username becomes non-empty (`:150-157`), and
→ the Create button whenever all required fields are filled (`:154-167`). `.onExitCommand { onCancel() }`
(`:208-210`).

`PlaylistCreationProgressModal.swift`: `Building Your Playlist` /
`We're syncing your server and loading your content — almost ready` (`:72-82`), a 20 pt bar animated
`.easeInOut(0.3)` (`:134-153`), `{n}%` in `white60`, and **five step buckets with four labels**
(`:33-62`): `0..<30 / 30..<40 / 40..<75 / 75..<85 / 85...100` gating
`Fetching streams from provider`, `Synchronizing categories`, `Synchronizing streams`,
`Creating hybrid structure`. Active step gets a pulsing ring (`:164-179`).

`PlaylistSuccessModal.swift`: `Your playlist is ready`, the name, `Movies: / Series: / Live
Channels:` and a `Let's Go` button (`:43-92`), autofocused on appear (`:104`) with
`.onExitCommand { onLetsGo() }` (`:110-112`) — so Back and the button do the same thing, which is the
right answer for a card with one action.

`handleLetsGo` (`AddPlaylistOverlay.swift:214-232`): clear the local progress, `clearCreationProgress()`,
`refresh()`, `presenter.cancel()`, `fireComplete()`, then
`navigationViewModel.selectItem(.home, forceReload: true)` — the tvOS equivalent of React's
`replace({name:'home'})`. **It does not re-fetch `/v1/me`**, which is React's step 2 and the thing
that makes the new playlist the store's active one.

### 7.3 `Managers/PlaylistManager.swift` (278 L)

A `@MainActor` singleton holding `[Shared.UserPlaylist]` and a selected id **in memory only** —
no disk, no keychain, no `UserDefaults` (`:13-14`). Rebuilt from scratch on every launch.

- `savePlaylists(_:)` (`:26-69`) — merges in a preserved `configPassword` when the incoming row's is
  empty, with the comment explaining why: *"The playlist-listing API endpoint does not return
  configPassword (security)"* (`:27-29`). Then recomputes the selected id from `isSelected`.
- `getPlaylistCredentials(id:)` (`:85-119`) — rebuilds `scheme://host:port` from `providerUrl`,
  dropping path and query, and resolves the password in three tiers: `configPassword`, then
  `accountInfo?.password`, then **the `password` query param of the provider URL** (`:109-116`).
- `storeSelectedPlaylistPassword(url:username:password:)` (`:123-189`) — the write path used by the
  login flows. Matches on `providerUrl == url && configUsername == username`; if nothing matches it
  **fabricates a playlist** with a fresh UUID, `title = URL(string:url)?.host ?? "Playlist"`,
  `isSelected: true`, `status: .success` and zero counts (`:159-186`).
- `getSelectedPlaylistCredentials()` (`:193-198`), `addPlaylist(_:)` (`:202-236`),
  `selectPlaylist(id:)` (`:240-272`), `clearAllPlaylists()` (`:274-277`).

Five of its nine methods exist only to rewrite one field of an immutable Kotlin struct, which is why
the file is 278 lines of `Shared.UserPlaylist(...)` re-construction. The Swift replacement is a
value type with `var`s and is roughly 40 lines.

### 7.4 `ViewModels/PlaylistsViewModelWrapper.swift` (416 L)

A thin `ObservableObject` over `Shared.PlaylistsViewModel`, obtained from `DIHelper` (`:59`) and
observed through `Shared.FlowHelpersKt.collectFlow` (`:340-361`). Everything is KMP-backed:
`refresh`, `loadMore`, `selectPlaylist`, `fetchPlaylistDetails`, `deletePlaylist`,
`createPlaylist(title:url:username:password:)`. Notable Swift-side behaviour:

- **it is the writer that keeps `PlaylistManager` alive**: every state emission ends in
  `PlaylistManager.shared.savePlaylists(updatedPlaylists)` (`:359`);
- `ensureSingleSelected` (`:364-369`) defends against the server returning two selected rows;
- `creationProgress` is **sticky** — `kotlinState.creationProgress ?? self.state.creationProgress`
  (`:357`), so a state update that drops the progress does not close the modal;
- `createPlaylist` writes an **optimistic local row** with a client UUID and `status: .pending`
  before calling Kotlin (`:204-256`), which is why the grid grows a tile the moment you submit;
- `createPlaylist(name:url:)` (`:259-318`) is a **second, dead overload** — it builds the optimistic
  row and never calls Kotlin at all. Zero call sites.

The Kotlin side (`KOTLIN/viewmodel/PlaylistsViewModel.kt`) is where the real behaviour lives:
`loadPlaylists()` in `init` (`:69-72`), `onPlaylistSelected` → remote PUT → `clearSessionCaches()` →
local re-mark (`:139-173`), `createPlaylist` → `startListeningToProgress` +
`setSelectedPlaylist` (`:184-207`), and the progress subscription itself
(`:213-244`, `:272-295`). Its `PlaylistsRepositoryImpl` is **cache-first with no TTL**
(`:41-49`) — `getPlaylists` returns the cached page if one exists and never revalidates, which is why
`refresh()` (which calls the same use case) can return stale data; the disk keys are
`playlists_page_{n}_v1` and `playlist_{id}_v1` (`KOTLIN/data/local/PlaylistsLocalDataSource.kt:23-24`).

### 7.5 What is missing versus React

| React has | tvOS |
|---|---|
| a confirm-**select** modal | absent — selection is immediate (arguably better; ask) |
| a **details** modal fed by `GET /v1/hybrid-playlist/{id}` | present (`PlaylistDetailPopupView.swift`) but reads the *list* row's fields: `Type:` shows `serverInfo?.url` (`:108`) — where React shows `providerUrl` — and there is no `Provider`, `Username` or `Password` row at all |
| `Select` in the card menu | absent (primary action) |
| a subscription gate on **Add** (`!subscriptionActive → subscription-end modal`, `Playlist.screen.tsx:158-159`) | **absent** — the Add tile always opens the wizard |
| the hourly provider status refresh (§5.2) | absent |
| `/v1/me` re-fetch after select **and** after create | select: absent; create: absent |
| `Playlist added successfully` / `Playlist selected successfully` / `Failed to select playlist` / `Failed to delete playlist` / `The playlist has been deleted successfully` toasts | different copy: `Playlist selected.\nYou can start watching now.` (`PlaylistsContentView.swift:278`), `Playlist removed successfully.` (`:326`); no add-success toast, no failure toasts |
| a rendered error for a failed create | the branch exists and **renders nothing** (§7.2) |
| pagination (`perPage: 100`, so effectively none) | `loadMore()` exists on the wrapper (`:99-102`) and has **zero callers** in the view |

And the reverse — things tvOS has that React does not: skeleton tiles inside the grid, the expired-tile
toast, the three-tier expiry colour scale, `Cancel`-first delete focus, `.onExitCommand` on the
success modal, and a native long-press menu instead of a hand-rolled 300 ms timer.

---

## 8. `PlaylistManager`'s readers — the whole list

This is the reason S8 is not a leaf slice. Nine sites in eight files; **all of them must be
repointed in one commit**, because the moment `PlaylistsViewModelWrapper` stops writing at `:359` the
store goes permanently empty and Live TV's EPG, Details' provider merge and Favorites' empty-state all
change behaviour silently.

| # | Site | Direction | What it does |
|---|---|---|---|
| 1 | `tvOSApp.swift:492` (`storeServerPlaylist`) | **write** | app boot: `SessionBootstrapper`'s `onServerPlaylist` hook (`:73-81`) stores the `/v1/me` playlist's credentials |
| 2 | `tvOSApp.swift:522` | **write** | same function: mirrors the whole playlist into the KMP list |
| 3 | `ViewModels/OnboardingViewModelWrapper.swift:260-261` | **write** | mid-session login (the surviving KMP login path, S1c §5.3 / KI-39) |
| 4 | `Components/LoginFlowModifier.swift:207, 226` | **write** | the other mid-session login copy — the in-app login modal reached from Account and Live TV |
| 5 | `ViewModels/PlaylistsViewModelWrapper.swift:359` | **write** | every Kotlin state emission; the steady-state writer |
| 6 | `ViewModels/AccountViewModel.swift:85` | **wipe** | `clearAllLocalStorage()` on logout, next to `AuthSessionStore.shared.clear()` (`:81`) |
| 7 | `ViewModels/FavoritesViewModelWrapper.swift:153-155` | **read** | `loadPlaylists()` → `hasPlaylists` and `allPlaylistsExpired` drive `.empty(.newUser)` / `.empty(.expiredPlaylists)` (`:158-175`) |
| 8 | `Views/LiveTVChannels/LiveTVPageView.swift:1129` | **read** | `getSelectedPlaylistCredentials()` → the EPG request `player_api.php?action=get_short_epg&stream_id=…&limit=7` (`:1140-1147`) |
| 9 | `Views/Detail/Handlers/DetailPlaylistHandler.swift:11, 15` | **read** | `getSelectedPlaylist()` + `getSelectedPlaylistCredentials()` → `hasPlaylists`, `selectedPlaylistCredentials`, `isPlaylistExpired`; **polled every 2 s** while a Details screen is open (`Views/Detail/DetailContentViewRefactored.swift:1876-1881`) |

One indirect dependency worth naming: `Views/ContentFeedView.swift:436-438` eagerly calls
`playlistsViewModel.ensureInitialized()` with the comment *"so PlaylistManager is populated before any
detail page navigation (avoids 'no playlist' false negative)"*. That line is a workaround for the
fact that the credential store is populated by a **screen's** view model rather than by the session.
S8's converged store removes the need for it, and the line should go in the same commit.

Reader 9 dies with the old Details screen, but that screen is still compiled and still reachable from
Favorites/Genre/Person (S7 note, `MASTER_PLAN.md` §3 S7 entry), so S8 cannot assume it is gone.

---

## 9. The two credential stores

### 9.1 Store A — `PlaylistManager` (KMP-shaped, in-memory)

Described in §7.3. Properties that matter for convergence:

- **volatile** — rebuilt from `/v1/me` at boot (site 1/2 above) and then continuously overwritten by
  the playlists screen's view model (site 5). Nothing persists it.
- **holds every playlist**, not just the selected one, and answers `loadPlaylists()` for Favorites'
  "all expired" check.
- **normalises the URL**: `getPlaylistCredentials` strips path and query to `scheme://host:port`
  (`:91-106`). That is what the EPG and `get_series_info` callers need, because `providerUrl` from the
  server may be a full `get.php?...` URL.
- **three-tier password resolution** including the URL query param (`:109-116`).
- keyed on `providerUrl` + `configUsername` (`:129`), not on `id`.

### 9.2 Store B — `PersistedSessionReader` → `PlaylistCredentials` (S7)

`ZebraIPTV/Packages/ZebraKit/Sources/ZebraCore/Session/PersistedSessionReader.swift` — a read-only
decoder over the same Keychain blob `SessionStore` writes (`:40-43`), carrying a banner that says it
is transition scaffolding for S11 (`:1-23`). `PlaylistCredentials`
(`.../Models/Content/ProviderSeriesInfo.swift:130-162`) is a three-field value —
`providerUrl`, `username`, `password` — whose failable init applies **React's** validity rule
(`:143-154`): id, provider URL and username all non-blank. It also offers `normalizedProviderUrl`,
which only trims trailing slashes (`:157-161`) — it does **not** strip a path or query the way
`PlaylistManager` does.

The wiring is `Views/Navigation/SidebarNavigationView.swift:1136-1153`:

```swift
let reader = PersistedSessionReader()
model = DetailsViewModel(
    …
    gate: reader.authSnapshot(),
    credentials: PlaylistCredentials(reader.snapshot()?.selectedPlaylist),
    …
)
```

Properties: **persistent** (Keychain), **single playlist only** (`SessionSnapshot.selectedPlaylist`),
refreshed only when `/v1/me` is re-read, and completely unaware of `PlaylistManager`.

### 9.3 What converging them requires

They disagree on four axes, and each needs a decision in the spec:

1. **Scope.** Store A holds a list; store B holds one. Favorites (reader 7) needs the list to answer
   "are they *all* expired". Either the converged store keeps a list, or Favorites' rule changes to
   "the active one is expired" — which is what React actually does
   (`app/favorites/Favorites.screen.tsx:189`: `if (!selectedPlaylist)`, no all-expired branch at all).
   **React's answer is the simpler one and it is already the behaviour we are porting.**
2. **Lifetime.** Store A is volatile and populated by a screen; store B is persisted and populated by
   the session. The converged store must be session-owned, so that Live TV's EPG works on a cold
   launch that never opens the playlists screen (today it works only because of
   `ContentFeedView.swift:436-438`).
3. **URL normalisation.** `PlaylistManager.getPlaylistCredentials` produces `scheme://host:port`;
   `PlaylistCredentials.normalizedProviderUrl` produces the URL minus trailing slashes. S7's
   `SeasonMerge` builds `{normalizedProviderUrl}/series/{u}/{p}/{id}.{ext}` from the latter, and the
   shipped `DetailSeriesInfoLoader` builds its request from the former. **If a provider's
   `providerUrl` carries a path, the two produce different URLs and only one of them works.** The
   converged type needs both accessors, named for their purpose (`apiBaseUrl` vs `providerUrl`), and
   a test with a `get.php?username=…` URL.
4. **Password provenance.** Store B takes `password` straight off `UserSelectedPlaylist`. Store A
   falls back to `accountInfo.password` and then to the URL's query param. React only ever reads
   `selectedPlaylist.password` (§4.1), so store B matches React — but store A's fallbacks exist
   because the *list* endpoint omits the password (`PlaylistManager.swift:27-29`), which is a real
   server behaviour the list screen has to live with. Keep the fallbacks in the list model, not in
   the session model.

The end state is: **one session-owned `SelectedPlaylist` value** in `ZebraCore/Session`, exposed as
`PlaylistCredentials` for the two provider callers (Details' merge, Live TV's EPG) and as a
`hasPlaylist`/`playlistExpired` pair for the gates — plus a separate, screen-owned list model in
`FeaturePlaylists`. `PlaylistManager.swift`, `PlaylistsViewModelWrapper.swift`,
`AddPlaylistPresenter.swift` and the whole of `KOTLIN/` go in the same commit, and
`PersistedSessionReader`'s banner (`:17-19`) is one of the two things S11 then deletes.

---

## 10. `CentrifugoClient` — what the playlist flow needs on top

`ZebraIPTV/Packages/ZebraKit/Sources/ZebraCore/Realtime/CentrifugoClient.swift`. Its own doc comment
(`:15-31`) is the accurate specification: opens the socket, sends **one** connect frame, answers
`{}` pings with `{}`, waits for the login push; no reconnect, no retry, no backoff, no timeout, no
`subscribe`, no heartbeat, no channel validation, no HTTP fallback. Single-use —
`connect(using:)` returns an already-finished stream on a second call (`:61-65`).

**What already fits the playlist flow, unchanged:**

- the transport seam (`WebSocketTransport`, `WebSocketTransport.swift:30-37`) including the
  synthesized `1006` on an abnormal close (`:43-50`);
- the connect frame, byte for byte — `{"id":1,"connect":{"token":"…"}}` (`:146-148`) is exactly what
  `usePlaylistProgress.ts:73-80` sends;
- the ping/pong rule — an object with zero keys, answered with `{}` (`:171-174`), matching
  `usePlaylistProgress.ts:87-90`;
- the connect-reply rule — any `connect` key means connected, contents ignored (`:177-181`), matching
  `:93-101`;
- the error-frame rule — `error.message` with a fallback, socket left open (`:190-195`), matching
  `:130-133`;
- **no subscribe**, which is correct for both flows (§3.2);
- single-use, which is also correct: React builds a new `WebSocket` per creation attempt.

**What the playlist flow needs that is not there:**

1. **A second push type.** `handlePush` (`:202-225`) hard-codes the login contract: it gates on
   `CentrifugoPushType.isLogin(payload.type)` (`:209`) and decodes `CentrifugoLoginPush`
   (`:213`). The playlist flow needs `type == "playlist_create_status"` decoded into a
   `PlaylistProgressUpdate`. The clean shape is to make the client **generic over its push payload**
   (a `CentrifugoPushDecoder` protocol with `accepts(type:)` + `decode(_:)`), leaving the login
   decoder as one conformance. Do **not** add an `if` for playlists next to the login `if`: the two
   flows must not be able to see each other's pushes.
2. **A different terminal rule.** The login client closes the socket the instant a push decodes
   (`:224`). The playlist socket must stay open across many pushes and close only on
   `status ∈ {success, failed}` — and React waits **1000 ms** before closing (`usePlaylistProgress.ts:120-125`).
3. **A different credentials type.** `connect(using:)` takes `LoginOrRegisterResults`
   (`Models/AuthPayloads.swift:5-10`), which carries `loginRequestId`. The playlist flow's
   credentials come off `CreatePlaylistResponse.results`. Extract a small
   `CentrifugoConnection {token, channel, wsUrl}` and have both call sites build one; `channel`
   is carried and unused in both, exactly as in React and in Kotlin.
4. **Nothing else.** No reconnect, no timeout, no subscribe, no `playlistId` filter — **React has
   none of those and neither should the port** (rule 2). The `playlistId` filter is the one place
   Kotlin is stricter (`CentrifugoServiceImpl.kt:86`); adopting it would be an improvement over
   React and therefore a decision for the owner, not for the spec (**Q-11**).

**Can the login frame set stay untouched? Yes.** Nothing above changes the connect frame, the pong,
the connect-reply handling, the error frame, the close-code table
(`CentrifugoEvent.swift:93-107` — only `3012`, `3500`, `3501` speak) or `CentrifugoPushType`
(`:51-67`, which carries the hard-won "two spellings" note). The only edits inside
`CentrifugoClient.swift` are at the two seams named in 1-3, and each is a substitution, not a change
of behaviour: the login path keeps its current decoder and its current close-on-push rule as the
default conformance. Every existing `CentrifugoClient` test should still pass unmodified — if one
does not, the refactor went too far.

---

## 11. Things that look wrong — for the owner to classify

Per `skills/react-quirk-triage.md`, these are **not** classified here. Numbered `Q-n`; the ones I am
confident are bugs are drafted for `KNOWN_ISSUES.md` (the next free number is **KI-57**).

**Q-1 — The playlists screen has no error state at all.** `Playlist.screen.tsx:75` destructures only
`data`, `isLoading`, `refetch`. A 500 on `GET /v1/hybrid-playlist` renders a grid containing nothing
but the Add card — indistinguishable from a brand-new account, and the user's existing playlists
appear to have been deleted. Guess: **bug**. The shipped tvOS app is no better (the Kotlin state
carries `error`, and `PlaylistsContentView` never reads it — grep: `state.error` appears only in
`AddPlaylistOverlay.swift`).

**Q-2 — A creation failure on tvOS renders an empty black screen.** Both error branches of
`AddPlaylistOverlay.swift` compute an `errorMsg` and then have an empty body (`:39-54`, `:59-77`); the
scrim at `:22` still covers the app, and `handleProgressStatusChange` dismisses it 3 s later
(`:191-198`). Guess: **bug**, and a shipped-side one rather than a React one — recorded so the port
does not lift it. → *KI-57*

**Q-3 — React's "focus the next playlist after a successful delete" is unreachable.** The success
path closes the modal by setting state directly (`Playlist.screen.tsx:133-138`), so
`handlers.closeDelete` — the only reader of `wasDeleteSuccessfulRef` — never runs, and the branch at
`:225-233` is dead. After a delete, focus is wherever the removed card used to be, i.e. nowhere.
Guess: **bug**. tvOS handles this by calling `focusAddTile()` explicitly
(`PlaylistsContentView.swift:325`). → *KI-58*

**Q-4 — `lastFocusedKeyRef` is never assigned** (`Playlist.screen.tsx:61`), so the window-focus
refetch's focus restoration at `:287-294` is a no-op. Guess: **bug**, harmless on a TV where the
window never loses focus. Related: the query is configured `refetchOnWindowFocus: false` at `:79`
*because* it caused focus loss, and then a hand-rolled window-focus refetch is added at `:284-300`.
Guess: **dead code to not port**.

**Q-5 — The select-failure toast uses a green check icon.** `Playlist.screen.tsx:124-129` renders
`CheckToast` with a `CheckIcon` for the message `Failed to select playlist`. Same for
`Failed to delete playlist` (`:142-147`). Guess: **bug**, cosmetic.

**Q-6 — Pressing an expired playlist does nothing, with no explanation.** `PlaylistCard.tsx:68-72`
short-circuits on `expirationInfo.isExpired`; there is no toast, no modal, no disabled styling beyond
the darker tint. The tvOS app shows a toast instead
(`PlaylistsContentView.swift:463-469`). Guess: **the tvOS behaviour is right and React is the bug** —
but the owner should confirm, because "expired playlists are simply inert" may be intentional.

**Q-7 — Deleting the *active* playlist flushes nothing.** `useDeletePlaylistMutation.ts:65-75`
invalidates `[PLAYLISTS]` and stops; `resetAllCachesOnPlaylistSwitch` is not called and
`/v1/me` is not re-read, so `useAuthStore.selectedPlaylist` still names a playlist that no longer
exists, `hasPlaylist` stays `true`, and every feed row stays in cache. Guess: **bug**, and a
user-visible one (Home keeps showing content from a deleted source). → *KI-59*

**Q-8 — The wizard's error card is a dead end on the `add-playlist` screen.** `PlaylistReadyStep.tsx:86-114`
renders no button; the sidebar is suppressed for that route (`App.tsx:89`); the screen registers no
Back handler. In the *modal* host Back rescues the user (`AddPlaylistModal.tsx:21`). Since the
`add-playlist` route is where a first-ever user lands after paying
(`WizardLogin.screen.tsx:340-345`), this is the worst-placed instance of it. Guess: **bug**. → *KI-60*

**Q-9 — The creation socket has no timeout and no reconnect** (§3.6). Same shape as **KI-26** on the
login socket, and the owner already ruled once that KI-26 is ported as-is. Recording it so the
ruling is explicit for this flow too, because the exposure is different: a login can be retried with
*Resend Link*, whereas a stalled creation has no visible action at all. Guess: **bug**, but possibly
one the owner wants left alone for parity. → *KI-61*

**Q-10 — `usePlaylistProgress` ignores `playlistId`** (`:104-118`) while the Kotlin client filters on
it (`CentrifugoServiceImpl.kt:86`). With one socket per creation this cannot currently misfire.
Guess: **latent bug**; adopting Kotlin's filter would be an improvement over React and therefore
needs a ruling.

**Q-11 — `centrifugoChannel` is requested, transported, dependency-tracked and never used** — in
React (`usePlaylistProgress.ts:59, 163`), in Kotlin (`PlaylistDto.kt:292-301`) and in the shipped
Swift wrapper. Identical to the S1 finding. Guess: **dead field**; carry it, do not act on it.

**Q-12 — Two different expiry formatters in one feature.** The card uses
`lib/utils/format-expiration.ts:10-48` (day granularity, `Expired N days ago`); the details modal
uses its own local one (`PlaylistDetailsModal.tsx:29-61`, day+hour granularity,
`Less than a minute`). They disagree for anything under 24 hours: the card says `Expires today`, the
modal says `7 hours`. Guess: **oversight**; the owner should pick one, and the tvOS three-tier
colour scale (§7.1) is a third opinion that also needs folding in.

**Q-13 — `expireAt` can be a unix-seconds string, and the shared formatter produces `NaN`.**
`PlayListXtreamCodeCheckProvider.tsx:67-70` writes the provider's `exp_date` (unix seconds as a
string) into `expireAt`; `formatExpiration` does `new Date(expireAt)` (`:19`), which is `Invalid
Date` for `"1767225600"`, so the card renders `Expires in NaN days` and `isExpired` is `false` —
i.e. **an expired playlist becomes selectable again after the hourly check runs.** This is KI-20's
consequence made visible. The shipped tvOS `PlaylistDetailPopupView.expirationText` handles both
forms explicitly (`:176-207`), and `PlaylistItemUIModel.parseDate` handles only ISO (`:52-56`).
Guess: **bug**, and the highest-severity one in this document. → *KI-62*

**Q-14 — `is_trial` is a string and is tested for truthiness**, so `"0"` renders `Trial: Yes`
(`PlaylistDetailsModal.tsx:126`). Kotlin gets this right with `FlexibleBooleanSerializer`
(`PlaylistDto.kt:40-69`) and the shipped Swift modal reads the parsed bool
(`PlaylistDetailPopupView.swift:170`). Guess: **bug** in React only.

**Q-15 — The provider password is displayed in plain text** in the details modal
(`PlaylistDetailsModal.tsx:122`), on a TV screen. The shipped tvOS modal does **not** show it
(`PlaylistDetailPopupView.swift:108-116`). Guess: this is a **product decision**, not a bug — the
owner should say whether the tvOS omission is deliberate (I suspect it is, and that the port should
keep the omission).

**Q-16 — React gates the Add button on an active subscription; tvOS does not.**
`Playlist.screen.tsx:158-159`: `!subscriptionActive` → open the subscription-end modal instead of the
wizard. `PlaylistsContentView.swift:458-462` has no such gate. Since S9 owns subscription, this
needs a ruling now: **does S8 add the gate, or does S9?** My guess: S8 adds the *decision function*
(it is pure and it belongs with the screen) and leaves the modal itself to S9, behind a callback.

**Q-17 — Two entry points, two focus orders, two default fields.** React's wizard focuses
`PLAYLIST_NAME_INPUT` (twice — `useFocusOnMount` at 200 ms and a raw timer at 300 ms,
`EnterPlaylistStep.tsx:95, 98-111`); the shipped tvOS modal focuses **URL** at 100 ms
(`AddPlaylistModal.swift:194-196`) and then auto-advances focus as fields fill (`:150-176`). The
tvOS behaviour is materially better on a remote (the name field is optional; landing on it means one
extra Down press for every user). Guess: **keep tvOS**, ground rule 4 — but it is a visible
behavioural difference from React, so it is recorded rather than assumed.

**Q-18 — The progress step labels and thresholds differ between the two apps** — React
`>0/>25/>50/>75` over `Connecting to your server... / loading playlist data / parsing playlist /
Almost there!` (`BuildingPlaylistStep.tsx:16-21`) versus tvOS's five buckets over
`Fetching streams from provider / Synchronizing categories / Synchronizing streams / Creating hybrid
structure` (`PlaylistCreationProgressModal.swift:33-62`). The tvOS labels look like they were written
against the *server's* real phases; React's read like placeholders (note the inconsistent
capitalisation). Guess: **keep tvOS's**, but this is copy and the owner owns copy.

**Q-19 — `AnchoredContextMenu` on the playlists screen is dead code.** `presentContextMenu`
(`PlaylistsContentView.swift:560-574`) has zero call sites; the `Menu`/`primaryAction` construction
at `:419-432` superseded it. It drags `TileFramePreferenceKey`, the `playlistArea` coordinate space,
`onPreferenceChange` on every layout pass (`:187-190`) and `contextMenuItems(for:)` (`:595-619`) with
it. Guess: **delete**. Likewise `PlaylistsViewModelWrapper.createPlaylist(name:url:)` (`:259-318`),
`LoadingPlaylistsView.swift` (zero references), `MyButtonStyle.swift` (used only by
`PlaylistDetailPopupView.actionRow`, which is itself never rendered — `:136-151`), and
`PlaylistDetailPopupView.actionRow` itself.

**Q-20 — The Kotlin details response shape looks wrong.** `PlaylistsApi.getPlaylistDetails` decodes
`PlaylistDetailResponseDto` whose `results` is a `PlaylistDto` **directly**
(`KOTLIN/data/model/PlaylistDto.kt:144-155`), but React's details endpoint returns
`results.data` (`useGetPlaylistDetailsQuery.ts:15-17`). If React is right, the Kotlin decode yields
`results == null` → `throw Exception("No playlist data in response")` (`PlaylistsApi.kt:158`), and the
details popup shows its error path on first open and its cache thereafter. Guess: **bug**, but it is
KMP code that S8 deletes, so it matters only as evidence about the **wire shape** — the spec must
state which of the two shapes the server actually sends, and the safest port accepts both.

---

## 12. What the shipped tvOS UI already provides — the starting point for the port

Per ground rule 4 this, not React's markup, is what S8 builds on. The inventory, with a verdict:

| Component | File | Lift / adapt / drop |
|---|---|---|
| Screen scaffold, header, 3-column grid, in-grid skeletons | `Views/Playlists/PlaylistsContentView.swift:122-402` | **lift** — the layout and the skeleton placement are better than React's |
| Tile chrome, focus inversion, selected badge, expiry label + 3-tier colour | `Views/Playlists/Components/PlaylistTileContent.swift` | **lift wholesale**; the tokens are already `ZebraIPTVTheme` and map 1:1 onto `ZebraDesignSystem` |
| Tile focus scale 1.08 / 0.2 s | `Views/Playlists/Components/PlaylistTileButtonStyle.swift:10-11` | **lift**; note T1.5f's ruling that feed cards *grow* rather than scale — this is not a feed card, so scaling stays |
| Native long-press card menu (`Menu` + `primaryAction`) | `PlaylistsContentView.swift:419-432, 622-653` | **lift** — this is the tvOS answer to `usePressAndHoldEnter`, already proven by S3 |
| Add-playlist form modal, four fields, conditional credentials, auto-advancing focus | `Views/Playlists/Components/AddPlaylistModal.swift` | **lift**; swap `CustomTextField` → `ZebraTextField` (which T1.5c/d rebuilt on exactly this construction) |
| Form model: URL parsing, credential extraction, `http://` prefixing, `pass`/`password` aliases, enablement rule | `ViewModels/AddPlaylistPresenter.swift:34-209` | **lift as a pure value type** — it is already React's zod schema + `playlistFormDataToVariables` in one place, and it is the single most directly reusable file in the slice |
| Creation progress modal: bar, comet-free 20 pt track, `{n}%`, four step rows with a pulsing active ring | `Views/Playlists/Components/PlaylistCreationProgressModal.swift` | **lift**; re-derive the thresholds against React's `>0/>25/>50/>75` or keep tvOS's five buckets per **Q-18** |
| Success modal: stats + `Let's Go`, autofocus, `.onExitCommand` | `Views/Playlists/Components/PlaylistSuccessModal.swift` | **lift** |
| Delete confirmation: Cancel-first focus, destructive styling, `onMoveCommand` fallback | `Views/Playlists/Components/PlaylistDeleteConfirmationModal.swift` | **lift**; add the copy React uses (`Remove Playlist` / `This action cannot be undone.`) |
| Details popup: label/value rows, glass background, dual-format expiry parsing | `Views/Playlists/Components/PlaylistDetailPopupView.swift` | **adapt** — the chrome is right, the *rows* are wrong (§7.5); add `Provider` and `Username`, decide `Password` per **Q-15**, and point it at `GET /v1/hybrid-playlist/{id}` |
| Guest view (user glyph, copy, Login button routing to Account) | `PlaylistsContentView.swift:687-724` | **adapt** to React's copy (`No playlists yet` / `login to access your playlists or create a new one.`) or keep tvOS's — copy decision |
| First-playlist onboarding flow | `Views/Onboarding/Intro/IntroView.swift:27-193` | **lift and finally wire it.** It is complete, it is preserved, and it is switched off by `tvOSApp.swift:383` (`firstPlaylistFlowEnabled = false`) because S1c's bar was "identical to today" and the KMP gate that fed it never fired (**KI-37**). React's trigger is explicit — `choosePlanVariant === 'free-trial'` after payment (`WizardLogin.screen.tsx:340-345`) — and S8 is the slice that owns it |
| Add-playlist overlay host | `Views/AddPlaylist/AddPlaylistOverlay.swift` | **rebuild** — the shell is fine, but two of its four branches render nothing (**Q-2**) and the state machine is spread across `onChange` handlers on a KMP struct; a `PlaylistWizardState` enum in the view model replaces all of it |
| `AnchoredContextMenu` path, `LoadingPlaylistsView`, `MyButtonStyle`, `PlaylistDetailPopupView.actionRow`, `PlaylistsViewModelWrapper.createPlaylist(name:url:)` | various | **drop** (**Q-19**) |

The two things the shipped app does **not** have and the port must write: a real **error state** for
the list (**Q-1**) and a real **error state** for creation (**Q-2**). Everything else on this screen
already exists in Swift and needs adapting, not inventing.

---

## 13. Contract summary for the spec

**Types for `ZebraCore` / `FeaturePlaylists`** (exact field lists at the cited lines):
`PlaylistSummary` ← `UserSelectedPlaylist` (`useGetCurrentUserQuery.ts:32-61`, already in
`ZebraCore/Models/UserSelectedPlaylist.swift`, reusable as-is for the list rows),
`PlaylistDetails` (`useGetPlaylistDetailsQuery.ts:15-57` — new; note `configUsername`, and the two
nested `serverInfo`/`accountInfo` objects), `PlaylistServerInfo`, `PlaylistAccountInfo`,
`CreatePlaylistRequest` (`useCreatePlaylistMutation.ts:63-68`), `CreatePlaylistResults`
(`:20-31`), `PlaylistProgressUpdate` (`usePlaylistProgress.ts:6-19`), `PlaylistSyncStatus`
(`pending|syncing|success|failed`), `ProviderAccountStatus`
(`useGetPlaylistStatusFromProviderQuery.ts:12-21`).

Boundary sloppiness to normalise, all confirmed on the wire: `expireAt` is ISO **or**
unix-seconds-as-a-string (§5.2, **Q-13**); `is_trial` is a string on the details payload and a bool on
the session payload (**Q-14**); `active_cons` / `max_connections` / `exp_date` / `created_at` are
strings holding numbers; the list payload uses `username`/`password` while the details payload uses
`configUsername`/`accountInfo.password`; the create payload's `results` is the object itself, the
details payload's is `results.data` (**Q-20**).

**Pure decision functions this slice should own** (the `CardMenu` / `resolvePlayButton` pattern —
every one of them has an edge case above that a test can pin):

- `formatExpiration(_:now:) -> (days: Int, text: String, isExpired: Bool)` — §5.1, plus the
  unix-seconds branch from **Q-13** and the tvOS colour tier from §7.1;
- `resolvePlaylistTileState(playlist:isFocused:) -> (fill, border, statusLine, expiryLabel)` — §7.1;
- `resolveTileAction(playlist:snapshot:) -> .openWizard | .showSubscriptionModal | .confirmSelect | .expiredToast | .none`
  — folds §1.2's expired gate, §1.1's `!isSelected` gate and **Q-16**'s subscription gate into one
  testable value;
- `resolveCardMenuItems(playlist:) -> [Item]` — the disabled-`Select` filtering of
  `PlaylistCardDropdown.tsx:51-59, 124`;
- `playlistFormToRequest(_:) -> CreatePlaylistRequest?` — `AddPlaylistPresenter`'s URL parsing plus
  `playlistFormDataToVariables` (`useCreatePlaylistMutation.ts:119-146`), one function;
- `resolveWizardStep(progress:error:) -> .enterInfo | .building | .ready(.success|.error)` — §3.4-3.6;
- `progressChecklist(percent:) -> [(String, Bool)]` — §3.4 / **Q-18**;
- `playlistSwitchInvalidations() -> [CacheKeyPrefix]` — §5.4, so the fan-out is a list a test can
  read rather than a sequence of calls.
