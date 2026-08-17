# refactor-flow — tvOS pure-Swift refactor control center

Rebuilding the tvOS app as pure Swift, translated from the proven React implementation
(`apps/zebra_webos`), removing KMP incrementally. **The Player is frozen — never touch it.**

| File | Role |
|------|------|
| [`MASTER_PLAN.md`](./MASTER_PLAN.md) | Phases, tasks, dependencies, live status board |
| [`KNOWN_ISSUES.md`](./KNOWN_ISSUES.md) | React bugs we replicate on purpose + declared Swift deviations. Append here, never fix silently. |
| [`REACT_DESIGN_DEBT.md`](./REACT_DESIGN_DEBT.md) | Visual/structural debt found in the React app (duplicate colors, missing tokens, dead CSS) — the to-do list for the eventual web cleanup. |
| [`ORCHESTRATOR_PROMPT.md`](./ORCHESTRATOR_PROMPT.md) | Paste into a strong-model session to start/resume the flow |
| [`SWIFT_ARCHITECTURE.md`](./SWIFT_ARCHITECTURE.md) | Target architecture (SPM `ZebraKit`, MVVM, DI, rules) |
| [`skills/refactor-task-flow.md`](./skills/refactor-task-flow.md) | The loop every implementer agent follows + hard rules |
| [`skills/swift-conventions.md`](./skills/swift-conventions.md) | Short conventions (where code goes, patterns, style) |
| [`skills/focus-playbook.md`](./skills/focus-playbook.md) | norigin (React) → SwiftUI tvOS focus translation table |
| [`skills/build-and-verify.md`](./skills/build-and-verify.md) | How to run and read the verify gate |
| [`scripts/verify.sh`](./scripts/verify.sh) | Build+test gate: `swift test` + `xcodebuild` (tvOS sim) |
| [`specs/SPEC_TEMPLATE.md`](./specs/SPEC_TEMPLATE.md) | Template for per-slice specs (written just-in-time) |

## Workflow

```
planner (strong model): write specs/<id>.md  →  implementer (cheap agent): build from spec only
        →  verify.sh green  →  human acceptance on simulator  →  commit + tick MASTER_PLAN
```

Specs are **not** written ahead of time — only when their slice is about to start.
