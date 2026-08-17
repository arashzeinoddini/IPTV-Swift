# Research digest — Home (feeds S2)

## Owner decisions, 2026-08-05 — these override the research where they conflict

1. **The hero follows React's design, not tvOS's** — but *by intent, not by literal copy*. What matters
   is the design and the flow, not React's markup. Concretely: a progress bar **only** when the item is
   in continue-watching; the title shrinks past a length threshold and wraps to two lines past a second
   one; the hero **changes as focus moves** (as React does).
2. **Keep two things from the shipped tvOS hero:** the **animation** and the **layout change** that
   happen when focus lands on an item that is *already cached* (no load flash — the panel re-arranges).
   The "load once, then read from the system cache" behavior is a separate topic already partly built
   (T1.7a) and is not re-litigated here.
3. **Hero visual treatment (both apps already have half of it):** a cover with **faded edges**, plus the
   *same cover* rendered **blurred in the background** with a **black mask on the left**. React has this
   — find it there rather than inventing it.
4. **Shimmers must match the real layout exactly.** The user must not see content jump when the shimmer
   is replaced. This is an acceptance criterion, not a detail.
5. **There is no genre row on Home.** Genre rows exist only on **Movies** and **Series**. React's
   disabled genre-row query on Home is therefore *correct behavior*, not the bug it looked like — and
   the `FeedGenreItem` gradient card is needed for those two screens, not for Home.
6. **Home / Movies / Series are one component** with small differences in data fetching — as in both
   codebases. Build them as one configurable feed screen.
7. **Home has exactly one state.** What varies per user is **only the header** (the five
   `resolveHomeHeaderCard` cases). There are no separate "new user" / "expired" home screens.


Captured 2026-08-05. REACT = `apps/zebra_webos` (behavior source), APP = `appleApp-tvOS`
(UI/implementation source per ground rule 4, `Player/**` excluded), Figma exports = visual target.

## A. React behavior

**Home is also Movies and Series.** One component, three routes; `params.type` filters
(`movie → ['movie','genre']`, `series → ['series','genre']`, else all three).
`Movies.screen.tsx:12-19`, `Series.screen.tsx:13`, `routes.tsx:60,108,112`.

Lifecycle (`src/app/home/Home.screen.tsx`): invalidate the continue-watching/favorites item caches on
mount (`:38-49`) → register the screen focus container → **one** network call,
`useGetFeedCollectionsInfiniteQuery(perPage: 5, page: 1, type, genreId)` (`:58-59`) → virtualize rows
(`estimateSize` 456 / 0 for empty, `overscan: 3`, custom `rangeExtractor` keeping the focused row and a
0..6 probe window mounted, `:95-126`) → each row fetches its own items. **No screen-level error state
and no per-row error state** — the collections query's `isError` is never read.

### Hero
`MainHero` (`components/shared/hero/index.tsx:28-46`) picks one of four: `ActiveHeroShimmer` (nothing
focused yet) · `PublicHero` (header-card states, or person/live focused) · `GenereHero` (genre focused)
· `ActiveHero` (movie/series focused). Store `useActiveHeroMoviesDetailsStore` de-dupes on
`tmdbId+type+showProgress`.

**Two-stage debounce:** card focus → store write at **120 ms** inside a `requestAnimationFrame`
(`FeedGridItem.tsx:19,120-124`), then store → fetch at **500 ms** (`ActiveHero.tsx:41-42`) hitting
`GET /v2/contents/{movies|series}/{tmdbId}/minify`. Hero blanks to shimmer on every settled focus
change. `FeedLiveItem` and `FeedPersonItem` **never** write the hero store.

### Rows
| Thing | Value |
|---|---|
| Row list | `perPage: 5`, key `[['feed-collections'],'infinite',5,type,genreId]` |
| Row items | `perPage: 10`; **50** when the key contains `continue_watching`/`favorites` |
| Row-item next page | **focus-driven only** — `itemIndex >= count - 3`; skipped for the two single-page rows |
| Row-list next page | **both** focus (`index >= floor(count*0.7)`, immediate) **and** scroll (`>0.7` → 1000 ms delay), sharing a 2000 ms throttle |
| Row UI | h-28.5rem, horizontal window (9 on TV, enabled past 12 items, edgeBuffer 2), out-of-window items become 15×22.5rem placeholders |
| Vertical scroll | one owner: 30 ms debounce → `smoothScrollTo(offsetForIndex(i,'start') - 24, 250ms)` |
| Column memory | `Map<rowIndex, itemIndex>`, empty rows skipped, mounts the target row and seeds `preferredItemIndex` |

Continue-watching/favorites rows: `perPage: 50`, `type` forced `undefined`, never paginated, shimmer on
**any** `isFetching` (so the mount invalidation visibly re-shimmers them). Session prefetch
(`useSessionListsPrefetch`, from `App.tsx`, authenticated non-guests only) warms
`favorites?page=1&perPage=100` and each matching collection with the *exact* key shape
`[FEED_COLLECTION_ITEMS, key, 'infinite', 50, undefined]` so it dedupes with the row query; retried once
after 5000 ms.

### Row kinds — both detected by **display-name substring**, not a field
- **Top 10:** `collection.name.includes('Top 10')` → `items.slice(0,10)`, each wrapped in a rank badge
  (SVG `number_1..10`, rank 10 is wider), card `ml-8`, `scrollLeft` reset on content change.
- **Genre row:** `collection.name.includes('genre')` → **the item query is disabled**, so the row is
  permanently empty → height 0 → invisible. ⚠️ **Ask the owner whether this is intended.**
- Genre *items* inside normal rows render `FeedGenreItem` — a 23.75×15rem gradient card seeded from
  `tmdbId`, poster at 20% opacity, uppercase name, `scale(1.1)` on focus.

### Header card (`resolveHomeHeaderCard`) — rendered by `PublicHero` in the hero slot
`isGuest → get-started` · `!subscriptionActive → renew-plan` · `!hasPlaylist → add-playlist` ·
`playlistExpired → manage-playlist` · else `none` (renders nothing). Copy table at
`PublicHero.tsx:31-69`; CTA takes focus after 100 ms. When a card is up,
`useHomeSkipFeedAutoFocus()` also `clearMovieDetails()` and flips the enter policy to `none`, so the
hero cannot become `ActiveHero`.

### Empty/error
Feed empty → hero only, **no empty-state copy exists anywhere**. A row that errors or returns 0 items
renders `null`, is measured at height 0, and is skipped by vertical navigation — silently. Expired
playlist → `manage-playlist` card, feed still loads, unplayable cards get a blur + lock + "Unavailable"
ribbon, hero shows "Not available in your current playlist".

### Exits
Card → `push(details, {itemId, type, isFavorites, isPlayable})` · genre card → `push(sameRoute,
{genreId, genreName})` · live → `push(player-live, {...streamId})` (subscription modal if inactive) ·
person → `push(person, {tmdbId})` · hero CTA → its route · **long-press 500 ms** → a portal dropdown
(Details / toggle favorite / remove continue-watching / cancel), enabled for non-guests on movie/series
and on live cards · Left on a row's first item → remember focus + focus the active sidebar item · Up on
the first row → the public hero if present.

## B. The shipped tvOS Home — what S2 cleans up and reuses

`HomeContentView.swift` (33 L) is a pass-through into **`ContentFeedView.swift` (3065 L)**, which serves
Home, Favorites, Genre, Movies, TV Shows and Person through three inits and a `Mode` enum whose three
`body` cases **all return the same view** — the fork is ~30 scattered branches. Each init also
constructs throwaway instances of the other two view models.

`FeedSectionRowView.swift` (1050 L) = `FeedSectionRowView` + `TopTenSectionRowView` + `TopTenCardView`.
17-parameter init; focus tracked through a shared `@FocusState.Binding`; **pagination is focus-driven**
(`index >= max(3, count-3)` → `loadMoreSectionItems`), never scroll-driven; callbacks are only
`onItemTapped` / `onGenreTapped` / `onWillRemoveItem` — **no row-ready/row-empty reporting**.
Context menu exists **only on the favorites section**; `TopTenSectionRowView` has none at all.

**tvOS has no left-text hero.** It has a full-bleed `BackgroundImageView` plus a right-hand panel
(`CurrentlyPlayingFocusedItemView` when the focused minify has watch progress, else
`FocusedItemDetailsView`). Both are stateless, animate `.easeInOut(0.25)` on text change, and have **no
debounce** — the only debounce is Kotlin-side `delay(200)` in `HomeViewModel.kt:794-796` (its comment
says 500 ms and is stale). React is 120 ms + 500 ms.

Data path: `HomeViewModel.swift` wrapper → Kotlin `HomeViewModel` → `HomeState` (a **flat** data class:
`isLoading`, `isLoadingMore`, `isRefreshing`, `sections`, `error`, `hasMore`, `nextPageUrl`,
`remainingItemsCount`, `isFocusedDetailLoading`, `focusedMinifyDetails` — not a sealed state; the
`.loading/.loaded/.empty/.error` enum exists only for Favorites, Swift-side).
Order: `loadHomeWidgets` → `startSerialCollectionQueue` (one section at a time) → per-section fetch at
`perPage: 10` → vertical prefetch at `index >= totalSections - 2` → horizontal `loadMoreSectionItems` →
focus minify after 200 ms → `refreshSpecificSections` on return from detail (prepends new items, but
**fully replaces** `continue_watching`).

Models crossing into Swift: `FeedSection{id,key,name,type,loginRequired,activePlaylistRequired,itemCount,items,hasMoreItems,nextItemsPageUrl,isLoadingMoreItems,currentItemsPage}`
and `CollectionContentItem{id,name,posterPath,backdropPath,isPlayable,type,tmdbId,year,rating,genres,summary,watchProgress,cast,crew,series,streamId,categoryName,isActive}`.

Focus on the shipped Home: `.focusScope` + `.focusSection()` per row + a 1×1 invisible
`prefersDefaultFocus` anchor; the "firstReady" equivalent re-asserts focus at **+0.02, +0.05, +0.2,
+0.4 s** (favorites: +0.1, +0.5); a +0.15 s nil-focus rescue; save/restore via
`lastFocusedSectionKey` + `lastFocusedColumnIndex` with a four-step resolver; d-pad vertical throttle
0.25 s.

### tvOS better than React
Right-side focused-item panel (with a continue-watching variant) · a real error state with a focusable
Refresh · on-disk session-scoped feed cache · sections arrive with items inline, and empty "v2 shell"
sections render focusable shimmer cards instead of collapsing · `refreshSpecificSections` on return ·
a post-deletion focus-restore contract · genre and live minify endpoints · welcome popup, guest
magic-link and add-playlist flows hosted on Home · Menu-button interception, toast overlay, d-pad
throttle · per-rank Top-10 badge/card widths (103/206 pt, 343/446 pt).

### tvOS worse than React
Context menu only on favorites · **no 50-item single-page treatment** for continue-watching/favorites
(everything is `perPage: 10`, so those rows are short and paginate) · no mount-time invalidation of
those two rows · **no genre gradient card and no genre hero** (genre items are ordinary cards with a
`"GENRE"` badge) · no true vertical virtualization (plain `LazyVStack`) and no column memory across
vertical moves · no declarative enter-focus policy — ~6 overlapping timer paths instead · focus debounce
200 ms · ~500 lines of dead code (`genreDestinationView`, `backgroundFavoritesView`,
`favoritesEmptyState`, `favoritesErrorState`, `pendingNavigationHandler` which early-returns,
`selectedGenreItem`/`showingGenreFeed`, `contentFocusAnchor`, unreachable `"welcomeBack"` branches).

## C. Data contracts

| Consumer | Endpoint | Params | Next-page rule |
|---|---|---|---|
| React collections | `GET /v2/feed/home` | `page`, `perPage=5`, `type`, `genre_id` | **`total` as page count** |
| React items | `GET /v2/feed/home/{key}` | `page`, `perPage` 10/50, `type`, `genre_id` | **`hasNext`** |
| React hero | `GET /v2/contents/{movies|series}/{tmdbId}/minify` | — | — |
| tvOS sections | `GET /api/v2/feed/home` | initial call sends **none**; later `page`, `perPage`, `type`, `genre_id`, `backdropSize`, `posterSize` | `hasNext \|\| total > page`; next URL **synthesized** |
| tvOS items | `GET /api/v2/feed/home/{key}` | `page`, `perPage=10`, `type`, sizes — **no `genre_id`** | same, with heuristics when `pagination` is absent |
| tvOS hero | `.../minify` plus **genre** `GET /api/v2/contents/genres/{id}` and **live** `.../live/{streamId}/minify` | | |

⚠️ **`/api` prefix:** tvOS paths carry it; React's client does not. Our `APIConfiguration` bakes `/api`
into the base URL, so S2's paths start at `/v2/...`.

Row descriptor (React): `{id, key, name, type: 'collection'|'category'}` — **nothing marks Top-10 or
genre**; both are name-substring conventions. tvOS receives more on the same object: `contentType`,
`loginRequired`, `activePlaylistRequired`, `itemCount`, `items[]`, `pagination`.

Item (React `FeedCollectionItemType`): `tmdbId`, `poster`, `backdrop`, `type` (movie/series/genre/live/
person + plural aliases), `isPlayable`, `watchProgress?`, `streamId?`, `streamLink?`, `name?`,
`originalName?`, `profilePath?`; genre adds `id?`, `description?`.

Hero detail: `MinifyMovieDetails` / `MinifySeriesDetails`. ⚠️ The **movie** variant has **no
`watchProgress`** field (only the series one does), yet the hero's `HeroContentData.watchProgress` is
non-optional — for movies the progress bar comes solely from the cache
(`getWatchProgressFromCache`). Model it as optional and cache-fed.

### Asymmetries to resolve in the S2 spec
tvOS-only: the `/api` prefix · `backdropSize`/`posterSize` (React declares but never sends) · initial
section call with no paging params · genre and live minify endpoints · using the inline `items[]` for
first render then re-fetching each section · `genre_id` on the section-list call but not on the items
call. React-only: `perPage: 50` + `type: undefined` for the two list rows · mount invalidation +
session prefetch · card context menus on every row. Different rules: the section-list next-page
predicate. tvOS also **fabricates** a next-page URL when `pagination` is missing.
