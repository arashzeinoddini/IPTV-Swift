# ZebraKit

The one local Swift package holding all reusable ZebraIPTV Swift code. The `appleApp-tvOS`
target links a single umbrella product, `ZebraKit`; every new module is a target inside this
package, added to that product's `targets:` list.

Dependency rules (`refactor-flow/SWIFT_ARCHITECTURE.md` §1), enforced by `Package.swift`:

- `ZebraCore` — no UI, Foundation only, no internal dependencies.
- `ZebraDesignSystem` — tokens + reusable SwiftUI components, no internal dependencies.
- `ZebraFocusKit` — focus helpers, no internal dependencies.
- `Features/*` — may depend on `ZebraCore`, `ZebraDesignSystem`, `ZebraFocusKit`, and **never**
  on another feature. Shared code moves down into Core/DesignSystem instead.

Every target must keep compiling for macOS as well as tvOS (`swift test` is the fast gate);
guard tvOS-only APIs with `#if os(tvOS)`.

**Never add files to `project.pbxproj` — add targets here.**
