# Research digest — authentication, onboarding and gating

Captured 2026-08-07, read-only audit of **REACT** = `apps/zebra_webos/src` (behaviour source of truth;
every path below is relative to that directory). Every claim carries `file:line`. Where two code paths
disagree the disagreement is *stated*, not resolved.

> Read §3 first. It is the part a port gets wrong: **there is no post-login "does this user have a
> playlist?" gate**, and the only *hard* gate is subscription — enforced in two places that use two
> different definitions of "authenticated".

---

## 0. The whole thing in one paragraph

Three deciders, all reading one pure module. `lib/auth/auth-flow.ts` turns raw store fields into an
`AuthSnapshot` (`:60-80`) and answers three questions: where does this user belong
(`resolveAuthDestination`, `:98-103`), is he hard-locked (`isChoosePlanLocked`, `:125-127`), and which
Home header card does he get (`resolveHomeHeaderCard`, `:147-153`). The consumers are **Splash**
(`app/splash/Splash.screen.tsx:84-88`), the **Router guard** (`components/shared/Router.tsx:89-137`) and
the **login wizard** (`app/login/wizard-login/WizardLogin.screen.tsx:64-74, 156-190`). Everything else —
Play buttons, Live TV, Favorites, Playlists, the home hero — reads the same snapshot but renders a
*local* CTA instead of navigating.

**Login is a magic link, not an OTP.** `POST /v1/auth/login-or-register` returns Centrifugo WebSocket
credentials; the user clicks a link in his email on another device and the token arrives as a WS push
(`lib/hooks/useCentrifugoLogin.ts:152-168`). There is no code entry anywhere in the codebase.

---

## 1. State

### 1.1 The store

`lib/stores/auth.store.ts` — plain Zustand, no `persist` middleware, hand-written to **IndexedDB** under
`auth_store` (`:69`, `lib/constants/index.ts:3-8`).

| Field | Set by | Note |
|---|---|---|
| `user`, `token` | `login()` `:305-330` | the axios interceptor reads `token` through a getter registered at module load (`:406-407`, `lib/services/axiosClient.tsx:10-12,45-49`) |
| `selectedPlaylist` | `login()`, `setSelectedPlaylist`, `updateSelectedPlaylist` | `login()` **nulls it when the argument is omitted** (`:314`) |
| `isAuthenticated` | `login()` sets `true` unconditionally (`:315`) | **`true` for guests** |
| `isGuest` | derived inside `login()`: `token === 'guest_token' \|\| user.email === 'guest@example.com'` (`:307`) | never set explicitly by a caller |
| `isLoading` | starts `true` (`:173`), cleared by `loadAuthState()` on every exit path | gates the Router (`Router.tsx:102,150`) |
| `isFirstTimeLogin` | login payload / `/v1/me` | cleared by the add-playlist wizard (`AddPlaylistWizard.tsx:206`) |
| `subscriptionPlan`, `isOnFreeTrial`, `hasUsedFreeTrial` | `login()`, `updateSubscriptionPlan()` (`:289-304`, which **merges**) | |

Guest sessions **cannot survive a restart, by design**: `saveAuthStateToIndexedDB` returns early when
`isGuest` (`:136-139`) and `loadAuthState()` deletes any guest record it finds (`:192-208`).
`loadAuthState()` also bails without writing if a real session landed while IDB was being read
(`:184-188`) — login can win the race against boot.

### 1.2 The snapshot — the only thing routing reads

`lib/auth/auth-flow.ts:60-80`:

```ts
const isAuthenticated    = !!token && !isGuest
const subscriptionActive = hasActiveSubscriptionAccess(subscription, { isOnFreeTrial })
const hasUsedFreeTrial   = subscription?.hasUsedFreeTrial ?? false
const hasPlaylist        = hasValidSelectedPlaylist(selectedPlaylist)
const playlistExpired    = hasPlaylist ? formatExpiration(selectedPlaylist?.expireAt).isExpired : false
```

- `hasActiveSubscriptionAccess` (`lib/utils/subscription-gate.ts:26-35`): `hasActiveSubscription`, **or**
  `isOnFreeTrial` from either source, **or** `status ∈ {active, trialing}`. With no subscription object
  at all it falls back to `Boolean(options?.isOnFreeTrial)` (`:30`).
- `hasValidSelectedPlaylist` (`lib/utils/selected-playlist.ts:7-16`): needs **all three** of `id`,
  `providerUrl`, `username` non-blank — the API returns a placeholder object otherwise.
- `playlistExpired`: day-granular (`lib/utils/format-expiration.ts:10-48`); a **missing** `expireAt`
  is *not* expired (`:15-17`).

Hooks: `useAuthSnapshot()` memoised on five fields (`lib/auth/useAuthSnapshot.ts:11-29`) and
`getAuthSnapshot()` for post-mutation callbacks (`:35-44`). There is a unit-test file asserting the whole
flowchart: `lib/auth/auth-flow.test.ts:194-426`.

### 1.3 ⚠️ Two conflicting definitions of `isAuthenticated`

- `auth-flow.ts:63` — `!!token && !isGuest`, **excludes** guests.
- `Router.tsx:74` — `!!(user && token)`, **includes** them; the store field is `true` for guests too.

The Router therefore counts a guest as authenticated for the "bounce to login" rule (`:107`) and
re-excludes him with an explicit `!isGuest` for the other two (`:113,121`). **Both readings are
load-bearing.** Do not unify without deciding per rule.

---

## 2. Guest mode

### 2.1 Becoming a guest — exactly one site

`app/login/Login.screen.tsx:64-75`, the **Explore First** button:

```ts
login({ user: { email: 'guest@example.com', firstName: 'Guest', lastName: 'Guest' },
        token: 'guest_token', subscriptionPlan: null })
push({ name: 'home' })
```

**No network call.** The magic strings are the only marker. Two consequences: `push` (not `replace`)
leaves `login` under `home`, and `guest_token` goes out as `Authorization: Bearer guest_token` on
**every** request (`axiosClient.tsx:45-49`).

### 2.2 What a guest reaches

The sidebar is **never** auth-gated — all eight items always render (`lib/constants/index.ts:61-70`,
`App.tsx:191`).

| Screen | Guest experience | Site |
|---|---|---|
| Home | full feed; hero replaced by the **Get Started** card | `hero/index.tsx:33-34`, `PublicHero.tsx:33-40` |
| Movies / Series / Search / Person | unchanged — no guest branch exists | — |
| Details | reachable; buttons collapse to one CTA (§5.1) | `DetailsActionButtons.tsx:110-152` |
| Live TV | **whole page replaced** by `IsGuestUser` | `Lives.screen.tsx:56-63` |
| Favorites | **whole page replaced** | `Favorites.screen.tsx:179-187` |
| Playlists | **whole page replaced** | `Playlist.screen.tsx:304-309` |
| Account → Profile | sign-in prompt + `LoginModal` | `AccountSetting.screen.tsx:94-139` |
| Account → Subscription | "No Plan Yet / Sign in to get your free trial…" + `LoginModal` | `CurrentPlan.screen.tsx:243-281` |

Queries disabled with `enabled: !isGuest` (6): `useDetailsContent.ts:81,115`; `Versions.tsx:72`;
`Playlist.screen.tsx:78`; `Favorites.screen.tsx:55`; `CurrentPlan.screen.tsx:133`;
`useGetSeriesSeasonsVersionsQuery.ts:389`. **Not** gated: the home feed collections
(`Home.screen.tsx:58-59` → `useGetFeedCollectionsQuery.ts:52`), Search, Movies, Series, Person.

---

## 3. The login wizard

### 3.1 Two independent copies of the same flow

| | Full screen | Modal |
|---|---|---|
| Component | `WizardLogin.screen.tsx` (route `wizard-login`, `lib/routes.tsx:92-94`) | `components/shared/LoginModal.tsx` |
| Steps | ENTER_EMAIL, CHECK_EMAIL, EMAIL_VERIFIED, **SUBSCRIPTION_SELECTION, QR_PAYMENT** | the first three only (`:236-266`) |
| Focus | screen-level | `isFocusBoundary: true` (`:30`) + `useModalBackButton(isOpen, onClose)` (`:34`) |
| On success | routes the app (`:156-190`) | `onLoginSuccess?.()`, auto-closes after 2 s (`:97-102`) |
| Reached from | Login "Sign in" (`Login.screen.tsx:60-62`), Home **Get Started** (`PublicHero.tsx:38-40,111`), Details favourite-as-guest (`DetailsActionButtons.tsx:320`), Splash for locked users | `IsGuestUser` on Live TV / Favorites / Playlists (`IsGuestUser.tsx:78-82`), Account → Profile, Account → Subscription |

**There is no `isTv` flag in REACT.** `usePlatform()` exposes `isWindows / isMacOS / isLinux / isWebOS /
isTizen / isAndroid / isDesktop` only (`usePlatform.tsx:18-25`), defaulting to `isWebOS: true`
(`usePlatformStore.ts:46-58`). The screen-vs-modal split is **entry-point driven, not platform driven**.
The only platform branch near this flow is `QrPaymentStep.tsx:40-41`.

### 3.2 Steps

`components/WizardSteps.tsx:1-9` — a const object: `ENTER_EMAIL | CHECK_EMAIL | EMAIL_VERIFIED |
SUBSCRIPTION_SELECTION | QR_PAYMENT`. `QR_PAYMENT` is **declared and never assigned**;
`WizardLogin.screen.tsx:377-378` handles it in the same `case` as SUBSCRIPTION_SELECTION because
`PaymentFlowWizard` owns its own step machine (`PaymentFlowWizard.tsx:33,63-104`).

**Initial step** (`:64-74`): `wasAuth && destination === 'choose-plan' ? SUBSCRIPTION_SELECTION :
ENTER_EMAIL`, with both values snapshotted **once at mount** into `initialAuthRef` (`:43-46`). That is
how a locked user arriving from Splash lands on Choose Plan without retyping his email. The choose-plan
*variant* is captured in a ref too (`:51-62`) so post-payment routing is not corrupted by the
subscription becoming active mid-flow.

**`ENTER_EMAIL`** (`EnterEmailStep.tsx`) — "Let's get you started" / "Enter your email to continue"
(`:74-75`); one email `FormInput`, zod-validated (`ValidationsSchemas.ts:11-13`); focus lands on the
**input** 200 ms after mount, not the button (`:55`); `Send Link` / `Sending…` (`:88-100`); `Cancel` →
`back()` on the screen, `onClose` on the modal.

`handleEmailSubmit` (`:221-256`): store the email → `POST /v1/auth/login-or-register {email}`
(`useLoginOrRegisterMutation.ts:29-34`) → `{loginRequestId, centrifugoToken, centrifugoChannel,
centrifugoWsUrl}` → `connectToCentrifugo(...)` (`:242`). On **`success: false` nothing happens but a
`console.log`** (`:244-246`). On **throw** → `EMAIL_VERIFIED` with `verificationStatus: 'error'` and
"Failed to send login link. Please try again." (`:247-255`).

**`CHECK_EMAIL`** — entered by an *effect*, not by the submit handler: `isConnected && currentStep ===
ENTER_EMAIL && email` (`:259-282`), and `isConnected` flips only when Centrifugo answers the `connect`
frame (`useCentrifugoLogin.ts:143-148`). Copy: "Check your email", "We've sent a link to {email}",
"Open the email and tap the link to continue" (`CheckEmailStep.tsx:25-44`). Two buttons: **Change
Email** (`:284-296`) and **Resend Link** (`:298-316`). **No Cancel/Back button** — the remote Back key
falls to the global handler, which calls `navigation.back()` and *leaves the flow*
(`useInputHandler.ts:79-81,101-104`). **No timeout**: `usePollLoginStatus` (a 2 s / 60-attempt fallback
poller, `usePollLoginStatus.ts:26-104`) exists, is exported, and is **called from nowhere**.

**The WebSocket** (`useCentrifugoLogin.ts:95-217`) is a raw `WebSocket` speaking Centrifugo by hand:
`connect` frame on open (`:115-127`); `{}` is a ping, answered with `'{}'` (`:136-140`);
`push.pub.data.type === 'login'` → `setLoginData`, then close (`:152-168`); close code `3012` → "no
pong", `3500`/`3501` → "invalid or expired token" (`:199-205`) — **any other close code sets no error**
and the wizard sits on CHECK_EMAIL forever. Payload shape at `:18-32`: `{type, token, user{…,
isFirstTimeLogin, hasPlaylist}, subscription, selectedPlaylist}`.

**`EMAIL_VERIFIED`** (`EmailVerifiedStep.tsx:8-16, 58-72`) — success: "Your email is already verified",
white tick, "…Safely close this tab; enjoy zebra iptv on your device."; error: "Verification Error", red
cross, the message then "Please try again or contact support…". **This step has no buttons at all.** On
success it is a 2-second dwell; on **error it is terminal** — the only escape is the Back key.

**`SUBSCRIPTION_SELECTION` / `QR_PAYMENT`** (`:377-393`) render `PaymentFlowWizard` with the captured
variant. `SubscriptionSelectionStep` (`:192-216`): `showFreeTrial = variant === 'free-trial'`, `canSkip =
variant === 'expired'`, and when `canSkip` the **"Your Plan Has Ended"** modal auto-opens on mount
(`:216, 405-412`) offering **Choose a Plan** / **Not Now** (`SubscriptionEndModal.tsx:56-77`).

---

## 4. After a successful login — the ordered sequence

### 4.1 The fresh-login path (`WizardLogin.screen.tsx:117-193`), in order

1. **Dedupe** on `${email}-${token}` (`:121-125`); set `isLoggingInRef` (`:126`).
2. **Disconnect the WebSocket** (`:129`).
3. **Wipe every cache** — `resetAllCachesOnPlaylistSwitch(queryClient)` (`:131`): React Query memory +
   IDB, live watch-id map, hero store, content-details store, player-episodes store, watch-progress
   tracking, `watchProgress_current` (`clear-react-query-cache.ts:108-129`).
4. **Decide whether the pushed playlist is real** — `user.hasPlaylist &&
   hasValidSelectedPlaylist(selectedPlaylist)`, else pass `undefined` so the store does not mistake a
   placeholder for a playlist (`:133-138`).
5. **Write the store** — `login({user, token, isFirstTimeLogin, selectedPlaylist, subscriptionPlan,
   isOnFreeTrial, hasUsedFreeTrial})` (`:141-153`).
6. **`resolveAuthDestination(getAuthSnapshot())`** (`:156`) — `'home'` iff `subscriptionActive`, else
   `'choose-plan'` (`auth-flow.ts:98-103`).
7. **`choose-plan`** → capture the variant (`:58-62,160`) and switch to `SUBSCRIPTION_SELECTION`
   (`:161-168`). **No navigation — same screen.**
8. **`home`** → `showWelcomeToast = qualifiesForWelcomeBackToast(...)` (authenticated ∧ non-guest ∧
   `subscriptionActive` ∧ `hasPlaylist` ∧ `!playlistExpired`, `auth-flow.ts:162-170`); show
   `EMAIL_VERIFIED`; after **exactly 2000 ms** fire the toast "Welcome back / Your plan and playlist are
   ready" and `replace({name:'home'})` (`:176-190`).

**The four specific answers:**

- **Does it fetch `/me`?** **No.** The fresh-login path trusts the WS payload entirely. `/v1/me` arrives
  later, asynchronously, via the app-level `useAuthRefresh` (`App.tsx:186`, `useAuthRefresh.ts:36-41`,
  `staleTime: 0`, `enabled: !!token && !isGuest && !isLoading`), eagerly after payment/trial
  (`sync-auth-from-current-user.ts:11-40`), and on the Current Plan screen (`:180-182`).
- **Does it check for a playlist?** **Not for routing.** `hasPlaylist` is computed and stored but
  `resolveAuthDestination` never reads it (`auth-flow.ts:98-103`). A subscribed user with **no playlist
  lands on Home**, prompted only by the hero card "Welcome to Zebra / You're All Set. Add Your Playlist
  And Start Watching / [Add Playlist]" → route `add-playlist`. **Skippable**, and even inside the wizard
  Cancel → `replace({name:'home'})` (`AddPlaylist.screen.tsx:31-34`). The only path that *forces* it is
  post-payment for a first-ever user (§4.2).
- **Does it check subscription?** **Yes — the only hard gate.** `subscriptionActive` false →
  `choose-plan`; `resolveChoosePlanVariant` (`:114-116`) splits on `hasUsedFreeTrial`: `false` →
  **`free-trial`** (trial card, **no skip**), `true` → **`expired`** (no trial card, skip modal
  auto-opens). Enforcement is `isChoosePlanLocked = isAuthenticated && !isGuest && !subscriptionActive
  && !hasUsedFreeTrial` (`:125-127`) — **only first-ever users are locked; expired users may skip into
  Home** and get the Renew Plan card.
- **Final destination:** `home` via `replace` after the 2 s dwell, plus the toast.
  `resolveHomeHeaderCard` then returns `'none'` (`:152`).

### 4.2 Post-payment routing

`navigateAfterPayment` (`:340-346`) reads the **captured** variant ref, not a fresh snapshot
(comment `:336-339`): `free-trial` → `replace({name:'add-playlist'})` — the one place the playlist wizard
is mandatory by navigation, still cancellable; `expired` → `replace({name:'home'})`. From the Account
entry point instead, `Subscription.screen.tsx:18-23` completes to `current-plan` and cancels with
`back()`.

### 4.3 The Splash path — a *different* ordering

`Splash.screen.tsx:33-113`: set `splash_shown` (`:37`) → if `isGuest`, `logout()` then +2 s
`replace('login')` (`:44-50`) → if `token`, `await GET /v1/me` (`:55`):

- success → validate the server playlist (`:58-60`), `resetAllCachesOnPlaylistSwitch` if
  `providerUrl`/`username` changed (`:20-27,64-66`), `login(server payload)` (`:68-80`), then
  `resolveAuthDestination` and +2 s `replace(DESTINATION_ROUTE[destination])` where the map is
  `login→login, choose-plan→wizard-login, home→home` (`:14-18, 84-88`). **Splash deliberately never
  fires the welcome-back toast** (`:82-83`).
- `!success`, or a throw including offline → `logout()` + `replace('login')` (`:89-103`).
- no token → +2 s `replace('login')` (`:104-109`).

**But Splash almost never runs.** The initial screen is chosen at navigation-store *module init*:
`getInitialScreen()` returns splash **only if `localStorage['splash_shown'] !== 'true'`**
(`navigation.store.ts:83-100`), and that flag is preserved by every clearing path — app exit
(`:293-306`), the error boundary (`ErrorBoundary.tsx:71-78`), the global error handler
(`global-error-handler.ts:13-20`) and `clearReactQueryCache` (`:13`). So it is a **once-per-install
screen**, and on every later launch there is **no `/me` verification before the app renders**.

### 4.4 ⚠️ Two code paths disagree

- **Splash validates the token against `/me` before routing; the fresh-login path does not.**
- **`LoginModal` is a materially weaker copy.** It stores `selectedPlaylist` **unconditionally** with no
  validity check (`:74,85`) — the exact bug `WizardLogin.screen.tsx:133-138` was written to avoid; it
  omits `isOnFreeTrial`/`hasUsedFreeTrial` (`:77-87`), leaving the guest-era `false` values; and it does
  **no destination resolution** — just `onLoginSuccess?.()`, whose implementations are
  `replace('playlists')` (`IsGuestUser.tsx:30-33`), `replace('home')`
  (`AccountSetting.screen.tsx:90-93`) or a local re-sync (`CurrentPlan.screen.tsx:127-131`). A user who
  signs in through the modal with no subscription is sent to a content screen and only then bounced by
  the Router.

### 4.5 `useAuthRefresh` — the standing `/me` sync

`useAuthRefresh.ts:32-78`, mounted app-wide (`App.tsx:41-44,186`). On success it detects an external
playlist switch (`:15-22,57-59`) and rewrites the store via `login()` (`:61-73`). On `success === false`
it calls **`logout()`** (`:74-77`). It passes `serverData.subscription ?? undefined` (`:70`), and
`undefined` means *keep existing* in `login()` (`auth.store.ts:308-309`) — so a server reporting "no
subscription" cannot clear a stale local one through this path.

---

## 5. Gating of actions — every call-to-action

### 5.1 Details, the Play button (`DetailsActionButtons.tsx:110-152`) — first match wins

| Condition | Label | Enter goes to (`:297-315`) |
|---|---|---|
| `isGuest` | **Add your first playlist** | `push('playlists')` → `IsGuestUser` + `LoginModal` |
| `!subscriptionActive` | **Subscribe to watch** | `push('subscription')` |
| `!storeIsPlayable` | **Manage your playlists** | `push('playlists')` |
| `!defaultVersion` | **Loading…** | nothing |
| movie + progress | `Resume (Xh Ym Left)` | player |
| movie | `Play` | player |
| series, seasons pending | `Loading Seasons…` | nothing |
| series + progress | `Resume S0x • E0y (… Left)` | player |
| series | `Play Season N, Episode M` | player |
| series, no episode | `No episodes available` | nothing |

The icon flips to **`+`** whenever `!isPlayable || isGuest` (`:353-357`). For guests **Favorite** is not
rendered (`:389`) and neither is **Play from Beginning** (`:405`); the Versions tab is hidden
(`DetailsTabs.tsx:82`) and so is the versions panel (`DetailsContentDisplay.tsx:30`); Enter on an episode
row is a **silent no-op** (`EpisodesList.tsx:61-66`); the card dropdown is disabled
(`MoreLikeThis.tsx:121`, `FeedGridItem.tsx:77`, `FeedLiveItem.tsx:111`).

### 5.2 Home header card (`PublicHero.tsx:31-69`)

`resolveHomeHeaderCard` order is **guest → renew → add → manage → none** (`auth-flow.ts:147-153`):

| Card | Title | Description | Button | Route |
|---|---|---|---|---|
| `get-started` | Welcome to Zebra | Explore zebra for now, or get started with a plan | Get Started | `wizard-login` |
| `add-playlist` | Welcome to Zebra | You're All Set. Add Your Playlist And Start Watching | Add Playlist | `add-playlist` |
| `manage-playlist` | Welcome to Zebra, {firstName} | Your plan is active, but this playlist can't be used anymore | Manage Playlist | `playlists` |
| `renew-plan` | Welcome Back, {firstName} | Your plan has ended. choose a plan to continue watching. | Renew Plan | `subscription` |
| `none` | — | renders `null` (`:93`) | — | — |

Whenever a card exists the feed is denied initial focus and the hero's movie details are cleared
(`hero/index.tsx:50-68`, consumed `Home.screen.tsx:36,91,305,309-311`). `MainHero` also falls back to
`PublicHero` whenever `movieDetails` is empty (`hero/index.tsx:33-34,42-43`).

### 5.3 Live TV (`Lives.screen.tsx:56-81`) — three whole-page gates, in order

1. `isGuest` → `IsGuestUser`: "No channels available yet" / "login and Add a playlist to unlock live
   channels and content.", **Login** → `LoginModal`, success → `replace('playlists')`
   (`IsGuestUser.tsx:17-33,60-84`).
2. `!subscriptionActive` → `IsNotHaveSubscribe`: "Your subscription has ended" / "Choose a plan to
   continue watching live channels and content.", **Renew Plan** → the app-level `SubscriptionEndModal`
   (`isNotHaveSubscribe.tsx:24-26,50-58`; wired `App.tsx:205-215`).
3. `!selectedPlaylist` → `IsEmptyPage`: "No channels available yet" / "Add or renew a playlist to start
   watching again", **Manage Playlists** → `replace('playlists')` (`IsEmptyPage.tsx:24-27,41-51`).

Gate 3 tests the **raw** object, not `hasValidSelectedPlaylist` — a placeholder passes.

### 5.4 Live cards on the home feed

`FeedLiveItem.tsx:114-134`: Enter with `!subscriptionActive` → open the "Plan Has Ended" modal, **no
navigation**; else `push('player-live')`. **No `isGuest` short-circuit** — a guest gets the wrong message.

### 5.5 Favorites (`Favorites.screen.tsx`)

`isGuest` → "Your Favorites Will Appear Here" / "Sign in to save movies, shows, and channels"
(`:179-187`); `!selectedPlaylist` → "No favorites yet" / "Add a playlist to start saving favorites."
(`:189-196`); empty list → the same page without the button (`:199`). **No subscription gate.**

### 5.6 Playlists (`Playlist.screen.tsx`)

Page level: `isGuest` → "No playlists yet" / "login to access your playlists or create a new one."
(`:304-309`). The **Add New** card (`:154-163`): for a guest **the push is commented out, so nothing
happens** (`:156-158`); `!subscriptionActive` → the plan-ended modal; else the add modal.

### 5.7 Account

`Account.screen.tsx:31-72` is ungated. `AccountSetting.screen.tsx`: guest → "Sign in to continue your
Zebra experience." + **Sign In** → `LoginModal` → `replace('home')` (`:94-139`); real user → email +
**Log Out** + **Delete Account** (`:142-203`). `CurrentPlan.screen.tsx`: guest → "No Plan Yet" / "Sign in
to get your free trial and start watching." (`:243-281`); non-guest without access →
`push('subscription')` (`:196-206`).

---

## 6. Logout, deletion, expiry

**Logout** — Account → Profile → **Log Out** → `LogoutConfirmModal` ("Log Out from IPTV?" / "You'll be
signed out from your account, but your playlists will stay saved for next time", **Cancel** / **Confirm &
Log Out**, `LogoutConfirmModal.tsx:52-89`) → `handleLogout` (`AccountSetting.screen.tsx:49-53`):
`resetAllCachesOnPlaylistSwitch` → `logout()` (all ten fields emptied **and**
`removeFromIndexedDB('auth_store')`, `auth.store.ts:332-352`) → `replace('login')`. **No server call** —
there is no logout endpoint anywhere in `lib/services/auth`, so the token is never invalidated.
`clearAuth()` (`:371-390`) is a byte-identical duplicate called from nowhere.

**Delete account** — `DELETE /v1/user` (`useDeleteAccountMutation.ts:40-52`), invalidate user/playlists/
favorites (`:68-90`), then the same three steps. On error the modal stays open (`:48-52`).

**Session expiry — there is effectively none.** `axiosClient.tsx:72-111` only normalises the error shape;
**the strings `401` and `403` appear nowhere** under `lib/`, `components/` or `app/`. `useAuthRefresh`
logs out only on a **200 with `success: false`** (`:74-77`); a 401 rejects, `retry: false`, and nothing
happens. Splash *would* log out but is once-per-install. `LOCALSTORAGE_KEYS.TOKEN`
(`lib/constants/index.ts:6`) is never read or written. **An expired or revoked token produces a silently
broken session that survives restarts.**

---

## 7. The route guard, quoted

`Router.tsx:59-62`:

```ts
const PUBLIC_ROUTES       = ['login', 'register', 'splash', 'wizard-login']
const SUBSCRIPTION_ROUTES = ['subscription', 'current-plan', 'qr-payment']
```

`:88-137`:

```ts
const snapshot = buildAuthSnapshot({ token, isGuest, subscription: subscriptionPlan,
                                     selectedPlaylist, isOnFreeTrial })
const locked = isChoosePlanLocked(snapshot)

useEffect(() => {
  if (isLoading) return
  if (current.name === 'splash') return
  if (!isAuthenticated && !isPublicRoute) { replace({ name: 'login' }); return }
  if (isAuthenticated && !isGuest && !isPublicRoute && locked && !isSubscriptionRoute) {
    replace({ name: 'wizard-login' }); return
  }
  if (isAuthenticated && !isGuest && isPublicRoute &&
      current.name !== 'wizard-login' && !locked) {
    replace({ name: 'home' })
  }
}, [...])
```

with matching render-time suppression so a bounced screen never flashes (`:139-163`). Note `:79-86`:
spatial navigation is paused for 80 ms on every route change to damp focus storms — a webOS measure.

### 7.1 The complete tree

```
app start
├─ splash_shown !== 'true' → 'splash'                          (navigation.store.ts:83-100)
│    ├─ isGuest            → logout, +2s 'login'               (Splash:44-50)
│    ├─ token → GET /v1/me
│    │    ├─ success → login(store) → resolveAuthDestination
│    │    │      ├─ 'home'        → +2s 'home'                 (Splash:84-88)
│    │    │      └─ 'choose-plan' → +2s 'wizard-login'  (opens at SUBSCRIPTION_SELECTION)
│    │    └─ !success | throw → logout, +2s 'login'            (Splash:89-103)
│    └─ no token           → +2s 'login'                       (Splash:104-109)
└─ else → getInitialScreen(): user && token && !isGuest ? 'home' : 'login'
          (evaluated before loadAuthState() resolves, so in practice 'login';
           the Router guard then corrects it)

'login'
├─ [Sign in]       → push 'wizard-login'                       (Login:60-62)
└─ [Explore First] → login(guest_token) + push 'home'          (Login:64-75)

'wizard-login'
  ENTER_EMAIL ──Send Link──▶ POST login-or-register ──▶ WS connect
      │                              │ throw ──────────▶ EMAIL_VERIFIED(error) ✖ terminal
      │ Cancel ─▶ back()             │ !success ───────▶ stays, silent
      ▼ (isConnected)
  CHECK_EMAIL  [Change Email → ENTER_EMAIL] [Resend Link → re-POST]
      │  Back key ─▶ leaves the flow (or exit-app if root)
      ▼ WS push type:'login'
  wipe caches → login(store) → resolveAuthDestination
      ├─ 'home'        → EMAIL_VERIFIED(success) → +2000ms → toast? → replace 'home'
      └─ 'choose-plan' → SUBSCRIPTION_SELECTION (variant = hasUsedFreeTrial ? expired : free-trial)
             ├─ free-trial: no skip. trial|paid → sync /me → replace 'add-playlist'
             └─ expired:    skip modal on mount. "Not Now" → replace 'home' (Renew card)
                            paid → sync /me → replace 'home'

'home' header card = resolveHomeHeaderCard(snapshot)
   guest→Get Started | !sub→Renew Plan | !playlist→Add Playlist | expired→Manage Playlist | none

Router guard, every route change (after isLoading):
   !isAuthenticated(user&&token) && !public                     → 'login'
   auth && !guest && !public && locked && !subscriptionRoute     → 'wizard-login'
   auth && !guest && public && name!=='wizard-login' && !locked  → 'home'
```

---

## 8. Things that look wrong — for the owner to classify

Each is a bug, a deliberate choice, or a webOS workaround. Not resolved here.

**W1 — Splash runs its effect twice and races two navigations.** Deps include `token` and `isLoading`
(`:113`), both of which change when `loadAuthState()` resolves. Pass 1 schedules a 2 s
`replace('login')`; pass 2 fetches `/me` and schedules its own. Neither timer is cancelled.

**W2 — Splash is effectively dead after first install.** `splash_shown` is preserved by app exit
(`navigation.store.ts:293-306`), the error boundary (`ErrorBoundary.tsx:71-78`), the global error handler
(`global-error-handler.ts:13-20`) and `clearReactQueryCache` (`:13`). The only boot-time token validation
never runs again.

**W3 — No 401/403 handling anywhere.** See §6. An expired token yields a permanently broken,
restart-surviving session.

**W4 — `LoginModal` is a second, weaker copy of the login handler.** See §4.4.

**W5 — `EMAIL_VERIFIED(error)` is a dead end.** No buttons at all; the only exit is Back, which leaves
the whole flow. Every failure funnel lands there (`:247-255`, `:207-219`).

**W6 — Success copy is browser copy on a TV.** "…Safely close this tab; enjoy zebra iptv on your device."
(`EmailVerifiedStep.tsx:16,58-62`) shown to a TV user as his success screen.

**W7 — `!response.success` on `login-or-register` is silent** (`:244-246`).

**W8 — Unhandled WebSocket close codes hang CHECK_EMAIL forever** (`useCentrifugoLogin.ts:199-205`), with
no step timeout, and `usePollLoginStatus` is dead code behind a live barrel export.

**W9 — Guest entry uses `push`, not `replace`** (`Login.screen.tsx:74`). Back from Home pops to `login`,
which immediately `replace`s to `home` (`:54-58`) — the guest can neither reach login nor exit.

**W10 — Guests are `isAuthenticated: true` and send `Bearer guest_token`** on ungated queries (home feed,
Search, Movies, Series, Person). Backend semantics for that token are undocumented in the repo.

**W11 — The Splash guest branch is near-unreachable** — guest state is never persisted and is scrubbed on
load, and Splash is once-per-install.

**W12 — Playlists → Add New does nothing for a guest** (`Playlist.screen.tsx:156-158`, commented out).

**W13 — Dead subscription check in `onPlay`** (`DetailsActionButtons.tsx:186-190`), already intercepted
by `handleButtonClick` (`:302-305`).

**W14 — Live-card Enter has no guest check** (`FeedLiveItem.tsx:117-127`) — a guest gets "Your Plan Has
Ended".

**W15 — Two definitions of `isAuthenticated`.** §1.3.

**W16 — Post-payment `replace('add-playlist')` can be bounced.** `add-playlist` is in neither allow-list
(`Router.tsx:59-62`); if the preceding `syncAuthFromCurrentUser()` fails (the paid path swallows the
error, `PaymentFlowWizard.tsx:46-50`) the user is still `locked` and is sent back to `wizard-login`.

**W17 — Two different playlist tests coexist.** Routing uses `hasValidSelectedPlaylist`; Live TV
(`:74`) and Favorites (`:189`) test the raw object.

**W18 — `login()` nulls `selectedPlaylist` on omission** (`auth.store.ts:314`) while `subscriptionPlan`
is *preserved* on `undefined` (`:308-309`). `useAuthRefresh:69-70` relies on both at once.

**W19 — `logout()` makes no server call**; `clearAuth()` is an unused duplicate;
`LOCALSTORAGE_KEYS.TOKEN` is never used.

**W20 — `updateSelectedPlaylist` does not persist** (`auth.store.ts:276-287`) — an in-place patch is lost
on restart.

**W21 — route `register` is public and renders a bare `<h1>Register</h1>`**
(`Register.screen.tsx:23-27`, registered `lib/routes.tsx:79-82`).

**W22 — `WizardStep.QR_PAYMENT` is declared and never assigned**; `WizardState.checkoutData` is never
written.

**W23 — Hard-coded 2000 ms dwells** before every navigation out of Splash and out of the wizard's success
step. Compare the tvOS 5.0 s splash.

**W24 — `WizardLogin`'s mount-redirect depends on effect ordering.** `wasAuthenticatedOnMountRef` is
written by an effect (`:97-99`) that runs before the redirect effect (`:104-114`) on the same commit, so
"was authenticated on mount" is really "is authenticated now"; the `isLoggingInRef` guard (`:105-107`) is
what actually prevents a self-redirect.

**W25 — no `isTv` flag exists in REACT**, and platform detection defaults to `isWebOS: true` when it
fails. Any port expecting an `isTv` switch on the login presentation must invent it.
