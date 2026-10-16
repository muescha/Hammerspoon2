# Documentation scripts

Generates the API documentation from the Swift sources and the TypeScript enhancements, and
compiles the engine and the enhancements for the app bundle. Nothing here is committed output: the Xcode build
generates it (see `.gitignore`).

## What runs when

```
Xcode build ──► generate-docs-if-needed.sh      Build phase: runs generate.sh when the output is
                │                               stale, then copies the compiled engine and
                │                               enhancements and the TypeScript language service
                │                               into the bundle
                ▼
npm run docs:generate ──► generate.sh           All steps, in this order; each is named after its output:
  docs:generate:swift-dts        generate/collect-typescript-export-names.js, then tools/dtsgen
                                 → build/generated/dts/swift.d.ts
  docs:generate:engine-js        tsc (tsconfig.engine.json): Engine/engine.ts, require.ts
                                 → engine.js, require.js (app bundle) + engine.d.ts
  docs:generate:enhancements-js  tsc: Modules/*/hs.*.ts → hs.*.js (app bundle) + their .d.ts,
                                 type-checked against swift.d.ts and engine.d.ts
  docs:generate:hammerspoon-dts  generate/merge-swift-and-typescript-declarations.js
                                 → docs/hammerspoon.d.ts
  docs:generate:html             TypeDoc → docs/ts/html + build/generated/typedoc.json
  docs:generate:api-json         generate/generate-api-json-from-typedoc.js → docs/api.json

npm run types                    only swift-dts and engine-js: the declarations to type-check
                                 the enhancements against
```

A single step (`npm run docs:generate:html`) needs the output of the steps before it.

## Checking

| npm | Script | |
|---|---|---|
| `docs:test` | `check/check-docs.sh` | runs `generate.sh`, then checks `build/generated/typedoc.json`, `hammerspoon.d.ts` and the HTML |
| | `check/check-docs-ci.sh` | `check-docs.sh` with GitHub annotations and a job summary (`docs-test.yml`) |
| `docs:coverage` | `check/check-docs-coverage-report.js` | documented members per module, from `build/generated/typedoc.json` |

## In CI

`docs-test.yml` runs `check/check-docs-ci.sh` on `macos-26`, like the test suite in `test.yml`,
and caches `tools/dtsgen/.build`. dtsgen also builds on Linux (see the comment in the workflow).

## Publishing

`publish/generate-versions-index.js` writes the root page of the versioned docs site
(`publish-docs.yml`).
