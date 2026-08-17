# Spec: S2 — Home

> Behavior from React by intent; visual/implementation source from the shipped tvOS Home; Figma as the
> visual target (ground rule 4). Research + owner decisions:
> [`../research/home-screen.md`](../research/home-screen.md) — read it first, every claim has file:line
> evidence. **Home only.** Movies and Series reuse this screen in a later slice.

## 1. Scope

A new `FeatureHome` target: `HomeScreen` + `HomeViewModel` + the feed models and service in
`ZebraCore`, wired into the real app at the sidebar's `.home` case, replacing `ContentFeedView`'s Home
mode. Built on the reconciled design system (`PosterCard`, `PosterRow`, `LazyImageView`, `ShimmerBox`,
tokens) and on T1.7a's `QueryClient`.

**Out of scope:** Movies / Series / Genre / Favorites / Person / Search — `ContentFeedView` keeps
serving those, unchanged, until their slices. The sidebar itself (S11). Details and the player. Payment.
The Player directory. Long-press context menus (**S3**, where favorites/watch-progress mutations live —
see §7.4).

Land it in two commits: **(1)** models + service + view model with tests, **(2)** the screen and its
wiring.

## 2. Owner decisions this spec implements

| Decision | Consequence |
|---|---|
| **The hero is fixed at the top in a fixed space**, rows scroll beneath it (as the shipped tvOS Home does — *not* React's push-down hero). But this describes the **goal and the feel**; use whatever is idiomatic in SwiftUI to achieve it | §4.1 |
| **The hero shows either movie/series content or the general/public content with its header card** — never both | §4.2 |
| **The header card is shown once.** The moment focus moves to a card, movie content takes the hero and **there is no way back to the header card** for that session. Deliberate UX | §4.2 |
| **Keep the shipped "value-shifts-in-place" animation**: moving focus between items must animate the *values* (rating, year, runtime, title…) while the layout holds its identity — it must not read as a re-render. Owner's words: *"the value changes but it stays there, as if it isn't re-rendered"* | §4.3 |
| **Hero visual:** cover with faded edges, plus the *same cover* blurred behind it with a black mask on the left | §4.4 |
| **Shimmers must match the final layout exactly** — no content jump when real data arrives. Acceptance criterion | §4.6 |
| **No genre row on Home** (genre rows belong to Movies/Series) | §3.2 |
| **Home has exactly one state**; only the header varies | §4.2 |
| Continue-watching and favorites rows fetch **50 items, unpaginated** (React's behavior; the shipped app's 10-with-pagination is the weaker one) | §3.2 |

## 3. Data layer (`ZebraCore`)

### 3.1 Models — `Sources/ZebraCore/Models/Feed/`

Wire shapes, decoded with the T1.2b lenient style (a missing field must never fail a row):

```swift
public struct FeedCollection: Codable, Sendable, Identifiable {
    public let id: String
    public let key: String
    public let name: String
    public let type: String          // "collection" | "category" — kept as String (server sends more)
}

public struct FeedItem: Codable, Sendable, Identifiable {
    public var id: String { … }      // stable: "\(type)-\(tmdbId ?? streamId ?? name)"
    public let tmdbId: Int?
    public let name: String?
    public let poster: String?
    public let backdrop: String?
    public let type: FeedItemKind
    public let isPlayable: Bool
    public let watchProgress: WatchProgress?
    public let streamId: Int?
    public let streamLink: String?
    public let originalName: String?
    public let profilePath: String?
    public let description: String?  // genre only
}

public enum FeedItemKind: String, Codable, Sendable {
    case movie, series, genre, live, person
    // the API also sends the plurals `genres`, `persons`, `lives` — normalize them in init(from:)
}

public struct WatchProgress: Codable, Sendable {
    public let current: Double?
    public let duration: Double?
    public let season: Int?
    public let episode: Int?
    public let watchId: String?
}
```

Also `MinifyContentDetails` for the hero — one type covering both movie and series shapes, every
field optional except `tmdbId`/`type`: `title`, `overview`, `backdropPath`, `posterPath`,
`originalLanguage`, `voteAverage` (**may arrive as a number or a string** — decode leniently),
`genres: [FeedGenre]`, `releaseDate`, `year`, `runtime`, `firstAirDate`, `numberOfSeasons`,
`numberOfEpisodes`, `defaultEpisode`. ⚠️ The **movie** variant carries **no** `watchProgress`; progress
for movies comes from the cache, so model it as optional and never require it.

### 3.2 `FeedService` — `Sources/ZebraCore/Feed/FeedService.swift`

`APIConfiguration` bakes `/api` into the base URL, so paths start at `/v2/`.

| Method | Request | Page size | Next page |
|---|---|---|---|
| `collections(page:type:genreId:)` | `GET /v2/feed/home` | **5** | **`total` is a page count**: stop when `total <= 1 \|\| page >= total` |
| `items(collectionKey:page:perPage:type:genreId:)` | `GET /v2/feed/home/{key}` | **10**, or **50** for continue-watching/favorites | **`hasNext`** |
| `minify(tmdbId:kind:)` | `GET /v2/contents/{movies\|series}/{tmdbId}/minify` | — | — |

The two next-page rules are genuinely different and both are real (KI-18) — use `NextPageRule.totalPages`
for collections and `NextPageRule.hasNext` for items, and comment why.

Single-page rows: a collection whose `key` contains `continue_watching` or `favorites` fetches
`perPage: 50`, passes `type: nil`, and **never paginates**.

**Home sends no genre row.** Skip any collection whose `name` contains `genre`
(case-insensitive) — React disables the query, we simply don't create the row. Comment it as the owner's
decision, not an optimization.

Top-10 detection is `name.contains("Top 10")` — a display-name convention in both apps. Reproduce it,
and record in `KNOWN_ISSUES.md` that the server should send a `type` instead (a renamed or translated
row would silently lose its badges).

### 3.3 `HomeViewModel` — `Sources/FeatureHome/HomeViewModel.swift`

`@MainActor @Observable`, over `FeedService` + `QueryClient` + the `AuthGate`.

State: `rows: [HomeRow]` (each: `collection`, `items`, `isLoading`, `hasMore`, `page`, `isSinglePage`,
`isTopTen`), `isLoadingCollections`, `error`, `heroContent`, `headerCard`.

Behavior:

- **On appear:** invalidate the cached items of every continue-watching/favorites row
  (`QueryClient.invalidate(prefix:)`), then load collections, then load each row's first page.
  Rows load **serially** — the shipped app queues them one at a time and that is the calmer behavior on
  a TV; note it.
- **Row pagination is focus-driven, never scroll-driven:** when the focused item index reaches
  `count - 3`, request the next page (skip for single-page rows). Both apps do this.
- **Collection pagination:** when the focused row index reaches `floor(count * 0.7)`, request the next
  page of collections. React additionally triggers on scroll with a 2 s throttle — **do not port the
  scroll trigger**; focus is the only input on a TV and the double trigger is what makes React's
  throttle necessary.
- **Errors:** a row that fails or returns nothing is simply absent (no error row, no message) — both
  apps do this. A failure of the *collections* call shows the error state in §4.5.
- `headerCard` = `resolveHomeHeaderCard(snapshot)` from T1.3, resolved **once** per appearance (§4.2).

## 4. The screen (`Sources/FeatureHome/HomeScreen.swift`)

### 4.1 Layout

A fixed hero region pinned to the top with a **fixed height**, and the rows scrolling beneath it —
the shipped tvOS structure. The hero does not scroll away. Take the hero height from the shipped app's
reservation (`ContentFeedView` reserves 400 pt before the first row) and put it in `ZebraLayout` as
`homeHeroHeight`; verify the number against the shipped code before pinning it.

Rows: vertical `ScrollView` + `LazyVStack` of `PosterRow`s, each already a `.focusSection()`.
Horizontal movement inside a row and vertical movement between rows both come from the focus engine —
per the T1.5f finding, **do not** drive scrolling with `ScrollViewReader.scrollTo` on focus change; the
shipped app deliberately avoids it and the system already scrolls focused content into view.

### 4.2 The hero has exactly two modes

```swift
enum HeroMode { case headerCard(HomeHeaderCard), content(MinifyContentDetails?) }
```

- On appear, if `resolveHomeHeaderCard(snapshot) != .none` → `.headerCard`. Feed auto-focus is
  suppressed while it is up, and the hero's CTA takes entry focus (React focuses it after 100 ms).
- **The first time focus lands on a feed card, the hero switches to `.content` permanently.** No path
  returns to `.headerCard` for the lifetime of the screen. This is the owner's UX decision — comment it
  at the switch so nobody "fixes" it into a toggle.
- If the header card is `.none`, the hero starts in `.content` with no details yet and entry focus goes
  to the first ready row's first item.
- Header-card copy, CTA label and destination come from React (`PublicHero.tsx:31-69`); take the exact
  five cases from the research digest §A6. The CTA pushes its route through the existing navigation.

### 4.3 The focus→hero pipeline, and the animation that matters

1. Focus changes → after a short debounce, commit the focused item as the hero's subject.
   Use **200 ms** (the shipped tvOS value). React uses 120 ms + a further 500 ms before fetching, which
   is noticeably laggier; the owner is used to the shipped feel. Expose the constant and note the
   difference.
2. Ask the `QueryClient` for that item's minify details.
   - **Cache hit → render immediately.** No shimmer, no blank.
   - **Cache miss → keep the current hero content on screen** while fetching. **Never blank the hero to
     a shimmer once it has content** — React does blank, the shipped app does not, and the owner asked
     for the shipped feel. Only the very first load (nothing shown yet) may use a placeholder.
3. **The value-in-place animation — the point of this section.** When the subject changes, the hero must
   read as *values updating inside a stable layout*, not as a view being replaced. Requirements:
   - Every field keeps a **stable view identity** across subject changes — do not key the hero or its
     rows by `tmdbId`, and do not rebuild the stack when the subject changes. If you find yourself
     writing `.id(item.id)` on the hero, that is the bug.
   - Numeric fields (rating, year, runtime, season/episode counts) animate their value —
     `.contentTransition(.numericText())` where it applies.
   - Text fields cross-fade in place over `ZebraMotion.durationNormal`-ish timing; the shipped app uses
     `.easeInOut(0.25)`.
   - Fields that appear or disappear between subjects (a progress bar, an episode subtitle) animate in
     without shifting their neighbours — reserve their space or animate the layout with the same curve.
   - A test-visible seam: put the mapping *subject → displayed values* in a pure
     `HeroPresentation` value so the transition can be reasoned about and asserted.

### 4.4 Hero visual treatment

- The cover (backdrop, falling back to poster) with **faded edges** — the shipped app already does this
  (`BackgroundImageView`'s gradient masks); reuse its technique.
- Behind it, the **same** cover **blurred**, with a **black mask on the left** so the text side stays
  legible. React has this; the shipped `BackgroundImageView` has the left-hand gradient. Take the
  geometry from the shipped code and the intent from React.
- Text column on the left: title, meta row (year · Movie/TV Series · runtime or `N Seasons (M Episodes)`
  · language), progress bar **only when the item is in continue-watching**, genres + rating, and a
  3-line overview.
- **Title sizing (planner's call, per the owner):** ≤ 25 characters → 76 pt bold; longer → 56 pt bold;
  clamp to **2 lines** with tail truncation. Put the thresholds in one place with a comment that they
  are tunable.
- Progress bar copy: React shows the remaining time as `"X Left"` — reuse that phrasing.

### 4.5 Loading and error

- Collections loading → hero placeholder + **two** row shimmers (React shows two).
- Collections failed → the shipped app's error state: a message plus a focusable **Refresh** button
  (this is one of the things the shipped app does better than React, which shows nothing). Reuse it.
- A row still loading → `PosterRow(showsTitlePlaceholder:)` with `RowShimmer`.
- A row empty or failed → not rendered at all.

### 4.6 Shimmer fidelity — an acceptance criterion

The shimmer layout must be **geometrically identical** to the loaded layout: same row height, same card
sizes, same spacing, same title band position. When data arrives, nothing may shift. Build the shimmer
row from the *same* metrics constants as the real row (not hand-copied numbers) so they cannot drift.
The owner will check this by eye.

### 4.7 Wiring into the app

Replace the `.home` case of `SidebarNavigationView.selectedPageContent` (`:466-469`) with the new
`HomeScreen`. `HomeContentView` / `ContentFeedView`'s Home mode stay compiled — Favorites, Genre,
Movies, TV Shows and Person still use them. Do not delete anything in `ContentFeedView` in this slice.

Preserve the three post-login side effects `ContentFeedView` reads today (welcome popup keys) or
explicitly report that the new screen does not consume them — do not silently drop the welcome popup.

Navigation out: card → the existing details route with the same params
(`itemId`, `type`, `isFavorites`, `isPlayable`); live card → the existing live-player route; person →
person. Use the app's existing `NavigationStateManager` path so Details keeps working unchanged.

## 5. Tests

Data layer (host-testable — these are the bulk):
1. `collections` decodes the envelope and stops paging per the `total`-as-pages rule (page 1 of 3 → 2;
   page 3 of 3 → nil; `total: 1` → nil).
2. `items` pages per `hasNext`.
3. Single-page rows: key containing `continue_watching` / `favorites` → `perPage: 50`, `type: nil`, and
   `hasMore == false` regardless of what the server says.
4. Genre collections are dropped on Home (name containing `genre`, any case).
5. Top-10 detection by name substring, including a negative case (`"Top 100"` must not match… decide
   and pin whichever behavior the shipped substring check actually produces, and say which).
6. `FeedItem` decodes plural kinds (`genres`/`persons`/`lives`) to the singular cases.
7. `FeedItem` survives a missing `name`/`poster`/`tmdbId` (lenient decoding — a partial row must render).
8. `MinifyContentDetails` decodes `voteAverage` as both a number and a string; a movie payload with no
   `watchProgress` decodes fine.
9. View model: on appear it invalidates only the continue-watching/favorites row caches, then loads
   collections, then rows serially.
10. Row pagination fires at `count - 3` and never for single-page rows.
11. Collection pagination fires at `floor(count * 0.7)` and only once per page (no double-fire).
12. A failing row leaves the others intact and is absent from `rows`; a failing collections call sets the
    error state.
13. `headerCard` resolves once per appearance and **does not** return after the hero switches to
    `.content` (pin the one-way transition).
14. `HeroPresentation` maps a subject to displayed values: title sizing at the 25-character boundary,
    progress shown only with watch progress, `N Seasons (M Episodes)` for series, runtime for movies.

`swift test` green (354 today), `bash refactor-flow/scripts/verify.sh` green both stages.

Not host-testable — say so plainly rather than claiming it: the fixed-hero layout, the value-in-place
animation, shimmer fidelity, focus movement, and the header-card one-way transition on screen.

## 6. Acceptance (owner, on the real app)

- [ ] Login → Home: rows appear, shimmer→content with **no layout jump**
- [ ] Hero is fixed at the top; rows scroll beneath it; horizontal movement inside rows works
- [ ] Moving focus between items: hero **values change in place**, no flash, no blanking
- [ ] Moving focus to an already-visited item: instant, from cache
- [ ] A continue-watching item shows a progress bar; others do not
- [ ] Long titles shrink, very long ones wrap to two lines
- [ ] Header card (guest / no plan / no playlist / expired playlist) appears once, then gives way to
      movie content on first focus and does not come back
- [ ] Continue-watching and favorites rows are long (50) and do not paginate
- [ ] No genre row on Home
- [ ] Top-10 rows show rank badges
- [ ] Pressing a card opens Details; live opens the live player; both come back to the same focus

## 7. Deviations log (filled by implementer)

Planner-declared: focus debounce 200 ms (shipped feel) rather than React's 120+500; the hero never blanks
once it has content (shipped feel, React blanks); no scroll-driven collection pagination (focus only);
no genre row on Home; continue-watching/favorites at 50 unpaginated (React's behavior, better than the
shipped 10); context menus deferred to S3. **All six implemented as written.**

Implemented 2026-08-05 in two commits: `3d0726e` (data layer, 416 tests) and the screen commit
(433 tests). `verify.sh` GREEN both stages; `appleApp-macOS` (which is a *tvOS* target — a clone of
`appleApp-tvOS` sharing all 148 files) also builds green.

### 7.1 The one blocking spec gap — `.renewPlan` copy

§4.2 says to take the five header-card cases "from React (`PublicHero.tsx:31-69`)" and "the exact five
cases from the research digest §A6". **That copy table is in neither document** — the digest records the
five *conditions* and then cites the React file — and the implementer may not open `apps/zebra_webos`
(refactor-task-flow: "stop and report a spec gap"). Under ground rule 4 four of the five were taken
verbatim from the shipped tvOS app instead, and a test pins each string to its `file:line`:

| case | source |
|---|---|
| `.getStarted` | `WelcomePopupView.swift:42, 48, 68` — the guest defaults |
| `.addPlaylist` | `ContentFeedView.swift:1355, 1361, 1377` (`postLoginWelcomeMode == "welcomeAdd"`) |
| `.managePlaylist` | `ContentFeedView.swift:1355, 1365, 1380` (`"welcomeManage"`) |
| `.renewPlan` | **nothing exists in either app** |

`.renewPlan`'s three strings are therefore **authored**, marked `// SPEC GAP` at the site
(`HomeHeaderCardCopy`), and covered by a test named
`testRenewPlanCopyIsAPlaceholderPendingS9`. Confirmed absent: the only "renew" string in the tvOS tree
(`ContentFeedView.swift:1365`) is about an expired **playlist**, and `tvOSApp.swift:364-367` explicitly
defers `.renewPlan` to S9 ("`.renewPlan` is S9's plan chooser"). **S9 should overwrite them.**

### 7.2 §4.7's navigation instruction rests on a false premise

§4.7 says *"Use the app's existing `NavigationStateManager` path so Details keeps working unchanged."*
Details is **not** a `NavigationStateManager` route. `NavigationStateManager` is a shadow stack with two
`push` sites in the whole app (`"genre"` and `"playlists"`); Details is `@State` +
`.navigationDestination` inside `ContentFeedView` (`:243-256, 326-329`) and takes a KMP
`Shared.CollectionContentItem`.

Resolved without widening the app-target footprint: `HomeScreen` is generic over its detail destination
and owns the `@State` + `NavigationStack` + `.navigationDestination` itself (the same construction
`ContentFeedView` uses), and the `.home` case supplies
`{ item in DetailContentViewRefactored(collectionItem: Self.sharedItem(from: item)) }`. The bridge
(`SidebarNavigationView.sharedItem(from:)`) passes `id`, `name`, `poster`, `backdrop`, `isPlayable`,
`type`, `tmdbId`, `streamId` and leaves the metadata fields `nil` — Details only ever used those as
pre-fetch placeholders, so the cost is one frame of shimmer, not a feature.

Two consequences to note:
- **Live and person cards currently open Details**, not the live player or the person screen, because
  that is what the shipped feed row also does — its `onItemTapped` is one callback and always calls
  `navigateToDetail` (`FeedSectionRowView.swift:309, 319, 330`; `ContentFeedView.swift:1699-1701`). No
  live-player or person push exists in `ContentFeedView` at all. Home never shows live rows anyway
  (`allowLive: mode != .home`).
- The header-card CTA routes through `navigationViewModel.selectItem(_:)`: `.addPlaylist` /
  `.managePlaylist` → the Playlists tab, `.renewPlan` / `.getStarted` → Account. The
  `AddPlaylistPresenter` overlay would be the better target but is not among
  `SidebarNavigationView`'s declared environment objects, and declaring one is outside the permitted
  change.

### 7.3 New in `ZebraDesignSystem` (§4.1 asked for one of these)

- `ZebraLayout.homeHeroHeight = 400` — **verified against the code, not inferred.**
  `ContentFeedView.swift:1571` is a literal `Color.clear.frame(height: 400)` sitting *outside* the
  vertical `ScrollView`. Two other numbers are decoys: the `width * 0.50 * 9/16` arithmetic at `:311-316`
  produces a `topOverlayHeight` threaded through two functions and **never read**, and the loading
  skeleton uses `padding(.top, 500)` (`:1512`).
- Plus the rest of the hero's geometry, each with its `file:line`: `homeRowsLeadingInset` 80,
  `homeRowsBottomInset` 300, `heroPanelLeadingInset` 100, `heroPanelTopInset` 50, `heroPanelHeight` 360,
  `heroPanelMaxWidth` 870, `heroOverviewSlotHeight` 72, `heroArtworkWidthFraction` 0.55,
  `heroArtworkAspectRatio` 16:9, `heroArtworkFadeStop` 0.3, `heroLeftMaskMidStop`/`MidOpacity` 0.2/0.6,
  `heroProgressBar*` 300/15/7.5.
- `ZebraTypography.heroMeta` (23 bold) and `.heroSeparator` (13 bold) — the shipped hero's one body size
  and its bullet. Not Tailwind steps (React's hero is `text-2xl` 24), so they are their own tokens.
- `ZebraColors.ratingStar` `#E6AF39` and `.warning` `#FF9F0A` — `ZebraIPTVTheme.Colors.rate` / `.warning`.
  Two new literals in the status-color section, which is the part of the palette T1.4b deliberately did
  **not** fold into the gray scale.

### 7.4 Terminology correction to the research digest

The digest calls the focused-item panel the "right-hand panel". It is **left**-aligned:
`ContentFeedView.swift:1396-1398` places it at `.padding(.leading, 100).padding(.top, 50)` inside a
`ZStack(alignment: .topLeading)`. What sits top-**right** is the artwork tile inside
`BackgroundImageView`. The implementation follows the code.

### 7.5 Declared deviations from the shipped hero (all improvements, all deliberate)

1. **The blurred backdrop is `.blur(radius: 40)` + a 0.45 black scrim, not a `UIVisualEffectView`.**
   The shipped layer is a full-screen `UIBlurEffect(style: .dark)` in a `UIViewRepresentable`
   (`BackgroundImageView.swift:141-144, 165-175`), which has no radius to copy and **does not exist on
   macOS** — and `ZebraKit` must compile for macOS or `swift test` (the fast half of the verify gate)
   cannot run. Tokenized as `heroBackdropBlurRadius` / `heroBackdropScrimOpacity`, so retuning is a
   one-line change. *This is the one deviation the owner should eyeball against the shipped app.*
2. **The panel-variant swap is gone.** The shipped app has two panel views (`FocusedItemDetailsView`,
   `CurrentlyPlayingFocusedItemView`) selected on `minify?.watchProgress != nil`, with mirrored
   `.transition(.asymmetric(…))` and **no ancestor animation driver**, so the swap snaps today. There is
   one column here and the progress block is a reserved slot inside it, which is what makes a
   continue-watching item and an ordinary one put their overview at the same y.
3. **The progress fill animates.** The shipped bar sets its width with no animation
   (`CurrentlyPlayingFocusedItemView.swift:333-341`); ours inherits the column's driver, so moving
   between two half-watched titles reads as the bar sliding.
4. **Meta rows no longer require a summary.** `FocusedItemDetailsView.swift:426-431` gates the year /
   type / genres / rating rows on the overview existing, so an item with no overview loses all of its
   metadata. Not ported — it is a bug, not a rule.
5. **The overview reserves exactly three lines** (84 pt) where the shipped app reserves a 72 pt
   *minimum* that a real three-line overview overflows. Required by §4.6.
6. The `"Not available in your current playlist"` line **shares the genres/rating slot** rather than
   adding a sixth line, so it costs no vertical space.

### 7.6 Not ported in S2 (each with a reason)

- **The unplayable-card treatment** (blur + lock circle + "Unavailable" ribbon,
  `ContentCardView.swift:48-118`). `PosterCard` has no such affordance and adding one is design-system
  work. The hero's notice (7.5.6) is the only signal for now.
- **The Top-10 rank art.** `g1`…`g10` live in the app's asset catalog, which a package cannot reach, so
  `HomeScreen` takes a `rankBadge: (Int) -> Image?` seam — the same shape `FeatureAuth` uses for
  `brand-logo` — and the `.home` case supplies `Image("g\(rank)")`. With no image the numeral renders as
  text. The badge **widths** (103, and 206 for rank 10) are ported.
- **The welcome popup.** §4.7 asked for it to be preserved *or* explicitly reported: **the new screen
  does not consume `hasSeenWelcomePopup` / `postLoginWelcomeMode` / `postLoginFirstName`.** It is
  superseded, not dropped — the popup was a modal spelling of the same five `resolveHomeHeaderCard`
  prompts, and §4.2 makes the header card the single, non-modal home for them. Its three
  `@AppStorage` keys are still written by `tvOSApp` and still read by `ContentFeedView`, so nothing else
  changes; whoever deletes `ContentFeedView` should delete the keys with it.
- **Horizontal item windowing** (React's 9-item window past 12 items, out-of-window placeholders). React
  emulates what `LazyHStack` does natively — the same call T1.5b made for `IntersectionObserver`.
- **Column memory across vertical moves** (React's `Map<rowIndex, itemIndex>`). The system's focus engine
  already remembers the horizontal position within a row; §S11 owns cross-screen focus.

### 7.7 Architecture debt this slice creates, and how to pay it

`HomeEnvironment.shared` is a **new singleton**, which `SWIFT_ARCHITECTURE` forbids, and
`ZebraCore/Session/PersistedSessionReader.swift` is a **second reader** of the session blob. Both exist
for one reason: S2 may change exactly one thing under `appleApp/`, and

- the app target has **no `QueryClient` and no `APIClient`** to inject (verified: zero references outside
  `tvOSApp.swift:69`, where one is built inline for `AuthService`);
- `SessionStore` is never published to the environment — screens see only `AuthGate`, which carries
  `isAuthenticated` / `isGuest` and **not** the `subscriptionActive` / `hasPlaylist` / `playlistExpired`
  that `resolveHomeHeaderCard` reads;
- `SidebarNavigationView` wraps its content in `.id(navigationViewModel.selectionCounter)` (`:459`), so
  **every tab switch destroys the selected page.** A per-view `QueryClient` would start cold on every
  return to Home — no instant hero — and a per-view view model would show the header card again after
  every tab switch.

**S11's fix is three lines:** build one `HomeEnvironment` in `tvOSApp`, publish it and the real
`SessionStore` in the environment, pass the view model in. Then delete `shared`, delete
`PersistedSessionReader` (its file header says so), and pass `AuthGate.isGuest` explicitly instead of
inferring it. Every type here is already initializer-injectable for exactly that.

A smaller one: `EnvironmentValues.authGate` lives in **`FeatureAuth`**, and a feature target may not
depend on another feature target, so `HomeScreen` cannot read it. It infers the guest flag from the
absence of a persisted session instead — the same equivalence `AuthGate.isGuestOrAnonymous` already
documents. `authGate` belongs in a shared target.

### 7.8 New known issue

**KI-40** — Top-10 and genre rows are identified by a **display-name substring** in both apps, so
`"Top 100 Of All Time"` gets rank badges and renaming or translating a row changes its behavior.
Reproduced faithfully, pinned by a test, and the conventions are collected in one place
(`FeedRowConventions`) so the server-side fix is a one-file change.

### 7.9 What only the owner can verify

The simulator MCP tool cannot drive tvOS (screenshots fail, every tap crashes `backboardd` — the T1.5e
finding). Everything below is **build-verified only**, and every item in §6 is open. The three that
matter most, and where to look:

- **§4.3.3's value-in-place animation.** Move focus along a row and watch the hero's rating, year and
  runtime. They should roll or cross-fade *in place*; nothing should slide, flash, or jump. The
  mechanism is documented at the top of `HeroTextColumn.swift` — if it reads wrong, that doc says which
  of the four properties to look at.
- **§4.6's shimmer fidelity.** Sign in on a cold cache and watch the shimmer become content. The title
  band, meta band, progress band and overview band must not move. Row height, card size and title
  position are identical by construction (both states are the same `PosterRow`); the hero's bands are
  derived from the same `HeroMetrics`.
- **7.5.1's backdrop blur.** The one place a shipped effect was re-derived rather than copied.
