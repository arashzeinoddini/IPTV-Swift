# Research digest — the real app's boot → auth → content path (feeds S1c)

Captured 2026-08-04, read-only audit. `APP/` = `ZebraIPTV/appleApp/appleApp-tvOS/`,
`KIT/` = `ZebraIPTV/Packages/ZebraKit/Sources/`, `KMP/` = `ZebraIPTV/`, `WEB/` = `apps/zebra_webos/`.

## 1. Boot sequence

`tvOSApp.init()` (`APP/tvOSApp.swift:23-32`): print version → `initializeDependencies()`
(`DIHelper.initialize(baseUrl:"https://staging.zebraiptv.com")` :121-127, background
`clearAllCacheOnAppLaunch()` :130-132, `AuthSessionStore.shared.baseUrl = …` :134) →
`ZebraWindow.installAsKeyWindow()` → **if `AuthSessionStore.shared.token != nil`, pre-set
`showingIntro = false` and `hasSeenWelcomePopup = true`** (:28-31).

`body` (:34-84), first match wins: `-ZebraGallery` → `-ZebraAuthPreview` → `showingSplash`
(`SplashScreenView`, :44) → `showingIntro` (`IntroView`, :55) → `SidebarNavigationView()` (:66, **no
arguments** — everything comes from five injected environment objects).

Delays: **splash 5.0 s** (`APP/Views/Onboarding/SplashScreenView.swift:13`, fired :81-83) — validation
does not start until it elapses; 0.5 s logo fade; 0.1 s no-token→intro; 0.6 s welcome toast; 5.0 s
`EmailVerifiedModal` dwell (`IntroView.swift:93`); **no URLSession timeout** on `/me` → system 60 s, so
worst-case splash ≈ 65 s.

`/v1/me` validation (`tvOSApp.swift:137-233`), URL `baseUrl + /api/v1/me`:

| Outcome | showingIntro | Token |
|---|---|---|
| no token | `true` | — |
| **401 / 403** | `true` | **cleared** |
| 2xx **or any other status (500, 404…)** | `false` | kept |
| **thrown error (offline/timeout)** | `false` | **kept — user enters the app** |

⚠️ React does the opposite: `WEB/src/app/splash/Splash.screen.tsx:96-103` logs out on **any** throw and
on `!success` (:89-95). Porting React's splash verbatim adds an **offline-logout regression** — tvOS's
choice is deliberate (comments at `tvOSApp.swift:172-173`, `225-226`).

`SplashScreenView` takes `isActive: $showingSplash` (:31) and **never writes it** — dismissal depends
entirely on `checkSessionOnLaunch` completing.

## 2. Legacy auth stack — disposition for S1c

| Component | Verdict | Why |
|---|---|---|
| `AuthSessionStore` (`APP/Managers/CentrifugoLoginService.swift:185-239`) | **KEEP TEMPORARILY** | 13 non-auth files read `.token`; also owns `loginRequestId` + bare-host `baseUrl`, which the bridge does not mirror |
| `CentrifugoLoginService` (:260-366) | **REPLACE** | `AuthService.loginOrRegister` covers `login-or-register`; **`poll-login-status` has no ZebraKit equivalent** |
| `CentrifugoRealtimeClient` (:588-716) | **REPLACE** | `KIT/ZebraCore/Realtime/CentrifugoClient.swift` |
| `LoginSuccessPayload` + ~150 lines of hand-rolled parsing (:30-180, :368-584) | **DELETE** | superseded by T1.2 models |
| `OnboardingViewModelWrapper` (330 L) | **REPLACE** | `LoginWizardViewModel` covers steps 1-4; **`PostLoginAction` (:36-42, :213-287) has no equivalent** — nearest is `resolveHomeHeaderCard`/`qualifiesForWelcomeBackToast` |
| `LoginFlowModifier` / `LoginFlowContainer` (`APP/Components/LoginFlowModifier.swift:6-245`) | **KEEP TEMPORARILY** | a *second* full copy of the magic-link flow, used only by `GuestLoginView` mid-session — not the boot path |
| `GuestLoginView` | **KEEP TEMPORARILY** | used by Account (:170) and Live TV (:1204) |
| `IntroView` (507 L) | **REPLACE PARTIALLY** | login half → `LoginScreen`+`WizardLoginScreen`; ⚠️ the **playlist-creation half** (:145-203, :424-491) has no counterpart and must survive |
| `SplashScreenView` | **REPLACE** | note `SplashScreen.duration = 2000 ms` vs legacy **5.0 s** |
| `EmailEntryModal`, `EmailVerificationWaitingModal`, `EmailVerifiedModal` | **KEEP TEMPORARILY** | still used by `LoginFlowModifier` and `ContentFeedView:2781-2845` |
| `MagicLinkWaitingView`, `AuthManagerWrapper`, `SettingUpAccountModal`, `AuthRequestBuilder`, `Config/SplashConfig.swift` | **DELETE** | all dead — referenced only by their own `#Preview`, or not in any build phase |
| `hasExistingSession`, `useUIKitFork` | **DELETE** | written 7× and 1×, **read 0 times** |
| 4 of the 7 types in `APP/Models/AuthModels.swift` | **DELETE** | `AppState`, `SendMagicLinkRequest`, `TokenStatusResponse`, `AuthResponse` have zero references |

## 3. Everyone who reads auth state — 13 Swift sites, all `token == nil` / `!= nil`

`DetailViewModelWrapper:48` · `FavoritesViewModelWrapper:133` (guest short-circuits, **no network**) ·
`LiveTVPageView:368` (whole-page branch) · `PlaylistsContentView:97` (whole-page branch) ·
`DetailContentViewRefactored:405, 750, 785` (**guest Play → `.showIntroForAddPlaylist`**), `1208`, `1371` ·
`DetailActionButtonsView:65` · `DetailDataSyncHandler:102` · `ContentFeedView:175-176`
(`loginRequestId`/`baseUrl`) · `tvOSApp:17, 28, 142, 151`.

Every one of these means **"a real, non-guest account"** = `AuthSnapshot.isAuthenticated`
(`KIT/ZebraCore/Session/AuthFlow.swift:54` — `hasToken && !isGuest`), **not**
`SessionStore.isAuthenticated` (which is `true` for guests, `SessionStore.swift:48-49`).

Indirect reader that does **not** go through `AuthSessionStore`: KMP
`AccountLocalDataSource.kt:11-14` reads the two `UserDefaults` keys directly →
`AccountViewModel.kt:35` `isLoggedIn = token?.isNotEmpty() == true` →
`AccountContentView.swift:40-43` picks logged-in vs guest view. And
`PlatformTokenProvider.kt:9-17` → `NetworkClient.kt:85-92` attaches `Bearer <token>` to **every
internal** request (external/provider URLs never get it, :93-106).

## 4. The guest divergence — both claims verified

- **React + our `SessionStore`:** guest is a magic token. `guest_token` / `guest@example.com`
  (`WEB/src/app/login/Login.screen.tsx:66-73`, `auth.store.ts:97,307`), `isAuthenticated: true` for
  guests, token sent verbatim with no special-casing. Our port matches, and **deliberately mirrors the
  guest token to KMP** (`SessionStore.swift:162-163`, `LegacyKMPTokenBridge.swift:32-33`, KI-24).
- **Current tvOS:** guest ≡ `token == nil`. `guest_token` appears **nowhere** in `APP/**` or `KMP/**`.
  `enterMainApp(isGuest:)` (`tvOSApp.swift:280-290`) is pure UI state and never touches the store.
- **Neither app calls anything server-side to become a guest.** React additionally disables its
  guest-gated queries (`enabled: !isGuest` at `useDetailsContent.ts:81,115`, `Versions.tsx:72`,
  `Playlist.screen.tsx:78`, plus render-level gates), so in practice React rarely sends `guest_token`
  to content endpoints.
- **Nothing in the repo documents how the backend treats `guest_token`.** Tests only assert the client
  *sends* it (`APIClientTests.swift:87-92`, `SessionStoreTests.swift:137`).

If S1c adopts the React model unchanged: Account shows `guest@example.com` with **Logout + Delete
Account** for guests; every internal KMP call becomes authenticated with an unvalidated token; and all
13 Swift sites must move to `AuthSnapshot.isAuthenticated` in the same slice or guest gating collapses
(Live TV and Playlists would show full pages, and the guest's Play→login escape hatch disappears).

Owner options (decision pending): **A** React verbatim · **B** React model in Swift, bridge suppresses
the guest token so KMP is unchanged · **C** keep the legacy "no token = guest" model.

## 5. The S1c seam

The only "logged in vs intro" branch is `tvOSApp.swift:44-67`. Replace the bodies of the splash and
intro branches, leave `:66 SidebarNavigationView()` untouched. `AuthPreviewHarness.swift:209-246` is a
working template for composing `SessionStore` / `AuthService` / `LoginWizardViewModel`.

Three post-login side effects in `transitionToMainApp` (:235-278) must be preserved or consciously
dropped: (1) `selectItem(.home)` + `replaceRoot(home)` — without them the sidebar lands on a stale
page; (2) the `postLoginWelcomeMode` / `postLoginFirstName` `@AppStorage` handoff consumed by
`ContentFeedView:133,497,1405-1426`; (3) the welcome-back toast.

## 6. Logout today

`AccountViewModel.logout()` (`APP/ViewModels/AccountViewModel.swift:41-56`): KMP `logout` (**error
swallowed**, :43-45) → `clearAllLocalStorage()` (:77-101 — `AuthSessionStore.clear()`, all playlists,
three `@AppStorage` keys, **the entire `FileManager.temporaryDirectory`** :103-116, `synchronize()`) →
post `.userDidLogout` → `tvOSApp.handleLogout()` (:298-309). `handleDeleteAccount()` (:311-322) is a
byte-for-byte duplicate. `zebraiptv_auth_base_url` **survives** `clear()`.

## 7. `baseUrl`

Hardcoded `https://staging.zebraiptv.com` in four places; **no runtime override exists** (no settings,
no launch arg, no plist key). So `APIConfiguration`'s hardcoded staging is not a regression.
⚠️ **The `/api` suffix moves**: legacy stores the bare host and appends `api/v1/...` per call;
`APIConfiguration` bakes `/api` in and paths start at `/v1/`. Keep the legacy key holding the bare host
or `ContentFeedView:176` builds `…/api/api/v1/…`.

## 8. Risks

**R1** KMP may call out with the old token before `/me` validates — `DIHelper.initialize` runs in
`init`, validation 5 s later. Order S1c as `loadSession()` → mirror → DI → content VMs.
**R2** `init` pre-commits `showingIntro = false`; splash dismissal depends solely on
`checkSessionOnLaunch` completing. `SessionStore.isLoading` (guaranteed `false` on every path) is
strictly safer.
**R3** **Three independent copies of the login flow write the token** (`OnboardingViewModelWrapper:199`,
`LoginFlowModifier:204`, `ContentFeedView:189`), each persisting playlists with different fidelity —
and `ContentFeedView:191-218` builds a `UserPlaylist` it **never saves** (dead code).
**R4** `pollLoginStatusIfNeeded` (`ContentFeedView:172-227`, fired from both `onAppear` and `.task`) can
`save(token:)` **after** `/me` cleared it, resurrecting a rejected session. No ZebraKit port of
`poll-login-status` exists — **owner decision: port it or drop interrupted-login recovery.**
**R5** network-error handling is opposite in the two apps (see §1).
**R6** splash 5.0 s → 2.0 s also removes an accidental DI warm-up window.
**R7** two `SplashConfig` definitions, one not compiled (`APP/Config/SplashConfig.swift` — file ref,
no build entry) — editing it silently does nothing.
**R8** `transitionToMainApp` mutates `@AppStorage` and navigation non-atomically; `ContentFeedView`
reads the welcome keys in `onAppear`. Preserve the write-then-navigate order.
**R9** logout deletes the **entire** temporary directory.
**R12** with `guest_token` mirrored, `tvOSApp.swift:28` would see a token on relaunch and skip Intro,
then call `/me` with `Bearer guest_token`. Boot must read `SessionStore`, never the mirror.
