# Skill: Swift Conventions (executive summary of SWIFT_ARCHITECTURE.md)

Full law: `refactor-flow/SWIFT_ARCHITECTURE.md`. This is the short version you must follow.

## Where code goes

- All new code → `Packages/ZebraKit/Sources/<Target>/`. Never into the app target, never via pbxproj.
- Targets: `ZebraCore` (no UI), `ZebraDesignSystem` (tokens + shared components), `ZebraFocusKit`, `Features/<Name>` (one per slice).
- Features may depend on Core/DesignSystem/FocusKit — **never on another Feature**.
- Tests → `Packages/ZebraKit/Tests/<Target>Tests/`, fixtures in `Fixtures/*.json`.

## Patterns

- ViewModels: `@MainActor @Observable final class <Name>ViewModel`. State mirrors the React screen's states (`isLoading`, `error`, data, pagination) with the same transitions.
- Concurrency: async/await only. No completion handlers. Streams = `AsyncSequence`.
- DI: initializer injection; app-level deps arrive via `AppEnvironment` in SwiftUI environment. No DI frameworks, no new singletons.
- Networking: use `ZebraCore` `APIClient` only. Never create your own `URLSession` in a feature.
- User-facing strings: through `ZebraCore` localization, keys mirroring React copy. Never hardcode display strings inline.
- Design values (colors, spacing, radii, fonts): from `ZebraDesignSystem` tokens only. Never literal values in views.

## Style

- Swift API Design Guidelines. One primary type per file, file named after it.
- `<Name>Screen` for feature screens, `<Name>View` for reusable views, `<Name>ViewModel` for VMs.
- No `!` force-unwrap, no `try!` (tests excepted), no `as!`. `guard` early-exit.
- The `Wrapper` suffix is reserved for legacy KMP bridges — never use it for new types.
- `import Shared` is forbidden in new code.
