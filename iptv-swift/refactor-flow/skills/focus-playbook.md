# Skill: Focus Playbook — norigin (React) → SwiftUI (tvOS)

The React app manages TV focus with `@noriginmedia/norigin-spatial-navigation`. SwiftUI on tvOS has a different paradigm: the system computes spatial moves; you shape them. **Do not port norigin concepts literally** — translate pattern-by-pattern using this table. Specs describe focus behavior in norigin terms; this playbook is how you implement them.

> Status: draft — validated/refined during task T1.6. If reality on the simulator contradicts a rule here, report it; do not silently invent a new pattern.

## Concept translation table

| norigin (React spec will say…) | SwiftUI tvOS (you implement…) |
|---|---|
| `useFocusable({ focusKey })` — element is focusable | `.focusable()` on custom views, or a real `Button`/control (preferred: buttons get tvOS press/lift animation free) |
| `focused` flag → styling (scale, border) | `@Environment(\.isFocused)` inside the view, or `.focused($focus, equals:)` + conditional modifiers. Standard focus style: scale ≈ 1.1 + shadow, via the shared `zebraFocusStyle()` modifier in `ZebraFocusKit` |
| `focusKey` constants (`FOCUS_KEYS.*`) | a feature-local `enum <Screen>Focus: Hashable` + one `@FocusState private var focus: <Screen>Focus?` per screen |
| `setFocus(KEY)` — programmatic focus | set the `@FocusState` var (`focus = .heroPlayButton`), usually inside `.onAppear` / after data loads. Must run on MainActor after layout — wrap in `Task { @MainActor in ... }` if a frame delay is needed |
| container with `trackChildren: true, focusable: false` | `.focusSection()` on the container — a plain grouping, not itself focusable |
| `isFocusBoundary: true` (trap focus, e.g. modals) | present as `fullScreenCover`/custom overlay + `.focusSection()`; tvOS keeps focus inside presented content automatically. For custom overlays add `.focusScope`/disable background interaction |
| `saveLastFocusedChild` / restore-focus-on-return (`lastFocus.store`) | keep the last focused value of the screen's `@FocusState` in its ViewModel; restore in `.onAppear` via `.defaultFocus(_:_:)` (preferred) or programmatic set |
| `preferredChildFocusKey` — default child on entry | `.defaultFocus($focus, .someItem)` on the container |
| `onArrowPress` returning `false` to block a direction | `.onMoveCommand { direction in ... }` on the focused view to intercept; or shape geometry so there is nothing to move to. Prefer geometry over interception |
| back key handling (`useModalBackButton`, exit confirm) | `.onExitCommand { ... }` at the appropriate level. NEVER leave a screen with no exit path — tvOS review rejects focus traps |
| throttling arrow keys (`useNavigationThrottle`) | not needed — the system throttles remote input. Do not port |
| scroll-into-view on focus (`useScrollWindowSync`, windowing hooks) | `ScrollViewReader` + `scrollTo` on focus change, or rely on `LazyHStack` in `ScrollView` auto-scroll behavior. Rails: `ScrollView(.horizontal)` + `LazyHStack` + `.focusSection()` per rail |

## Standing rules

1. **One `@FocusState` per screen**, typed with the screen's focus enum. Components receive `FocusState<...>.Binding` when they need to participate — they never own **screen-level** focus.
   *Clarified after T1.5a:* a component owning a **local, private** `@FocusState` for its own styling is fine and sometimes unavoidable — `TextField` does not publish `@Environment(\.isFocused)` for its own container, so `ZebraTextField` must track its own focus to render the focused border/fill. The rule forbids a component owning the *screen's* focus enum or driving navigation, not knowing whether it itself is focused.
2. **Sidebar pattern** (matches React's sidebar + content split): sidebar and content are sibling `.focusSection()`s; moving right from sidebar lands in content at the last-focused item (restore rule above).
3. **Never fight the focus engine.** If a spec's norigin behavior needs elaborate `onMoveCommand` gymnastics, first check whether correct layout/`focusSection` placement gives it natively; report if genuinely impossible.
4. **Shimmers/skeletons are not focusable.** While `isLoading`, focus stays on the sidebar/previous element (mirrors React: skeletons have `focusable: false`).
5. Focus changes must never trigger network calls directly — focus updates ViewModel state; data intents are explicit (mirrors React's separation).
6. Test every screen for: entry focus, all 4 directions from every region, back/exit, and focus restore on return.
7. **Back must never be swallowed.** `ZebraModal` ports React's `useModalBackButton`, which ignores Back while focus sits in a text field (so typing can consume it). On tvOS the system text-entry surface normally consumes Menu itself, so that branch should rarely fire — but if a field keeps focus after the keyboard dismisses, Back gets eaten and the modal becomes inescapable. **Validate this on the simulator in T1.6**; if it reproduces, drop the exemption on tvOS and record it as a declared deviation.
8. **The inset focus glow is a solved problem — copy the shipping technique, do not re-derive it.**
   `FocusGlow` now uses the construction the previous developer already shipped in this app
   (`appleApp-tvOS/Components/ButtonStyles/FocusableCardButtonStyle.swift:169-179`): a **centred**
   `.stroke` of width **10** (not `.strokeBorder`), blurred by **10.3**, then clipped back to the same
   shape. Because the stroke is centred, half of it falls outside the shape and the clip discards that
   half — leaving a bright edge that decays inward with a hard outer boundary. That is what an inset
   box-shadow looks like. T1.5a's 2 pt `strokeBorder` sat entirely *inside* the shape, so the clip
   removed nothing and it read as a faint border.
   Two `ZebraFocus` tokens therefore no longer match React's CSS, deliberately: `glowSpread` (2) is a
   CSS *spread*, which is not a stroke width, and `glowBlur` (20) is a CSS blur ≈ 2× the Gaussian sigma
   SwiftUI's `.blur(radius:)` takes. Colour, opacity (0.7) and fade (0.1 s) still come from the tokens.
   If the glow ever needs tuning, change `FocusGlow.strokeWidth` — **never** `glowColor`'s alpha.
   Still open for T1.6 eyes: `ZebraCard` uses `.ultraThinMaterial` where CSS has a fixed `blur(18px)`,
   so it may lift more over bright content; the sanctioned fix is `ZebraCard.fallbackFill`.
9. **Never wrap a `TextField` in view modifiers that change on focus or on the text itself.** Doing so
   re-runs `body`, SwiftUI rebuilds the backing `UITextField`, first responder is dropped, and tvOS
   tears down the keyboard on the **first keypress**. This bit us in T1.5a and the owner found it in
   T1.6. The shipping pattern (also already in this app, `Components/Common/CustomTextField.swift`) is:
   a plain `Button` wearing the chrome, plus a transparent `UITextField` in a `UIViewRepresentable`
   sibling whose inputs never depend on focus. Keep responder-owning views out of the reactive path.
