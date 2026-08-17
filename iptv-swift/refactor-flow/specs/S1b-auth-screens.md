# Spec: S1b — Splash, Login (intro) and the login wizard

> The UI half of slice S1, on top of **S1a** (`AuthService`, `CentrifugoClient`, `EmailValidator` —
> commit `ce71e3c`). Translated from `src/app/splash/Splash.screen.tsx`, `src/app/login/Login.screen.tsx`
> and `src/app/login/wizard-login/**`.
> The implementer must NOT open `apps/zebra_webos` — every string, size and transition is inline here.

## 1. Scope

Three screens plus the view model that drives the wizard, as a **new `FeatureAuth` target** in the
package, reachable behind a debug launch argument. **Not wired into the app's real navigation** —
routing is S11's job and the owner has not approved the wiring yet. Building them standalone means
they can be reviewed on the simulator without disturbing the shipping flow.

**Out of scope:** the navigation shell/router, the sidebar, payment steps (`SUBSCRIPTION_SELECTION`,
`QR_PAYMENT` — those render `PaymentFlowWizard`, slice S9), the `register` route (a 28-line stub that
renders only `<h1>Register</h1>`), QR login (**does not exist on TV** — the app's only QR is payment),
`project.pbxproj`, the Player, `Sources/ZebraCore/**` changes.

## 2. Files

**Create** (inside `ZebraIPTV/Packages/ZebraKit/`):

| Path | Purpose |
|------|---------|
| `Sources/FeatureAuth/SplashScreen.swift` | §4.1 |
| `Sources/FeatureAuth/LoginScreen.swift` | §4.2 |
| `Sources/FeatureAuth/WizardLoginScreen.swift` | §4.3 host + step switch |
| `Sources/FeatureAuth/Steps/EnterEmailStep.swift` | §4.4 |
| `Sources/FeatureAuth/Steps/CheckEmailStep.swift` | §4.5 |
| `Sources/FeatureAuth/Steps/EmailVerifiedStep.swift` | §4.6 |
| `Sources/FeatureAuth/LoginWizardViewModel.swift` | §3 — the state machine |
| `Sources/FeatureAuth/AuthPreviewHarness.swift` | §6 — the debug entry point |
| `Tests/FeatureAuthTests/LoginWizardViewModelTests.swift` | §7 |

**Modify** (exhaustive):

| Path | Allowed change |
|------|----------------|
| `Package.swift` | add `.target(name: "FeatureAuth", dependencies: ["ZebraCore", "ZebraDesignSystem"])`, add `"FeatureAuth"` to the umbrella `ZebraKit` product's `targets`, and add `.testTarget(name: "FeatureAuthTests", dependencies: ["FeatureAuth"])`. Same `swiftSettings: [.swiftLanguageMode(.v5)]` as the others. Nothing else. |
| `ZebraIPTV/appleApp/appleApp-tvOS/tvOSApp.swift` | one extra `#if DEBUG` branch for the launch argument `-ZebraAuthPreview`, mirroring the existing `-ZebraGallery` branch. Keep it under ~8 lines. |
| `refactor-flow/specs/S1b-auth-screens.md` | §8 |

**Files you may read:** the whole `ZebraIPTV/Packages/ZebraKit/` tree (especially S1a's
`AuthService`/`CentrifugoClient` and the design system), all of `refactor-flow/`, and
`appleApp-tvOS/tvOSApp.swift`. Nothing else under `appleApp/`.

Read `skills/focus-playbook.md` (all rules, especially 1, 7, 9) and `skills/react-quirk-triage.md`
before starting.

## 3. `LoginWizardViewModel` — the state machine (the heart of this task)

`@MainActor @Observable public final class LoginWizardViewModel`, initialized with
`AuthServiceProtocol`, a factory for `CentrifugoClient` (so tests inject a mock transport), and the
`SessionStore`.

```swift
public enum WizardStep: Equatable, Sendable { case enterEmail, checkEmail, verified(VerificationStatus) }
public enum VerificationStatus: Equatable, Sendable { case success, failure(String) }
```

State: `step`, `email`, `emailError: String?`, `isBusy`, plus whatever the views need.

### Transitions — reproduce these exactly

| Trigger | Effect |
|---|---|
| `submitEmail()` | validate with `EmailValidator`; on failure set `emailError` and stop. On success: `isBusy = true`, `POST login-or-register`, then open the Centrifugo connection with the returned credentials. |
| Centrifugo `.connected` | **only now** advance to `.checkEmail`, and only if the current step is `.enterEmail` and `email` is non-empty. React does this in a separate effect (`WizardLogin.screen.tsx:259-282`) — the step does **not** advance on the HTTP response. |
| Centrifugo `.loginSucceeded(data)` | write the session (`SessionStore.login`) from the push payload, set `.verified(.success)`, then after **2000 ms** fire the completion callback (§4.6). Guard against processing the same push twice — React keeps a `processedLoginDataRef`. |
| Centrifugo `.failed(message)` | `step = .verified(.failure(message))` — terminal. |
| Centrifugo `.closed(code:)` with no error | **nothing happens.** The user sits on `.checkEmail` forever. This is **KI-26**; reproduce it. |
| `changeEmail()` | disconnect, clear the processed-push guard, return to `.enterEmail` **keeping the typed email**. |
| `resendLink()` | disconnect, clear the guard, re-`POST login-or-register`, reconnect. On failure: **do nothing visible** — React swallows it in an empty `catch` (**KI-28**). No cooldown, no counter, no confirmation. |
| `loginOrRegister` HTTP failure on first submit | `.verified(.failure("Failed to send login link. Please try again."))` |

**No timeout on waiting for the push** and **no retry control on the failure screen** — KI-26/KI-27.
Do not add either. They are logged and the owner will decide.

## 4. Screens — exact content

Everything below is verbatim from the shipping React app. Use `ZebraTypography` where a token matches;
where React uses a size the ramp does not have, use an explicit `Font.system(size:weight:)` and note it
in §8 rather than inventing a token.

### 4.1 `SplashScreen`

- Background `ZebraColors.gray900`, full screen, centred column. No animation, no spinner.
- Logo, 288 × 288 pt. **Asset gap:** the package has no image assets and adding resources is out of
  scope here — take `logo: Image?` as an init parameter, default `nil`, and render a neutral
  placeholder of the same size when it is `nil`. Record the asset wiring as a follow-up in §8.
- Wordmark **`IPTV Zebra`**, `Font.system(size: 72, weight: .heavy)`, white, 48 pt below the logo
  (React: `text-7xl font-extrabold mt-12`).
- Behavior: after **2000 ms** call `onFinished(destination)`. The destination is computed by the caller
  (S11 owns routing) — this screen takes `destination: @Sendable () async -> AuthDestination` or simply
  reports "done" and lets the host decide. Use a single structured `Task`, cancelled on disappear:
  React schedules uncancelled timers from an effect that can re-fire (**KI-31**); we do not reproduce
  that bug because it is a lifecycle artifact, not behavior — note it in §8.
- Nothing on this screen is focusable (React has no focusables here either).

### 4.2 `LoginScreen` — this *is* the intro (there is no separate onboarding)

Background: `intro-bg` image, `.scaledToFill()`, with a heavy blur overlay (React: `bg-cover bg-center`
+ a full-size `backdrop-blur-xl` layer) over black. Same asset gap as §4.1 — take `background: Image?`.

Content column, leading inset 88 pt, max width 1024:

| Order | Content | Style |
|---|---|---|
| 1 | logo, 112 × 112 pt, 64 pt bottom margin | |
| 2 | `Streaming, Simplified` | `Font.system(size: 72, weight: .bold)`, tight line height, 16 pt bottom |
| 3 | `Start with a plan, then make it yours.` | `ZebraTypography.rowTitle` (30, bold), white |
| 4 | button `Sign in` | `FocusableButton`, full width, pill |
| 5 | button `Explore First` | same |
| 6 | hint line | `ZebraTypography.bodyLarge` (24) bold, 32 pt above; text depends on focus: **`Get started with a plan`** when `Sign in` is focused, otherwise **`Explore Zebra for now`** |

Button stack: 16 pt spacing, 80 pt below the subtitle. Entry focus on **`Sign in`**, applied after
**100 ms** (React uses a bare `setTimeout` + `setFocus`); use `.defaultFocus` if it behaves, otherwise
a `Task` with that delay — say which in §8.

Actions: `Sign in` → `onSignIn()`; `Explore First` → `onContinueAsGuest()`, which the host wires to
`SessionStore.login(user: guest, token: SessionStore.guestToken, subscriptionPlan: .clear)` — the guest
literals are already in T1.3.

### 4.3 `WizardLoginScreen` — host

- Same background treatment as §4.2.
- Header row, 48 pt from the top and leading: logo 80 × 80 pt + `Zebra IPTV`,
  `ZebraTypography.title` (36, bold).
- The current step renders centred in the remaining space, inside a `ZebraCard` at
  `ZebraModal.Width.large` (1152) — React uses `max-w-6xl`.
- **One `@FocusState`** on this screen typed with a `WizardFocus` enum; steps receive a binding
  (focus-playbook rule 1).

### 4.4 `EnterEmailStep`

| Order | Content | Exact string / style |
|---|---|---|
| 1 | title | `Let's get you started` — `ZebraTypography.title` (36, bold) |
| 2 | subtitle | `Enter your email to continue` — `ZebraTypography.control` (18), `ZebraColors.textTertiary` |
| 3 | text field | placeholder `Enter your email address`, `ZebraTextField` size `.large` |
| 4 | error, when present | red (`ZebraColors.red500`), bold, `ZebraTypography.controlLarge` (20), directly under the field |
| 5 | submit | `Send Link`, → `Sending...` while busy |
| 6 | cancel | `Cancel`, `.ghost` variant |

Body spacing 32 pt; title block 40 pt from the card top. Entry focus on the **text field** after
**200 ms** (React: `useFocusOnMount(key, 200)`).

Validation runs **on submit only**, then re-validates as the text changes — react-hook-form's default
mode. Do not validate while typing before the first submit.

### 4.5 `CheckEmailStep`

| Order | Content | Exact string / style |
|---|---|---|
| 1 | title | `Check your email` — `ZebraTypography.title` (36, bold) |
| 2 | line | `We've sent a link to ` + the email in white — rest in `ZebraColors.gray300`, `ZebraTypography.bodyLarge` (24) |
| 3 | icon | an envelope glyph, 56 × 56 pt, white, 48 pt below (React inlines an SVG; use `Image(systemName: "envelope")` and note it in §8) |
| 4 | line | `Open the email and tap the link to continue` — white, 24, 48 pt below, max width ~672 |
| 5 | button | `Change Email` — default variant |
| 6 | button | `Resend Link` — `.ghost` variant |

⚠️ **Entry focus:** React sets **none** here (**KI-29**) — on a TV that means a dead remote. Assign
entry focus to **`Change Email`** and record it in §8 as a declared deviation.

React passes `isConnected` and `wsError` into this step and renders **neither** — there is no
connection indicator. Do not add one.

### 4.6 `EmailVerifiedStep` — terminal

**Success:**
1. Title `Your email is already verified` — 36 bold.
2. A 96 pt white circle containing a black checkmark.
3. Body: `Looks like you've already confirmed this email. Safely close this tab; enjoy zebra iptv on your device.`
   — `ZebraTypography.control` (18), `ZebraColors.gray300`.
   ⚠️ **KI-30**: "close this tab" is web copy on a television. Ship it verbatim for parity and flag it;
   the owner decides the rewrite. Put a `// KI-30` comment on the string.
4. After **2000 ms**: if `qualifiesForWelcomeBackToast(snapshot)` (T1.3) show a `ZebraToast` with
   `Welcome back\nYour plan and playlist are ready` (a real newline), then call `onFinished()`.

**Failure:**
1. Title `Verification Error`.
2. A 96 pt red circle (`ZebraColors.red500`) with a white ✕.
3. The error message, or `An error occurred during verification` — `ZebraColors.red500`-ish, semibold.
4. `Please try again or contact support if the problem persists.` — `ZebraColors.textTertiary`.

**No buttons on either variant** (**KI-27**). The only way out is Back, which the host must handle —
make sure `.onExitCommand` on the wizard does something sane (call `onCancel()`), or the screen is a
focus trap and tvOS review would reject it. Note it in §8.

## 5. Focus contract

| Screen | Entry focus | Focusables | Directions |
|---|---|---|---|
| Splash | none | none | — |
| Login | `Sign in` after 100 ms | 2 buttons | vertical |
| Enter email | text field after 200 ms | field, Send Link, Cancel | vertical |
| Check email | **Change Email** (our addition, KI-29) | 2 buttons | vertical |
| Verified | nothing focusable | none | Back only |

Playbook rule 9 applies to the email field: never wrap it in modifiers that change with focus or with
the text — T1.5c/T1.5e's construction already handles this; just use `ZebraTextField` as-is.

## 6. Debug entry point

`AuthPreviewHarness` — a small screen listing the three screens plus the wizard's states, so they can
be driven without a real backend: a mock `AuthServiceProtocol` and a mock Centrifugo transport that a
button can push events into (`connected`, `login success`, `error`, `close 1006`). Gate it in
`tvOSApp.swift` behind `-ZebraAuthPreview`, exactly like `-ZebraGallery`.

## 7. Tests (`FeatureAuthTests`, host-run, no network)

1. `submitEmail` with an invalid address sets `emailError` to the exact validator message and does
   **not** call the service.
2. Valid email → service called once with that email; step stays `.enterEmail` until `.connected`.
3. `.connected` advances to `.checkEmail`; `.connected` while already on `.checkEmail` does nothing;
   `.connected` with an empty email does nothing.
4. `.loginSucceeded` writes the session (assert on a stubbed `SessionStore`) and sets
   `.verified(.success)`.
5. A duplicate `.loginSucceeded` is ignored (the processed-push guard).
6. `.failed("boom")` → `.verified(.failure("boom"))`.
7. **`.closed(code: 1006)` changes nothing** — still `.checkEmail`, no error. Comment it with KI-26 so
   nobody "fixes" it.
8. `changeEmail()` returns to `.enterEmail` with the email preserved and disconnects the client.
9. `resendLink()` re-calls the service and reconnects; a **failing** resend leaves the state untouched
   and surfaces nothing (KI-28).
10. An HTTP failure on first submit → `.verified(.failure("Failed to send login link. Please try again."))`.
11. No timer fires the wizard forward on its own — assert that after an injected long delay with no
    events the step is still `.checkEmail` (pins the absence of a timeout).
12. Guest login calls the session store with `guest_token` / `guest@example.com` and nothing is
    persisted (T1.3 already guarantees the persistence half — assert the call).

`swift test` green (274 today) and `bash refactor-flow/scripts/verify.sh` green both stages — the tvOS
stage matters, `tvOSApp.swift` changes.

## 8. Deviations log (filled by implementer)

Planner-declared up front:
- Screens are standalone behind a debug flag; **not** wired into the app's navigation (S11 owns that).
- Assets (`logo`, `intro-bg`) are injected `Image?` parameters with placeholders — the package has no
  resource bundle yet.
- `CheckEmailStep` gets an entry focus React does not set (KI-29) — a TV cannot ship a screen with no
  focused element.
- Splash uses one cancellable `Task` instead of React's uncancelled, re-firing timers (KI-31).
- KI-26 (no timeout), KI-27 (no retry button) and KI-28 (silent resend failure) are reproduced as-is.
- KI-30's "close this tab" copy ships verbatim, flagged in code.

### Filled by the implementer (2026-08-04)

**Parity gaps reproduced on purpose**, each carrying a `KI-NN` comment at the site:

| KI | Where | What was reproduced |
|---|---|---|
| KI-26 | `LoginWizardViewModel.handle(_:)` `.closed` branch; `LoginWizardViewModelTests.testCloseWithNoErrorChangesNothing`, `…testNoTimerAdvancesTheWizardWithoutAnEvent` | A close with no error message changes nothing; there is no timeout anywhere in the wizard. The only timer in the file is the 2 s success delay. |
| KI-27 | `EmailVerifiedStep` (type doc) | No buttons on either terminal variant. |
| KI-28 | `LoginWizardViewModel.resendLink()` empty `catch`; `CheckEmailStep.buttons`; `…testAFailingResendLeavesEverythingUntouchedAndSaysNothing` | A failed resend surfaces nothing — no error, cooldown, counter or confirmation. |
| KI-30 | `EmailVerifiedStep.successBody` + the comment above its use | "Safely close this tab…" ships verbatim. |
| KI-31 | `SplashScreen` (type doc) | **Not** reproduced: one `.task`-owned structured `Task`, cancelled on disappear, cannot double-fire. |

**Declared deviations:**

1. **`CheckEmailStep` gets an entry focus React does not set (KI-29)** — `Change Email`, after
   `ZebraModalStyle.defaultAutofocusDelay` (50 ms) rather than a number React never had. A tvOS
   screen with no focused element is a dead remote.
2. **`WizardLoginScreen` handles Back** (`.onExitCommand` → `viewModel.cancel()` → `onCancel`).
   Without it the KI-27 terminal screen — which has no buttons — would be a focus trap and tvOS
   review would reject it. The debug harness wires `onCancel` for the same reason.
3. **The Centrifugo seam is a one-method protocol, `LoginEventSource`**, rather than a
   `CentrifugoClient` concrete factory. `CentrifugoClient` already has exactly that shape, so the
   conformance is empty and production behavior is unchanged; the point is that a test drives the
   wizard by yielding `CentrifugoEvent`s instead of re-scripting the wire protocol, which
   `CentrifugoClientTests` already covers in `ZebraCoreTests`.
4. **`SplashScreen` reports "done" rather than resolving an `AuthDestination`** — §4.1 allows
   either; S11 owns routing, so the screen stays ignorant of it.
5. **`LoginScreen` entry focus uses both `.defaultFocus($focus, .signIn)` and React's 100 ms
   programmatic set.** tvOS was build-verified only in this task (see §Verification below), so
   `.defaultFocus` alone could not be confirmed on hardware; setting the same value twice is a
   no-op. If the simulator shows `.defaultFocus` is sufficient, the `.task` can go.
6. **`LoginWizardViewModel.email` is mutated through `setEmail(_:)`,** not a plain settable
   property: react-hook-form's "validate on submit, then on every change" rule lives in that
   setter, and `@Observable` does not support `didSet` on a stored property.
7. **The success delay is injectable** (`successCompletionDelay`, default 2000 ms, pinned by a
   test) so the tests do not sleep for two seconds.

**Off-ramp values (React sizes the type ramp has no token for)** — spec §4 says to use an explicit
`Font.system` and record it here rather than invent a token:

- `SplashScreen.wordmarkFontSize` = 72 / heavy (`text-7xl font-extrabold`). The ramp steps 56 → 76.
- `LoginScreen.headlineStyle` = 72 / bold, line height 90 (`leading-tight`, 1.25).
- `LoginScreen.hintStyle` and `EnterEmailStep.errorStyle` re-bind an existing ramp step's **weight**
  to bold (24 and 20 respectively) — the same move `ZebraToastAppearance.standard` already makes.
- `LoginScreen.contentLeadingInset` = 88 and `buttonStackTopMargin` = 80 are literals; `Spacing`
  stops at 64 and neither is on the 4-pt scale's upper reach.
- `LoginScreen.backgroundBlurRadius` = 24 (`backdrop-blur-xl`), mapped 1 CSS px → 1 pt exactly as
  `ZebraModalStyle.scrimBlurRadius` (4, `backdrop-blur-sm`) already does.
- `CheckEmailStep` uses `Image(systemName: "envelope")` at 56 pt where React inlines an SVG.

**Follow-ups (not this slice):**

- ~~**Assets.** `logo` and `intro-bg` are injected `Image?` parameters and render
  `AuthAssetPlaceholder` (a neutral rounded square at the real footprint) when `nil`. The package
  has no resource bundle; wiring one is follow-up work, and until then the screens ship with
  placeholders.~~ **Done** — see the visual-parity pass below. The parameters remain (a preview or a
  test can still inject anything), but both images now resolve by default.
- **Not in the app's navigation.** The three screens are reachable only through
  `AuthPreviewHarness` behind `-ZebraAuthPreview`. S11 owns routing.
- The harness's `SessionStore` uses `InMemorySecureStore` and a throwaway `UserDefaults` suite, so a
  preview session can never be read back by the shipping app or by KMP through
  `LegacyKMPTokenBridge`.

**Verification:** `swift test` 295 passing (276 before this task + 19 new), and
`bash refactor-flow/scripts/verify.sh` green on both stages. **The screens were not run on the
tvOS simulator** — the iOS-Simulator MCP tool cannot drive tvOS (screenshots fail, taps crash
`backboardd`, T1.5e). Everything visual and every focus behavior here is build-verified only and
needs the owner's eyes on `-ZebraAuthPreview`.

---

### Visual pass (2026-08-04, second implementer)

The owner ran `-ZebraAuthPreview` and reported a missing splash image, a missing login background,
and wrong button sizes. This pass rebuilt both screens and produced screenshots from all three
references, on the simulator and in a browser.

**The reference changed twice while the work was in flight**, so the order matters:

1. The task began as "match the running React app" and the screens were measured against it.
2. The owner then exported the intended design from Figma and made it primary.
3. The owner then issued **ground rule 4**: where `appleApp-tvOS` already renders a screen, that
   implementation is the reference; React and Figma supply *content*, not metrics.

The shipped result follows (3). What makes that comfortable rather than a compromise is that
**Figma and the native app agree almost everywhere** — the design was evidently drawn from the tvOS
app, and React is the outlier. The numbers below show it.

#### The three references, measured

All three are 1920 × 1080 and directly comparable: the web app is authored at 1 rem = 16 px with no
TV scaling layer, the Figma frames export at 1920 × 1080, and the simulator is an
`Apple TV 4K (at 1080p)`. One CSS pixel = one Figma pixel = one tvOS point.

| Login | native `IntroView` (**shipped**) | Figma `intro screen-1.png` | React `Login.screen.tsx` |
|---|---|---|---|
| headline | `.system(size: 76, weight: .bold)`, line height 96 | ink 727 × 69 → **76 / bold, untracked** | 72 / bold, line box 90, `tracking-tight` (−1.8) |
| subtitle | 29 / bold, white 80 % | ink 466 × 26 → ~28 / bold | 30 / bold, white |
| hint | `sfPro(25, .bold)`, `textSecondary`, max 520 wide | ink 257 × 23 → ~24 / bold | 24 / bold, white |
| button label | 28, semibold → **bold on focus** | — | 30 / medium |
| button padding | 24 × 18, `Capsule()` | pill 872 × 66 | 32 × 8, pill, 52 tall |
| focused button | `scale 1.05`, white fill, black label, shadow `0.3/r15/y5` | 902 × 70, white fill | `h-14` (56) then `scale(1.05)` |
| column | `width / 2` (960) inside `.padding(.horizontal, 60)` → x 60 | x 88, width 872 | x 88, `max-w-4xl` = 896 |
| logo | `brand-logo`, `.fit`, `width * 0.04` = 76.8 | ink 82 × 98 at (97, 207) | `logo.png` 112 × 112 at (72, 237), ink 74 × 94 |
| background | `frame1…8` diagonal cascade + two black→clear scrims | `intro-bg.png`, no scrim | `intro-bg.png`, no scrim |
| entry focus | `asyncAfter(1.0)` | — | `setTimeout(…, 100)` |

| Splash | native `SplashScreenView` (**shipped**) | React `Splash.screen.tsx` |
|---|---|---|
| field | `Color(hex: "202020")` | `bg-gray-900` = `#1f1f1f` |
| logo | `brand-logo`, `.fit`, `width / 7` = 274.3 | `logo.svg`, box 288 × 288, `pl-4` stretches it to 272 × 288 |
| gap | `VStack(spacing: 30)` | `mt-12` = 48 |
| wordmark | `IPTV zebra`, 48 / heavy | `IPTV Zebra`, 72 / extrabold, line box 72 |
| entrance | `.easeIn(0.5)` fade | none |
| duration | `SplashConfig.default` 5 s | 2000 ms |

Figma has **no splash frame**, so the splash is a two-way comparison.

#### What shipped, and why

**Splash** — `SplashScreenView`'s field, logo sizing, 30 pt gap, 48 pt heavy wordmark and half-second
fade, with two things taken from React because they are *behaviour* or *content*, not looks:

- **2000 ms, not 5 s.** Timing is behaviour; S1's research pinned React's flat two seconds on every
  branch, and `SplashConfig.default.duration = 5.0` is the value the KMP flow used while it waited
  on `Shared`.
- **"IPTV Zebra", not "IPTV zebra".** Content comes from the web references.

**Login** — `IntroView`'s structure, verbatim: a leading column half the screen wide inside 60 pt of
padding, the logo/headline/subtitle block at `spacing: 32`, a spacer capped at 80, the two buttons at
`spacing: 20`, the hint 16 + 8 below them and capped at 520 pt, and both black→clear scrims at 80 %.
The content is React's strings and the focus-swapped hint line.

**Buttons** — `CustomButton`'s `.normal` metrics lifted into `LoginActionButton` /
`LoginPillButtonStyle`: 28 pt label (semibold → bold on focus), 24 × 18 padding, `Capsule()`, focused
white-on-black with `scale 1.05` and `black 0.3 / r15 / y5`, `.easeInOut(0.2)`, `lineLimit(1)` +
`minimumScaleFactor(0.7)`. Lifted rather than imported because the package cannot depend on the app
target and `CustomButton` carries a `Shared`-era API surface this slice does not need.

**Assets, two sources:**

- **Logo from the app target.** `Assets.xcassets/brand-logo.imageset/logo-withe.pdf` is the same mark
  the web serves as `logo.svg` / `logo.png`, as a vector PDF with `preserves-vector-representation`;
  `SplashScreenView` and `IntroView` already use it. `tvOSApp.swift` passes
  `Image(AuthAssets.appLogoName)` into `AuthPreviewHarness`, which forwards it to all three screens.
- **`intro-bg.png` from the package.** It has no catalog entry and this slice may not add files under
  `appleApp/`, so it ships as a `.process` resource of `FeatureAuth` (`Package.swift` gains
  `resources:`). It is loaded through `Bundle.module.url(forResource:)` + `UIImage(contentsOfFile:)`
  and cached, **not** through `Image("intro-bg", bundle: .module)` — the name-based lookup returned
  nothing for a loose resource in the app build (verified on the simulator: correct bundle inside the
  `.app`, black screen on screen).

**One bug fixed along the way.** `AuthBackground`'s `scaledToFill()` *reports* the scaled-up size, so
in any container that is not 16:9 the enclosing `ZStack` grew past its slot and dragged the screen's
content sideways — visible as the wizard's header logo hanging off the left edge. Now `GeometryReader`
+ an explicit frame + `clipped()`.

#### Where the three references disagree — owner's call, not the implementer's

1. **Background artwork.** `IntroView` draws a diagonal cascade of `frame1…frame8`; both Figma and
   React show the `intro-bg.png` poster wall. **`intro-bg` shipped** — it is what both newer
   references show and what the owner was looking for when they reported the missing image. This is
   the one deliberate departure from `IntroView`, and it is a one-line reversal (the `frameN` assets
   are still in the catalog). `IntroView`'s two scrims were kept on top of it: they are what keeps
   the column legible over a busy poster wall, and the web screen has no equivalent.
2. **Copy casing.** Figma writes "**s**tart with a plan, then make it yours.", "Sign **I**n" and
   "Explore **z**ebra for now"; React writes "**S**tart…", "Sign **i**n", "Explore **Z**ebra for
   now". **React's shipped**, because ground rule 3 makes React the source of truth for content and
   ground rule 4 hands Figma only the visual layer. Three string literals if the owner prefers
   Figma's.
3. **Column inset and width.** Native x = 60 / 960 wide; Figma x = 88 / 872. **Native shipped**
   (ground rule 4), so every element sits ~28 pt further left than the Figma frame and the pills are
   ~88 pt wider.
4. **Vertical distribution.** The native layout floats the column between flexible spacers, which
   puts the headline within 3 pt of Figma's y but the logo 45 pt higher and the buttons 21 pt higher.
   Native shipped.
5. **Button label alignment.** `CustomButton`'s `Text` convenience defaults to `.leading` and
   `IntroView` never overrides it, so the shipping intro's labels sit against the left edge of a
   full-width pill. Both Figma and React centre them, and the default reads as incidental rather than
   chosen — **centred here**.
6. **Splash field colour** `#202020` (native) vs `#1f1f1f` (React `bg-gray-900`), and **splash logo
   size** 274 (native, a seventh of the screen) vs 288 with a stretch (React). Native shipped.
7. **Entry-focus delay.** `IntroView` waits a full second before setting focus, which leaves the
   remote dead; React sets it at 100 ms. **React's 100 ms shipped** — it is behaviour, and a second
   of unfocused UI is the kind of thing that fails a tvOS review.
8. **Hint animation.** `IntroView` animates the hint swap with a spring and a move transition, gated
   on an `animateHint` flag so it does not fire on first paint. Not ported: it needs the same gate,
   which belongs with the S11 pass that brings the screen into the real navigation. The copy swaps
   instantly today.

#### Measured result — shipped Swift against the Figma intent

| Element | Figma | Swift (native metrics) |
|---|---|---|
| headline ink | 727 × 69 | 726 × 69 |
| subtitle ink | 466 × 26 | 482 × 26 |
| hint ink | 257 × 23 | 259 × 22 |
| logo ink | 82 × 98 | 77 × 92 |
| focused pill height | 70 | 72 |
| headline ink top | 389 | 392 |

The type ramp lands on the design almost exactly — which is the evidence for ground rule 4, not a
coincidence. What differs is position: everything sits 28 pt further left (item 3 above) and the
logo/buttons/hint are 21–45 pt higher (item 4).

The remaining text-width differences (≤ 3 %) are SF against Inter in the React captures, at identical
size and weight. That is the master plan's font ruling, not a defect.

#### Verification

`swift test` **309 passing** (295 before this pass + 14 in `AuthScreenMetricsTests`, each quoting the
line of `IntroView.swift` / `SplashScreenView.swift` / `CustomButton.swift` it pins), and
`bash refactor-flow/scripts/verify.sh` green on both stages. Unlike the first pass, the screens were
**run and screenshotted on the tvOS simulator**.

#### How to reproduce the captures

- **React:** `npm run dev` in `apps/zebra_webos` (port 5174), driven by headless Chrome over CDP at
  1920 × 1080. `#/splash` renders only when `localStorage.splash_shown` is unset, and
  `#/wizard-login` bounces an unauthenticated session back to `#/login` — which is why there is no
  React capture of the wizard.
- **Figma:** the owner's PNG exports, already 1920 × 1080.
- **Swift:** the `XCUIRemote` script harness in the scratchpad (`simdriver/`), whose `launch` command
  now takes the launch argument, so `launch -ZebraAuthPreview` drives this slice and a bare `launch`
  still drives T1.6's gallery. Screenshots land in `/tmp/simdriver/`.

---

### Device-test fixes (2026-08-05) — wizard button width and the resend spinner

The owner ran the real login flow on a device and reported three bugs. The first (the magic link not
logging the app in) was a `ZebraCore` problem and is written up in **S1a §7**. The other two were
here.

**1. The step buttons were not full width.** React puts `w-[98%] mx-auto` on every wizard button
(`EnterEmailStep.tsx:91,106`, `CheckEmailStep.tsx:52,65`) and swaps it for `!w-full` on focus. Ours
were intrinsically sized: `.frame(maxWidth: .infinity)` on the *outside* of a `FocusableButton` only
widens the button's slot — the pill is drawn inside `ZebraButtonStyle`, where the background is
applied to the label, so it kept hugging "Send Link".

Fixed at both levels:

- **Design system** (`FocusableButton.swift`): `ZebraButtonStyle` and `FocusableButton` gain
  `isFullWidth`, which applies `.frame(maxWidth: .infinity)` to the content *before* the background.
  Default `false`, so no existing button moves.
- **Steps** (`WizardButtonLayout`, in `WizardLoginScreen.swift`): the 98 % inset, in one place because
  React uses the same two classes on every wizard button. `cardContentWidth` = 1344 − 2 × 40 = 1264,
  so `horizontalInset` = 12.64. Pinned by `AuthScreenMetricsTests`.

  **Deviation:** the focused `98 % → !w-full` growth is **not** reproduced. Our focused button already
  scales 1.05 (T1.5f, ground rule 4); 2 % of the width under a 5 % scale is invisible and animating
  both at once makes the pill wobble.

**2. `Resend Link` had no loading state.** Two separate faults:

- `LoginWizardViewModel.resendLink()` never touched `isBusy`, so the step had nothing to render from.
  It now sets it before the call and clears it on **both** paths. Note *where*: in `resendLink()`
  itself, not in `handle(.connected)` — a resend runs from `.checkEmail`, where the `.connected`
  branch bails out on its `step == .enterEmail` guard, so leaving the reset to the socket would strand
  the spinner forever. `testConnectedDoesNotClearIsBusyFromCheckEmail` pins that reasoning.
- `FocusableButton` had no loading treatment at all. Added as a design-system value,
  `ButtonLoadingAppearance` (pure and `Equatable`, per the T1.5a §2 rule): a `ProgressView` of
  `Spacing.xxxLarge` (40 = React's `w-10 h-10`) **replaces** the label, tinted with the label's own
  foreground so it inverts on focus, and `isLoading` joins `!isEnabled` in `.disabled(…)` because
  React's `isDisabled = disabled || isLoading` does. The colors stay the variant's — React keeps its
  variant classes while loading and only sets the `disabled` attribute, so the pill does **not** turn
  grey.

  `CheckEmailStep` passes `isLoading: viewModel.isBusy` to `Resend Link` and **not** to
  `Change Email`, exactly as React does. `EnterEmailStep` passes it to `Send Link`.

  ⚠️ **KI-28 still holds and is not weakened.** A failed resend still says nothing — no message, no
  cooldown, no counter, no confirmation. KI-28 is about the *outcome*; the spinner reports that a
  request is open, and it stops on success and on failure alike
  (`testResendLinkClearsIsBusyOnFailureWhileStayingSilent`).

  **Consequence worth knowing on a TV:** a loading button is not focusable (React's
  `data-focusable="false"`), so pressing `Resend Link` moves focus to `Change Email` for the duration
  of the request and leaves it there. React behaves identically. `Cancel` on the email step is
  deliberately **not** disabled while `Send Link` loads — React disables it, but on tvOS that would
  leave the step with no focusable control but the text field.

  `EnterEmailStep.submitBusyTitle` (`"Sending..."`) survives as a label with no spinner behind it —
  React's own `'Sending...'` is likewise unreachable, because its `Loader` replaces `children`.

**Tests:** 453 passing (433 before). New: both `type` spellings, a partial payload, a tokenless push,
the diagnostic prefixes and truncation, seven `LoginPushData` leniency cases, `isBusy` set-and-cleared
on resend success and failure, the loading appearance value, and the 98 % button geometry.
`bash refactor-flow/scripts/verify.sh` green on both stages. **Not run on the tvOS simulator** — the
iOS-Simulator MCP tool cannot drive tvOS (T1.5e); the button width and the spinner need the owner's
eyes on a device.
