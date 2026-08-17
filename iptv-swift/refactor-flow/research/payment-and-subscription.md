# Payment & Subscription — React (TV path only)

Scope: `/Users/fariborz/projects/zebra/iptv-crossplatform/apps/zebra_webos/src`. Logic and data only, no visuals.
Owner ruling: only the `isTv` branch is ported. **There is no `isTv` check anywhere in the payment flow.** The single
platform branch is a *Windows/desktop* branch in `QrPaymentStep.tsx:40-41,80-90`; TV is the `else`. So "TV path" =
everything except `WindowsPaymentView`.

**Transaction boundary (read first).** The client never handles card data, never sees a Stripe secret key, and never
calls Stripe directly. It POSTs a `planId`, receives a `checkoutUrl` from *our* backend, renders that URL as a QR code
(`QrCodeBox.tsx:11-17`), and polls our backend for the session's status. Money moves on the phone that scans the QR.
The one sensitive-looking field the client receives and ignores is `publishableKey`
(`useCreateCheckoutMutation.ts:19`) — declared in the response type, never read on the TV path.

---

## 1. The flow, as an ordered list of steps

### 1a. Entry points

There are three, all landing on the same `PaymentFlowWizard`:

| # | Entry | file:line |
|---|-------|-----------|
| E1 | **Login wizard**, when `resolveAuthDestination` returns `'choose-plan'` after a successful login | `app/login/wizard-login/WizardLogin.screen.tsx:158-165` |
| E2 | **Login wizard on cold start**, when the user was already authenticated and already destined for `choose-plan` | `app/login/wizard-login/WizardLogin.screen.tsx:68-71` |
| E3 | **`subscription` route** pushed from Account / Play button / hero card / Lives / Playlist / `SubscriptionEndModal` | `app/account/subscription/Subscription.screen.tsx:16-24` |

A fourth, `app/qr-payment/QrPayment.screen.tsx`, is a standalone screen reachable via
`push({ name: 'qr-payment', params: {...} })`. On the wizard path it is **dead code** — `SubscriptionSelectionStep`
only takes that `push` branch when `onPaidPlanSelected` is *not* supplied (`SubscriptionSelectionStep.tsx:277-281`),
and both wizard callers always supply it (`PaymentFlowWizard.tsx:69-72`).

### 1b. Steps

The wizard is a 4-state machine held in local React state, no router involvement:
`PaymentFlowWizard.tsx:33` — `useState<PaymentFlowStep>` over `'plan-selection' | 'qr-payment' | 'success' | 'expired'`
(`payment-flow.types.ts:3`).

1. **`plan-selection`** — `PaymentFlowWizard.tsx:64-75` renders `SubscriptionSelectionStep`.
   - Fetches plans: `useGetPaymentPlansQuery()` (`SubscriptionSelectionStep.tsx:203`).
   - Splits them: the plan with `amountCents === 0` is the free-trial plan, the rest are paid
     (`SubscriptionSelectionStep.tsx:223-224`).
   - `variant` decides whether the free-trial card is offered at all
     (`SubscriptionSelectionStep.tsx:198-199`, `228-230`): `'free-trial'` shows it, `'expired'` hides it and instead
     auto-opens a skip modal on mount (`SubscriptionSelectionStep.tsx:216`, `405-412`).
   - Card focus is auto-set to the first `available` card after load (`SubscriptionSelectionStep.tsx:240-252`).

2. **Selection (`handleSelect`, `SubscriptionSelectionStep.tsx:287-320`)** — four outcomes:
   - free-trial card, or the card that *is* the current plan → straight to `proceedWithCard` (`:290-293`);
   - **downgrade blocked**: an active paid plan and the chosen plan has fewer days
     (`planDurationDays`, `:31-40`) → `PlanDowngradeBlockModal`, flow stops (`:299-310`);
   - **plan change**: active paid plan, longer-or-equal → `PlanChangeConfirmModal`, resumes on confirm
     (`:313-317`, `:322-327`);
   - otherwise → `proceedWithCard` (`:319`).

3. **`proceedWithCard` (`SubscriptionSelectionStep.tsx:254-285`)** — two branches:
   - **free trial** → `POST /v1/payment/free-trial/start` (`useStartFreeTrialMutation`). On success the wizard runs
     `syncAuthFromCurrentUser()` then `onComplete()` (`PaymentFlowWizard.tsx:58-61`). **The QR step is skipped
     entirely.** If no zero-cost plan came back from the API it logs a warning and does nothing (`:257-260`).
   - **paid plan** → `POST /v1/payment/stripe/checkout-session` with `{ planId }`. The response's `checkoutUrl` is
     renamed to `qrCode` and handed up (`:275-278`).

4. **`qr-payment`** — `PaymentFlowWizard.tsx:77-89` renders `QrPaymentStep` with the checkout data. See §3.

5. **`success`** — reached from `handlePaymentSuccess` (`PaymentFlowWizard.tsx:42-52`): sets the step, then awaits
   `syncAuthFromCurrentUser()` (`GET /v1/me`) so the store shows the now-active subscription before the parent
   navigates. `Continue` is disabled while that runs (`PaymentSuccessView.tsx:38-40`) and then calls `onComplete`.

6. **`expired`** — `PaymentFlowWizard.tsx:99-100`, `PaymentExpiredView`. Its only action, "Go Back", returns to
   `plan-selection`.

### 1c. Terminations

| Outcome | Trigger | Where it goes |
|---|---|---|
| Success (paid) | poll reports success | `success` → `onComplete` → `push('current-plan')` (E3, `Subscription.screen.tsx:20`) or `navigateAfterPayment` (E1/E2, `WizardLogin.screen.tsx:340-345`) |
| Success (trial) | `POST /v1/payment/free-trial/start` resolves | `syncAuthFromCurrentUser()` then `onComplete` — never enters QR (`PaymentFlowWizard.tsx:58-61`) |
| Failure | poll reports `status === 'failed'` | **treated as expiry** (`QrPaymentStep.tsx:70-73`) |
| Expiry (server) | poll reports `expired` | `expired` step |
| Expiry (client) | 15-min countdown hits 0 | `expired` step (`PaymentTimer.tsx:32-39`) |
| Cancel | Cancel button on the QR screen | `onCancel()` then back to `plan-selection` (`PaymentFlowWizard.tsx:83-86`) |
| Skip | "Not Now" in `SubscriptionEndModal`, `variant === 'expired'` only | `onSkip` → `back()` (E3) / into the app (E1) |
| Back | no explicit back handling inside the wizard | — |

Note the double-fire on cancel from E3: `onCancel` runs `back()` *and* the wizard sets its step to `plan-selection`
(`PaymentFlowWizard.tsx:83-86` vs `Subscription.screen.tsx:21`).

---

## 2. Every endpoint

All via `axiosClient`. Envelope is uniformly `{ status, success, message, results: { data } }`.

| Method | Path | Request | Response `results.data` | Hook / file:line |
|---|---|---|---|---|
| GET | `/v1/payment/plans` | — | `PaymentPlan[]` | `useGetPaymentPlansQuery.ts:44`; key `['payment-plans']`, `staleTime` 10 min (`:52-54`) |
| GET | `/v1/payment/subscription` | — | `SubscriptionData` | `useGetCurrentSubscriptionQuery.ts:53`; key `['current-subscription']`, `staleTime` 5 min (`:65-67`); response run through `normalizeSubscriptionData` (`:54-57`) |
| POST | `/v1/payment/free-trial/start` | `{ planId: string }` | *(no `results`; `message: string \| string[]`)* | `useStartFreeTrialMutation.ts:31-35`; invalidates `[USER,'current']` and `['current-subscription']` (`:51-52`) |
| POST | `/v1/payment/stripe/checkout-session` | `{ planId: string }` | `CheckoutData` | `useCreateCheckoutMutation.ts:43-47` |
| GET | `/v1/payment/stripe/checkout-session/{sessionId}` | path param | `CheckoutSessionData` | `useGetCheckoutSessionQuery.ts:70-75`; key `['checkout-session', sessionId]`, `staleTime: 0`, `enabled: !!sessionId` (`:84-88`) |
| POST | `/v1/payment/stripe/subscription/cancel` | *(no body)* | *(no `results`)* | `useCancelSubscriptionMutation.ts:25-27`; invalidates `['current-subscription']` (`:42`) |
| POST | `/v1/payment/stripe/subscription/resume` | *(no body)* | *(no `results`)* | `useResumeSubscriptionMutation.ts:25-27`; invalidates `['current-subscription']` (`:42`) |
| GET | `/v1/me` | — | full current user incl. `subscription`, `isOnFreeTrial`, `hasUsedFreeTrial` | called indirectly by `syncAuthFromCurrentUser` (`lib/utils/sync-auth-from-current-user.ts:16`) |

Query keys live at `lib/constants/index.ts:57-59`.

**Shapes.**

- `PaymentPlan` — `useGetPaymentPlansQuery.ts:11-23`: `id, name, amountCents, compareAtAmountCents|null, currency,
  interval ('month'|'year'|'week'|'day'), intervalCount, provider, providerProductId,
  revenuecatEntitlementId|null, description|null`.
- `CheckoutData` (create response) — `useCreateCheckoutMutation.ts:13-22`: `provider, sessionId, checkoutUrl,
  customerId, trialPeriodDays|null, publishableKey, amount, currency`. Only `sessionId`, `checkoutUrl`, `amount`,
  `currency` are consumed (`SubscriptionSelectionStep.tsx:276`).
- `CheckoutSessionData` (poll response) — `useGetCheckoutSessionQuery.ts:20-35`: `provider, sessionId, status,
  sessionStatus, paymentStatus, amountTotal|null, currency|null, customerId|null, subscriptionId|null,
  planId|null, hasActiveSubscription`.
- `SubscriptionData` — `useGetCurrentSubscriptionQuery.ts:18-34`: `tier, status, provider, plan|null,
  currentPeriodStart, currentPeriodEnd, cancelAtPeriodEnd, canceledAt, isOnFreeTrial, hasUsedFreeTrial,
  hasActiveSubscription`. Same shape arrives over the login WebSocket (`:15-17`).

---

## 3. The QR step

`components/shared/payment-flow/steps/QrPaymentStep.tsx`.

- **Interval: confirmed 4000 ms**, hard-coded, no env override: `refetchInterval: 4000` (`:44-46`).
- **Endpoint:** `GET /v1/payment/stripe/checkout-session/{sessionId}` via `useGetCheckoutSessionQuery`.
  `staleTime: 0` so every tick hits the network (`useGetCheckoutSessionQuery.ts:87`).
- **QR value** is `checkoutUrl` verbatim, rendered client-side by `react-qr-code` at error level `M`
  (`QrCodeBox.tsx:11-17`). Nothing is generated server-side; empty value renders a "No QR data" placeholder (`:19-24`).
- **Terminal states**, evaluated in order on every response (`:59-74`):
  1. `isCheckoutSuccess` — `hasActiveSubscription === true` **OR** `status === 'paid'`
     (`useGetCheckoutSessionQuery.ts:54-56`) → `onSuccess()`.
  2. `isCheckoutExpired` — `status === 'expired'` **OR** `sessionStatus === 'expired'` (`:59-61`) → `onExpired()`.
  3. `isCheckoutFailed` — `status === 'failed'` (`:64-66`) → also `onExpired()`, deliberately
     (`QrPaymentStep.tsx:71`).
  Anything else (`'open'`) keeps polling.
- **No stop condition.** Nothing sets `enabled: false` or clears `refetchInterval` after a terminal state, so the
  4 s poll continues until the component unmounts.
- **Client-side timer:** `PaymentTimer` counts down `VITE_PAYMENT_DURATION_SECONDS`, default **900 s / 15 min**
  (`PaymentTimer.tsx:5`), and calls `onExpire` → the same `onExpired` (`QrPaymentStep.tsx:78`). Purely local; it
  does not tell the server anything.
- **TV branch:** `isWindows || isDesktop` picks `WindowsPaymentView`; TV falls through to `TvPaymentView`
  (`:80-100`). TV shows QR + amount + timer + a single **Cancel** button; initial focus goes to Cancel (`:51-55`).
  `TvPaymentView.tsx:38` sizes the QR 280 on Android TV vs 380 elsewhere — the only other platform read.

---

## 4. Subscription state and every gate it controls

### Storage

- Canonical store: Zustand `useAuthStore`, fields `subscriptionPlan: SubscriptionData | null`, `isOnFreeTrial`,
  `hasUsedFreeTrial` (`lib/stores/auth.store.ts:33-35`), persisted to IndexedDB (`:105-107`, `:146-148`) and
  **not** persisted for guests (`:136`).
- Writes: `login()` (`auth.store.ts:305-321`), `updateSubscriptionPlan()` which normalizes then merges
  (`:289-297`), and `syncAuthFromCurrentUser()` from `GET /v1/me` (`sync-auth-from-current-user.ts:20-34`).
- Normalization handles snake_case aliases and unix-timestamp dates (`lib/utils/subscription-data.ts:28-46`);
  `mergeSubscriptionData` prevents a partial payload from nulling known period dates (`:52-68`).
- Derived read model: `buildAuthSnapshot` → `AuthSnapshot.subscriptionActive`
  (`lib/auth/auth-flow.ts:60-80`), exposed as the hook `useAuthSnapshot()` (`lib/auth/useAuthSnapshot.ts:11-29`) and
  the imperative `getAuthSnapshot()` (`:35-44`).
- The predicate itself: `hasActiveSubscriptionAccess` (`lib/utils/subscription-gate.ts:26-34`) — true if
  `hasActiveSubscription`, or `isOnFreeTrial` (store or subscription), or `status` is `'active'`/`'trialing'`.
  Note it is `true` when `subscription` is null but the store's `isOnFreeTrial` override is set (`:30`).
- A second, three-valued predicate `getSubscriptionGateStatus` (`subscription-gate.ts:12-23`) returns
  `'locked' | 'can-skip' | 'ok'`. **It has no callers** — the shipped gate is `isChoosePlanLocked`.

### The gates

| # | Gate | Rule | file:line |
|---|---|---|---|
| G1 | **Router hard lock** | `isChoosePlanLocked` → authenticated, non-guest, no active sub, never used trial. Such a user is bounced to `wizard-login` from every route except `PUBLIC_ROUTES` and `SUBSCRIPTION_ROUTES` (`['subscription','current-plan','qr-payment']`) | `components/shared/Router.tsx:62`, `89-98`, `112-116`; predicate `lib/auth/auth-flow.ts:125-127` |
| G2 | **`resolveAuthDestination`** | guest → `home`; not authenticated → `login`; `subscriptionActive` → `home`; else → `choose-plan` | `lib/auth/auth-flow.ts:98-103` |
| G3 | **Choose-plan variant** | `hasUsedFreeTrial ? 'expired' : 'free-trial'` — decides trial card + skip affordance | `lib/auth/auth-flow.ts:114-116` |
| G4 | **Home header card** | guest → `get-started`; `!subscriptionActive` → `renew-plan`; no playlist → `add-playlist`; expired playlist → `manage-playlist`; else `none` | `lib/auth/auth-flow.ts:147-153`; rendered `components/shared/hero/PublicHero.tsx:57-64` (routes to `subscription`) |
| G5 | **Play button (details)** | `isGuest` short-circuits first (`:112`), then `!subscriptionActive` changes the button's state (`:116`) and its press handler pushes `subscription` instead of playing (`:187-188`) | `app/details/components/DetailsActionButtons.tsx:51`, `112-116`, `187-188` |
| G6 | **Secondary details action** | same shape: guest first, then `!subscriptionActive → push('subscription')` | `app/details/components/DetailsActionButtons.tsx:298-303` |
| G7 | **Lives screen** | `!subscriptionActive` replaces the whole screen with `IsNotHaveSubscribe` ("Your subscription has ended") | `app/lives/Lives.screen.tsx:18`, `65-68` |
| G8 | **`IsNotHaveSubscribe` CTA** | "Renew Plan" opens the global `SubscriptionEndModal` via `useSubscriptionModalStore` | `components/shared/isNotHaveSubscribe.tsx:20`, `24-26` |
| G9 | **Playlist screen select** | guest branch, then `!subscriptionActive` opens the subscription-end modal instead of selecting | `app/playlists/Playlist.screen.tsx:64`, `158-163` |
| G10 | **Live feed tile** | `!subscriptionActive` opens the subscription-end modal instead of playing | `components/shared/feed-grid/FeedLiveItem.tsx:109`, `118` |
| G11 | **Global subscription-end modal** | mounted app-wide; "choose plan" pushes `subscription` | `App.tsx:171`, `205-213`; store `lib/stores/useSubscriptionModalStore.ts:8-12` |
| G12 | **Current-plan screen access check** | if no access and a real user, redirect to `subscription`; query disabled for guests | `app/account/subscription/CurrentPlan.screen.tsx:131-133`, `195-210` |
| G13 | **Welcome-back toast eligibility** | requires `subscriptionActive` among other things | `lib/auth/auth-flow.ts:162-169` |

### Guest handling

Guests are **excluded from every subscription gate** and never see the payment flow: `resolveAuthDestination`
returns `home` for a guest before any subscription check (`auth-flow.ts:99`); `isChoosePlanLocked` requires
`!isGuest` (`:126`); `resolveHomeHeaderCard` returns `get-started` first (`:148`); G5/G6/G9 all check `isGuest`
before `subscriptionActive`. Guest state is never persisted (`auth.store.ts:136`, `:192-205`) and the current-plan
query is disabled for them (`CurrentPlan.screen.tsx:133`).

---

## 5. What the tvOS Swift app has today

Path: `/Users/fariborz/projects/zebra/iptv-crossplatform/apps/iptv-swift/ZebraIPTV/appleApp/appleApp-tvOS`
(157 Swift files).

**Confirmed: there is no payment UI, no plan chooser, no QR screen, no checkout, and no Stripe code at all.** A
case-insensitive grep for `payment|subscri|stripe|checkout|paywall|freetrial` returns only four kinds of hit, none
of them functionality:

1. `tvOSApp.swift:217-224` — `SessionBootstrapper` can resolve `.choosePlan`, and the app deliberately treats it
   the same as `.home`: `case .home, .choosePlan: hasSeenWelcomePopup = true; phase = .mainApp`. The comment at
   `:217-222` records the ruling — "the shipping app has no choose-plan gate at all, so entering the app *is* the
   current behaviour" (Planner, 2026-08-05). **G1 and G2 are therefore not enforced on tvOS.**
2. `Views/Navigation/SidebarNavigationView.swift:608`, `:729`, `:773-775` — a `.subscription` destination is mapped
   to `.account` with the comment "S9 owns the plan chooser".
3. `Managers/CentrifugoLoginService.swift:206` — a note that the subscription in the login WebSocket payload is
   discarded and re-fetched. `CentrifugoSubscription` at `:515-518` is a Centrifugo *channel* subscription, unrelated.
4. Nothing else.

The only gating that exists is the **guest** gate, `AuthGate.isGuestOrAnonymous`:
`Views/Detail/Components/DetailActionButtonsView.swift:66-69`, `:103`, `:180`, `:228`, `:250`, `:285`, `:318`;
`Views/Detail/DetailContentViewRefactored.swift:410-411`, `:755`, `:790-793`;
`ViewModels/FavoritesViewModelWrapper.swift:140-143`. The Play button branches on guest only — it has **no
`subscriptionActive` branch**, so G5/G6 are absent. G7 (Lives), G9 (Playlist), G10 (feed tile), G11 (global modal),
G12 (current plan) have no counterpart.

---

## 6. What `ZebraCore` is missing

Path: `/Users/fariborz/projects/zebra/iptv-crossplatform/apps/iptv-swift/ZebraIPTV/Packages/ZebraKit/Sources/ZebraCore`

### Already present

- `Models/PaymentPlan.swift:10-46` — full `PaymentPlan`, lenient decode, matches the React shape field-for-field.
- `Models/Subscription.swift:11-93` — `SubscriptionData`, incl. snake_case aliases and unix-date normalization,
  i.e. `normalizeSubscriptionData` is already ported.
- `Session/SubscriptionMerge.swift:15` — `mergeSubscription`, i.e. `mergeSubscriptionData`.
- `Session/AuthFlow.swift` — the whole decision layer is already there: `AuthSnapshot` (`:11`),
  `buildAuthSnapshot` (`:42`), `hasActiveSubscriptionAccess` (`:72`), `AuthDestination` (`:113-116`),
  `resolveAuthDestination` (`:130`), `ChoosePlanVariant` (`:138-140`), `resolveChoosePlanVariant` (`:143`),
  `isChoosePlanLocked` (`:149`), `HomeHeaderCard` (`:157-162`), `resolveHomeHeaderCard` (`:168`),
  `qualifiesForWelcomeBackToast` (`:178`).
- `Query/QueryOptions.swift:65` — `tenMinutes` preset, comment says "Payment plans"; `:74` `always`
  (`staleTime: 0`), comment says "checkout session, current-plan screen". The plumbing anticipated this work.

### Missing — `refetchInterval`

**`QueryOptions` has no `refetchInterval`.** `Query/QueryOptions.swift:8-38` declares exactly `staleTime`, `gcTime`,
`retryCount`, `retryDelay`, `refetchOnForeground`, `refetchOnMount`, `persist`. A repo-wide grep for
`refetchInterval` in `ZebraCore` returns nothing. The QR poll's 4 s cadence therefore has **no** representation in
the query layer today; it must be added to `QueryOptions` (plus a timer in `QueryClient`) or the poll must be driven
by a task loop outside the cache.

### Missing — everything payment-networking

There is **no payment service at all**: grep for `v1/payment` across `ZebraCore` returns zero hits.
`Auth/AuthService.swift:83-85` only declares `/v1/auth/login-or-register`, `/v1/me`, `/v1/user`.

To be added:

- **`PaymentService`** with the seven calls from §2.
- **Models**: `CheckoutData` (create-checkout response), `CheckoutSessionData` + a `CheckoutSessionStatus`
  string-union-tolerant type, `CreateCheckoutRequest { planId }`, `StartFreeTrialRequest { planId }`, and the
  bare `{ status, success, message }` envelope used by free-trial / cancel / resume (note `message` is
  `String | [String]` on free-trial, `useStartFreeTrialMutation.ts:18` — needs a lenient decoder).
- **Predicates**: `isCheckoutSuccess` / `isCheckoutExpired` / `isCheckoutFailed`
  (`useGetCheckoutSessionQuery.ts:54-66`).
- **Query keys**: `["payment-plans"]`, `["current-subscription"]`, `["checkout-session", sessionId]` —
  `QueryKey` (`Query/QueryKey.swift:19-32`) is all-`String`, so `sessionId` interpolates cleanly.
- **Invalidations**: cancel/resume/free-trial must invalidate `["current-subscription"]`, and free-trial also
  `["user","current"]`.
- Optional: `getSubscriptionGateStatus` — but it is unused in React, so porting it would be porting dead code.
- Not needed in `ZebraCore`: QR *rendering* (a view concern; tvOS would use CoreImage `CIQRCodeGenerator` in place
  of `react-qr-code`) and the 15-minute countdown (pure view state, `PaymentTimer.tsx:26-39`).

---

## Things that look wrong — for the owner to classify

1. **The poll never stops.** After `onSuccess`/`onExpired` fires, nothing disables the query, so
   `GET /checkout-session/{id}` keeps firing every 4 s until unmount. On the success path the wizard immediately
   also fires `GET /v1/me`. `QrPaymentStep.tsx:44-46` + `:59-74`.
2. **A declined payment is shown as "This session has expired."** `isCheckoutFailed` routes to `onExpired`, with an
   in-code comment acknowledging it (`QrPaymentStep.tsx:70-73`). Users are told the wrong thing about their money.
3. **`onSuccess` / `onExpired` can fire repeatedly.** The effect depends on `session`, a new object each poll, and
   there is no "already terminal" guard (`QrPaymentStep.tsx:59-74`).
4. **The 15-minute client timer is invented.** `VITE_PAYMENT_DURATION_SECONDS` defaults to 900
   (`PaymentTimer.tsx:5`) with no relation to the Stripe session's real expiry; nothing in `CheckoutSessionData`
   carries an expiry the client could use. The client can declare a still-valid session dead.
5. **`publishableKey` is delivered to the TV and never used** (`useCreateCheckoutMutation.ts:19`). Harmless as such
   (it is a publishable key), but it is payment-provider material crossing to a device that has no reason for it.
6. **Cancel from the Account entry double-navigates**: `back()` and a step reset both run
   (`Subscription.screen.tsx:21` + `PaymentFlowWizard.tsx:83-86`).
7. **`getSubscriptionGateStatus` is dead code** with a documented three-valued contract that contradicts the
   two-valued gate actually shipped (`subscription-gate.ts:12-23` vs `auth-flow.ts:125-127`). If it was meant to be
   the gate, the `'can-skip'` case is not being honoured anywhere.
8. **`buildFooter` has identical branches** — both the `year` and the fallback path return `'7 Day Free Trial'`
   (`SubscriptionSelectionStep.tsx:94-95`), so every paid card advertises a free trial regardless of variant, even
   on the `'expired'` variant where the trial is deliberately withheld.
9. **`hasActiveSubscriptionAccess` returns true on a null subscription** when the store's `isOnFreeTrial` flag is
   set (`subscription-gate.ts:30`). Every gate in §4 inherits that.
10. **`QrPayment.screen.tsx` is unreachable dead code** on the current wiring (see §1a), yet
    `'qr-payment'` is still whitelisted in `Router.tsx:62`'s `SUBSCRIPTION_ROUTES`, i.e. a locked first-time user is
    permitted to reach a screen that cannot be reached.
11. **The Router lock and the tvOS app disagree.** React hard-locks a plan-less real account out of the app
    (`Router.tsx:112-116`); tvOS deliberately lets it in (`tvOSApp.swift:217-224`). This is a recorded decision, not
    an accident, but porting G1 will reverse the current tvOS behaviour and needs an explicit call.
