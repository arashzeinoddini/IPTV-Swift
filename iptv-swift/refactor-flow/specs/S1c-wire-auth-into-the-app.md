# Spec: S1c — Replace the legacy auth stack on the real boot path

> **The first slice that lands in the shipping app.** Everything before this built and verified in
> isolation; this one changes what a user sees when they launch. Research:
> [`../research/app-boot-and-auth-path.md`](../research/app-boot-and-auth-path.md) — every claim below
> has file:line evidence there. Read it before starting; it is the map.

## 1. Scope

Swap the boot-path auth stack for the ZebraKit one:

- boot routing driven by `SessionStore` + `resolveAuthDestination(buildAuthSnapshot(...))`
- splash → `FeatureAuth.SplashScreen`; intro/login → `FeatureAuth.LoginScreen` + `WizardLoginScreen`
- login mechanics → `AuthService` + `CentrifugoClient` + `LoginWizardViewModel`
- session storage → `SessionStore` (Keychain), with `LegacyKMPTokenBridge` keeping KMP alive
- the 13 Swift guest/auth checks → `AuthSnapshot.isAuthenticated`
- logout → `SessionStore.logout()` inside the existing teardown
- delete the dead auth code the research inventoried

**Out of scope:** the navigation shell / sidebar (S11), the playlist-creation wizard that lives inside
`IntroView` (must survive — see §5.4), the mid-session re-login flow (`LoginFlowModifier` /
`GuestLoginView`, still used by Account and Live TV — keep compiling), Account screen internals (S9),
payment (S9), `Player/**`, `project.pbxproj`.

## 2. Owner rulings that shape this slice

| Ruling | Consequence |
|---|---|
| **Use React's auth flow; we are dropping KMP** (2026-08-05) | The React guest model is the destination: `SessionStore` keeps `guest_token`; Swift consumers gate on `AuthSnapshot.isAuthenticated` |
| **The bridge does not mirror a guest token** (KI-24 amendment) | `LegacyKMPTokenBridge.mirror` writes nothing for a guest, so KMP's `isLoggedIn` and its request headers behave exactly as today. Transitional — dies with the bridge in P-FINAL-2 |
| **`poll-login-status` is dropped** (KI-36) | Not ported. Substitute: persist the last entered email so the field is pre-filled on return |
| **UI = existing tvOS code, cleaned and synced with the design system** (ground rule 4) | The S1b screens are already rebuilt on `SplashScreenView` / `IntroView`; do not re-style them here |
| **Network error must not log the user out** | tvOS's deliberate behavior (`tvOSApp.swift:225-226`), the opposite of React's splash. **Keep tvOS's.** Record as a declared deviation from React |

## 3. Boot: the new `tvOSApp` composition

### 3.1 Ordering (fixes R1)

`SessionStore.loadSession()` → bridge mirror → `DIHelper.initialize` → any content view model.
Today `DIHelper` runs in `init()` while validation waits 5 s behind the splash, so KMP can call out
with a token that `/v1/me` is about to reject. Establish the order explicitly and comment why.

### 3.2 Replace only the splash/intro branches

`tvOSApp.swift:44-64` is the single "logged in vs intro" branch in the app. Replace the bodies of the
`showingSplash` and `showingIntro` branches; **leave `:66 SidebarNavigationView()` exactly as is** —
it takes no arguments and reads five environment objects.

New gating:

- splash shows while `sessionStore.isLoading` (guaranteed `false` on every path — safer than the current
  `showingSplash`, which `SplashScreenView` never writes, R2)
- then `resolveAuthDestination(buildAuthSnapshot(token:isGuest:subscription:selectedPlaylist:isOnFreeTrial:))`:
  `.home` → main app · `.login` → `LoginScreen` · `.choosePlan` → `LoginScreen` for now, with a
  `// S9` comment (the payment steps are that slice; do not build a stub screen)
- delete `hasExistingSession` and `useUIKitFork` (8 writes, 0 reads — R10) and the `init()` token
  pre-check at `:28-31` (R2); routing now comes from `SessionStore`, never from the legacy mirror (R12)

### 3.3 Session validation on launch

Replace the hand-rolled `URLSession` block (`tvOSApp.swift:137-233`, plus its four private envelope
types at `:339-370`) with `AuthService.currentUser()`. Behavior table — **keep tvOS's semantics**, not
React's:

| Outcome | Session | Destination |
|---|---|---|
| no token | — | login |
| `401` / `403` | **cleared** (`sessionStore.logout()`) | login |
| any other HTTP status (500, 404…) | kept | main app |
| thrown error (offline, timeout) | **kept** | main app |
| success | updated from the payload | `resolveAuthDestination(...)` |

`APIError.status` distinguishes these (T1.1): `.http` with 401/403 → clear; `.transport` → keep.
`AuthServiceError.unsuccessful` (HTTP 200, `success: false`) → **keep the session and enter the app**,
matching today's tvOS behavior; React logs out here. Declare both as deviations from React in §8.

The success path must preserve what today's parser does at `:184-217`: persist the returned
`selectedPlaylist` into `PlaylistManager` **and** the `Shared.UserPlaylist`, and never let a decode
failure log the user out (T1.2b's lenient decoding already guarantees the second half).

Splash duration becomes **2000 ms** (`SplashScreen.duration`) instead of 5.0 s. Verify DI is ready that
early (R6); if it is not, say so rather than restoring 5 s silently.

### 3.4 Post-login side effects that must survive (R8)

`transitionToMainApp` (`:235-278`) does three things beyond navigation. Preserve all three, in order —
write the storage keys **before** navigating:

1. `navigationViewModel.selectItem(.home)` + `navigationStateManager.replaceRoot(NavigationNode(kind: .root, feature: "home", screenId: "home"))` — without these the sidebar lands on a stale page
2. the `postLoginWelcomeMode` / `postLoginFirstName` `@AppStorage` handoff, read by `ContentFeedView:133,497,1405-1426`
3. the welcome-back toast — now gated by `qualifiesForWelcomeBackToast(snapshot)` (T1.3) with
   `LoginWizardViewModel.welcomeBackToastMessage`. Copy and trigger differ from the legacy toast; note it.

## 4. Guest mode

- Entry: `GuestLogin.apply(to: sessionStore)` (already written) — writes `guest_token` /
  `guest@example.com`, persists nothing.
- `LegacyKMPTokenBridge.mirror` gains a guest guard: **write nothing when the session is a guest**;
  `clear()` unchanged. Update its header comment and the KI-24 reference. Add a test: after a guest
  login the `UserDefaults` keys are absent, while `SessionStore.token == "guest_token"`.
- Relaunch: `SessionStore.loadSession()` already discards a persisted guest blob
  (`SessionStore.swift:99-107`), so a guest returns to login — same as today, same as React.

### 4.1 The 13 call sites — migrate them all in this slice

Leaving any of them on `AuthSessionStore.shared.token` breaks guest gating the moment a guest has a
token. Each becomes `AuthSnapshot.isAuthenticated` (**not** `SessionStore.isAuthenticated`, which is
`true` for guests):

`DetailViewModelWrapper:48` · `FavoritesViewModelWrapper:133` · `LiveTVPageView:368` ·
`PlaylistsContentView:97` · `DetailContentViewRefactored:405, 750, 785, 1208, 1371` ·
`DetailActionButtonsView:65` · `DetailDataSyncHandler:102`.

`ContentFeedView:175-176` reads `loginRequestId` / `baseUrl`, not the token — see §5.3.
`tvOSApp:17, 28, 142, 151` is handled by §3.2.

How they reach a snapshot: inject the `SessionStore` (or a small `AuthGate` value exposing
`isAuthenticated`/`isGuest`) through the environment from `tvOSApp`. Do **not** add a global singleton.
Behavior must be identical to today for real accounts and for guests — that is the acceptance bar.

## 5. Legacy code: delete, replace, keep

### 5.1 Delete outright (all verified dead)
`Views/Onboarding/MagicLinkWaitingView.swift` · `Managers/AuthManagerWrapper.swift` ·
`Views/Onboarding/Intro/SettingUpAccountModal.swift` · `Services/AuthRequestBuilder.swift` (empty, not
in any build phase) · `Config/SplashConfig.swift` (file reference with **no build entry** — a trap,
R7) · `hasExistingSession`, `useUIKitFork` · the four unreferenced types in `Models/AuthModels.swift`
(`AppState`, `SendMagicLinkRequest`, `TokenStatusResponse`, `AuthResponse`; keep
`SendMagicLinkResponse` and `AuthError`, which have live callers).

Removing files from the target **does** touch `project.pbxproj`. That is permitted for deletions in this
slice only — the build-file and file-reference entries for the deleted files, nothing else. Keep the diff
reviewable and list every removed entry in §8.

### 5.2 Replace
`CentrifugoLoginService` + `CentrifugoRealtimeClient` + `LoginSuccessPayload` and its ~150 lines of
hand-rolled `JSONSerialization` fallback (`Managers/CentrifugoLoginService.swift:30-180, 260-366,
368-584, 588-716`) → `AuthService` + `CentrifugoClient` + T1.2 models.
`OnboardingViewModelWrapper` → `LoginWizardViewModel`. ⚠️ Its `PostLoginAction` derivation
(`:36-42, :213-287`) has **no** ZebraKit equivalent; map it onto `resolveHomeHeaderCard` /
`qualifiesForWelcomeBackToast` where the intent matches and record anything that does not fit in §8
rather than inventing behavior.

### 5.3 Keep temporarily (must still compile)
`AuthSessionStore` — 13 sites migrate away from `.token`, but it still owns `loginRequestId` and the
**bare-host** `baseUrl` that `ContentFeedView:176` reads. ⚠️ Do not point that at
`APIConfiguration.baseURL`: legacy stores the host bare and appends `api/v1/...`, while
`APIConfiguration` bakes `/api` in — crossing them yields `…/api/api/v1/…` (§7 of the research).
Since `poll-login-status` is dropped (KI-36), `ContentFeedView.pollLoginStatusIfNeeded` (`:172-227`,
called from `:472` and `:528`) is **deleted** too, which removes the R4 race and the dead
`UserPlaylist` build at `:191-218`.
Also keep: `LoginFlowModifier` / `LoginFlowContainer`, `GuestLoginView`, `EmailEntryModal`,
`EmailVerificationWaitingModal`, `EmailVerifiedModal` — the mid-session login path, out of scope here.

### 5.4 Preserve from `IntroView`
The **playlist-creation half** (`:145-203`, `:424-491`, `PlaylistFlowState` `:495-500`) has no ZebraKit
counterpart and is a real feature: first-playlist onboarding. Extract it so it still runs after a
successful login. Do **not** delete it, and do not rebuild it — lift it.

## 6. The email pre-fill substitute (KI-36)

`LoginWizardViewModel` persists the last submitted email (`UserDefaults`, one key, e.g.
`zebra_last_login_email`) and pre-fills `email` on init when present. Cleared on successful login and on
logout. One test each: pre-filled after a submit + relaunch; cleared after success; cleared after logout.

## 7. Tests

Host-testable (`FeatureAuthTests` / `ZebraCoreTests`):
1. Bridge suppresses a guest token: guest login → both `UserDefaults` keys absent, `SessionStore.token == "guest_token"`.
2. Bridge still mirrors a real token, and `clear()` removes both keys.
3. Boot destination table: for each of (no token · 401 · 403 · 500 · transport error · success+active sub ·
   success+no sub · guest blob on disk) assert the resulting `AuthDestination` **and** whether the session
   survived. This is the behavioral heart of the slice — table-driven.
4. `AuthServiceError.unsuccessful` keeps the session and routes to the app (tvOS semantics, not React's).
5. Email pre-fill: the three cases in §6.
6. Existing suites stay green (322 today), `PlayerTokenParityTests` included.

Not host-testable — call it out in the report rather than claiming it: the actual boot on device, the 13
migrated gates, and the sidebar landing on Home.

`bash refactor-flow/scripts/verify.sh` green both stages.

## 8. Deviations log (filled by implementer)

Planner-declared: keep tvOS's network-error and `success: false` handling (React logs out — would be an
offline-logout regression); guest token suppressed at the bridge only; `poll-login-status` dropped with
an email pre-fill substitute; splash 5 s → 2 s; `project.pbxproj` touched **only** to remove deleted
files. All five hold as written; the first is pinned by `SessionBootstrapperTests`.

### 8.1 Raised for decision — all three ruled on 2026-08-05

1. **`.choosePlan` must not show the login screen. ✅ RULED: route it into the app.** §3.2 originally
   asked for `.choosePlan` → `LoginScreen`, which would have been the one place S1c changed what an
   *existing* real account sees: an account whose `/v1/me` returns `subscription: null` and
   `isOnFreeTrial: false` resolves `.choosePlan`, and would have landed on the login screen instead of
   entering the app. That is incoherent — a signed-in account is still signed in — and it would have
   locked out any account without an active plan, acceptance testing included. **The spec was wrong and
   is overruled:** `tvOSApp.apply(_:)` maps `.choosePlan` alongside `.home` to `.mainApp`, with an
   `// S9: route to the plan-selection flow once it exists` comment at the branch. This is also exactly
   what the shipping app does — it has no choose-plan gate at all.
   `resolveAuthDestination` is **unchanged** and still answers `.choosePlan`: it reports what the session
   *needs*, which is what S9 will read. `SessionBootstrapperTests` pins that, plus the fact that the
   session survives — a missing plan must never look like a missing session.
2. **The first-playlist flow was dead in the shipping app. ✅ RULED: keep the code, leave the trigger
   off.** §5.4 says "extract it so it still runs after a successful login", but its legacy gate was
   `OnboardingViewModelWrapper.PostLoginAction.showAddPlaylist`, which
   `handlePlaylistsFromPayload` (`:213-287`) **never assigns** — it only ever produces `.welcomeAdd`,
   `.welcomeManage`, `.welcomeBack` or `.welcomeSelect`. The screen was unreachable, so giving it a live
   trigger would be **new behaviour, not preservation**, against an acceptance bar of "identical to
   today". `FirstPlaylistFlowView` is therefore preserved intact and **unreachable by design**:
   `tvOSApp.firstPlaylistFlowEnabled` is `false`, and `shouldRunFirstPlaylistFlow` still carries the
   trigger it *would* use (`isAuthenticated && isFirstTimeLogin && !hasPlaylist`) so **S8** inherits the
   reasoning instead of re-deriving it. Recorded as **KI-37**.
3. **`"welcomeSelect"` has no counterpart. ✅ RULED: accepted as recorded, no action.** It meant "several playlists, at least one usable, none
   selected" — a state `AuthSnapshot` does not model (it has one `selectedPlaylist`, not a list).
   `applyWelcomeHandoff` therefore never produces it, so `ContentFeedView:1416,1430`'s
   `"Select a playlist…"` copy is now unreachable from the boot login path. Not invented around, per
   §5.2. Recorded as **KI-38**.

### 8.2 Spec gaps found and filled

4. **The mid-session login flow had to be bridged.** §5.3 keeps `LoginFlowModifier` /
   `OnboardingViewModelWrapper` compiling, but both *finish* a login by calling
   `AuthSessionStore.save(token:email:)` and nothing else. With the 13 gates moved onto `SessionStore`,
   a user signing in from the Account or Live TV screen would have written the legacy `UserDefaults`
   keys (enough for KMP) while the Swift session stayed empty — still gated as a guest, and with no
   Keychain blob, so the next launch would send them back to the login screen. Fixed with a one-closure
   hook: `AuthSessionStore.onSave`, installed by `tvOSApp.installLegacyLoginBridge()`, forwarding token
   + e-mail into `SessionStore.login`. Only those two fields cross; `/v1/me` re-fetches the rest on the
   next launch. Dies with `AuthSessionStore`. Recorded as **KI-39**.
5. **`APIClient` needed a token source that works off the main actor.** `APIClient.send` is a plain
   `async` method, so its `@Sendable () -> String?` provider runs on the generic pool where
   `SessionStore.token` (main-actor) is unreachable without an `await` the signature has no room for.
   Added `AuthTokenRelay` (a locked box `SessionStore` pushes into on every token transition) and
   `SessionStore.tokenProvider`. Without it there is no way to build an authenticated `APIClient` from
   the composed session at all.
6. **Splash gating needed two more conditions than §3.2 gives.** `sessionStore.isLoading` alone goes
   `false` when `loadSession()` returns, while `/v1/me` is still in flight — gating on it would flash
   the login screen at a signed-in user. `isShowingSplash` is
   `isLoading || phase == .booting || !splashMinimumElapsed`: the spec's condition, plus "the launch
   check has produced a destination", plus the 2 s floor so a fast boot cannot strobe three screens.
   Side effect worth noting: worst-case splash drops from ~65 s (no `URLSession` timeout, system 60 s)
   to ~30 s (`APIConfiguration.defaultTimeout`).
7. **`AuthGate` was added rather than injecting `SessionStore` itself.** §4.1 allows either. A value type
   means the three non-`View` consumers can take it as a parameter — compiler-enforced — instead of
   defaulting to something wrong, and no `ObservableObject` view model needs a main-actor session
   reference. `AuthGate` lives in `ZebraCore` (pure value); the SwiftUI `EnvironmentKey` lives in
   `FeatureAuth`, because `ZebraCore` may not import SwiftUI (`SWIFT_ARCHITECTURE`: "no UI").

### 8.3 Smaller notes

8. **`IntroView.swift` keeps its name and no longer contains an `IntroView`.** It now holds
   `FirstPlaylistFlowView`. Renaming the file means editing its `PBXFileReference.path`, which §5.1
   permits only for deletions. One-line follow-up for the next slice with project-file permission (S11).
9. **`OnboardingViewModelWrapper` was not deleted**, though §5.2 lists it as "replace". `ContentFeedView`
   (`:59`, `:1267`, `:2781-2845`, `:2912`) still drives its own mid-session copy of the flow, and that
   screen is S2's. Same for `CentrifugoLoginService` / `CentrifugoRealtimeClient` / `LoginSuccessPayload`,
   which `LoginFlowModifier` still needs. What *was* deleted from `CentrifugoLoginService` is everything
   the surviving callers do not use: `pollLoginStatus`, its three `PollStatus*` envelope types, and the
   ~130-line `parseLoginSuccessPayload` `JSONSerialization` fallback (~150 lines total).
10. **`SendMagicLinkResponse`, `AuthError` and `User` are kept**, as §5.1 instructs — but their only
    caller was `AuthManagerWrapper`, deleted in this slice, so all three are now unreferenced. Accepted
    by the planner 2026-08-05: they die with `LoginFlowModifier` in a later slice.
11. **`Views/Onboarding/SplashScreenView.swift` is now unused but retained.** §5.1 does not list it, and
    it holds the *compiled* `SplashConfig` (the deleted `Config/SplashConfig.swift` was the file-reference
    duplicate with no build entry — R7). Removing it would need a `project.pbxproj` edit beyond deletions
    of listed files.
12. **The welcome-back toast's copy changed.** It is now
    `LoginWizardViewModel.welcomeBackToastMessage` — "Welcome back\nYour plan and playlist are ready",
    React's string — instead of the legacy "Welcome to Zebra IPTV. Your playlist is ready. / Start
    watching movies, series, and live TV." Trigger changed too: `qualifiesForWelcomeBackToast(snapshot)`
    rather than `PostLoginAction.welcomeBack`. Presentation (0.6 s delay, `.topTrailing`, 5 s,
    `checkmark.circle.fill`) is unchanged. §3.4 asked for this and for it to be noted.
13. **`storeServerPlaylist` uses the payload's `userId`**, not the profile e-mail the old `/me` parser
    used at `:193`. The two legacy login copies disagreed (`OnboardingViewModelWrapper:238` preferred the
    wire value) and nothing downstream reads the field — `PlaylistManager` keys on
    `providerUrl` + `configUsername`.
14. **A guest is never validated against `/v1/me`.** `SessionBootstrapper` returns early for
    `isGuest`. Sending `Bearer guest_token` could only produce a 401 and undo the choice the user just
    made; React's splash only runs for a real account. Not stated in §3.3's table, so it is called out
    here and pinned by a test.
15. **`DetailContentViewRefactored:750`'s `isGuest` is an unused local** and was one before this slice
    (the compiler warned about it in the pre-change build too). Migrated faithfully rather than tidied,
    per the "do not refactor outside your file list" rule — except that it *is* in the list, so: left
    alone deliberately to keep the 13-site diff mechanical.

### 8.4 What could not be verified without a device

The MCP simulator tool crashes `backboardd` on this machine, so nothing below was exercised — all of
§9's acceptance items are still open:

- the real boot on device: splash → login, splash → home, and the offline-launch-stays-logged-in case
  (including a plan-less real account now entering the app rather than being bounced to login — §8.1.1)
- all 13 migrated gates as *rendered* behaviour (the guest Live TV / Playlists pages, the guest Play →
  login hop, Account still showing the sign-in view for a guest)
- the sidebar landing on Home after login
- the lifted first-playlist flow end to end (it needs a real Xtream provider)
- that KMP-backed screens still load for a real account (the bridge is unit-tested; the KMP side is not)

Build-verified only: `swift test` 354 green (322 before) and `verify.sh` green on both stages.

## 9. Acceptance (owner, on the real app — no launch arguments)

- [ ] Cold launch, logged out → splash (~2 s) → login screen; `Sign in` → email → link → home
- [ ] Cold launch, logged in → splash → straight to home, sidebar on Home
- [ ] `Explore First` → home as a guest; Live TV and Playlists still show their guest screens; on a
      details page, Play still routes a guest to login
- [ ] Account screen for a guest still shows the sign-in view (not `guest@example.com` with Logout)
- [ ] Turn off the network, then cold launch while logged in → **stays logged in**, enters the app
- [ ] Logout → returns to login; relaunch → login
- [ ] Live TV, Playlists, Details, Favorites still load for a real account (KMP still authenticated)
