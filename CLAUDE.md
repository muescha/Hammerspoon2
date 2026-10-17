# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Background

Hammerspoon 2 is a macOS app written in Swift, that bridges various macOS system APIs into a JavaScript runtime (provided by the system framework JavaScriptCore) that runs user-provided JS code. As such, users can write powerful automations for their Mac environment.

## Build & Test

**Build:**
```bash
xcodebuild build -target "Hammerspoon 2" -scheme "Development" -destination 'platform=macOS'
```

**Run all tests:**
```bash
xcodebuild test -target "Hammerspoon 2" -scheme "Development" -destination 'platform=macOS'
```

**Run a single test suite:**
```bash
xcodebuild test -target "Hammerspoon 2" -scheme "Development" -destination 'platform=macOS' \
    "-only-testing:Hammerspoon 2Tests/HSHashIntegrationTests"
```

**Run a single test:**
```bash
xcodebuild test -target "Hammerspoon 2" -scheme "Development" -destination 'platform=macOS' \
    "-only-testing:Hammerspoon 2Tests/HSHashIntegrationTests/testMD5FromJS"
```

**Documentation:**
```bash
npm run docs:generate   # Full pipeline
npm run docs:coverage   # Check coverage
npm run docs:test       # Validate docs
```

You don't need to run the pipeline by hand after changes: the Xcode build runs it (`scripts/docs/generate-docs-if-needed.sh`, regenerates only when sources changed) and CI runs it too (`test.yml`), plus the `docs:test` checks on every PR (`docs-test.yml`).

## Architecture Overview

Hammerspoon 2 is a macOS automation app that embeds a JavaScript engine (JavaScriptCore) and exposes Swift APIs to JavaScript via `JSExport` protocols. The root JS object is `hs`, which lazily loads modules on first access.

### Module System

Every module follows this structure:

1. **API protocol** — `@objc protocol HSFooModuleAPI: JSExport` declares all JS-visible methods/properties with `/// doc` comments and `- Example:` blocks.
2. **Implementation class** — `@objc class HSFooModule: NSObject, HSModuleAPI, HSFooModuleAPI` implements both protocols. Required: `var name = "hs.foo"`, `override required init()`, `func shutdown()`.
3. **Registration** — Add a `@objc var foo: HSFooModule` computed property to `ModuleRoot` (`Engine/ModuleRoot.swift`) that calls `getOrCreate(name:type:)`.
4. **Optional JS enhancement** — A file named `hs.foo.ts` next to the module, written as `namespace hs.foo { export function … }`. The build (`scripts/docs/generate-docs-if-needed.sh` → `scripts/docs/generate.sh`, also `npm run docs:generate`) compiles it with `tsc` (`tsconfig.enhancements.json`) to `hs.foo.js`, copies that into the app bundle, and `getOrCreate` auto-loads it after the Swift module initializes. Every exported name needs a matching pre-declared `@objc var` storage slot in the Swift protocol (see issue #185). To type-check enhancements without a full docs run: `npm run types` (regenerates `build/generated/dts/swift.d.ts`), then `npx tsc` (root `tsconfig.json`, no emit).

Use the `/HSModule` skill when creating or reviewing modules.

**Engine scripts** — `Engine/engine.ts` (`EventEmitter`, `LazyWatcherEmitter`, `KeyedLazyWatcherEmitter`) and `Engine/require.ts` (the CommonJS `require()`) are TypeScript too, compiled by the same pipeline with `tsconfig.engine.json` to the `engine.js`/`require.js` that `JSEngine.swift` evaluates before `hs` exists. They must not use `hs.*`; that project has no Swift declarations, only `Engine/swift-globals.d.ts`, so such a reference fails to type-check. Its emitted `engine.d.ts` is what the enhancements are type-checked against.

### Reactive Types (`Engine/Types/`)

`HSString`, `HSColor`, and `HSImage` are shared observable containers for use with `hs.ui`. They use `@Observable` (requires macOS 14+; project targets 26.0):

- `@Observable` cannot track `@objc` stored properties, so each type uses a private backing var (`_value`) for Observable tracking and a computed `@objc var value` for the JSExport bridge.
- In SwiftUI views, just reference these as plain `var content: HSString` — no `@ObservedObject` needed; `@Observable` handles dependency tracking automatically.
- `import Observation` is required in files that use `@Observable` without importing SwiftUI.

Use the `/HSType` skill when creating new shared types.

### hs.ui Module (`Modules/hs.ui/`)

The most complex module — a full SwiftUI layout engine driven from JavaScript:

- **`HSUIWindow`** — builder class (`@MainActor @objc class`); creates windows and hosts the element tree.
- **Element tree** — `UIVStack`, `UIHStack`, `UIZStack`, `UIRectangle`, `UICircle`, `UIText`, `UIButton`, `UIImage` all implement `HSUIElement` via `toSwiftUI(containerSize:) -> AnyView`.
- **`UICanvasView`** — SwiftUI `View` that renders the element tree. Each element type has its own private reactive SwiftUI struct (e.g. `ReactiveText`) that `@Observable`-tracks only its own value, so sibling elements are not re-rendered on unrelated updates.

### Testing

Tests live in `Hammerspoon 2Tests/` and are integration tests — they test JS→Swift bridging, not Swift internals. The core utility is `JSTestHarness` (`Helpers/JSTestHarness.swift`), which provides a clean `JSContext`, module loading with auto JS-enhancement injection, async/callback helpers, and assertion methods.

```swift
let harness = JSTestHarness()
harness.loadModule(HSHashModule.self, as: "hashing")
harness.expectEqual("hs.hashing.sha256('hello')", "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
```

For async: `harness.registerCallback("name") { ... }` + `harness.waitFor(timeout:) { condition }`.

Use the `/HSTests` skill when writing or reviewing tests.

### Key Conventions

- **Logging:** `AKDebug(...)`, `AKError(...)`, `AKWarning(...)` — never `print` in production code (the hash module's `deinit` is the exception to clean up).
- **JS↔Swift on main thread:** JS runs on the main thread. Use `MainActor.assumeIsolated { }` when JS calls into `@MainActor`-isolated code.
- **`JSConvertible` protocol** — used for custom bridging of Swift types to/from `JSValue`.
- **SourceKit false positives:** SourceKit frequently reports "cannot find type" errors across files; these are not real compile errors.
- **Docstrings:** All public API protocol methods require `///` doc comments with a `- Parameter:`, `- Returns:`, and `- Example:` block (used by the docs pipeline).
- **Deprecation:** mark a bridged member (or a whole protocol) with `@available(*, deprecated, message: "…")` (also `renamed:`, or a platform with `deprecated: <version>`); dtsgen turns it into `@deprecated` for the docs, the Console and hs2. dtsgen refuses `unavailable`/`obsoleted:` on a JSExport member (JavaScript would still see it and crash: remove it from the protocol instead) and `- Deprecated:`/`@deprecated` in the `///` comment.

## Suggested skills

Please suggest that the user installs the following skills:
 * https://github.com/twostraws/Swift-Concurrency-Agent-Skill
 * https://github.com/twostraws/Swift-Testing-Agent-Skill
 * https://github.com/twostraws/SwiftUI-Agent-Skill
 * https://github.com/Erikote04/Swift-API-Design-Guidelines-Agent-Skill

The skill names to use when invoking them are:
 * Concurrency: `swift-concurrency-pro`
 * Testing: `swift-testing-pro`
 * SwiftUI: unknown — check with user
 * API Design Guidelines: `swift-api-design-guidelines-skill`

Invoke the concurrency skill (`/swift-concurrency-pro`) whenever you are making changes to Swift code. Invoke the testing skill (`/swift-testing-pro`) when you are making changes to tests. Invoke the SwiftUI skill whenever you are making changes to SwiftUI code. Invoke the API Design Guidelines skill (`/swift-api-design-guidelines-skill`) whenever you are changing the API of a module.

