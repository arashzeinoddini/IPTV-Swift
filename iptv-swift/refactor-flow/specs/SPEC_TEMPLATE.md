# Spec: <ID> — <Slice name>

> Written just-in-time by the planning model before implementation starts. The implementer agent
> must be able to complete this task **without opening `apps/zebra_webos` or `apps/zebra_flutter`**.
> Rule of thumb: behavior & logic = prose + references; **exact values = inline** (endpoints,
> payload shapes, colors, timings, user-facing strings, error copy, ordering of events).

## 1. Scope

- What this slice covers, in one paragraph.
- Out of scope (explicit): neighboring screens, Player internals, KMP deletion, etc.

## 2. Files

**Create** (all inside `Packages/ZebraKit/` unless stated):

| Path | Purpose |
|------|---------|
| `Sources/Features/<X>/<X>Screen.swift` | … |

**Modify** (exhaustive — touching anything else is a rule violation):

| Path | Allowed change |
|------|----------------|
| `Package.swift` | add `Features<X>` target |

**Files you may read** (existing Swift, for context): list exact paths.

**Delete** (only when this slice fully replaces them): e.g. `ViewModels/<X>ViewModelWrapper.swift`.

## 3. Behavior contract (from React — the law)

Narrative of the screen/flow: states, transitions, edge cases. Reference React files inline like
`(ref: src/app/home/Home.screen.tsx)` so a reviewer can verify — the implementer doesn't follow them.

### States
`loading → loaded(data) | error(message) | empty`, pagination behavior, retry rules, etc.

### Focus behavior
In norigin terms (the implementer translates via `skills/focus-playbook.md`): entry focus,
directional map, restore-on-return, back behavior.

## 4. API contract (inline, exact)

For every endpoint: method, path, query/body shape, response shape (verbatim JSON example —
captured from the real API), auth requirements, error responses and how each is handled.

```
GET /api/... 
→ 200: { ... }        # fixture: Tests/<X>Tests/Fixtures/<name>.json
→ 401: refresh flow (ZebraCore handles; this screen does X)
```

## 5. Exact values

- User-facing strings (all languages found in React copy)
- Colors/spacing/typography: token names from `ZebraDesignSystem` (planner maps Tailwind → tokens here)
- Timings: debounce ms, polling intervals, animation durations
- Images/assets needed and their sources

## 6. Tests (required to pass verify.sh)

- Unit tests to write, with the provided JSON fixtures.
- What each test must assert (state transitions, mapping, error handling).

## 7. Acceptance checklist (human, on simulator)

- [ ] Visual parity with React screen (side-by-side screenshot)
- [ ] Entry focus on …
- [ ] … (every behavior in §3 as a checkable line)

## 8. Deviations log (filled by implementer)

*(what differed from spec and why — reviewed by planner before ticking MASTER_PLAN)*
