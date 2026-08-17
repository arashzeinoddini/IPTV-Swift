# Skill: Refactor Task Flow

You are implementing ONE task of the ZebraIPTV tvOS refactor. Follow this flow exactly.

## Before writing any code

1. Read your spec: `refactor-flow/specs/<your-task-id>-*.md`. It is self-contained.
2. Read `refactor-flow/skills/swift-conventions.md` (short) and, if your task has UI, `refactor-flow/skills/focus-playbook.md`.
3. Open ONLY the existing Swift files listed in your spec's "Files you may read" section.

## Hard rules — violating any of these fails the task

- **NEVER touch `appleApp-tvOS/Player/**`.** It is frozen. If your task seems to require it, stop and report.
- **NEVER edit `project.pbxproj`, `*.xcworkspace`, `Podfile`, or anything under `Pods/`.**
  New files go inside `Packages/ZebraKit/` (SPM discovers them automatically). New targets = edit `Package.swift` only.
- **NEVER `import Shared`** (KMP) in new code. If a type you need only exists in KMP, your spec has its Swift replacement; if it doesn't, stop and report a spec gap.
- **Do not explore** `apps/zebra_webos` or `apps/zebra_flutter`. The spec already contains the extracted behavior and exact values. If something is missing from the spec, stop and report a spec gap — do not guess, do not go read React.
- **Do not refactor code outside your task's file list**, even if it looks wrong. Note it in your report instead.
- Edit only files inside the `apps/iptv-swift` repo.

## Implementation loop

1. Implement per spec. Match the React behavior described — including loading/error/empty states and exact user-facing strings.
2. Write/extend unit tests as required by the spec's "Tests" section (fixtures are provided in the spec).
3. Run `bash refactor-flow/scripts/verify.sh` from the `apps/iptv-swift` root.
4. If it fails, fix and re-run. Do not finish with a red build. If blocked > 5 iterations on the same error, stop and report with the error summary.

## When done

- Re-run `verify.sh` one final time (must be green).
- Commit in the `apps/iptv-swift` repo: `refactor(<slice-id>): <summary>`.
- Report: what was built, test results, any deviations from the spec (with reasons), any spec gaps found, files changed.
- Append one line to `refactor-flow/MASTER_PLAN.md` §6 Progress notes; tick your task's checkbox only if fully done.
