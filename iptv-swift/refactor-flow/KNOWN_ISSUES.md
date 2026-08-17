# Known issues & parity debt

Bugs, gaps, and deliberate deviations discovered while translating the React app
(`apps/zebra_webos`) to pure Swift.

**Policy (decided by the repo owner, 2026-08-04):** the Swift port **replicates React's behavior
as-is**, bugs included, so that behavior stays comparable during the refactor. Every issue found is
recorded here with exact references and revisited later — in both apps. The only exceptions are
entries explicitly marked **DEVIATION**, which the planner declared up front in a spec.

All `file:line` references are relative to `apps/zebra_webos/` unless stated otherwise. Line numbers
were accurate at webOS `master` = `9ab4a80` (2026-08-04).

Status legend: `OPEN` = present in both apps · `FIXED-SWIFT` = corrected in Swift only ·
`FIXED-BOTH` = corrected everywhere · `DEVIATION` = intentional difference.

---

## Auth / session

### KI-1 — There is no 401 handling; session-invalid detection is status-agnostic and launch-only
**Status:** OPEN (replicated in Swift) · **Severity:** high · **Area:** auth, networking

The axios response interceptor (`src/lib/services/axiosClient.tsx:82-109`) does **no** status
branching — it normalizes every failure into `{ handled, status, message, errors, url, method }` and
rejects. There is no token refresh, no 401→logout, no request replay. Grep proof: `401` appears
nowhere in `src/` on any of the 19 remote branches (the single hit,
`docs/PERFORMANCE_OPTIMIZATION.md:95`, is a line-number citation).

The only session-invalid handling is a bare `catch` in the splash screen
(`src/app/splash/Splash.screen.tsx:96-103`): any throw from `GET /v1/me` → `logout()` → 2000 ms
delay → `replace({ name: 'login' })`.

Two consequences:
1. **A transient network failure at launch logs the user out**, because the `catch` cannot tell 401
   from a timeout, a 500, or CORS.
2. **Mid-session expiry is never handled.** After launch nothing reacts to a 401; content queries
   retry 3× (React Query default) and the user is left with bare "Failed to load …" text
   (`src/app/details/Details.screen.tsx:71`, `src/app/person/Person.screen.tsx:65`,
   `src/app/lives/components/LiveCategoriesList.tsx:137`, `…/LiveChannelsList.tsx:137`).

History note: the fix was written down but never shipped — an `if (error.response?.status === 401)`
interceptor existed only as a recommendation in `docs/REFACTORING_REPORT.md` (added in commit
`2a58522`, file deleted in `fb50262`).

**Eventual fix:** a single 401-only hook in `APIClient` (Swift) / the interceptor (React) that wipes
the session and routes to login, plus distinguishing transport errors from HTTP 401 at the splash so
a network blip no longer logs the user out.

### KI-2 — `useAuthRefresh`'s logout is unreachable for any HTTP error
**Status:** OPEN · **Severity:** medium · **Area:** auth

`src/lib/hooks/useAuthRefresh.ts` mounts `useGetCurrentUserQuery` with
`refetchOnWindowFocus: 'always'`, `staleTime: 0`, `retry: false` (`:36-41`), then in an effect does
`if (!data) return` (`:44`) before its `logout()` at `:76`. A 401/500/network error makes the query
*error*, so `data` stays `undefined` and the effect bails. The `logout()` therefore only fires on an
HTTP **200** carrying `success: false`. This is why returning to the app from another webOS app with
a dead token produces broken screens instead of a re-login.

### KI-3 — `success: false` in a 200 body is the de-facto auth signal, and `status` in the body is never read
**Status:** OPEN · **Severity:** low (design smell) · **Area:** auth, API contract

Every response type declares both `status: number` and `success: boolean`
(e.g. `src/lib/services/auth/useGetCurrentUserQuery.ts:23-30`), but the body's `status` is never read
anywhere; only `success` is checked (8 sites, of which only
`src/app/splash/Splash.screen.tsx:57` and `src/lib/hooks/useAuthRefresh.ts:49` act on it; the other
six fall through silently: `src/components/shared/LoginModal.tsx:143,195`,
`src/app/login/wizard-login/WizardLogin.screen.tsx:236,309`,
`src/app/add-playlist/components/AddPlaylistWizard.tsx:215`,
`src/lib/utils/sync-auth-from-current-user.ts:17`).

### KI-4 — Guest sessions are a magic string sent as a real bearer token
**Status:** OPEN · **Severity:** low · **Area:** auth

`isGuest` is derived, never persisted: `token === 'guest_token' || user.email === 'guest@example.com'`
(`src/lib/stores/auth.store.ts:97,307`). The literal `guest_token` is sent as
`Authorization: Bearer guest_token` on every guest request because the interceptor does not
special-case it.

### KI-5 — Dead storage key `LOCALSTORAGE_KEYS.TOKEN`
**Status:** OPEN · **Severity:** trivial · **Area:** auth

`'token'` is declared at `src/lib/constants/index.ts:6` with zero read/write sites. Auth lives
entirely under the single IndexedDB key `auth_store` (db `zebra_app_db` v1, store `app_data`).
Do not port this key.

### KI-6 — Only one status-code branch exists in the whole app, and 4xx during login polling is swallowed
**Status:** OPEN · **Severity:** low · **Area:** auth

`src/lib/services/auth/usePollLoginStatus.ts:76` — `if (err.status && err.status >= 500)` → stop
polling with `'Server error - Please try again'`. Any 4xx (including a genuine 401) is treated as
"not ready yet" (`:74-75`), so a real auth failure during login is invisible for up to 2 minutes
(2000 ms interval × 60 attempts).

---

## Caching

### KI-7 — `useSelectVersionMutation` writes to a cache key no query owns (numeric vs string `tmdbId`)
**Status:** OPEN · **Severity:** high (user-visible: the selected version never updates)

The query is registered with a **string** id —
`queryKey: [QUERY_KEYS.CONTENT_VERSIONS, 'movie', String(tmdbId)]`
(`src/lib/services/content/useGetContentAvailableVersionsQuery.ts:32-35,55`) — but the mutation
patches with the **numeric** id:
`queryClient.setQueryData([QUERY_KEYS.CONTENT_VERSIONS, type, tmdbId], …)`
(`src/lib/services/content/useSelectVersionMutation.ts:92-93`). React Query hashes `1 !== "1"`, so
the `isSelected` flip lands in an orphan cache entry and the UI never reflects it.

**Swift note:** a typed cache key would make this impossible; the port must reproduce the *behavior*
for now, but T1.7's key type should be designed so the bug cannot recur once we fix it.

### KI-8 — `clearReactQueryCache` never deletes the persisted IndexedDB snapshot
**Status:** OPEN · **Severity:** medium

`src/lib/utils/clear-react-query-cache.ts:22-96` clears memory and removes localStorage keys matching
`REACT_QUERY` / `tanstack-query` / `REACT_QUERY_OFFLINE_CACHE`, but the real persisted copy lives in
IndexedDB db `keyval-store`, store `keyval`, key `REACT_QUERY_CACHE`. Only the fresh-start path
(`src/App.tsx:136-151`) deletes it. Playlist switch therefore relies on the persister overwriting the
emptied cache within its `throttleTime` of 1000 ms — a race. The code's own comment is stale:
"React Query persister typically uses keys like 'REACT_QUERY_OFFLINE_CACHE' or
'tanstack-query-cache'" (`:42`).

### KI-9 — `staleTime: 0` with a comment claiming 5 minutes
**Status:** OPEN · **Severity:** trivial

`src/lib/services/content/useGetSeriesSeasonsVersionsQuery.ts:448` —
`staleTime: 0, // 5 minutes`. The hook (`useGetSeriesSeasonsVersionsOnlyQuery`) is not mounted
anywhere, so the effect is latent.

### KI-10 — Dead sync persister that would fight the async one over the same key
**Status:** OPEN · **Severity:** low

`src/lib/queryClient.ts:15-19` exports a `createSyncStoragePersister` on `window.localStorage` with
key `REACT_QUERY_CACHE`. It is never imported. If it ever were, it would contend with the async
IDB/LS persister in `src/lib/providers/CustomPersistClientProviderIDB.tsx:186-201` for the identical
key.

### KI-11 — No `dehydrateOptions`: the whole successful cache is persisted for 24 h, user data included
**Status:** OPEN · **Severity:** medium (privacy/staleness)

The persist setup (`src/App.tsx:176-185`) passes no `dehydrateOptions`, so the default
`shouldDehydrateQuery` (status === 'success') persists **everything**, including `['user','current']`
and subscription data, with `maxAge` 24 h and `buster '1.0'`.

### KI-12 — Default 3 retries apply to auth failures too
**Status:** OPEN · **Severity:** low

`src/lib/queryClient.ts:6-13` sets only `staleTime`/`gcTime`; `retry` is unset, so React Query's
default 3 attempts with exponential backoff apply to every content query — including ones failing
with 401. Only four call sites opt out (`retry: false` in `useGetCurrentUserQuery.ts:84`,
`useAuthRefresh.ts:40`, `useDeleteWatchProgressMutation.ts:57`; `retry: 0` in
`useCreateReportMutation.ts:105`).

### KI-13 — Nested query keys: some `QUERY_KEYS` are arrays, some are strings
**Status:** OPEN (must be replicated deliberately) · **Severity:** medium (footgun)

`src/lib/constants/index.ts:29-60` mixes shapes: most keys are arrays (`FAVORITES = ['favorites']`),
some are bare strings (`USER`, `WATCH_PROGRESS`, `PLAYABLE_FAVORITE`, `CONTENT_STATIC`,
`DEFAULT_VERSION`, `CONTENT_COUNTS`, `CONTENT_VERSIONS`, `SEASONS`, `PERSON_COLLECTION_ITEMS`). So
`[QUERY_KEYS.FAVORITES, params]` hashes as `[["favorites"], params]`. `CacheManager`'s partial
matching depends on this asymmetry and documents the workaround at
`src/lib/cache/cache-manager.ts:91-96`. T1.7's key design must preserve matching semantics without
inheriting the accident.

### KI-14 — Eight query keys have no mounted hook; their entries exist only via `CacheManager` writes
**Status:** OPEN (informational, shapes T1.7) · **Severity:** low

`['watch-progress',…]`, `['playable-favorite',…]`, `['content-counts',…]`, `['default-version',…]`,
`[['favorite-status'],…]`, `[['playlist-status'],…]`, and the flat variants of `live-categories` /
`feed-collection-items` are never fetched by a mounted query. In Swift these should be modeled as
**write-through local state**, not server-backed queries.

---

## API contract / models

### KI-18 — `pagination.total` means "total pages" in some hooks and is ignored in others; two different paging rules coexist
**Status:** OPEN (replicated per-feature in Swift) · **Severity:** medium

The pagination object is identical everywhere (`total, page, perPage, totalItems, hasNext` —
`src/types/index.ts:7-13`), but `getNextPageParam` is implemented two incompatible ways:

- **`total`-as-total-pages**: `if (totalPages <= 1 || currentPage >= totalPages) return undefined`
  — `src/lib/services/feed/useGetFeedCollectionsQuery.ts:60-72`,
  `src/lib/services/lives/useGetLiveCategoriesQuery.ts:134-146`,
  `…/useGetLiveCategoryChannelsQuery.ts:174-186`.
- **`hasNext`-authoritative** (comment: "Use hasNext from backend (most reliable)"):
  `src/lib/services/feed/useGetFeedCollectionItemsQuery.ts:120-131`,
  `src/lib/services/search/useSearchCollectionQuery.ts:96-107`,
  `src/lib/services/content/useGetPersonCollectionItemsQuery.ts:89-92`.

`perPage` and `totalItems` are never used for paging decisions. Swift must keep `Pagination` a dumb
wire type and let each feature carry its own rule, matching its React counterpart exactly.

### KI-19 — The envelope has five incompatible shapes across endpoints
**Status:** OPEN (modeled as separate generics in Swift) · **Severity:** low (footgun)

Only feed hooks use the shared `ApiResponseType<T>` (`src/types/index.ts:1-15`); every other hook
re-declares the envelope inline, producing five variants: `results: { data: T }` (most);
`results?: { data?: T }` (poll-login-status, select-playlist, toggle-favorite, select-version);
`results: T` with **no** `data` wrapper (`POST /v1/auth/login-or-register`
`src/lib/services/auth/useLoginOrRegisterMutation.ts:11-21`, create-playlist
`…/useCreatePlaylistMutation.ts:16-32`); envelope only, no `results` (`DELETE /v1/user`,
delete-playlist, cancel/resume subscription, free trial); and one non-conforming
`{ success, message? }` (`src/lib/services/report/useCreateReportMutation.ts:43-46`). One endpoint
types `message` as `string | string[]` (`…/useStartFreeTrialMutation.ts:15-19`). `success` is the only
reliable discriminator; the envelope's `status` and `message` are never branched on anywhere.

### KI-20 — `UserSelectedPlaylist` carries duplicate camelCase/snake_case fields, and `expireAt` can hold two different date formats
**Status:** OPEN (replicated; Swift parses leniently) · **Severity:** medium

`UserSelectedPlaylist` (`src/lib/services/auth/useGetCurrentUserQuery.ts:33-61`) mixes conventions:
`createdAt` **and** `created_at`, plus `expireAt`, `lastSyncAt`, `updatedAt`, and the provider's
`exp_date`. `exp_date` is unix **seconds as a string**, and it is written straight into `expireAt`
(`src/lib/providers/PlayListXtreamCodeCheckProvider.tsx:66-70`), so persisted `expireAt` is sometimes
ISO-8601 and sometimes unix-seconds. The app copes with a sniffer:
`typeof d === 'number' || /^\d+$/.test(d) ? new Date(Number(d) * 1000) : new Date(d)`
(`src/lib/utils/format-expiration.ts:68-73`).

Same field names also disagree on type between our API and the provider API: `active_cons` /
`max_connections` are `string` in `UserSelectedPlaylist` but `number` in
`src/lib/services/xtream-code/useGetPlaylistStatusFromProviderQuery.ts:15-19`; `is_trial` is `boolean`
vs `string | number`. Real captured values include empty strings rather than nulls
(`rtmp_port: ''`, `exp_date: ''` — `src/lib/auth/auth-flow.test.ts:56-66`).

### KI-21 — Subscription fields arrive in three shapes each, normalized by hand
**Status:** OPEN (replicated in the Swift decoder) · **Severity:** low

`src/lib/utils/subscription-data.ts:6-44` accepts, per field: camelCase or snake_case keys
(`currentPeriodStart ?? current_period_start`, `canceledAt ?? canceled_at`,
`cancel_at_period_end`, `is_on_free_trial`, `has_used_free_trial`, `has_active_subscription`);
dates as ISO strings, unix seconds, or unix milliseconds (`value < 1e12` → seconds); and booleans as
real booleans or the literal strings `'true'` / `'false'`.

### KI-22 — `/v1/me` returns no user id, and `poll-login-status` is dead code
**Status:** OPEN · **Severity:** low

`CurrentUserData` has no `id` field (`src/lib/services/auth/useGetCurrentUserQuery.ts:11-21`), while the
Centrifugo login push does carry `user.id: string` and a non-null `lastName`
(`src/lib/hooks/useCentrifugoLogin.ts:18-32`) — the two session sources disagree in shape.
`usePollLoginStatus` is exported (`src/lib/services/auth/index.ts:3`) but has **no callers**; the HTTP
fallback for login is never actually used. Also `DELETE /v1/user`'s response is never checked at all —
a non-throwing call is treated as success (`src/app/account/components/DeleteAccountConfirmModal.tsx:41-49`).

### KI-23 — Swift's strict decoding turns a missing provider field into a forced logout (JS would shrug)
**Status:** FIXED-SWIFT in T1.2b (commit `9443317`) — still worth checking on the React side ·
**Severity:** high · **Area:** models, auth

`UserSelectedPlaylist` was modeled with every field required (spec `T1.2-core-models.md` §4.2, faithful
to the React type). In JavaScript a missing `timezone` / `exp_date` / `timestamp_now` is simply
`undefined` and nothing breaks. In Swift the whole `GET /v1/me` decode throws — and because the splash
screen's only session check is a status-agnostic `catch` (**KI-1**), that throw logs the user out and
routes them to login. A single flaky provider field would therefore sign every user out.

This is a case where literal type parity produces *worse* behavioral parity. **Fix (T1.2b):** keep
`id`, `userId`, `providerUrl`, `title`, `isSelected`, `status` required; decode the remaining fields
leniently with defaults (`""`, `0`, `false`, `[]`) so a partial payload behaves like JS's `undefined`
instead of throwing. Same treatment for any future model whose fields come from the Xtream provider
rather than our own API.

---

## Error handling / UX

### KI-15 — A window error arms a Back-key handler that wipes localStorage and exits the app, with no UI
**Status:** OPEN · **Severity:** medium

`src/lib/utils/global-error-handler.ts` (installed at `src/main.tsx:33`) listens for `error` and
`unhandledrejection` (`:93,99`) and then binds a capture-phase `keydown` handler (`:59`). After that,
pressing Back/Escape runs `closeApp()` (`:10-39`): `localStorage.clear()` preserving only
`splash_shown`, then exits. Nothing is shown to the user first. `ErrorBoundary.tsx:65-86` does the
same. Auth survives only because it lives in IndexedDB.

### KI-16 — Query errors never reach the ErrorBoundary
**Status:** OPEN · **Severity:** low

No `throwOnError` / `useErrorBoundary` anywhere (0 hits), and no `QueryCache`/`MutationCache`
`onError`. Every request failure is handled — or not — locally per hook.

### KI-17 — The normalized error object is never consumed
**Status:** OPEN · **Severity:** low

`handled: true` (`src/lib/services/axiosClient.tsx:101`) has zero readers, and the fallback message
`'Request failed'` (`:103`) is never rendered anywhere. Success/error toast blocks in the interceptor
are entirely commented out (`:76,89,95`) — they look live but are no-ops.

### KI-42 — A failed favourite or watch-progress removal from the card menu is completely silent
**Status:** OPEN (reproduced deliberately) · **Severity:** medium · **Found:** S3, 2026-08-06

Both of the card menu's mutations end the same way on failure: the dropdown closes and **nothing at
all is shown**. `onError: () => handleCloseDropdown('cancel')` at
`src/components/shared/feed-grid/FeedGridItem.tsx:317` (remove-from-continue-watching) and `:345`
(toggle-favourite); `FeedLiveItem.tsx:270` is the same for a live channel's favourite. There is no
toast, no inline message, no retry, and the row keeps the state it had — so from the user's side a
failed *Add to Favorites* is indistinguishable from a successful one that simply has not refreshed.

`useToggleFavoriteMutation.onError` only `console.error`s (`:83-86`), and
`useDeleteWatchProgressMutation.onError` only `console.warn`s (`:65-70`); neither surfaces anything.
KI-17 explains why nothing catches it further up — the interceptor's toast blocks are commented out.

**Ported as-is** (S3): `HomeViewModel.toggleFavorite` / `removeProgress` log at `debug` and return
`.dismiss`, and a test (`testAFailureClearsThePendingStateAndSaysNothing`) pins that `error` stays
`nil` so nobody "improves" it in passing. Inventing an error state here would be new product
behaviour, not a port — the owner should decide whether the card menu gets a toast, and `ZebraToast`
already exists for it.

⚠️ One asymmetry to know about when fixing this: a **live** channel's removal is treated as successful
even when the server refuses, by design (`FeedLiveItem.tsx:276-288` patches the local list first and
only calls the API if a `watchId` happens to be known). So a "removal failed" message must not be
shown for live, or it would contradict the list the user is looking at.

---

## Transition scaffolding (must be deleted, not forgotten)

### KI-24 — `LegacyKMPTokenBridge`: the token is mirrored into `UserDefaults` for KMP's benefit
**Status:** OPEN — **delete in P-FINAL-2** · **Severity:** medium if forgotten · **Area:** session

The tvOS app today keeps its session in `UserDefaults.standard` under four string keys —
`zebraiptv_auth_token`, `zebraiptv_auth_email`, `zebraiptv_auth_login_request_id`,
`zebraiptv_auth_base_url` (defined in `appleApp-tvOS/Managers/CentrifugoLoginService.swift:188-192`).
The Kotlin side reads the same keys directly: `network/src/appleMain/kotlin/ir/zebraiptv/network/PlatformTokenProvider.kt:7`
authenticates **every** KMP network call from `zebraiptv_auth_token`, and both
`shared/src/{tvosMain,iosMain}/kotlin/ir/zebraiptv/account/AccountLocalDataSource.kt:7-8` read/write
token + email.

T1.3 makes Keychain the single source of truth, so a one-file bridge keeps writing the two legacy
keys. Without it every KMP-backed screen (Live TV, playlists, details) silently loses its token the
moment T1.3 lands, and stays broken until KMP is removed — which would also block slice-by-slice
testing. **P-FINAL-2 must delete the bridge in the same commit that removes the last KMP consumer.**

**Amended for S1c (owner ruling 2026-08-05: "we don't want KMP any more, so use React's approach"):**
the React guest model is the destination — `SessionStore` keeps `guest_token`, and Swift consumers use
`AuthSnapshot.isAuthenticated` (`token != nil && !isGuest`). But **the bridge does not mirror a guest
token**: `mirror(token:email:)` writes nothing when the session is a guest.

Why this is not a second model: KMP reads the two `UserDefaults` keys directly and can never see
`isGuest` (`PlatformTokenProvider.kt:9-17`, `AccountLocalDataSource.kt:11-14`). Mirroring `guest_token`
would make `AccountViewModel.kt:35` report `isLoggedIn == true` for guests — the Account screen would
show `guest@example.com` with **Logout** and **Delete Account** — and would attach
`Authorization: Bearer guest_token` to every internal KMP request, where today it attaches nothing.
Suppressing it at the bridge keeps KMP's behavior identical to today, and it is also closer to React's
*observable* behavior: React disables its guest-gated queries (`enabled: !isGuest`), so it rarely sends
`guest_token` to content endpoints either. The suppression is transitional scaffolding that dies with
the bridge in P-FINAL-2, leaving the pure React model behind.

**Still open (not blocking S1c):** nothing in either repo documents how the backend treats
`Bearer guest_token`. Our own `APIClient` *will* send it for Swift-side guest calls in later slices.
One authenticated request to a staging content endpoint would settle it — worth doing before S2 (Home)
gates any guest content on it.

Related hazard: the KMP Keychain path (`auth/src/appleMain/.../session/SecureStorage.ios.kt:83-87`)
implements `clear()` as a `SecItemDelete` with only `kSecClass` set — it deletes **every**
generic-password item belonging to the app. The new Swift `KeychainStore` must always scope queries by
its own `kSecAttrService`, and nothing in the new code may call that Kotlin `clear()`. (That path is
currently dead: `AuthManagerWrapper` is only referenced by `Views/Onboarding/MagicLinkWaitingView.swift`,
which is never presented.)

---

## Auth / login flow (found while speccing S1)

### KI-26 — The Centrifugo login socket never reconnects, and nothing times out
**Status:** OPEN (replicated) · **Severity:** high · **Area:** auth

`src/lib/hooks/useCentrifugoLogin.ts` has no retry, no backoff, no max attempts, and no timeout on
waiting for the login push. `onclose` (`:192-206`) only clears state. Three close codes are handled —
`3012` → `'Connection lost - No pong response'`, `3500`/`3501` → `'Invalid or expired token'` — and
**every other code, including 1006, sets no error at all**, so the "Check your email" step sits there
silently dead forever. The only recovery is the user pressing **Resend Link**.
There is also no client heartbeat: the app relies entirely on the server closing with 3012.

### KI-27 — The verification error screen is a dead end
**Status:** OPEN (replicated) · **Severity:** medium · **Area:** auth

Any websocket error routes to `EMAIL_VERIFIED` with `status: 'error'`
(`src/app/login/wizard-login/WizardLogin.screen.tsx:207-219`), and `EmailVerifiedStep.tsx` renders
**no buttons at all**. The user's only way out is the hardware Back key. A "Try again" control would
be one button.

### KI-28 — A failed "Resend Link" is completely invisible
**Status:** OPEN (replicated) · **Severity:** medium · **Area:** auth

`handleResendLink` (`WizardLogin.screen.tsx:298-316`) swallows errors with `catch {}` and the comment
"Error handling is done by the mutation" — but the mutation only `console.error`s
(`useLoginOrRegisterMutation.ts:39-42`). There is also **no cooldown, no countdown, no attempt limit**
and no "link sent" confirmation, so the button can be hammered with zero feedback either way.

### KI-29 — `CHECK_EMAIL` sets no entry focus
**Status:** OPEN (replicated) · **Severity:** low · **Area:** auth, focus

`EnterEmailStep` focuses its input after 200 ms and `Login.screen` focuses its first button after
100 ms, but `CheckEmailStep` has no `useFocusOnMount` — after the step swap, focus is wherever the
engine left it. On tvOS this must be given a deliberate entry focus regardless (a screen with no
focused element is a dead remote), so S1b will assign one and record it as a deviation.

### KI-30 — Web copy shipped to the TV screen
**Status:** OPEN · **Severity:** low (but user-visible) · **Area:** auth, copy

`EmailVerifiedStep.tsx:59-61` success text reads: *"Looks like you've already confirmed this email.
Safely close this tab; enjoy zebra iptv on your device."* — "close this tab" on a television.
Needs a rewrite in both apps; the Swift port should not ship it verbatim. **Owner decision pending.**

### KI-31 — Splash schedules timers it never cancels, and its effect can re-fire
**Status:** OPEN (fixed structurally in Swift) · **Severity:** low · **Area:** splash

`src/app/splash/Splash.screen.tsx:33` depends on `[replace, token, isGuest, login, logout, isLoading]`
and calls `login()` inside itself, which mutates `token` — so the effect can run again and schedule a
second 2000 ms navigation timer, and no cleanup ever clears them. The Swift port uses a single
structured `Task`, which cannot double-fire; noted so the two apps' behavior is knowingly different
under fast state changes.

---

## Navigation shell (found while researching S11)

### KI-32 — Two different "hide the sidebar" lists that disagree
**Status:** OPEN · **Severity:** medium · **Area:** navigation

`src/App.tsx:87-91` hides the sidebar on **seven** routes
(`player, login, wizard-login, splash, debug, add-playlist, player-live`), while the Back handler
`src/lib/engines/input/useInputHandler.ts:79-81` uses a **four**-route list
(`player, login, wizard-login, splash`). So on `debug`, `add-playlist` and `player-live` the sidebar is
unmounted but Back still takes the "sidebar is visible" branch. It is currently harmless only because
none of those names appear in `SIDEBAR_DEFAULT_ITEMS`, so the branch falls through. One list, one
source of truth, in both apps.

### KI-33 — `reset()` leaves stale real history entries behind
**Status:** OPEN (web-only) · **Severity:** medium

Tapping a sidebar item calls `reset([{name: id}])` (`Sidebar.tsx:173-176`), which rewrites the Zustand
stack and **one** history entry via `replaceState` — but the browser's actual history still holds the
old entries. A hardware/browser Back after a sidebar switch can therefore resurrect a stale stack via
`popstate`. Does not reproduce on tvOS (no browser history), but it means the *intended* semantics of
`reset` were never actually tested on the web.

### KI-34 — `pop()` has no root guard while `back()` does
**Status:** OPEN · **Severity:** low

`navigation.store.ts:178-189` — `pop()` silently does nothing at the root, whereas `back()` calls
`exitApp()`. Two functions, two behaviors, no comment explaining which callers should use which.

### KI-35 — `hideSidebar` store flag is dead
**Status:** OPEN · **Severity:** trivial

`useSidebarStore.hideSidebar` gates the sidebar's render (`Sidebar.tsx:78`) but `setHideSidebar` is
never called anywhere. Same for `closeTimeoutRef` (`Sidebar.tsx:28`), which is only ever cleared and
never set.

---

### KI-36 — Interrupted-login recovery (`poll-login-status`) is deliberately dropped
**Status:** DECIDED 2026-08-05 — removed on purpose · **Severity:** low · **Area:** auth

The shipping tvOS app can finish a login the user abandoned: it stores `zebraiptv_auth_login_request_id`
and, on the next launch, `ContentFeedView.pollLoginStatusIfNeeded` (`:172-227`, fired from both
`onAppear` and `.task`) asks `GET /api/v1/auth/poll-login-status?loginRequestId=…` whether the magic
link was clicked. React implements the same endpoint (`usePollLoginStatus.ts`) but **never calls it** —
dead code.

**Decision (owner: follow React's auth flow):** not ported. Two reasons beyond parity — it is racy
(**R4** in `research/app-boot-and-auth-path.md`: the poll can `save(token:)` *after* `/v1/me` already
cleared it, resurrecting a session the splash just rejected), and it is one of three independent copies
of the login flow that each write the token with different fidelity (**R3**).

**Substitute shipped instead:** the wizard persists the **last entered email** so a returning user finds
the field pre-filled and needs one click, not a remote-typed address. This addresses the actual cost of
losing recovery (typing on a TV) without the race. If real recovery is ever wanted, it is a small
additive task: one `AuthService` method plus a guarded check that runs *after* session validation, never
before.

**Shipped in S1c:** `ZebraCore/Session/LastLoginEmailStore.swift`, one `UserDefaults` key
(`zebra_last_login_email`). Written by `LoginWizardViewModel.submitEmail()` *after* validation passes,
cleared in `applyLogin` and in `SessionStore.logout()`. `ContentFeedView.pollLoginStatusIfNeeded` and
`CentrifugoLoginService.pollLoginStatus` (plus its three envelope types and the ~130-line
`JSONSerialization` fallback) are gone.

---

### KI-37 — First-playlist onboarding was unreachable in the shipping app
**Status:** OPEN — code preserved in S1c, trigger deliberately off; **S8 wires it** · **Severity:** medium · **Area:** onboarding

`IntroView` (pre-S1c, `:95-100`) presented its playlist-creation flow only when
`OnboardingViewModelWrapper.postLoginAction` was `.showAddPlaylist`. Nothing ever assigned that case:
`handlePlaylistsFromPayload` (`:213-287`) produces `.welcomeAdd`, `.welcomeManage`, `.welcomeBack` or
`.welcomeSelect` and nothing else, and `.showAddPlaylist` appears in exactly two places — its `enum`
declaration and the `if case` that matched it. So a first-time user with no playlist never saw the
add-playlist wizard on the login path; they landed on Home and got `ContentFeedView`'s welcome popup
instead (`postLoginWelcomeMode == "welcomeAdd"`), which offers an *Add playlist* button.

S1c had to preserve the screen (spec §5.4 — "lift it, do not rebuild it"), so it now lives in
`FirstPlaylistFlowView`.

**Ruling (planner, 2026-08-05): preserved but unreachable by design.** Giving the screen a live trigger
would be *new behaviour, not preservation*, and S1c's acceptance bar is "identical to today". So
`tvOSApp.firstPlaylistFlowEnabled` is `false` and `shouldRunFirstPlaylistFlow` early-returns.
`FirstPlaylistFlowView`, the `.firstPlaylist` boot phase and the whole presentation path are intact and
compiled; only the trigger is off. `shouldRunFirstPlaylistFlow` still carries the condition the flow
*would* use — `isAuthenticated && isFirstTimeLogin && !hasPlaylist`, the intent behind the legacy
`.showAddPlaylist` case expressed from the session — so the reasoning is not lost.

**Owner of the fix: S8** (Playlists + Add Playlist). It should decide the real trigger deliberately
rather than inherit an inferred one, and note that the legacy flow was mutually exclusive with
`ContentFeedView`'s welcome popup (`IntroView:95-100`) — `tvOSApp.completeLogin` preserves that
exclusivity, so turning the flag on does not double-prompt.

---

### KI-38 — `"welcomeSelect"` is now unreachable
**Status:** OPEN — accepted for S1c · **Severity:** low · **Area:** onboarding

The legacy post-login hand-off had four modes; `AuthSnapshot` models three of them.
`"welcomeSelect"` meant "the account has several playlists, at least one usable, and none is selected" —
`AuthSnapshot` carries a single `selectedPlaylist`, not a list, so `resolveHomeHeaderCard` cannot express
it. `tvOSApp.applyWelcomeHandoff` therefore never writes it, and `ContentFeedView:1416,1430`'s
"Select a playlist to start watching movies, series, and live TV." / "Manage Playlist" copy is now
unreachable from the boot login path.

Not worked around, per spec §5.2 ("record anything that does not fit rather than inventing behavior").
Whoever owns the playlist-list slice should decide whether the state is worth modelling; if it is, the
snapshot needs a playlist *count*, not just the selected one.

---

### KI-39 — The mid-session login flow needs a bridge into `SessionStore`
**Status:** OPEN — transitional shim in place · **Severity:** medium · **Area:** auth

Two copies of the magic-link flow survive S1c because they are the *mid-session* path, out of that
slice's scope: `Components/LoginFlowModifier.swift:204` (reached from `GuestLoginView` in Account and
Live TV) and `ViewModels/OnboardingViewModelWrapper.swift:199` (reached from `ContentFeedView`). Both
finish a login by calling `AuthSessionStore.save(token:email:)` and nothing else — they know nothing
about `SessionStore`.

S1c moved the thirteen guest/auth gates onto `SessionStore`, so on its own that combination breaks:
signing in from the Account or Live TV screen would write the legacy `UserDefaults` keys (enough for
KMP) while the Swift session stayed empty, leaving the user gated as a guest — and with nothing in the
Keychain, so the next cold launch would send them back to the login screen.

**Shim:** `AuthSessionStore.onSave`, a single closure installed by
`tvOSApp.installLegacyLoginBridge()`, forwarding token + e-mail into `SessionStore.login`. Only those
two fields cross; the playlist and subscription in those payloads are re-fetched by `/v1/me` on the next
launch. **The shim dies when those two copies do** — whichever slice ports the mid-session flow should
delete `AuthSessionStore` and this hook together, and R3's "three independent copies of the login flow"
finally becomes one.

### KI-40 — Top-10 and genre rows are identified by a **display-name substring**, so a rename or a translation silently changes behavior
**Status:** OPEN (replicated in Swift) · **Severity:** medium · **Found while implementing:** S2 (Home)

The feed row descriptor carries nothing that says what kind of row it is. `GET /v2/feed/home` sends
`{id, key, name, type}` where `type` is `"collection"` / `"category"` — never `"top-10"` and never
`"genre"`. Both apps therefore branch on the row's **human-readable title**:

- Top-10: `collection.name.includes('Top 10')` in React; `section.key.contains("top_10")` in
  `appleApp-tvOS/Views/Home/Components/FeedSectionRowView.swift:283`.
- Genre row: `collection.name.includes('genre')` in React (which then disables the row's item query,
  leaving a permanently empty 0-height row).

Three consequences, all live:

1. **`"Top 100 Of All Time"` gets rank badges**, because `"Top 100"` contains `"Top 10"`. Swift
   reproduces this and pins it with a test (`FeedServiceTests.testTopTenIsDetectedByNameSubstring…`)
   so it is a recorded decision rather than a surprise.
2. The React check is **case-sensitive** for Top-10 and case-insensitive for genre. Swift matches both
   exactly (`FeedRowConventions`).
3. **Renaming a row in the CMS, or localizing it, turns its badges off** — and translating "genre"
   turns a genre row into an ordinary one.

**Ask of the server:** send a row `type` (or a `layout`) discriminator. Until then the conventions live
in one place, `ZebraCore/Models/Feed/FeedCollection.swift` → `FeedRowConventions`, so the fix is a
one-file change. Note the tvOS side also has a *typo'd* copy of the Top-10 check —
`section.key.contains("top_10>=")` at `FeedSectionRowView.swift:854`, which can never match; it only
gates a dead `isFocused` on the standalone Top-10 row, so it has no visible effect.

---

## Details screen (found while researching S7)

All eight are **ported as-is** on the owner's ruling of 2026-08-06 (*"reproduce React, do not fix"*), so
the two apps stay comparable and can be swept in one pass later. Each has a Swift test named after it
pinning the reproduced behaviour, with a `// KI-nn` comment at the site. Full evidence:
[`research/details-screen.md`](./research/details-screen.md). None of the eight crashes or loses data.

### KI-43 — The select-version cache patch is keyed with a number against a string key
**Status:** OPEN in React · **cannot reproduce in Swift** · **Pinned by:** `DetailsViewModelTests.testTheSelectVersionCachePatchLandsOnTheEntryTheQueryReads` · **Area:** React `useSelectVersionMutation.ts:92-110`

`useSelectVersionMutation` writes `[CONTENT_VERSIONS, type, tmdbId]` with a **numeric** `tmdbId`
(`:16`, supplied from `contentDetails.tmdbId` at `Versions.tsx:57,114`); the query that reads it is keyed
`[CONTENT_VERSIONS, type, String(tmdbId)]` (`useGetContentAvailableVersionsQuery.ts:32-35,55,67`). React
Query compares keys structurally, so `550 ≠ "550"` and the optimistic `isSelected` patch lands on
nothing. Same class as **KI-7**.

Invisible while the store holds `selectedVersionId`. Visible on *Details A → switch version → Details B
→ Details A*: the store resets on the item change, the 24-hour-cached versions array still carries the
old `isSelected`, and the default ladder re-selects the **previous** version. Our `QueryKey` is
all-`String` by construction, so the Swift port cannot reproduce the *mismatch* — it reproduces the
*outcome* by patching the same entry the query reads, which is the behaviour React intended. The
user-visible reversion is therefore **not** reproduced; noted here as the one place the port is
necessarily better.

### KI-44 — `selectedEpisodeId` holds three different kinds of value
**Status:** OPEN (reproduced) · **Swift:** `DetailsViewModel.selectedEpisodeStreamID`, `EpisodeResolution.current` rung 3 · **Area:** React `useDetailsContent.ts:240,244`, `EpisodesList.tsx:179`

Three writers, three meanings: a **streamId** (`useDetailsContent.ts:240`), an **episode number**
(`EpisodesList.tsx:179`, `usePlaybackActions.ts:70,80`), and the literal **`1`** on the no-progress
reset (`useDetailsContent.ts:244`, where the store's own initial value is `null`). The single reader
compares it to `streamId` (`DetailsActionButtons.tsx:81`), so two of the three writers can never match
and silently fall through to `episodes[0]`. Ported by keeping the reader's meaning (streamId) and
reproducing the fall-through; the Swift property is named `selectedEpisodeStreamID` so a future writer
cannot re-introduce the ambiguity without noticing.

### KI-45 — Season/episode zero-padding uses `> 10`, so season 10 renders `S010`
**Status:** OPEN (reproduced) · **Swift:** `SeasonEpisodeLabel` — both spellings in one file · **Pinned by:** `PlayActionTests.testKI45TheButtonPadsCorrectlyWhileTheBadgeDoesNot` · **Area:** React `HeroCommonUi.tsx:239-247`, `EpisodesList.tsx:137-138`

`n > 10 ? n : '0' + n`. At `n == 10` the ternary takes the false branch and prints `010`. The Play
button's `padStart(2,'0')` (`DetailsActionButtons.tsx:142-143`) is correct, so the same title can show
`S10` on the button and `S010` on the episode badge at the same time.

### KI-46 — A failed static request shows the loading shimmer forever
**Status:** OPEN (reproduced) · **Pinned by:** `DetailsViewModelTests.testKI46AFailedStaticRequestLeavesTheSkeletonUpForever` · **Area:** React `Details.screen.tsx:63-73`

`isError` is only checked *after* the `if (isMainLoading || !contentDetails) return <DetailsShimmer/>`
early return. A failed `/static` leaves `contentDetails` undefined permanently, so the error branch at
`:67-73` is unreachable and the user sits on a skeleton with no message and no retry. (The shipped tvOS
app has the mirror-image defect: it *writes* an error message that nothing renders and merely disables
the screen — `DetailDataSyncHandler.swift:122-123`, `DetailContentViewRefactored.swift:554`.)

### KI-47 — A provider outage and "the provider does not carry this series" are the same state
**Status:** OPEN (reproduced) · **Pinned by:** `DetailsViewModelTests.testKI47AProviderFailureIsIndistinguishableFromNotCarryingTheSeries` · **Area:** React `useGetSeriesSeasonsVersionsQuery.ts:111-180, 198-205`

After 3 attempts with 1 s / 2 s / 4 s backoff, `fetchXtreamWithRetry` returns `null`, and the merge
turns `null` into `seasons: []` — the same value a provider that genuinely lacks the show produces. The
user waits ~3 s and gets a series page with no seasons, no message and no retry. Missing credentials
(`:400-406`) collapses into the same state.

### KI-48 — A failed version switch is silent, and the success toast fires before the request
**Status:** OPEN (reproduced) · **Pinned by:** `DetailsViewModelTests.testKI48AFailedVersionSwitchIsSilentAndIsNotRolledBack` · **Area:** React `Versions.tsx:127-135`, `useSelectVersionMutation.ts:113-120`

`onError` only `console.error`s. The local selection is applied, the "Version switched to: …" toast is
shown, and the POST is fired — in that order — so on failure the client and the server disagree and
nothing says so. Same shape as **KI-42**.

### KI-49 — When provider and TMDB number episodes differently, the season silently loses all its metadata
**Status:** OPEN (reproduced) · **Area:** React `useGetSeriesSeasonsVersionsQuery.ts:241-302`
· **The one most likely to be hit in the field**

The merge keys episodes on TMDB `episodeNumber` == provider `episode_num`. A provider that numbers
0-based, uses absolute numbering across seasons, or offsets for specials produces **two disjoint sets**:
every TMDB episode is filtered out as unavailable (`:274`) and every provider episode is appended as a
stranger (`:277-302`). The season still renders with a plausible episode count, but with provider-only
metadata — no plot, no air date, `averageVote: 0`, titles reading `"Episode 3"`. There is no
diagnostic, no partial-match fallback and no way for the user to tell this happened.

Not a crash and not data loss — the episodes still play, because the provider half is exactly the half
that carries `streamId` and the playback URL. It is a degraded-metadata state. Pinned by
`SeasonMergeTests.testTotalEpisodeNumberMismatchYieldsProviderOnlyMetadata`.

### KI-50 — Three small Details defects, ported together
**Status:** OPEN (reproduced) · **Area:** React, various

1. **`MoreLikeThis` opens the recommended title with the *current screen's* type**
   (`MoreLikeThis.tsx:48-57`; the comment at `:54` admits the guess). A series recommended from a movie
   page opens as a movie and its `/static` call 404s.
2. **Cast & Crew's empty copy is unreachable on a successful empty response** — the condition includes
   `!castCrewData` (`CastCrew.tsx:106-113`), so an empty-but-successful payload renders nothing at all.
3. **The Versions loading placeholders do not shimmer** — `bg-gray-500` rather than `bg-shimmer`
   (`Versions.tsx:200-209`), the only skeleton on the screen that is inert. *Exception to the
   port-as-is rule:* ground rule 3 makes shimmer suppression a webOS compositing workaround, and
   the tvOS port animates every skeleton, so this one is **restored**, not reproduced.

**Swift, 2026-08-06:** 1 is at `SidebarNavigationView.DetailsScreenHost.openSimilar` and
`DetailsScreen.openSimilar`; 2 is the `castCrew == nil` branch of `DetailsCastCrewPanel`; 3 is
`DetailsVersionsPanel`'s `ShimmerBox` placeholders, at the real card height so nothing jumps.

Also recorded, not ported: `hooks/useDetailsNavigation.ts` + `hooks/usePlaybackActions.ts` (~350 lines,
a second divergent play path that nothing mounts, including a never-rendered "not playable" modal), and
the `/counts`, `/playable-favorite`, `/default-version`, `/watch-progress` hooks, which have no mount
site anywhere in `src/`.

---

## Swift-side bugs found on device (S2)

### KI-40 — A mask that observes the scroll makes tvOS navigate Home by itself
**Status:** OPEN (effect disabled) · **Area:** `FeatureHome/HomeScreen`, `ZebraDesignSystem/VerticalScrollFade`

`.verticalScrollFade()` masked the rows `ScrollView` with a gradient whose height came from
`onScrollGeometryChange`. On device, one press of Down from the first row set focus walking down the
rows on its own, continuing into the sidebar; it never stopped until the list ran out.

The owner's reproduction is what identified it, after ruling out the machine entirely by restarting it:
*"it only happens on Home, when I go one row down from the first row; from then on it keeps going down
by itself, and it doesn't happen on any other screen."* Row 0 needs no scroll, and Home was the only
screen carrying this modifier. Removing the modifier fixed it; nothing else changed.

Mechanism (inferred, not proven): observing the scroll writes `@State` while a focus-driven scroll is
animating, the masked scroll view re-renders, and the focus engine re-evaluates mid-animation and moves
focus again. Three earlier explanations for the same symptom were wrong and are recorded so nobody
re-runs them: unfocusable shimmer rows (the device log showed rows arrive from cache in ~1 ms and never
shimmer), a focused-row input to the mask (removing it did not help), and a crash-looping simulator
`tvremoted` (real — 12 crashes in `SiriRemoteMonitor.init()` that day — but not this).

The rule and its tests are kept. Before switching it back on, it must stop writing state during a
scroll: draw the gradient *over* the rows instead of masking the scroll view, or start the rows
container high enough that a static band never reaches the focused row.

### KI-41 — The persisted query cache is not scoped to a session, so a guest's Home survives sign-in
**Status:** FIXED-SWIFT (commit `d3b1ba7`) — React has the same hole, see below ·
**Area:** `ZebraCore/Query/QueryPersistence`, `ZebraCore/Query/SessionCacheIdentity`,
`FeatureHome/HomeEnvironment`

Signed in with a valid token (`PersistedSessionReader` returns it, 165 chars), Home still rendered the
**guest** feed: six public collections, where the account's own list has ten and begins with Continue
Watching and Favorites. The rows are served from the disk snapshot within a millisecond of the
collections call, so the network result never gets a say.

`PersistedCache` busts on `version` and `maxAge` only — nothing ties a snapshot to *whose* data it is,
and nothing clears the cache when the session changes. Two consequences: another session's feed is
shown after signing in, and pages accumulate across launches, because each run restores every page the
row ever fetched and then adds more (`Trending` came back with **100 items from 10 pages**, `Mystery &
Drama` with 80). The second one is what made `PosterRowWindow` necessary.

**Fix — session scoping.** `SessionCacheIdentity` is a new non-secret identity written into the
snapshot next to `version`, and `validated(now:session:)` discards the whole file on a mismatch, the
same way a wrong buster does. Nothing derived from a secret reaches the plain file:
`SessionSnapshot` carries no user id (`SessionUser` is email / first / last, and an email is exactly
what must not be written in clear), so an account's identity is `SHA-256("zebra.query-cache.session.v1:"
+ token)` in hex — one-way, and domain-separated so the value can never coincide with a plain
`sha256(token)` used as a lookup key elsewhere. Guests share the constant `"guest"` (they all send the
same `SessionStore.guestToken`), and "no session" is `"none"`. A snapshot written before scoping
existed has no `session` field, matches nobody, and is deleted on first launch — the only safe
migration. A rejected snapshot is now removed from disk rather than left there until the next write.

The in-memory half: `QueryClient.adoptSession(_:)` drops the cache, the in-flight tasks, the refetchers
and the disk copy when the identity changes, and is a no-op when it has not. `HomeEnvironment.refreshToken()`
calls it on every appearance of Home, which is where a mid-session login (KI-39) surfaces. The identity
is **seeded** in `HomeEnvironment.init` from the reader, so the first appearance of each launch is not
mistaken for a session change and does not throw away the snapshot the previous launch wrote.

**Fix — page bounding.** `PersistedCache.pageBounded(to:)` trims every paged query to its first
`PageDefaults.maxRestoredPages` = **1** page on restore. React does *not* do this — its persister
passes no `dehydrateOptions`, so it dehydrates and rehydrates every page — but React largely gets away
with it because `App.tsx` wipes the entire persisted cache on each fresh app start (a `sessionStorage`
probe plus an explicit IndexedDB delete), so its cross-launch restore is effectively a no-op and has
never had to be correct. On tvOS every mounted card is a focus target, so a restored 100-card row is
100 stops for the remote; one page is also exactly what a cold load produces, since
`HomeViewModel.firstPage` only ever asks for `PageDefaults.initialPageParam`. Warm and cold launches
therefore render the same row and both resume paging at page 2. The bound applies to **restoring
only** — pages fetched during a run are all kept, or items would vanish from the front of a row the
user is scrolling.

Tests: `SessionCacheIdentityTests` (guest / account / none distinctness, stability, no token or email
in the encoded value, domain separation, JSON round-trip) and the KI-41 sections of
`QueryPersistenceTests` (guest snapshot refused by an account and vice versa, account-to-account,
legacy snapshot without a session, `adoptSession` drops vs no-ops, the written snapshot carries the
identity, 10 pages restore as 1 with paging resuming at 2, short and non-paged payloads untouched).
483 → 496 tests.

---

### KI-53 — The feed sends two collections with the same id
**Status:** OPEN (worked around) · **Area:** server, `FeatureHome/HomeViewModel`

A genre-filtered feed returned two collections sharing id `36`, and SwiftUI said so itself:
`ForEach<…HomeRow>: the ID 36 occurs multiple times within the collection, this will give undefined
results!` (device log, 2026-08-06). "Undefined" includes focus resolving to a row other than the one on
screen, which is exactly the class of defect the genre screen was being debugged for at the time.

`applyCollections` now keeps the first of a repeated id. The duplicate is not itself illegitimate as
*data* — the same collection can be listed twice — so the fix is at the point where a collection becomes a
**row**, whose identity has to be unique. The server should not be sending it, and until it stops, a
second listing of a collection is silently invisible.

### KI-54 — A `@FocusState` write may only name a card the layout has already mounted
**Status:** FIXED · **Area:** `FeatureHome/HomeScreen`, `appleApp-tvOS/SidebarNavigationView` · **Found:**
2026-08-06

Six attempts at *"pressing a sidebar item while a genre screen is showing loses focus entirely"* treated it
as a shell-timing problem — suppression flags, an earlier placeholder, a resume bump. It was not. The shell
was doing its job; the screen was asking for something impossible.

`contentView` is wrapped in `.id(selectionCounter)` and `selectItem` bumps that counter on **every** press
(`NavigationViewModel.swift:81`), so a sidebar press builds a new screen. The new screen called
`takeEntryFocus(.returning)`, which resolves `model.lastFocusAnchor` — and that anchor lives in the view
model, so it outlives the view and names wherever the user had been, e.g. row 4, column 12. A freshly built
feed has not mounted that card: `rowsContent` is a `LazyVStack` at `defaultScrollAnchor(.top)`, and each
`PosterRow` mounts only `PosterRowWindow`'s span around an `advance` of 0. **A `@FocusState` assignment
naming a view that is not in the layout is dropped silently**, and it cannot bootstrap itself: `PosterRow`
is *told* where focus is and only then slides, so the item would have to be mounted for the write to land,
and the write would have to land for it to be mounted.

Focus therefore stayed on the shell's `contentFocusAnchor` — 20×20, invisible, answering to nothing — so
every press went nowhere. It hit nearly every sidebar item, because every screen left with focus deep in
its feed had a deep anchor to restore. The owner: *"when I press the Movies link again focus is lost, I
can't do anything… note this was one example, it happens for nearly every item in the sidebar."*

Two changes, one per side:

* **A freshly built screen arrives, it does not resume** — `HomeScreen.entryForFreshlyBuiltScreen`, decided
  from `hasTakenEntryFocus`, whose `@State` initial value belongs to the view's identity. Row 0, item 0 is
  always mounted. The restore is kept for the appearances where the view stayed built and the card is
  therefore still there: Right from the rail, a dismissed search, a closing card menu, and a return from
  Details. See **DEV-4** for what this changes for the user.
* **`contentFocus` is set synchronously, and nothing else fires with it.** It was set 100 ms after the
  press, which left a frame in which the content had no candidate and the engine took the rail instead
  (`focusedItem: movies → search`, device log). The resume bump that went out alongside it — added the round
  before — was the second authority asking for the impossible restore in the same runloop turn; it is gone
  from `handleNavigation` and from the pop path. The counter now means only *the screen is still the one you
  left*.

React had solved both halves already, in the place easiest to miss: the virtualizer's `rangeExtractor` adds
`focusedIndexRef.current` to the mounted range and keeps rows 0…6 mounted "until enter focus resolves"
(`Home.screen.tsx:100-116`), and the screen-identity effect clears the column memory and resets the focused
row to 0 on every route change (`:299-313`).

### KI-55 — The pure-Swift Details path writes no watch progress at all
**Status:** OPEN · **Area:** `appleApp-tvOS/SidebarNavigationView`, `ZebraCore` · **Found:** 2026-08-07

Since S7 routed Home / Movies / Series / Favorites / Genre through `DetailsScreenHost`, **playing from any
of them reports nothing to the server.** The host presents the player with no `onProgressUpdate`, and its
`onDismiss` is `{ _, _, _ in model?.reappear() }` — a cache read
(`SidebarNavigationView.swift:1153-1178`, `DetailsViewModel.swift:214`).

The player is not at fault: `VLCPlayerWrapperView` emits both callbacks and fires `reportProgress()` on a
30 s timer, on play/pause, on seek commit and on dismiss. There is simply no Swift consumer —
`ZebraCore`'s `WatchProgressService` implements only `DELETE /v1/watching/{watchId}`
(`LibraryService.swift:112-165`), and its own doc comment says posting "stays with the player". Nothing
writes `ContentStatusResolver.watchProgressKey` either, though that key's comment calls it "the key the
player writes on exit" (`ContentStatusResolver.swift:71-73`).

The KMP path still reports — periodically, on exit, plus `submitReport`
(`DetailContentViewRefactored.swift:1253,1295,1312` → `POST /api/v2/watching`, `DetailApi.kt:376-397`). So
progress survives only for titles opened from **Search** or **Person**, the two screens still on KMP.
Continue Watching and resume degrade to whatever the cache already held.

Fixed by **W-PROGRESS**, which must land before S4 and S6 — each of those adds a play entry point.

### KI-56 — Search cannot open a title from four of the tabs
**Status:** FIXED 2026-08-07 · **Area:** `appleApp-tvOS/SidebarNavigationView`, search hand-off ·
**Found:** 2026-08-07

Dismissing search with a chosen item posts `.searchNavigateToDetail`
(`SidebarNavigationView.swift:75`). Every receiver is a KMP screen — `ContentFeedView.swift:332`,
`PlaylistsContentView.swift:280`, `AccountContentView.swift:160`,
`DetailContentViewRefactored.swift:466` — and `Packages/ZebraKit` contains **no `NotificationCenter` usage
at all**. So on Home, Movies, Series and Favorites, which are pure Swift now, choosing a search result
does nothing: search closes and the user is returned to the same screen.

It works on Playlists and Account only because those are still KMP and still listening.

**Fixed by making search a page.** The owner asked for the sidebar on the search screen, which it could
never have while search was a `fullScreenCover` — a cover paints over the rail, and the shell hid the rail
again on top of that. As a page it pushes its own Details through `SearchableList.detailDestination`, the
seam `HomeScreen` already had, so there is nothing left to broadcast. Search no longer posts the
notification; the four KMP receivers are now dead code that dies with their screens.

---

## Toolchain gotchas (not bugs in either app)

### KI-25 — Naming an extension's key enum `CodingKeys` crashes the Swift 6.3.3 frontend
**Status:** OPEN (workaround in place) · **Area:** build

While adding `Encodable` to a type declared elsewhere (`extension Pagination: Encodable` in
`Sources/ZebraCore/Query/PagedQuery.swift`), naming that extension's key enum `CodingKeys` makes the
compiler fail with **"Broken module found"** — a crash, not a diagnostic, so the error message points
nowhere useful. Renaming it (e.g. `PaginationEncodingKeys`) compiles fine. Toolchain: Swift 6.3.3
(swiftlang-6.3.3.1.3), Xcode 26.6. If a future task hits an unexplained "Broken module found", check
for a `CodingKeys` declared inside an extension first.

---

## Genre filtering (found while implementing the genre-card fix, S5 groundwork)

### KI-51 — A genre card with no `id` pushes an unfiltered duplicate of the screen you are on
**Status:** OPEN in React · **diverged in Swift (see DEV-2)** · **Severity:** low · **Found:** 2026-08-06

`FeedGenreItem.handleEnterPress` (`components/shared/feed-grid/FeedGenreItem.tsx:111-117`) pushes

```ts
push({ name: current.name, params: { genreId: item?.id?.toString(), genreName: item?.name } })
```

`FeedCollectionItemGenreType.id` is declared optional (`useGetFeedCollectionItemsQuery.ts:39`). When it
is absent the optional chain yields `undefined`, the push still happens, and the screen that arrives is
the **same screen with no filter** — an identical copy of the one the user was already looking at, which
they now have to press Back to leave. Nothing warns them. (The URL written into `history` is worse still:
`screenToUrl` runs the params through `URLSearchParams`, which stringifies `undefined` to the literal
`"undefined"` — `navigation.store.ts:49-55` — so a reload of that entry would filter by a genre called
"undefined". Unreachable on a TV, where nothing reloads a URL, but it is the same defect one layer down.)

**Ask of the server:** send `id` on every genre item. **Swift:** DEV-2.

### KI-52 — Genre cards stay pressable inside a genre, and each press deepens the stack
**Status:** OPEN (replicated in Swift) · **Severity:** low · **Found:** 2026-08-06

`typesToShow` is computed from `params.type` alone and never consults `params.genreId`
(`Home.screen.tsx:318-323`), so a screen already filtered to Comedy still renders genre cards and still
lets you press them. The push **replaces** the filter rather than combining it (the new params carry only
the new `genreId`), but it is a *push*, so Comedy → Horror → Action leaves three entries on the stack and
needs three Back presses to get out — and the two intermediate screens are indistinguishable from one
another apart from their content. Nothing marks the genre you are currently inside, either: the genre row
on a filtered screen renders exactly as it does on the unfiltered one.

Replicated rather than fixed, because *what* it should do instead is a design question (hide the genre
row once filtered? mark the active card? replace instead of push?) and that is the owner's call.

---

## Declared deviations (Swift differs on purpose)

### DEV-3 — The active-genre badge matches on trimmed, case-insensitive containment
**Status:** DEVIATION · **Severity:** low · **Pinned by:** `HeroGenreLineTests` · **Declared:** 2026-08-06

The hero badges the genre the feed is filtered to by finding it in the *focused title's* genre list. The
two references decide "found" differently, and neither is obviously right:

- **React** — `contentData.genres?.find(g => g.name.includes(activeGenreName))?.name`
  (`HeroCommonUi.tsx:112-118`). A **case-sensitive substring**, so a route reading `Action` badges a title
  tagged `Action & Adventure`, but a route reading `action` badges nothing at all.
- **Shipped tvOS** — `$0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == highlight`
  (`FocusedItemDetailsView.swift:154-164`). Trimmed and case-insensitive, but **equality**, so
  `Action & Adventure` is not matched by `Action`.

`HeroPresentation.genreLine` takes the union — trimmed, case-insensitive **containment** — which is a
superset of both and therefore cannot fail to badge where either reference would have badged. The case
that only this version catches is a route/title pair that differs in *both* case and length.

**For the owner:** if you would rather one of the two exactly, it is one predicate in
`Sources/ZebraHero/HeroPresentation.swift`. The visible difference is how often the badge appears on
titles whose genre is spelled differently from the row that led you to them.

### DEV-4 — A sidebar press starts the feed at the first card, and does not resume where you were
**Status:** DEVIATION (from the *shipped tvOS app*; **matches React**) · **Counterpart:** KI-54 ·
**Pinned by:** `FeedEntryFocusTests.testAFreshlyBuiltScreenArrivesRatherThanResumes`

Press Movies while already on Movies — or come back to Home from another tab — and focus lands on the first
card of the first ready row, not on the card you were looking at last time. React does the same, and for the
same reason it is stated as a rule rather than an accident: its screen-identity effect resets the focused row
to 0 and clears the column memory on every route change (`Home.screen.tsx:299-313`).

The **shipped tvOS app** did resume, and could: it kept the selected page mounted under a `GenreContentView`
overlay, so the card was still on screen to go back to. Our shell renders only the top of the stack, so the
page is rebuilt — and a rebuilt page has not mounted the card the memory names, which is KI-54.

Resuming across a rebuild is possible, and it is the work KI-54 does not do: the intended position would have
to drive the layout — scroll the row in, prime the row's window — before focus is asked for, which is
precisely React's `rangeExtractor` trick. Worth doing if the owner wants the resume back; not worth doing on
the way to fixing a dead remote.

### KI-57 — The Person screen has one state: details, or an endless skeleton
**Status:** FIXED (85bc4d0) · **Found by:** the owner, pressing Enter on a cast member

**Root cause, confirmed:** the detail request went to a URL the backend answers with 404. React says so
in its own comment (`useGetPersonDetailsQuery.ts:57-59`): person details are served on the
`/collections/` path, and plain `/v2/contents/persons/{id}` 404s. The KMP screen called
`/api/v1/contents/persons/$tmdbId` (`DetailApi.kt:447`) — the plain path, and v1. So it 404'd for
every person, always, and the two layers of all-or-nothing gating below turned that into a skeleton
with no end.

The `tmdbId` was never the problem. Cast & Crew handed over the right id to a screen that could not
have used any id.

Replaced rather than patched: `FeaturePerson` is pure Swift, on the documented URL, with React's three
states as an enum. The KMP `PersonContentView` and `PersonFeedSectionBuilder` are now unreferenced.

*Original report:*

`PersonFeedSectionBuilder.sections(from:)` opens with

```swift
guard let details = state.details else { return [] }
```

(`Views/Person/PersonFeedSectionBuilder.swift:15`) and `PersonContentView` feeds that array straight into
`ContentFeedView`. So **every** outcome that is not "details arrived" produces the same empty array, and a
feed with no sections renders its loading skeleton — forever. `PersonState` carries an `error`, and the
builder never reads it.

The owner: *"Enter on a cast member didn't go to their detail page, it went to a screen like Home with
endless loading."* That screen **is** the Person screen; it is doing the only thing it can do when the
details request has not resolved.

Two separate things are wrong here and they should not be conflated:

1. **The missing states.** Error and successful-empty both need somewhere to land. This is a defect in the
   builder regardless of what the network is doing, and it is what makes the real cause invisible.
2. **Why `details` is nil in the first place** — unknown. Not yet reproduced from this end: the screen is
   KMP-backed (`PersonViewModel` through `DIHelper`) and driving it needs the device. The KMP layer logs
   every request, so one press with the log attached settles whether `/persons/<tmdbId>` is failing, or
   never being sent, or being sent with the wrong id.

The `tmdbId` handed over is *probably* sound — `CastMember`/`CrewMember` decode `tmdbId` under exactly the
key React reads (`ContentModels.swift:513, 541`; `content.types.ts:118-132`) — but `decodeLenientInt`
returns 0 for a missing key rather than failing, so a renamed field would arrive as person 0 and look
precisely like this. The log rules it in or out in one line.

Both belong to **S-PERSON**, which already owns replacing this screen (plan item 4). Recorded here so the
endless spinner is not rediscovered as a Cast & Crew bug: Cast & Crew hands over the right id to a
destination that cannot yet show anything.

### DEV-2 — A genre card with no `id` does nothing, instead of pushing an unfiltered duplicate
**Status:** DEVIATION · **Counterpart:** KI-51 · **Pinned by:**
`FeedSelectionTests.testAGenreWithNoIdDoesNothing`

`FeedSelection(item:)` resolves such a card to `.ignored`, so pressing it has no effect. React's ending —
a duplicate screen with no filter, escapable only by pressing Back — filters exactly as much and adds a
trap. If parity is preferred, the change is one `guard` in
`Sources/ZebraCore/Feed/FeedSelection.swift`.

### DEV-1 — Request timeout: 30 s in Swift, none in React
**Status:** DEVIATION · **Declared in:** `specs/T1.1-networking-apiclient.md` §3.5

React's axios instance sets no timeout (`src/lib/services/axiosClient.tsx:29-31`), i.e. axios's
default `0` = wait forever. On a TV with a flaky network that hangs a request indefinitely. The Swift
`APIConfiguration.timeout` defaults to **30 seconds** and surfaces as
`APIError(kind: .transport, status: nil, …)`. If exact parity is preferred, set the timeout to `0`
in one place — no other code changes.
