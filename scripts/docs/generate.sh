#!/bin/bash
# Generates the API documentation and compiles the engine and the JavaScript enhancements.
#
#   scripts/docs/generate.sh [<step>...]    (default: every step, in order)
#
# Each step reads what the earlier ones wrote, so running a single step only
# makes sense once the steps before it have run (e.g. `html` while working on
# the TypeDoc theme). npm runs this as docs:generate and docs:generate:<step>;
# `npm run types` runs just swift-dts and engine-js, which the enhancements are
# type-checked against. Each step is named after what
# it produces. The Xcode build phase
# (generate-docs-if-needed.sh) runs all steps when the output is stale.
set -euo pipefail

cd "$(dirname "$0")/../.."

STEPS=(swift-dts engine-js enhancements-js hammerspoon-dts html api-json)
# Run only when named: TypeDoc's default layout, for the docs migration's
# HTML comparison (_wip/docs-migration). Goes away with that directory.
EXTRA_STEPS=(html-plain)

GENERATED="build/generated"
BIN="node_modules/.bin"

# Swift half of the API: tools/dtsgen reads the JSExport protocols and writes
# build/generated/dts/swift.d.ts (+ swift.internal.d.ts). It leaves out the
# storage slots Swift pre-declares for what an enhancement exports (issue #185),
# so it first collects those names from the hs.<mod>.ts files. swift.d.ts is also
# what the enhancements are type-checked against.
DTSGEN="tools/dtsgen/.build/debug/dtsgen"
step_swift_dts() {
    node scripts/docs/generate/collect-typescript-export-names.js "$GENERATED/enhancement-exports.json"
    # swift build is incremental, but even with nothing to do it spends a few
    # seconds planning the swift-syntax build, so skip it while the binary is current.
    if [ ! -x "$DTSGEN" ] || find tools/dtsgen/Package.swift tools/dtsgen/Package.resolved tools/dtsgen/Sources \
            -newer "$DTSGEN" -print -quit | grep -q .; then
        swift build --package-path tools/dtsgen --quiet
        touch "$DTSGEN"
    fi
    "$DTSGEN" --repo . --out "$GENERATED/dts" --exports "$GENERATED/enhancement-exports.json"
}

# The engine (Engine/engine.ts, Engine/require.ts): engine.js and require.js for
# the app bundle, which JSEngine.swift evaluates before the hs object exists
# (runtime code, the build fails without them), and engine.d.ts, which the
# enhancements below are type-checked against. Not part of the docs.
step_engine_js() {
    rm -rf "$GENERATED/engine"
    "$BIN/tsc" -p tsconfig.engine.json
    node scripts/docs/generate/inline-enhancement-source-maps.js "$GENERATED/engine/js"
}

# The enhancements (Modules/<mod>/hs.<mod>.ts): hs.<mod>.js for the app bundle
# (runtime code, the build fails without it) and their declarations for the docs.
# Each hs.<mod>.js carries its source map inline, for a debugger on the JSContext.
step_enhancements_js() {
    rm -rf "$GENERATED/enhancements"
    "$BIN/tsc" -p tsconfig.enhancements.json
    node scripts/docs/generate/inline-enhancement-source-maps.js "$GENERATED/enhancements/js"
}

# Both halves -> docs/hammerspoon.d.ts, the input of everything below and the
# declarations the Console's TypeScript completion loads.
step_hammerspoon_dts() {
    node scripts/docs/generate/merge-swift-and-typescript-declarations.js
}

# TypeDoc -> docs/ts/html (the site, bundled into the app) and
# build/generated/typedoc.json (its model, for the next step).
step_html() {
    "$BIN/typedoc" --tsconfig docs/tsconfig.docs.json
}

# typedoc.json -> docs/api.json, read by the Console's API completion and hs.docs.
step_api_json() {
    node scripts/docs/generate/generate-api-json-from-typedoc.js
}

# docs/hammerspoon.d.ts -> docs/ts/html-plain (not bundled, see EXTRA_STEPS).
step_html_plain() {
    "$BIN/typedoc" --tsconfig _wip/docs-migration/tsconfig.docs-plain.json
}

if [ "$#" -eq 0 ]; then
    set -- "${STEPS[@]}"
fi
for step in "$@"; do
    if [[ ! " ${STEPS[*]} ${EXTRA_STEPS[*]} " =~ " $step " ]]; then
        echo "error: unknown step '$step' (steps: ${STEPS[*]} ${EXTRA_STEPS[*]})" >&2
        exit 2
    fi
done
for step in "$@"; do
    echo "==> docs:generate:$step"
    "step_${step//-/_}"
done
