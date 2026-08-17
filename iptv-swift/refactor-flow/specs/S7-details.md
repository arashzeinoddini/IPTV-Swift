# Spec: S7 — Details (movie / series)

> **Numbering settled 2026-08-06:** the slice is **S7**. `S3` was spent on the card menu in the commit
> history (`50f9805`, `8cf6fc8`) before Details started; Favorites + Continue Watching moves to **S12**.
> `MASTER_PLAN.md` §3 updated to match.

> Behavior from React by intent; visual/implementation source from the shipped tvOS Details screen
> (ground rule 4); Figma as the visual target. Research:
> [`../research/details-screen.md`](../research/details-screen.md) — **read it first**, every claim
> there carries a `file:line`. The implementer must not need to open `apps/zebra_webos`.

> ✅ **Ruled on and ready, 2026-08-06.** §2 records the owner's answers; the rest of the spec has been
> rewritten to match them. The governing instruction is **"exactly like React's logic"**.

## 1. Scope

A new `FeatureDetails` target — `DetailsScreen`, `DetailsViewModel`, and the pure decision types that
carry the sensitive logic — plus the content models, `ContentService` and `ProviderSeriesService` in
`ZebraCore`. It replaces `DetailContentViewRefactored` **on the Home path only**: `HomeScreen`'s
`detailDestination` starts returning the new screen. `ContentFeedView` keeps handing Favorites / Genre /
Movies / TV / Person taps to the KMP screen until their own slices land, so
`DetailContentViewRefactored` and `DetailViewModelWrapper` are **not deleted** by this slice.

**Out of scope:** the Player (the slice ends at the hand-off contract in §4.7 — nothing under
`Player/**` changes); the Person screen (Details links to the existing one); Search; the sidebar and
route stack (S11); playback reporting (`submitReport`); the "next episode" hand-off; the 2 s playlist
poll.

**Coordination:** another agent owns `Sources/FeatureHome/**`. This slice needs exactly one line of
`HomeScreen.swift` — the `detailDestination` closure supplied by the host, not the screen — so it should
touch **`SidebarNavigationView.swift:521-523` only** and leave `HomeScreen.swift` alone.

Land it in three commits: **(1)** models + services + the merge, with tests; **(2)** the decision
functions (versions, episode resolution, play button, tabs) with tests; **(3)** the screen and its
wiring.

## 2. Owner rulings, 2026-08-06 — these govern everything below

| # | Ruling | Consequence |
|---|---|---|
| **D1** | **React's rule: the provider gates the episode list.** Only seasons the user's Xtream provider carries are shown; TMDB decorates them | §3.4 |
| **D2** | **React's behaviour as written:** TMDB-only episodes are dropped **silently** — no greyed-out rows | §3.4 rule 4 |
| **D3** | ~~Should Details fetch watch progress?~~ **The question was wrong.** *"The hero on the details page is the same as the hero on Home or Series or Movies — so we do have a progress bar and continue watching."* Confirmed in the code: Details renders the same shared hero, which reads the watch-progress cache itself, and that cache is warmed by a **session-level prefetch** plus a **persisted store** — not by a per-screen request. **Port the prefetch, add no endpoint.** | §3.7, §4.1 |
| **D4** | **Reproduce React's oddities, do not fix them.** All seven (plus the merge-key failure mode) are ported as written and recorded as **KI-43 … KI-50** | §5.6 |
| **D5** | The slice is **S7** | header |

### 2.1 What D3 actually changed in this spec

The first draft had Details issuing `GET /v2/contents/{type}/{tmdbId}/watch-progress` and treating
resume as a per-title fetch. That was drawn from the wrong layer — the Details *screen* issues no such
request, but the hero it renders is `HeroCommonUi`, the **same component Home, Movies and Series
render**, and it resolves progress from the shared cache (`HeroCommonUi.tsx:83-90`). Four things write
that cache — a once-per-session prefetch of the continue-watching row that exists specifically so
"screens that never load the home rows" still work, the IndexedDB-persisted cache, the player's
`updateContinueWatching`, and the player writing the Details store directly on exit. Full trace and the
one genuine gap (a first-ever launch with a cold cache) in research §1.3a.

**So:** no new endpoint; a `ContentStatusResolver` that reads the cache the way React's `CacheManager`
does (§3.7); a `SessionListsPrefetch` in `ZebraCore` mirroring React's (§3.8); and the hero on Details
is the *same* `FocusedItemDetailsView` / `CurrentlyPlayingFocusedItemView` pair S2 already built, not a
Details-specific one (§4.1).

## 3. Data layer (`ZebraCore`)

### 3.1 Models — `Sources/ZebraCore/Models/Content/`

Decode with the T1.2b lenient style throughout: a missing field must never fail a payload, and
`LossyDecodedArray` must be used for every array so one bad episode does not delete a season.

```swift
public enum ContentKind: String, Codable, Sendable { case movie, series }

public struct ContentStatic: Codable, Equatable, Sendable {   // GET …/static
    public let tmdbId: Int
    public let type: ContentKind
    public let title: String
    public let originalTitle: String?
    public let overview: String?
    public let posterPath: String?
    public let backdropPath: String?
    public let voteAverage: Double?          // number OR string — reuse decodeLenientOptionalDouble
    public let voteCount: Int?
    public let genres: [FeedGenre]           // reuse the S2 type
    public let trailers: [String]            // YouTube URLs, inline in this payload
    public let originalLanguage: String?
    public let status: String?
    public let imdbId: String?
    // movie only
    public let releaseDate: String?
    public let year: Int?
    public let runtime: Int?
    // series only
    public let firstAirDate: String?
    public let lastAirDate: String?
    public let numberOfSeasons: Int?
    public let numberOfEpisodes: Int?
    public let networks: [ContentNetwork]
    public let seriesType: String?
}

public struct VersionReport: Codable, Equatable, Sendable {
    public let healthy: Int?                 // 0…100, nil means "unknown" → hide the badge
    public let audios: [String]
    public let codecs: [String]
    public let languages: [String]
    public let subtitles: [String]
    public let videoQualities: [String]
}

/// One copy of this title in one of the user's provider sources.
public struct ContentVersion: Codable, Equatable, Sendable, Identifiable {
    public enum Handle: Equatable, Sendable, Hashable {
        case stream(Int)                     // movie: streamId
        case series(Int)                     // series: seriesId (the provider's id for the show)
    }
    public var id: Handle { handle }
    public let handle: Handle
    public let title: String                 // the provider's own name for this copy
    public let playbackUrl: String?          // movies only; nil for series
    public let isSelected: Bool
    public let report: VersionReport?
    // `isDefault` is in the payload and is read by nothing in either app — do not model it.
}

public struct SeasonEpisode: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(seasonNumber)-\(episodeNumber)" }
    public let seasonNumber: Int
    public let episodeNumber: Int
    public let title: String
    public let tmdbId: String?               // string in the payload, unlike every other tmdbId
    public let duration: String?             // string in the payload
    public let plot: String?
    public let brief: String?
    public let averageVote: Double?
    public let airDate: String?
    public let backdropPath: String?
    // filled by the merge, never by the wire:
    public let streamId: Int?
    public let playbackUrl: String?
}

public struct ContentSeason: Codable, Equatable, Sendable, Identifiable {
    public var id: Int { seasonNumber }
    public let seasonNumber: Int
    public let name: String
    public let episodeCount: Int             // recomputed by the merge, never trusted from the wire
    public let episodes: [SeasonEpisode]
    public let tmdbId: String?
    public let cover: String?
}

public struct WatchProgressDetail: Codable, Equatable, Sendable {
    public let watchId: Int?
    public let current: Double?
    public let duration: Double?
    public let streamId: Int?
    public let seriesId: Int?
    public let season: Int?
    public let episode: Int?
    public let playbackUrl: String?
}

public struct CastMember / CrewMember / SimilarContent   // fields in research §9
```

Provider shapes (`Sources/ZebraCore/Models/Provider/`):

```swift
public struct ProviderSeriesInfo: Decodable, Sendable {
    /// Season number as a *string* key — the provider sends `{"1": [...], "2": [...]}`.
    public let episodes: [String: [ProviderEpisode]]
}

public struct ProviderEpisode: Decodable, Sendable {
    public let id: String                    // stringified stream id
    public let episodeNum: Int               // `episode_num` — USE THIS, not the array index
    public let title: String?
    public let containerExtension: String?
    public let info: Info?
    public struct Info: Decodable, Sendable {
        public let tmdbId: Int?              // `tmdb_id`
        public let releasedate: String?
        public let plot: String?
        public let duration: String?
        public let movieImage: String?       // `movie_image`
        public let rating: Double?
    }
}
```

### 3.2 `ContentService` — `Sources/ZebraCore/Content/ContentService.swift`

`APIConfiguration` bakes `/api` into the base URL, so paths start at `/v2/`. Same shape as
`FeedService`: a protocol, an `APIClientProtocol`-backed struct, a `ContentServiceError` with
`.unsuccessful(message:)`. **No caching or retrying here** — `QueryClient` owns both.

| Method | Request | Notes |
|---|---|---|
| `staticData(tmdbId:kind:)` | `GET /v2/contents/{movies\|series}/{tmdbId}/static` | the one blocking request |
| `versions(tmdbId:kind:)` | `GET /v2/contents/{movies\|series}/{tmdbId}/versions-with-report` | signed-in only |
| `seasons(tmdbId:)` | `GET /v2/contents/series/{tmdbId}/seasons` | **takes `tmdbId` only** — the version's `seriesId` is never sent to our backend, so the TMDB half is identical for every version |
| `castCrew(tmdbId:kind:)` | `GET /v2/contents/{movies\|series}/{tmdbId}/cast-crew` | on tab focus |
| `similar(tmdbId:kind:)` | `GET /v2/contents/{movies\|series}/{tmdbId}/similar` | on tab focus |
| `selectVersion(_:)` | `POST /v2/contents/select-version`, body `{tmdbId, type, streamId?, seriesId?, reset_watch:false}` | returns `{streamId?, seriesId?}` |

**There is no watch-progress request and no `/counts` request** (D3). `versionsCount` is
`versions.count`; watch progress comes from §3.7.

Favourite toggling already exists — reuse `FavoritesService.toggle(_:)`
(`Sources/ZebraCore/Feed/LibraryService.swift:95`), which posts `/v1/favorites/toggle`.

### 3.3 `ProviderSeriesService` — `Sources/ZebraCore/Content/ProviderSeriesService.swift`

The only third-party request in the app.

```
GET {providerUrl}/player_api.php
    ?username={username}&password={password}&action=get_series_info&series_id={seriesId}
```

- Build it with a **second `APIClient`** constructed per call from
  `APIConfiguration(baseURL: providerUrl)` and **no token provider**. Our bearer token must never be
  sent to a host the user typed in — say so in a comment; it is a security requirement, not a style
  preference.
- Trim a trailing `/` from `providerUrl` before composing.
- Credentials come from `SessionStore`'s `UserSelectedPlaylist` (`providerUrl`, `username`, `password`
  — `Sources/ZebraCore/Models/UserSelectedPlaylist.swift:21,48,49`). Treat the playlist as usable only
  when `id`, `providerUrl` and `username` are all non-blank after trimming.
- **Retry: 3 attempts, backoff 1 s → 2 s → 4 s.** A 200 whose `episodes` map is *empty* counts as a
  failure and is retried; the third attempt's result is returned regardless. All three failing →
  `throw ProviderSeriesError.unavailable`, which is a **distinguishable** error, not an empty list
  (that is what makes §5.4's error copy possible — React cannot tell the two apart, and that is Q-3).

### 3.4 `SeasonMerge` — `Sources/ZebraCore/Content/SeasonMerge.swift` — **the heart of the slice**

A pure, `Sendable`, free function. No networking, no state, fully testable.

```swift
public enum SeasonMerge {
    public static func merge(
        tmdb: [ContentSeason],
        provider: ProviderSeriesInfo?,
        credentials: PlaylistCredentials
    ) -> [ContentSeason]
}
```

Under **D1 = React** (the assumed default), the rules, in order:

1. `provider == nil` (no data, or all retries exhausted) → **return `[]`**. Not the TMDB seasons.
2. Season numbers to show = `provider.episodes.keys` parsed as `Int` (drop unparseable keys), **sorted
   ascending**. TMDB seasons the provider does not list are **not shown**.
3. For each such season number, if the provider's episode array is empty → skip the season entirely.
4. Match the TMDB season by `seasonNumber`.
   - **Matched:** for each TMDB episode, look for a provider episode with the same
     `episodeNum`. Found → keep **all TMDB metadata** and overwrite `streamId`, `playbackUrl` (TMDB wins
     on text, the provider wins on playability). Not found → **drop the episode** (D2 default).
     Then append every provider episode whose `episodeNum` matched no TMDB episode, built from provider
     fields with these fallbacks: `title ?? "Episode \(episodeNum)"`, `plot`/`brief` both from
     `info.plot`, `averageVote` from `info.rating ?? 0`, `airDate` from `info.releasedate`,
     `backdropPath` from `info.movie_image`, `tmdbId` from `info.tmdb_id`.
   - **Unmatched** (provider has the season, TMDB does not): build the whole season from provider
     fields; `name = "Season \(n)"`, `cover` = the first episode's `info.movie_image`.
5. Sort each season's episodes by `episodeNumber`; set `episodeCount` to the merged count.
6. Sort seasons by `seasonNumber`.

Playback URL, built at all three sites identically:

```
{providerUrl-without-trailing-slash}/series/{username}/{password}/{streamId}.{containerExtension ?? "mp4"}
```

`streamId = Int(providerEpisode.id)`, and the `.mp4` default is React's — **not** the shipped app's
`"ts"` (research §8.2), which is the outlier.

Non-integer provider `id`: React's `parseInt` yields `NaN` and it builds the literal string
`".../NaN.mp4"` (`useGetSeriesSeasonsVersionsQuery.ts:254`), so the episode stays in the list and
404s on play. Swift's `Int(_:)` returns `nil` instead, and fabricating the text `"NaN"` would be
cargo-culting a JS artefact. **Keep the episode in the list with `streamId == nil` and
`playbackUrl == nil`** — same visible list, same unplayable outcome, no invented URL. One line in §8.

⚠️ **Do not port the shipped app's merge** (`Views/Detail/Handlers/DetailSeriesInfoLoader.swift:200-273`).
It reads the provider's episode number from the **array index** rather than `episode_num` (`:180`) and it
can emit a TMDB id where a stream id belongs (`:239`). Ground rule 4 makes its *UI* our starting point,
not its data layer.

### 3.5 Decision functions — `Sources/FeatureDetails/`, pure and `Equatable`

Same discipline as `CardMenu` / `HeroPresentation`: values, not view code.

**`VersionSelection.resolveDefault(versions:watchProgress:existingSelection:)`** →
`(version: ContentVersion?, isPlayableOverride: Bool?)`. In order:
1. `existingSelection != nil` → return it unchanged, `isPlayableOverride = nil`. *(This is what keeps
   the user's choice across a Player round-trip and across re-renders — do not remove it.)*
2. `versions.isEmpty` → `(nil, isPlayableOverride: false)`. Empty means "no playable copy in the user's
   playlists", and the screen must not offer a Play state.
3. the version whose handle matches watch progress — `.stream(id)` vs `watchProgress.streamId`,
   `.series(id)` vs `watchProgress.seriesId`. *Continue-watching must resume on the version it was
   watched on.*
4. else the version with `isSelected`.
5. else `versions.first`.

**`EpisodeResolution.current(seasons:selectedSeason:selectedEpisode:watchProgress:)`** →
`SeasonEpisode?`:
1. watch progress with `current > 0` and both `season` and `episode` → that season's episode with that
   `episodeNumber`, if it exists.
2. else the season matching `selectedSeason`; no episodes → `nil`.
3. else, inside it: the episode whose **`streamId`** equals `selectedEpisode`, falling back to
   `episodes.first`.
4. else `episodes.first`.

`selectedEpisode` is typed `Int?` and **means a `streamId`, always**. React has three writers with three
different meanings for it (research Q-5) — make it one, and name the property `selectedEpisodeStreamID`
so it cannot drift.

**`PlayAction.resolve(gate:isPlayable:hasVersion:kind:seasonsLoading:watchProgress:episode:selectedSeason:)`**
→ `(label: String, icon: PlayIcon, route: PlayRoute)`. The full ladder and copy is §5.1.

**`DetailsTabs.resolve(kind:isPlayable:hasVersion:isGuest:versionsCount:seasons:seasonsLoading:)`**
→ `[DetailsTab]`. Order and rules in §4.3.

**`PlayerHandoff.make(...)`** → the one struct in §4.7. React builds it at five sites with five
different field sets (research §5.5); build it once.

### 3.5b The resume ladder — `Sources/ZebraCore/Content/ResumeTime.swift`

`resolveResumeTime(kind:tmdbId:streamId:season:episode:fromBeginning:apiWatchProgress:)` → `Double?`:
`fromBeginning` → `0`; else the local watch-progress store if it has a position; else the API/detail
progress, but **movies resume title-scoped** (a position survives a version switch) while **series
resume only when the season *and* episode both match**.

### 3.7 `ContentStatusResolver` — `Sources/ZebraCore/Content/ContentStatusResolver.swift`

The cache read that replaces the endpoint D3 asked about. React's equivalents are
`CacheManager.checkIsPlayableOrIsFavorite` and `getWatchProgressFromCache`; the Swift precedent is
`FeatureHome/CardMenuStatusResolver`, whose doc comment already predicts this slice — *"When S3 and S7
land … this gains a second source rather than being replaced."* Put this one in `ZebraCore`, not a
feature, because Details and the feed screens both need it and a feature may not depend on a feature.

```swift
public struct ContentStatus: Equatable, Sendable {
    public let isFavorite: Bool
    public let isPlayable: Bool?          // nil = "the cache has never heard of this title"
    public let watchProgress: WatchProgress?
}

public enum ContentStatusResolver {
    public static func status(tmdbId: Int, kind: ContentKind, in cache: QueryClient) -> ContentStatus
}
```

Lookup order, exactly React's:
1. **playability + favourite** — scan every `feed-collection-items` entry whose collection key contains
   `favorites`; a hit means favourited and supplies `isPlayable` (defaulting to `true` when the field is
   absent). Then the same scan over keys containing `continue_watching`, which supplies `isPlayable`
   only. No hit in either → `isPlayable == nil`, and the caller falls through to its own defaults.
2. **watch progress** — the per-title entry first (`["watch-progress", kind, tmdbId]`, which only the
   player writes), then the `continue_watching` rows' `item.watchProgress`.

Match with `FeedRowPatch.matches` so "same title" has one definition in the package.

### 3.8 `SessionListsPrefetch` — `Sources/ZebraCore/Query/SessionListsPrefetch.swift`

React's `useSessionListsPrefetch`, ported by intent. Once per session, for authenticated non-guests
only, warm the `continue_watching` and `favorites` feed rows using **the exact key
`HomeQueryKeys.items(collectionKey:perPage:type:genreId:)` produces for a single-page row**
(`perPage: 50`, `type: nil`) so an in-flight screen query de-duplicates with it instead of creating a
second entry. Resolve the row keys from the cached collections entry; if it is not there yet, skip and
retry **once after 5 s**. Errors are swallowed — `QueryClient.prefetch` already does that.

This is what makes the hero's progress bar work on Details when the user arrives from Search, from
More Like This, or from a cold deep link. **Without it, Details is correct only after Home has been
visited** — which is precisely the bug the first draft of this spec mistook for React's design.

Call it once from the app's session bootstrap, next to the existing `HomeEnvironment` wiring. It is not
Details' to own; Details only reads what it warms.

### 3.6 `DetailsViewModel` — `Sources/FeatureDetails/DetailsViewModel.swift`

`@MainActor @Observable final class`, over `ContentService` + `ProviderSeriesService` + `QueryClient` +
`SessionStore`/`AuthGate` + `FavoritesService`.

Input: `tmdbId: Int`, `kind: ContentKind`, and the optional hints `isPlayableHint: Bool?`,
`isFavoriteHint: Bool?` carried by the card tap.

Requests, and when:

- **Phase 1, in parallel on appear:** `staticData` (24 h stale / 24 h gc, no refetch on mount, focus or
  reconnect) and, for signed-in non-guests, `versions` (same options). **No third request** — watch
  progress and playability come from `ContentStatusResolver` (§3.7), read synchronously off the cache.
- **Phase 2, dependent:** for a series with a resolved version handle `.series(seriesId)` and a real
  playlist — `seasons(tmdbId:)` **and** `ProviderSeriesService` in parallel, then `SeasonMerge`. Cache
  the **merged** result under `["details","seasons", tmdbId, seriesId, providerUrl]`, 24 h / 24 h, no
  refetch. Re-runs only when that key changes, i.e. on a version switch or a playlist switch.
- **On tab focus, once each:** `castCrew`, `similar`. Never prefetched.
- **Guests:** no `versions`, no `seasons`, no provider call. `isPlayable = false`.

`isPlayable` / `isFavorite` resolution, in priority order:
1. `ContentStatusResolver.status(...)` — if `isPlayable != nil` the cache knows this title, and both
   flags come from it;
2. the tap's hints;
3. default `isPlayable = true`, `isFavorite = false` — except guests, who get `isPlayable = false`;
4. then **overridden to `false`** if the versions list came back empty (§3.5 rule 2).

`watchProgress` comes from the same resolver and is re-read whenever the screen reappears, which is
what makes the Play button say `Resume …` after a playback round-trip: the player writes the
continue-watching row and the per-title entry on exit, and Details reads them back.

State that survives a Player round-trip: `selectedVersionHandle`, `selectedSeasonNumber`,
`selectedEpisodeStreamID`. Reset them **only when `(tmdbId, kind)` changes**. In SwiftUI that is
automatic if the view model is created per destination — but the resume-after-playback behaviour
depends on it, so pin it with a test.

**Version re-selection** (`select(_ version:)`), in this order: write the local selection (which also
clears `seasons`, resets `selectedSeasonNumber = 1` and `selectedEpisodeStreamID = nil`) → move focus to
Play → fire `POST /v2/contents/select-version` → patch the cached versions array's `isSelected` flags →
show the toast. **React's order and React's silence** (D4 / **KI-48**): the toast fires *before* the
request resolves, and a failure is not surfaced — no rollback, no error toast. Comment the site with
`// KI-48` so the next reader knows it is deliberate.

The cache patch is the one place the port is unavoidably better than React: React writes the patch under
a numeric id while the query reads a string one, so it lands on nothing (**KI-43**). Our `QueryKey`
components are all `String` by construction — that is what makes KI-7 impossible — so the patch simply
works. Patch the same entry the query reads and note in the test why the React-visible symptom (the
version reverting when you come back to the title) does not reproduce.

## 4. The screen — `Sources/FeatureDetails/DetailsScreen.swift`

Start from `DetailContentViewRefactored`, cleaned, on `ZebraDesignSystem`. Do not start from React's
markup: the two screens are already the same screen (research §8.1).

### 4.1 Layout

`ZStack(alignment: .top)`: the reconciled backdrop treatment from S2's `HeroBackdropView` behind, then
a `VStack(alignment: .leading, spacing: Spacing.large)` at `.padding(.leading, 124)`:

- the hero text block at `.padding(.top, 70)`;
- the selected version's title beneath it, `ZebraTypography` body, `textSecondary`, hidden (not
  collapsed) while no version is chosen;
- a two-column `HStack(alignment: .top, spacing: Spacing.xxLarge)`:
  **left** the button column at `width * 0.38`; a 1 pt divider, `white.opacity(0.08)`, `.padding(.vertical, 16)`;
  **right** the panel.

Reuse S2's hero pair verbatim — `FocusedItemDetailsView` for the plain state and
`CurrentlyPlayingFocusedItemView` for the has-progress state, both already reconciled — including the
`.easeInOut(0.25)` value-in-place animation and the `HeroPresentation` equality trick documented at the
top of `Sources/FeatureHome/HeroTextColumn.swift`. **The hero swaps to the progress variant only while
the Play button holds focus** (`showProgress` on focus, off on blur) — that is deliberate design in both
apps: the episode still + progress bar are an answer to "what happens if I press this", so they appear
exactly when the user is about to press it.

### 4.2 The left button column

In order: **Play** (label from §5.1), an inline sub-line when a series is playable but has no episode in
this version (§5.1), **Favorites** (hidden for guests), **Play from Beginning** (only with watch
progress, and not for guests), then the tab buttons. Buttons are the reconciled `FocusableButton`;
count labels sit right-aligned in the row, `textPrimary` → `.black` on focus.

### 4.3 The tabs, and the rule that surprises people

**Tabs switch on focus, not on Enter.** Moving the remote down the left column changes the right panel
as you go. Both apps do this and it is deliberate: on a TV, "look at it" is a cheaper gesture than
"select it", and it makes the right panel a preview rather than a destination. Enter on a tab does
nothing; Right moves into the panel.

Order (`DetailsTabs.resolve`):
1. **Available Versions** — `"{n} version" / "{n} versions"` — only when `isPlayable && hasVersion &&
   !isGuest && versionsCount > 0`.
2. **one per season** — `"Season {n}"` / `"{episodeCount} episodes"`; or, while the seasons are loading,
   **three shimmer pills** with a `0.1 s × index` stagger (series only).
3. **Trailers**, **Cast & Crew**, **More Like This** — always, subtitle empty.

The **default panel** (nothing focused yet) is the Versions list when playable and not a guest, and the
"not available for playback" copy otherwise. `Up` on the first tab returns to that default.

### 4.4 The right panel

Five cases, each a `VerticalFadingList` (200 pt fades top and bottom) with the shipped geometry:

| Panel | Row | Numbers |
|---|---|---|
| Versions | the glass card | `height 132`, `cornerRadius 20`, stroke `lineWidth 3`, focused bg white / idle `surface.opacity(0.45)`; a radio glyph, the title, a health chip (`12×12` dot: red < 33, orange < 66, green ≥ 66, hidden when `healthy == nil`), then quality / audio / subtitle chip groups, each `prefix(3)` with a `+N` overflow chip; movies also get a format chip. `itemHeight 126`, `itemSpacing 24`, scroll-to-centre `.easeInOut(0.3)` |
| Episodes | still + text | still `380×214` → `444×254` focused, `cornerRadius 20`, glow stroke `lineWidth 10` `blur 8` `opacity 0.65`, `.spring(response: 0.3, dampingFraction: 0.7)`; `S{ss}:E{ee}` badge; title (fallback `"Season {s} Episode {e}"`); `brief ?? plot`, 3 lines; air date; `⭐ averageVote` |
| Cast & Crew | circular avatar + text | avatar `184` → `214` focused; name / role, crew role reads `"{job} · {department}"`; Enter → the existing Person screen |
| More Like This | backdrop + text | same `380×214` geometry; title 2 lines, brief 3 lines |
| Trailers | thumbnail + text | same geometry; title + author from YouTube oEmbed, with a per-row shimmer until it lands |

**Padding is React's, bugs included (D4 / KI-45):** the episode badge and the hero's `S… , E…` line use
`n > 10 ? "\(n)" : "0\(n)"`, so season 10 renders `S010`; the Play button uses a real two-digit pad and
renders `S10`. Put both behind one shared helper with the `> 10` comparison and a `// KI-45` comment so
the discrepancy is in one place when the owner sweeps it.

**Trailers** keep React's lazy load — 3 rows, +3 as the list nears its end — and the two-step modal:
a poster with a **Play Trailer** button, and only then the video. Closing restores focus to the Trailers
tab. **`More Like This` navigates with the *current screen's* type**, not the item's own (D4 /
**KI-50.1**) — `// KI-50` at the site.

### 4.5 Loading, error and empty — per region

| Region | Loading | Error | Empty |
|---|---|---|---|
| Whole screen | the shipped whole-page skeleton: hero skeleton (`maxWidth 860`, `.padding(.top, 100)`) + the left-column skeleton (4 pills `260×64` r16, 4 bars `height 90` r14), both `.redacted(.placeholder)` + `.shimmer()`. **Every skeleton bar's height must be derived from the type style that will occupy it**, per S2 §4.6 — the shipped hero skeleton uses a 420×32 bar under 76 pt type and visibly jumps; that is a *layout* fidelity rule the owner already set, and it is not one of the ported bugs | **the skeleton stays up forever** — React's error branch is unreachable because the static payload never arrives, so `contentDetails` stays nil and the shimmer never yields (D4 / **KI-46**). `// KI-46` at the guard | — |
| Version title | none | — | hidden, space held |
| Play button | expressed as a **label**, not a skeleton: `Loading...`, `Loading Seasons...` | — | — |
| Tab list | 3 shimmer pills for the seasons, stagger `0.1 s × index` | — | the season block is simply absent |
| Versions panel | 3 placeholder cards at the real `132` height, **animated `ShimmerBox`** — React's flat `bg-gray-500` is skeleton-animation suppression, which ground rule 3 classifies as a webOS workaround, so this one is restored rather than reproduced (**KI-50.3**) | none — see §3.6 | renders nothing |
| Episodes | covered by the tab shimmer | **none.** A provider outage, exhausted retries, and "the provider does not carry this series" all collapse into zero seasons with no message (D4 / **KI-47**). `// KI-47` where `ProviderSeriesError` is swallowed into `[]` | `"No episodes available for Season {n}."` |
| Cast / Similar / Trailers | 5+5 / 10 / per-row shimmers | silent | `"No trailers available."` / `"No similar content available."`; Cast & Crew's copy is **gated on `data == nil`** so a successful empty response renders nothing at all (D4 / **KI-50.2**) |

Per ground rule 3, every shimmer animates on tvOS: React's hero skeleton carries `no-animate`, which is
a webOS compositing workaround, not a design choice.

### 4.6 Focus

Entry focus is the **Play button**, requested once per `(tmdbId, kind)`, ~50 ms after the content
resolves; while the screen is still a skeleton, focus sits on the skeleton so the remote is never dead.
Follow `skills/focus-playbook.md`; do **not** port the shipped app's eight overlapping
`asyncAfter` timers (research §8.3 lists them: 0.05 / 0.1 / 0.2 / 0.25 / 0.3 / 0.5 s) — one declarative
policy, as S1c and S2 did.

Directional contract inside every right-panel list: `Up` on the first row and `Down` on the last stay
put; `Right` stays put; `Left` returns to the tab that opened the panel. Remember the focused row **per
panel** so returning to a tab restores the row you were on — the shipped app does this and React does
not.

⚠️ **Do not port React's scroll-observing fade mask** (`useMaskedOverflow`). On tvOS that construction
caused **KI-40** — a mask that observes the scroll made the focus engine navigate by itself. Use
`VerticalFadingList`'s existing fades.

Back pops the destination. No custom Back handling; no exit-command interception.

### 4.7 The Player hand-off — the slice boundary

One value, built once, for all four play paths:

```swift
public struct PlayerHandoff: Equatable, Sendable {
    public let videoURL: String
    public let title: String
    public let subtitle: String?          // movie: version title. series: "S{s} · E{e} — “{title}”"
    public let poster: String?
    public let backdrop: String?
    public let kind: ContentKind
    public let tmdbId: Int
    public let streamId: Int?
    public let seriesId: Int?
    public let season: Int?
    public let episode: Int?
    public let episodeName: String?
    public let initialTimeSeconds: Double  // 0 for "from beginning"
}
```

React builds this at five sites with five different field sets and, from an episode row, always passes
`initialTime: 0` so an episode with progress restarts (research §5.5, Q-11). **Build it once, and
reproduce the field sets and the `0` per path** — a single `PlayerHandoff.make(...)` with a `source`
parameter (`.playButton`, `.playFromBeginning`, `.episodeRow`) that decides which fields are populated
and whether the resume time is looked up at all. One function, React's five behaviours, each pinned by
a test. `// KI-*`-free: this one is not a defect list, it is React's shape.

The screen presents the **existing** player exactly as `DetailContentViewRefactored.swift:1136-1151`
does — same type, same parameter list, `startPositionMs = initialTimeSeconds * 1000`. **Nothing under
`Player/**` changes.** The presenting call site lives in the app-target wiring block, not in
`FeatureDetails`, so the package stays free of the player dependency and still compiles on macOS.

### 4.8 Wiring

`SidebarNavigationView.swift:521-523` swaps `DetailContentViewRefactored(collectionItem:)` for the new
screen, taking `tmdbId`, `kind` and the two hints straight off the `FeedItem` — the
`FeedItem → Shared.CollectionContentItem` bridge at `:533-555` is no longer needed on this path and its
ten `nil` fields disappear with it. **Do not edit `HomeScreen.swift`** (another agent owns
`Sources/FeatureHome/**`); the destination is already a closure the host supplies.

## 5. Exact values

### 5.1 Play button

| Condition, top-down | Label | Icon | Action |
|---|---|---|---|
| guest | `Add your first playlist` | plus | → Playlists |
| no active subscription (from `AuthSnapshot.subscriptionActive`, which counts trials) | `Subscribe to watch` | plus | → Subscription |
| not playable | `Manage your playlists` | plus | → Playlists |
| no version resolved yet | `Loading...` | play | none |
| movie, has progress | `Resume ({durationLeft} Left)` | play | play |
| movie | `Play` | play | play |
| series, seasons loading | `Loading Seasons...` | play | none |
| series, has progress | `Resume S{ss} • E{ee} ({durationLeft} Left)` | play | play |
| series, an episode resolved | `Play Season {n}, Episode {m}` | play | play |
| otherwise | `No episodes available` | play | none |

`durationLeft` = `max(0, duration - current)` seconds → `"{h}h {m}m"` when the remainder exceeds
60 minutes, else `"{m}m"`. `ss`/`ee` zero-padded to two digits.

Sub-line, shown only when the title is playable, non-guest, a series, and no episode resolved:
`Episode not available in this version. Choose another version.`

Other copy: favourite `Add to Favorites` / `Remove from Favorites`; version panel headings
`Current Version` and `Other Versions ({n})`; toast `Version switched to: {title}`; not-playable panel
`This content is not available for playback.`; `Play from Beginning`.

**All of it goes through `ZebraCore` localization** (`skills/swift-conventions.md`), keys mirroring
these strings. None of it is inlined in a view.

### 5.2 Timings

provider retry backoff **1 s / 2 s / 4 s**, 3 attempts · entry focus **50 ms** · trailer lazy page **3 + 3** ·
panel switch `.spring(response: 0.4, dampingFraction: 0.8)` · row focus `.spring(response: 0.3,
dampingFraction: 0.7)` · hero value change `.easeInOut(0.25)` · list scroll-to-centre `.easeInOut(0.3)` ·
version toast **4 s** with `checkmark.circle.fill`, top-trailing.

### 5.3 Caching

| Key | staleTime / gcTime | refetch |
|---|---|---|
| `["details","static", kind, tmdbId]` | 24 h / 24 h | none |
| `["details","versions", kind, tmdbId]` | 24 h / 24 h | none |
| `["details","seasons", tmdbId, seriesId, providerUrl]` (**the merged result**) | 24 h / 24 h | none |
| `["details","castCrew", kind, tmdbId]`, `["details","similar", kind, tmdbId]` | `.default` (5 min / 24 h) | on mount |
| `["watch-progress", kind, tmdbId]` | written by the player only; **never fetched** | — |

Use `Int` for every id inside a key. React mixes `String(tmdbId)` and `parseInt(tmdbId)` for the same
title across two queries on the same screen, and that mismatch is what breaks its select-version patch
(research §3.5).

### 5.4 The 24-hour season cache has a consequence worth stating

Because the merged seasons are cached for 24 h with no refetch on mount, **a provider that gains
episodes during the day will not show them until the entry ages out**, including after a return from the
player. Both apps behave this way (the shipped app caches to disk, keyed differently). Keep it — but if
the owner would rather episodes refresh on return from playback, that is one line and belongs in D4.

### 5.5 What is deliberately *not* ported

`hooks/useDetailsNavigation.ts` and `hooks/usePlaybackActions.ts` — ~350 lines implementing a second,
divergent play path that nothing mounts, including a "not playable" modal that is never rendered
(research Q-15). The `/counts` endpoint (`versionsCount` is derivable from the versions array).
`isDefault` on a version (read by nothing). The shipped app's dead files, empty handlers, unread props
and `print` statements (research §8.5).

### 5.6 The bug-parity ledger — **D4: reproduce, do not fix**

| KI | Behaviour to reproduce | Where |
|---|---|---|
| **KI-43** | the select-version cache patch | §3.6 — *cannot* be reproduced: our keys are all-`String`, so the patch lands. Note it, do not fake the bug |
| **KI-44** | `selectedEpisodeStreamID` compares against `streamId`; an episode-number writer silently falls back to `episodes.first` | §3.5 |
| **KI-45** | `> 10` padding → `S010` on the badge and the hero, `S10` on the button | §4.4 |
| **KI-46** | a failed `/static` leaves the skeleton up forever | §4.5 |
| **KI-47** | provider outage, exhausted retries and "not carried" are one silent empty state | §3.3, §4.5 |
| **KI-48** | the version-switch toast fires before the request; failure is silent | §3.6 |
| **KI-49** | an episode-numbering mismatch yields a season with provider-only metadata, no diagnostic | §3.4 |
| **KI-50** | 1) More Like This opens with the screen's type; 2) Cast & Crew's empty copy gated on `data == nil`; 3) *(restored, not reproduced — webOS)* the versions skeleton animates | §4.4, §4.5 |

Each site carries a `// KI-nn` comment and each has a test **named after the KI** asserting the
reproduced behaviour, so a future "fix" fails a test that explains itself. This is ground rule 2 in its
normal form; nothing here crashes or loses data.

## 6. Tests

`Tests/ZebraCoreTests/Content/` and `Tests/FeatureDetailsTests/`. Fixtures under
`Tests/<Target>Tests/Fixtures/Content/` (`.copy`, per the settled convention).

**`SeasonMerge` — the priority target. Every row of §3.4 gets a case:**
1. provider `nil` → `[]` (and *not* the TMDB seasons);
2. season in both → TMDB text preserved, `streamId`/`playbackUrl` filled, `isAvailable` true;
3. episode in TMDB only → absent from the result (D2 default);
4. episode in the provider only → present, `"Episode {n}"` title, `averageVote == 0`;
5. season in the provider only → present, `"Season {n}"`, cover from the first episode;
6. season in TMDB only → absent;
7. provider season with `[]` episodes → season absent;
8. **total key mismatch** (provider numbers episodes 0-based) → the season survives with
   provider-only metadata and the right count — the field failure mode, pinned deliberately;
9. `episodeCount` equals the merged count, not TMDB's;
10. both sorts hold when the provider's keys arrive out of order and as strings (`"10"` before `"2"`);
11. playback URL exact string, including a trailing slash on `providerUrl` and a missing
    `container_extension` → `.mp4`;
12. non-integer provider `id` → the episode survives with `streamId == nil`, `playbackUrl == nil` (§3.4);
13. `episode_num` is read, **not** the array index (the shipped app's bug, `DetailSeriesInfoLoader.swift:180`).

Case 8 is named `testTotalEpisodeNumberMismatchYieldsProviderOnlyMetadata` and carries a `// KI-49`
comment — it is the field failure mode, deliberately pinned rather than fixed.

**`VersionSelection.resolveDefault`** — all five ladder rungs, plus: an existing selection survives a
new versions payload; empty list yields `isPlayableOverride == false`; watch progress beats `isSelected`;
a movie matches on `streamId` and a series on `seriesId` and never crosswise.

**`EpisodeResolution.current`** — all four rungs; `selectedEpisodeStreamID` that matches nothing falls
back to `episodes.first`; watch progress pointing at a season that no longer exists after a version
switch falls through to the selected season.

**`PlayAction.resolve`** — one case per row of §5.1, plus `durationLeft` at 59 / 60 / 61 / 3600 s and
the `S09`/`S10` padding boundary.

**`DetailsTabs.resolve`** — versions tab hidden for guests / when count is 0 / when no version is
resolved; season tabs present, replaced by three shimmer entries while loading, absent for movies; the
three static tabs always last.

**`PlayerHandoff.make`** — each `source` reproduces React's field set: the series play path omits
`streamId`, "from beginning" omits `subtitle`/`backdrop`, the episode row omits `seriesId` and passes
`initialTimeSeconds == 0` **even when that episode has progress** (KI-11 behaviour, pinned).

**`ContentStatusResolver`** (§3.7) — a title on a favorites row reads favourited and playable; a title
on a continue-watching row reads not-favourited but playable and carries its `watchProgress`; a title
in neither yields `isPlayable == nil` so the caller's defaults apply; the per-title `watch-progress`
entry beats the row copy; a live-kind row never matches a movie with the same numeric id.

**`SessionListsPrefetch`** (§3.8) — warms exactly the keys the single-page row query uses (assert key
equality against `HomeQueryKeys.items`, not a hand-built array); does nothing for guests; skips quietly
when the collections entry is absent and retries once; never throws.

**`ProviderSeriesService`** — 3 attempts on transport failure; a 200 with an empty `episodes` map
triggers a retry and the third result is returned as-is; exhaustion throws `.unavailable`, distinct from
"decoded, empty"; the request carries **no `Authorization` header** (assert it explicitly — this is the
security-relevant one); a trailing slash on `providerUrl` does not double.

**Model decoding** — `voteAverage` as number *and* string; `SeasonEpisode.tmdbId` as a string;
one undecodable episode does not delete its season (`LossyDecodedArray`); a missing `report` decodes to
`nil` rather than throwing.

**`DetailsViewModel`** — guests make no versions/seasons/provider request; empty versions flips
`isPlayable` false; a version switch clears seasons and re-keys the seasons query; the selection
survives a simulated Player round-trip; a failed `selectVersion` rolls back.

## 7. Acceptance (owner, on the real app)

Every item carries a Persian "where to look" hint, per the standing rule.

- [ ] یک **فیلم** را از Home باز کنید. اسکلت لود باید دقیقاً همان‌جایی باشد که بعداً متن می‌آید — وقتی
      اطلاعات می‌رسد هیچ چیزی نباید بپرد. *(صفحهٔ جزئیات، لحظهٔ اول باز شدن)*
- [ ] فوکوس اول روی دکمهٔ **Play** بنشیند، بدون مکث محسوس. *(دکمهٔ بزرگ بالای ستون چپ)*
- [ ] در ستون چپ با ریموت پایین بروید: پنل سمت راست باید **با حرکت فوکوس** عوض شود، نه با زدن OK.
- [ ] یک **سریال** با چند نسخه باز کنید. لیست فصل‌ها باید فقط فصل‌هایی را نشان دهد که در پلی‌لیست خودتان
      واقعاً وجود دارد. *(دکمه‌های «Season …» در ستون چپ)*
- [ ] نسخه را عوض کنید: فصل‌ها باید دوباره لود شوند (سه نوار شیمر)، توست «Version switched to: …» بیاید،
      و فوکوس روی Play برگردد. *(پنل راست → Available Versions)*
- [ ] یک قسمت را پخش کنید، وسطش بیرون بیایید و برگردید: دکمه باید `Resume S… • E… (… Left)` بگوید و
      همان نسخه انتخاب‌شده باقی مانده باشد.
- [ ] از **Search** یا از «More Like This» وارد جزئیات فیلمی شوید که قبلاً نیمه‌کاره دیده‌اید (بدون رفتن
      به Home): نوار پیشرفت و «Resume …» باید همان‌جا هم باشد. *(همان هیروی بالای صفحه، مثل Home)*
- [ ] سریالی را باز کنید که پلی‌لیست شما ندارد: طبق رفتار فعلی وب، صفحه فقط بدون فصل می‌ماند و پیامی
      نمی‌دهد — این **عمداً** همان‌طور مانده (KI-47). فقط تأیید کنید که چیزی نمی‌شکند.
- [ ] فصل ۱۰ (اگر سریالی دارید) روی نشان قسمت `S010` نوشته می‌شود ولی روی دکمهٔ Play `S10` — این هم
      عمداً مثل وب مانده (KI-45).
- [ ] تب Trailers: اولین ۳ تریلر بیاید، با پایین رفتن ۳ تای بعدی اضافه شود؛ OK → پوستر + دکمهٔ
      «Play Trailer»، و بعد از بستن فوکوس به تب Trailers برگردد.
- [ ] تب Cast & Crew → OK روی یک نفر → صفحهٔ شخص باز شود؛ با Back برگردید و فوکوس روی همان نفر باشد.
- [ ] Favorite را بزنید: بلافاصله عوض شود؛ اگر شبکه قطع باشد باید برگردد به حالت قبل.
- [ ] با حساب **مهمان** وارد شوید: دکمه باید `Add your first playlist` باشد، دکمهٔ Favorite اصلاً
      نباشد، و هیچ لیست نسخه‌ای نیاید.

## 8. Deviations log

*(what differed from spec and why — reviewed by the planner before ticking MASTER_PLAN)*

Known-in-advance departures from React, all deliberate: the provider-URL `NaN` guard and the `.mp4`
default (§3.4); the distinguishable `ProviderSeriesError.unavailable` (§3.3). **D4 overturned two of the
pre-declared ones** — there is no real error state with Retry and no version-switch rollback; both are
reproduced as KI-46 and KI-48 instead.

### Filled in by the implementer, 2026-08-06 (commits `25544d2`, `1b1a7f2`, `a70a6c1`)

**D-1 — The hero moved to a new target, `ZebraHero`.** §4.1 says "reuse S2's hero pair verbatim", and
§1 says to touch only one line outside `FeatureDetails`. Those two cannot both hold: the hero lives in
`Sources/FeatureHome/**` and a feature may not depend on a feature (`SWIFT_ARCHITECTURE`). Rather than
copy it — which is what the ground rules exist to prevent — `HeroPresentation`, `HeroMetrics`,
`HeroTextColumn`, `HeroBackdropView` and `FeedImageURL` moved down a layer into a new `ZebraHero` target
that both features depend on. Nothing Home-shaped moved: `HomeHeroView`, `HeroMode`, `HeroLoadingState`
and `resolveHeroBackdropSource` are still `FeatureHome`'s. The cost to `FeatureHome` is five `git mv`s
and one `import` in each of four files; four test files gained the same import. **`FeatureHome`'s owner
should know this happened.**

**D-2 — `HeroPresentation` gained a Details initializer** (`HeroPresentationDetails.swift`), building the
same value from a `ContentStatic` + `WatchProgress` instead of a `FeedItem` + `MinifyContentDetails`. The
`showProgress` state re-fills the **existing four slots** — meta ← `S02 , E01`, genres ← episode name,
overview ← episode overview — rather than adding any, so the two states are the same height and the swap
animates in place under the column's one `.easeInOut(0.25)` driver.

**D-3 — Strings are a `DetailsStrings` enum, not a localization layer.** §5.1 asks for "`ZebraCore`
localization". There is none in the package — no `Localizable.strings`, no lookup helper — and every
screen already landed (`HomeErrorView`, `FavoritesScreen`, the auth wizard) keeps its copy in `static
let`s. One file, nothing inlined in a view; when the localization layer lands, this is the one file that
changes.

**D-4 — `SessionListsPrefetch` takes its key builder as a closure.** §3.8 puts it in `ZebraCore` *and*
has it call `HomeQueryKeys.items`, which `ZebraCore` cannot reach. The builder is injected, and the test
that matters lives in `FeatureHomeTests` where it can assert key equality against the real
`HomeQueryKeys.items`. It is mounted from `FeedGraph.restoreCacheIfNeeded()`, i.e. once per session
after the disk restore, which is the moment §3.8 describes.

**D-5 — `FadingScrollList` drops the shipped list's scroll observation.** §4.6 says to use
`VerticalFadingList`'s existing fades. The shipped list computes its *top* fade from a live `scrollTop`
preference — which is the exact construction behind **KI-40**. Both fades are static here. The cost is a
fade over the first row at rest; the alternative cost is a screen that navigates by itself.

**D-6 — The swap covers every `FeatureHome` path, not Home alone.** §1 scoped it to Home because Movies,
Series, Genre and Favorites were `ContentFeedView`'s when the spec was written. They are all `HomeScreen`
now and all hand `detailDestination` a `FeedItem`, so scoping the swap would have left two Details
screens in the app and an acceptance test that depended on which tab a title was opened from.
`ContentFeedView` still serves Person and Search, so nothing is deleted.

**D-7 — The app-target host lives inside `SidebarNavigationView.swift`.** Ground rule 8 forbids
hand-editing `project.pbxproj`, and this project has no file-system-synchronised groups, so a new
app-target file cannot compile without one.

**D-8 — §6 asks for a test named "a failed `selectVersion` rolls back".** That contradicts §3.6 and the
KI-48 ledger entry, which both say the failure is silent and nothing is rolled back. The ledger won:
`testKI48AFailedVersionSwitchIsSilentAndIsNotRolledBack`. Favourites *do* roll back — React rolls those
back too (`DetailsActionButtons.tsx:344-346`), and §5.1's acceptance list asks for it.

**D-9 — Trailer playback stops at the hand-off.** §4.4's two-step modal is built (poster + **Play
Trailer**, focus restored to the Trailers tab on close), and pressing Play Trailer hands the URL to the
same `VLCPlayerWrapperView` the shipped screen uses. Whether VLC can resolve a bare YouTube watch URL is
the player's business and outside this slice; the shipped screen has the identical arrangement.

### The on-device pass, 2026-08-06 (commit `ac674f9`)

Five reports from the owner. Four were straightforward; one needs a decision.

| # | Report | What it was |
|---|---|---|
| **O-1** | *"the right column … is stretched all the way up and has gone into the hero's territory"* | the board pass had put the hero text **inside** the left column. React puts the hero and the version title in a block of their own with the two columns below (`Details.screen.tsx:81-97`). Reverted |
| **O-3** | focus must lock one row from the end | `ColumnFocusStop` — `PosterRowFocusStop` transposed. Reserves derived from the gradients (gutter + half the fade), a minimal move both ways, no `ScrollView` and no `scrollTo`: a plain stack under `.offset(y:)` and a mask that both fades and bounds it. `ColumnFade` carries `PosterRowFade`'s rule as well, so the first row is not dimmed at rest nor the last at the end |
| **O-4** | Play must be left-aligned | React's button is `flex items-center space-x-2` with a `justify-between` span for the count (`DetailsTabs.tsx:55-58`); our `ButtonLabel` centres, so the label is built in the column |
| **O-5** | the version card's fill must not spill past its frame | it was **tvOS's own** focus effect on a `.plain` button — a plate slightly larger than the label, over ours. `.focusEffectDisabled()` on the card and on the four media rows, where the same plate is the likeliest source of the previous round's *"turns everything white"* |

**O-2 — ⚠️ OPEN, and the one thing on this screen where React and the owner disagree.**

The owner: *"on the focused items in that same left section a white background appears that shouldn't."*
React: **every** row in that column focuses to `bg-white text-black border-white scale-smooth shadow-lg`
— `components/ui/button.tsx:120-124` (`default`) and `:127-131` (`ghost`), and React uses that one
`Button` for the three pinned buttons (`DetailsActionButtons.tsx:362,388,405`) *and* for every tab row
(`DetailsTabs.tsx:48-58`). There is no other focused style on those rows anywhere in the web app.

Per the standing ruling — React is the source of truth for what is on the screen — **the fill stays**,
and everything around it that was *not* React was removed instead:

* the 2 pt capsule overhang, borrowed from `AnchoredMenu` (whose 15 pt overhang is that component's
  design, as the owner's O-5 note says, and not a house rule);
* the second, non-scaling dark plate behind Play, which the board asked for and which left a dark ring
  around the white pill when the button scaled to 1.05;
* the dimming of an inert Play button;
* the **missing** active-tab state — React draws the row whose panel is showing as `variant="default"`,
  a dark plate at rest (`DetailsTabs.tsx:50`). Without it every row looked identical and white was the
  only thing distinguishing any of them, which may be the whole of what the owner reacted to.

The bespoke row style is gone; every row is now `FocusableButton`, which is the same consolidation React
already has. **If the white is still wrong after that, it is a deliberate change to React** and belongs
in `KNOWN_ISSUES.md` as a declared deviation rather than in a view. `DetailsActionColumn.focusIsWhite`
carries the trace so the next reader does not have to re-derive it.

### The React-truth pass, 2026-08-06 (commit `5d5ca8b`) — **this supersedes the design pass below**

Owner ruling: *"React is the source of truth. The content it shows is what must be shown — not the Figma
design, because there are many things drawn in Figma that we don't support yet."* The board stays the
reference for **how** a thing looks once React says it is there; it is not the authority on **what** is
there. Everything the previous pass took from the board alone was revisited.

**Four behaviours, each traced:**

| # | Behaviour | React |
|---|---|---|
| **R-1** | `Current Version` takes no focus | `useFocusable({ focusKey, focusable: !isActive })` — `VersionCardItem.tsx:69`; the active card is the only one with `isActive: true` — `Versions.tsx:174`. Enter and click are guarded on `!isActive` — `VersionCardItem.tsx:85-95` |
| **R-2** | Only the `Other Versions` cards scroll | the current card is rendered *above* the scroll container — `Versions.tsx:167-181` vs `<div ref={scrollRef} … overflow-y-auto>` at `:194`; its own `onFocus` comment says *"Active card is outside scrollable area, no scroll needed"* (`:178-180`) |
| **R-3** | Fixed head, scrolling tail | `DetailsActionButtons` is a plain `<div className="space-y-2 mb-2">` (`:359`); `DetailsTabs` is `flex-1 min-h-0 overflow-y-auto` under `maskClassName` (`DetailsTabs.tsx:196`); siblings in a flex column at `Details.screen.tsx:89-97` |
| **R-4** | Focus is a halo + growth, not a fill | episode still: `transform: scale(1.15)`, `0.2s`, plus `box-shadow: inset 0 0 1.25rem 0.125rem rgba(255,255,255,0.7)` — `EpisodesList.tsx:121-133`; cast avatar: `scale-125 shadow-inner` — `CastCrew.tsx:205-206` |

R-3's mask is React's `useMaskedOverflow`, computed from a live `scrollTop`. **Not ported** — that is
the construction behind KI-40. The fades are static, sized at half a row on top and a full row at the
bottom. R-4 is `FocusGlow` (a centred stroke, blurred, clipped — the same shape as an inset box-shadow)
plus `PosterCard`'s reserved-footprint growth, so rows do not shuffle as focus moves.

**Reverted from the board pass, because React does not have them:** the `Some audio or subtitles may be
different.` caption; the `Stream Quality` label; `3 video` / `5 video` on the static tabs (React sets
`subtitle: ""` at `DetailsTabs.tsx:134-153`); the two-line `Server switched to:` toast (`Versions.tsx:132`
is one line and says `Version`); the vertical rules between chip groups; a boxed `+N` (`:47-50` is bare
text); and the `Default` chip for an empty group (React omits the group — `:381,391,404`).

**Restored, because React has them and the board dropped them:** the count in `Other Versions (n)`
(`Versions.tsx:188-189`); the 4 px rounded rule between the current card and that heading (`:184`);
`10 episodes` plural (`DetailsTabs.tsx:106` — always plural, even at one); and React's casing throughout
(`Add to Favorites`, `Play from Beginning`, `Choose another version`).

**The board still governs the look** of what survived: the two floating columns, the wide Play capsule,
the light capsule on a focused row, the solid-white focused version card, the health pill.

**One number changed for correctness, not taste:** the health thresholds are React's `< 33` / `< 66`
(`VersionCardItem.tsx:364-368`), where the shipped tvOS card uses `<= 33` / `<= 66`.

### The design pass, 2026-08-06 (commit `5032a98`) — **the design supersedes §4.1–§4.4**

The owner rejected the first layout on device (*"it bears no resemblance to the UI"*) and sent two
screenshots. Where those disagree with this spec, **the screenshots win**. What changed:

| # | Spec said | The design says |
|---|---|---|
| **L-1** | hero text block full width, a two-column `HStack` **beneath** it | the hero text block is the **top of the left column**; the two columns run side by side from the top |
| **L-2** | a 1 pt divider between the columns | **no divider, no card, no box** — both columns float on the backdrop |
| **L-3** | left column then "the tab buttons" | Play capsule → caption → **Favorites, Play From Beginning**, then the tabs. The first two carry a leading glyph and no count; the tabs carry a count and no glyph |
| **L-4** | static tabs have empty subtitles (§4.3) | **Trailers and More Like This carry counts** (`3 video`, `5 video`); Cast & Crew still does not |
| **L-5** | `"{n} episodes"`, `Other Versions ({n})`, `Version switched to: …`, `Add to Favorites`, `Choose another version` | `10 episode` (singular, beside `8 versions` plural), `Other Versions`, a two-line `Server switched to:` toast, `Add To Favorites`, lower-case `choose another version` |
| **L-6** | version card: title, health chip, chip groups | plus **`Stream Quality`** before the pill on the *current* card only, hairline dividers between groups, and `+N` drawn as a chip rather than bare text |
| **L-7** | — | the right panel carries a **small grey heading** |

**Numbers taken from the shipped screen or the scale, not invented:** left column `screenWidth × 0.38`
(`DetailContentViewRefactored.swift:831`), leading 124 / top 70 (`:545,552`), column gap
`Spacing.xxLarge`, action row 74 pt and its 2 pt capsule overhang (`AnchoredMenuMetrics.standard`),
capsule height `ZebraLayout.controlHeight`, card 132 / radius 20 (`DetailInfoGlassyView.swift:124-131`),
trailing inset `ZebraLayout.tvSafeAreaHorizontalInset`.

**Numbers I had to guess — the owner should sweep these in one pass:** the unfocused capsule and card
fill (`surface` @ 0.45, from the shipped card, but the design's capsule may be darker or lighter); the
focused action row's capsule opacity (0.9 — the design's is translucent, the menu's is solid); the
dimming of an inert Play button (0.55); the row label inset (`Spacing.large`); the chip fill (10 %); the
group divider (1 × 28 at 50 %); and the skeleton's two placeholder widths (version line 0.5 of the
column, caption 0.66).

**Two things the design shows that the payload does not carry.** The meta line ends `TV-MA`, a content
rating; `/static` has no certification field in `content.types.ts`, so that segment is still the
uppercased original language (`EN`). And the design's meta reads `2 Season (12 Episodes)` — singular
`Season` at 2 — where `HeroPresentation.seasonsText` pluralises; that function is **shared with Home**,
so it was left alone rather than changed under another screen.

**One open behaviour question, not decided here.** §4.1 and ruling **D3** have the hero swap to the
progress variant while Play holds focus. The design shows a focused, resuming Play button above the
**plain** meta line — no bar. The swap was kept, because D3 is an explicit owner ruling and this round
was scoped to layout; if the design is right, it is one argument at `DetailsScreen.heroPresentation`.

**D-10 — Not built, and deliberately left:** the per-row `+3` trailer window is driven by `onAppear`
rather than an intersection observer (same effect, no geometry reading); `More Like This` pushes a nested
Details rather than routing through the shell's stack, because the shell's stack is S11's; and the
version card's rotated "glass shine" (research Q-13) has no `.glassEffect` equivalent and is not
reproduced.
