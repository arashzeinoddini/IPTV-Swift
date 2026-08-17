# Research digest — shipped tvOS UI vs ZebraDesignSystem (feeds T1.5f)

Captured 2026-08-04 by a read-only audit of `appleApp-tvOS/**` (excl. `Player/**`) against
`Packages/ZebraKit/Sources/ZebraDesignSystem/**`. Under ground rule 4, the **shipped values win**.
APP = `appleApp-tvOS`, DS = the package.

## Verdicts per component

| DS component | Shipped counterpart | Verdict |
|---|---|---|
| `FocusableButton` | `APP/Components/Common/CustomButton.swift` (~49 uses) | **REPLACE** metrics + behavior |
| `ZebraTextField` | `APP/Components/Common/CustomTextField.swift` | structure ALIGNED (was ported from it); **REPLACE** surface metrics |
| `ZebraCard` | inlined modal-card pattern (`ErrorModalView.swift:79`, `EmailEntryModal.swift:102`) | **REPLACE** fallback values; glass path stays (rule 5) |
| `ZebraModal` | `APP/Components/Common/AnimatedModalView.swift` (11 modal files) | **REPLACE** — shipped entrance wins (owner-pending confirm) |
| `ZebraToast` | `APP/Components/ToastCenter.swift` (`ToastOverlay`, the standard; `ToastView` in GlassyModalView is a one-off) | **OWNER DECISION** — owner explicitly praised the DS glass toast in the gallery |
| `ShimmerBox` | `APP/Components/Shimmer/ShimmerEffect.swift` + `ShimmerContentCard/WidgetRow` | **REPLACE** look (white shine over surface@0.3, 1 s — not the dark 4 s React gradient) |
| `FocusGlow` | `FocusableCardButtonStyle.swift:142-151` | **ALIGNED** (rebuilt from it in T1.5c). Residual: shipped animates with the card spring and adds a resting hairline (white 0.1, lw 1→4) |
| `PosterCard` | `ContentCardView` + `FocusableCardButtonStyle` | **REPLACE, structural** — shipped cards **grow their frame** on focus (240×360→320×452; wide 380×214→430×264; person 220×270→280×340; top10 240×360→280×400) with `spring(0.3, 0.7)`, radius 20, no resting scrim |
| `PosterRow` | `APP/Views/Home/Components/FeedSectionRowView.swift` (`HorizontalScrollView` is dead — previews only) | **REPLACE** metrics: row height 500 (45 top pad), title sfPro 31 bold **white**, spacing 40, leading/trailing gradient fade masks, Menu long-press wiring, Top10 badge slot |
| `LazyImageView` | `APP/Components/Images/CachedImageView.swift` (Kingfisher, 16 uses) | **ADOPT SHIPPED** — Kingfisher disk cache (already an app dependency), `.fade(0.25)`, contentMode **.fill**, failure tile r20 |
| `Marquee` | `ScrollingLabelView` (private to LiveTVPageView) | **DS stands** (tokenised + tested); optionally adopt shipped's edge fades / speed 30 as options |
| — | `VerticalFadingList`, `StickyScrollList`, `AnchoredContextMenu`, `BackgroundImageView`, `CircularGlassyButtonStyle`, sidebar style | shipped vocabulary with no DS counterpart — future intake candidates |

## Shipped values to adopt (the correction list)

| Thing | DS value (wrong) | Shipped value (adopt) | Evidence |
|---|---|---|---|
| Button padding | 32/16 | **24/18** | `CustomButton.swift:110-126` |
| Button text | 18–20 | **28 semibold; bold when focused** | `:97-104` |
| Button focus | scale 1.0, no anim (React-parity pin) | **scale 1.05**, shadow black 0.3 r15 y5, `.easeInOut(0.2)` | `:304-311` — overturns the T1.5a pin |
| Destructive | red900@0.5 / red500 | `#FF453A`@0.9 fill at 0.2 opacity, white text | `:60-62` |
| Text field radius | 8 | **12** | `CustomTextField.swift:120` |
| Text field resting | gray800@0.5, gray600 lw1 | **white 0.07 fill, white 0.2 stroke lw1.5** | `:121,142` |
| Text field height/text | 48/66, ramp 14/16/36 | always **66**, text **25 medium** | `:139` |
| Card (modal) surface | r32, stroke 0.2 lw1, shadow 0.1 r15 y10, tint 0.1 | **r24, stroke white 0.3 lw2, shadow black 0.5 r30 y15**, plain ultraThinMaterial | `ErrorModalView.swift:79-87` |
| Modal entrance | fade + scale 0.98 (0.2 s) | backdrop ultraThinMaterial@0.7; card **slides from bottom**, `interpolatingSpring(170, 15)`; persistent brand-logo header ("IPTV zebra", 32 bold, pad 60) | `AnimatedModalView.swift:14-60` |
| Modal width | fixed 1024/1152 | **0.6–0.7 × screen width** | modal files |
| Card radius | 24 | **20** | `ContentCardView.swift:50` |
| Row height / spacing / title | 456 / 32 / 30 bold gray300 | **500 / 40 / sfPro 31 bold ~~white~~ white @ 0.6** — see the correction below | `FeedSectionRowView.swift:117,189-190,217` |
| Sidebar widths | 256/96 | **350/70**; item r12, icon 25, text sfPro 20 heavy; expansion `spring(0.55, 0.75)` | `SidebarNavigationView.swift:25-26,589-629` |
| `textSecondary` | gray500 `#8a8a8a` | **`#E0E0E0`** (KMP onSurfaceVariant) | `ZebraIPTVExtensions.swift:148` |
| `surface` | `#2A2A2C` | **`#1E1E1E`** | KMP `ColorPalette.kt` |
| Shimmer | dark gradient, 4 s | **white 0.82/0.9/0.82 over surface@0.3, 1 s easeInOut** | `ShimmerEffect.swift:14-32` |
| Card focus anim | easeInOut 0.1 + scaleEffect | **frame growth** + `spring(response 0.3, dampingFraction 0.7)` | `FocusableCardButtonStyle.swift:107-129` |
| Toast (if replaced) | 352×88 r56, 5 s, lw1 | top-trailing pill r999, stroke lw4, sfPro 23 bold, **2 s**, move-from-top; presenter = `ToastCenter` singleton + `.toastOverlay()` | `ToastCenter.swift:4-76` |

### ⚠️ Correction, 2026-08-05 (found while implementing T1.5f)

**The row-title colour above was wrong.** Both shipped row types render
`ZebraIPTVTheme.Colors.white60` = `Color.white.opacity(0.6)` —
`FeedSectionRowView.swift:190` (`FeedSectionRowView`) and `:780` (`TopTenSectionRowView`). The pure
white `sfPro 31 bold` this audit measured is the **genre tile's overlay label** (`:409-410`), a
different site: it sits on artwork and needs full contrast. Size and weight (31 bold) were correct.

The Swift side pins `white60` (`ZebraColors.textMuted`) accordingly — see T1.5f spec §7.1. Anything
else in this digest that reads like a colour taken from a *card overlay* rather than from a row/label
site is worth re-checking against the file before it is pinned.

Confirmed agreements: background `#121212`; no accent color anywhere in shipped screens
(`#D32B4E` appears only in dead previews); white-on-black focus inversion; no pressed states;
`controlFill #4d4d4d` ≈ gray700 (2/255).

## Assets (`APP/Assets.xcassets`)

`brand-logo` (= web logo, white PDF) · `guestBGimage`/`guestBGimageTile` (= web `intro-bg` role) ·
`frame1–8` (intro collage) · `numbers/g1–g10` (Top-10 badges) · `user` (avatar placeholder) ·
`innerglow`(+` 1`) **unused** · AppIcon/Brand Assets/Top Shelf.

## Cross-cutting patterns

- Standard control animation `.easeInOut(0.2)`; glassy styles 0.15; cards `spring(0.3, 0.7)` — DS
  `ZebraMotion` has **no spring tokens**; add them.
- Focus scales in practice: button 1.05, universal 1.08, text field 1.02, circular 1.15, list rows 1.2,
  cards = frame growth.
- Surface recipe: ultraThinMaterial + stroke white 0.25–0.3 lw1–2 + heavy shadow (black 0.35–0.5,
  r20–40, y10–20).
- tvOS workarounds already learned by the app: avoid `ScrollViewReader.scrollTo` with focus
  (`StickyScrollList` offset-scrolls instead — relevant to Focus-lab Q5); 1 s focus-retention grace
  around context menus.
- Duplicates/dead in APP: two `HorizontalScrollView.swift` sharing one pbxproj fileRef (top-level copy
  orphaned); `ToastView` vs `ToastOverlay` (screens use the overlay); `innerglow` assets unused.
