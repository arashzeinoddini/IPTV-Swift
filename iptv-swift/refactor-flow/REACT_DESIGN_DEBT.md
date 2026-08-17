# React design debt — what to fix in `apps/zebra_webos` later

Written 2026-08-04 while building the Swift `ZebraDesignSystem`. The React app has **no design-token
layer**: no semantic color names, no custom spacing/radius/typography scales, and dozens of one-off
literals inlined in components. The Swift port consolidates them (task T1.4b); this file is the
to-do list for doing the same on the web side, so the two apps converge instead of drifting.

Nothing here is urgent or user-visible on its own. Every item is a *maintainability* fix plus a small
visual normalization. All `file:line` references were accurate at webOS `master` = `9ab4a80`.

Related: [`KNOWN_ISSUES.md`](./KNOWN_ISSUES.md) tracks *behavioral* bugs; this file is visual/structural only.

---

## 1. Near-duplicate colors (the main problem)

Ten distinct hex literals are visually indistinguishable from a value that already exists in the
Tailwind `gray` scale. Every pair below differs by ≤ 17/255 per channel — invisible on a TV panel at
viewing distance, but it means a color change requires hunting through components instead of editing
one token.

| Literal in use | Sites | Canonical value | Δ per channel | Swift name after consolidation |
|---|---|---|---|---|
| `#808080` | **16** (`text-[#808080]`) | see §1a — **the web's own value, not ours** | — | `textSecondary` = `#E0E0E0` |
| `#4d4d4d` / `#4D4D4D` | 4 (`button.tsx:121,124`) | `gray700 #4f4f4f` | 2 | `controlFill` → `gray700` |
| `#333` | 1 | `gray800 #343434` | 1 | `gray800` |
| `#3A3A3C` | 1 (`PlanCardItem.tsx:237`) | `gray800 #343434` | 6 / 8 | `controlFillDisabled` → `gray800` |
| `#2a2a2e` | 1 (shimmer mid-stop) | see §1a — the shipped surface is `#1E1E1E` | — | `surface` = `#1E1E1E` |
| `#1a1a1e` | 2 (shimmer end-stops) | `gray900 #1f1f1f` | 5 / 1 | `gray900` |
| `#1a1a1a` | 1 | `gray900 #1f1f1f` | 5 | `gray900` |
| `#5a5a5a` | 1 | `gray600 #6b6b6b` | **17** | `gray600` |
| `#606060` | 1 | `gray600 #6b6b6b` | 11 | `gray600` |
| `#b0b0b0` | 1 | `gray400 #a6a6a6` | 10 | `gray400` |

Two more that are *not* merged, deliberately:

- `#121212` (`.bg-default`, `index.css:43`) stays its own token — it is the app background and the one
  neutral that must not drift.
- `#242424` (`:root { background-color }`, `index.css:35`) is **dead**: `.bg-default` on the shell
  overrides it. Delete the rule.

**Suggested fix on the web side:** define these as CSS custom properties or Tailwind semantic colors
(`--color-bg`, `--color-surface`, `--color-text-secondary`, `--color-control`, …) and replace the
arbitrary-value classes. The 16 `text-[#808080]` sites are the highest-value single change.

### 1a. Where the web should adopt the tvOS values (added by T1.5f, 2026-08-05)

T1.4b assumed React was normative and merged its literals onto the gray scale. **Ground rule 4 later
made the shipped tvOS app the visual source of truth** (measurement showed Figma matches the tvOS app
almost pixel-for-pixel — React is the visual outlier). So two of the rows above are no longer "React
literal → Swift scale member": they are *web debt*, where the web should move to the tvOS value.

| Web value | Sites | tvOS value the web should adopt | Evidence |
|---|---|---|---|
| `text-[#808080]` | **16** | **`#E0E0E0`** — the KMP palette's `onSurfaceVariant` | `ZebraIPTVExtensions.swift:148`, `ColorPalette.kt:161` |
| `#2A2A2C` card surface | — | **`#1E1E1E`** — the KMP `surface` | `ColorPalette.kt:134` |
| shimmer: dark 3-stop gradient, **4 s** linear, translating horizontally | ~30 | **white shine** (0.82 / 0.9 / 0.82) masked over `surface @ 0.3`, **1 s** `ease-in-out`, endpoints travelling diagonally | `ShimmerEffect.swift:6-32,94-101`, `ShimmerContentCard.swift:8-9` |
| `object-contain` on every poster (letterboxes) | 16 | **crop to fill** — the artwork is poster-shaped, so the bars are the bug | `CachedImageView.swift:17` |
| poster `opacity`/scrim on unfocused cards (`gray700 @ 0.3`) | 4 | **no resting scrim** — full brightness at rest; focus is signalled by growth + halo | `ContentCardView` / `FocusableCardButtonStyle.swift` |
| modal backdrop `black @ 0.8` | 11 | **plain blur at 0.7** — the screen behind stays legible | `AnimatedModalView.swift:29-32` |
| card surface r32 / 1 pt white @ 0.2 / `shadow-lg` | 25 | **r24 / 2 pt white @ 0.3 / black @ 0.5 r30 y15** | `ErrorModalView.swift:79-87` |
| text field r8, `gray800 @ 0.5` fill, `gray600` 1 pt | — | **r12, white @ 0.07 fill, white @ 0.2 at 1.5 pt, 66 pt tall, 25 pt medium** | `CustomTextField.swift:120-142` |
| button pad 32/16, type 14 / 18 / 20 | 49 | **pad 24/18, one 28 pt semibold ramp** | `CustomButton.swift:110-126,345-351` |
| row 456 tall / gap 32 / title 30 bold `gray300` | — | **500 tall (45 pt title band) / gap 40 / 31 bold white @ 0.6** | `FeedSectionRowView.swift:113-127,189-190` |
| sidebar 256 / 96 | — | **350 / 70** | `SidebarNavigationView.swift:25-26` |

Two things the web should also grow, which it has no counterpart for at all: **card focus as frame
growth** (the shipped cards resize, they do not scale — 240×360 → 320×452 and friends) and the
**permanent white @ 0.1 card outline** that thickens to 4 pt on focus.

## 2. Missing semantic layer

`tailwind.config.js` extends **only** `colors.gray`. There is no `background`, `surface`, `primary`,
`accent`, `muted`, `border`, `destructive`, or `ring` token, so every component re-decides its own
semantics. Consequences found:

- `placeholder:text-muted-foreground` (`ui/input.tsx:263`) references a color that was **never
  defined** — a silent no-op. Either define the token or delete the class.
- The focus treatment (white fill + black text + `shadow-lg`) is re-spelled in every component
  instead of being one utility. Six components repeat it; the Swift side has it once in
  `ZebraFocus` + one modifier.
- The inset focus glow is a **copy-pasted inline style** in four files
  (`FeedGridItem.tsx:465`, `FeedLiveItem.tsx:398`, `FeedGenreItem.tsx:220`, `FeedPersonItem.tsx:209`):
  `inset 0 0 1.25rem 0.125rem rgba(255,255,255,0.7), inset 0 0 0 0 rgba(255,255,255,0.9)`.
  The **second layer is a zero-size no-op** — dead code in all four copies. Extract one component.

## 3. Inconsistent focus behavior across sibling components

These look like oversights rather than design decisions, and they make the feed feel uneven:

| Component | Scale | Transition |
|---|---|---|
| Portrait card (`FeedGridItem`) | 1.16 | `transform 0.1s ease-in-out` |
| Person card (`FeedPersonItem`) | 1.16 | `transform 0.1s ease-in-out`, but the glow appears with **no fade** |
| Live card (`FeedLiveItem`) | 1.1 | **no transition at all** — the scale snaps instantly |
| Genre card (`FeedGenreItem`) | 1.1 | 150 ms `cubic-bezier(0.4,0,0.2,1)` |

Pick one scale per card shape and one duration, then use them everywhere.

⚠️ **Updated 2026-08-05 (T1.5f).** The Swift port *used* to reproduce this inconsistency on purpose.
It no longer does: under ground rule 4 the shipped tvOS card is the source, and it treats all four
shapes **identically** — no scale at all, a frame that grows on
`spring(response: 0.3, dampingFraction: 0.7)`, and one halo animated by that same spring
(`FocusableCardButtonStyle.swift:85-151`). So the whole table above is now web-only debt, including
both oddities: the live card's untransitioned snap and the person card's unfading glow. The two apps
are *deliberately* different here until the web adopts the shipped model.

## 4. `scale-smooth` never scales anything

`.scale-smooth` (`index.css:103-106`) is
`transform: translateZ(0) scale(var(--tw-scale-x,1), var(--tw-scale-y,1))`, and **no `scale-N` class
sets those variables** on buttons. So every focused button in `ui/button.tsx` intends to grow and
silently does not — it only inverts to white. The sidebar item works only because it *also* has
`scale-110`. Either add a scale class to buttons or drop `scale-smooth` from them; right now the code
says one thing and does another.

✅ **Resolved on the tvOS side, 2026-08-05 (T1.5f) — the web should close it the same way.** T1.5a
pinned `scale == 1.0` in Swift to reproduce this bug for parity. Ground rule 4 overturned that: the
shipped button scales to **1.05** and casts **black @ 0.3, r15, y5**, eased over **0.2 s**
(`CustomButton.swift:304-311`). So the intent `scale-smooth` expresses is correct and the web is
simply missing the class — **add `scale-[1.05]`** (plus the shadow) to `ui/button.tsx`'s focus state
rather than dropping `scale-smooth`. The shipped button also goes **bold** on focus, which the web
does not do at all.

## 5. Arbitrary sizes that should snap to a scale

Radii in use: `rounded-3xl` (24) 28×, `rounded-full` 26×, `rounded-xl` (12) 6×, `rounded-2xl` (16) 4×,
`rounded-lg` (8) 3× — plus these one-offs:

| Arbitrary | px | Nearest scale value |
|---|---|---|
| `rounded-[10px]` | 10 | 12 (`rounded-xl`) |
| `rounded-[1.3rem]` | 20.8 | 20 |
| `rounded-[20px]` | 20 | 20 |
| `rounded-[2rem]` | 32 | 32 (add to the scale — the base `ui/card.tsx` uses it) |
| `rounded-[2.5rem]` | 40 | 40 (add — plan cards) |
| `rounded-[3.5rem]` / `[7rem]` | 56 / 112 | layout-specific, leave alone |

Font sizes: the app uses Tailwind defaults plus `text-[2.375rem]` (38), `text-[3rem]` (48),
`text-[3.4rem]` (**54.4**), `text-[3.5rem]` (56), `text-[4.75rem]` (76). `54.4` and `56` are the same
size to the eye — collapse to 56. Line heights `leading-[1.875rem]` (30), `leading-[4.125rem]` (66),
`leading-[6rem]` (96) should become named styles.

The Swift side now has `CornerRadius` with 32 and 40 members and a fixed typography ramp; adding the
same two radii to Tailwind's `borderRadius` would let the web drop all six arbitrary radius classes.

## 6. Config declarations that do nothing

| Item | Where | Why it's dead |
|---|---|---|
| `animation.shimmer` = `shimmer 2s infinite linear` | `tailwind.config.js:44` | `.bg-shimmer` in `index.css:69` re-declares `4s`; the CSS class wins. Effective shimmer is **4s** — the config lies. Note (T1.5f): **neither** number is the design value; the shipped tvOS shimmer is **1 s `ease-in-out`** — see §1a. |
| `backgroundImage.shimmer` | `tailwind.config.js:36` | duplicate of the `.bg-shimmer` gradient in CSS, unused |
| `@keyframes slide-in-right` / `slide-out-right` | `App.css:5-25` | no `animation` utility references either |
| `gray.50` `#f7f7f7` | `tailwind.config.js:7` | never used in any component |
| `--scrollbar-width` / `--scrollbar-height` | `index.css:238,318` | verify these are still read; they look like leftovers |

## 7. Root text color vs component usage

`:root { color: rgba(255,255,255,0.87) }` (`index.css:34`) sets 87%-opacity white as the default text
color, but components almost always pass `text-white` (100%). So the root value only affects text that
forgot a color class — i.e. it hides inconsistencies rather than defining a rule. Decide on one:
either make 87% the real body color and remove the redundant `text-white` classes, or set the root to
pure white. The Swift port uses **pure white** (`textPrimary`), matching what components actually
render.

## 8. Two sources of truth for platform metrics

`Sidebar.tsx:88-92` and `App.tsx:197` each hard-code the sidebar width and the matching content inset,
with an Android-specific variant (`w-20`/`w-24` and `pl-24`/`pl-28`). If one changes and the other does
not, the layout breaks silently. Make the inset derive from the width.

---

## Suggested order if/when we do the web pass

1. §1 — add semantic color tokens, replace the 10 near-duplicate literals (biggest win, lowest risk).
2. §2 — extract the focus treatment + glow into one component; delete the no-op second shadow layer
   and the undefined `muted-foreground` class.
3. §4 — resolve the `scale-smooth` contradiction. **Already decided** by T1.5f: buttons scale to
   1.05 with a shadow and go bold. The web change is additive.
4. §1a — adopt the tvOS values. Highest-visibility items first: the 16 `#808080` text sites, the
   resting card scrim, and `object-contain` on posters.
4. §3 — unify card focus scale/duration; this is the only item with a visible behavioral effect, so
   decide it deliberately and mirror it in `ZebraFocus.swift` at the same time.
5. §5, §6, §7, §8 — cleanup, any time.
