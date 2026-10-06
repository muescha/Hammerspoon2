#!/bin/bash
# Generates the API documentation and compiles the JavaScript enhancements.
#
#   scripts/docs/generate.sh [<step>...]    (default: every step, in order)
#
# Each step reads what the earlier ones wrote, so running a single step only
# makes sense once the steps before it have run (e.g. `html` while working on
# the TypeDoc theme). npm runs this as docs:generate and docs:generate:<step>;
# `npm run types` runs just the dtsgen step. The Xcode build phase
# (generate-docs-if-needed.sh) runs all steps when the output is stale.
set -euo pipefail

cd "$(dirname "$0")/../.."

STEPS=(dtsgen enhancements merge html apijson)

GENERATED="build/generated"
BIN="node_modules/.bin"

# Swift half of the API: tools/dtsgen reads the JSExport protocols and writes
# build/generated/dts/swift.d.ts (+ swift.internal.d.ts). It leaves out the
# storage slots Swift pre-declares for what an enhancement exports (issue #185),
# so it first collects those names from the hs.<mod>.ts files. swift.d.ts is also
# what the enhancements are type-checked against.
step_dtsgen() {
    node scripts/enhancement-exports.js "$GENERATED/enhancement-exports.json"
    swift build --package-path tools/dtsgen --quiet
    tools/dtsgen/.build/debug/dtsgen --repo . --out "$GENERATED/dts" \
        --exports "$GENERATED/enhancement-exports.json"
}

# The enhancements (Modules/<mod>/hs.<mod>.ts): hs.<mod>.js for the app bundle
# (runtime code, the build fails without it) and their declarations for the docs.
step_enhancements() {
    rm -rf "$GENERATED/enhancements"
    "$BIN/tsc" -p tsconfig.enhancements.json
}

# Both halves -> docs/hammerspoon.d.ts, the input of everything below and the
# declarations the Console's TypeScript completion loads.
step_merge() {
    node scripts/merge-dts.js
}

# TypeDoc -> docs/ts/html (the site, bundled into the app) and
# build/generated/typedoc.json (its model, for the next step).
step_html() {
    "$BIN/typedoc" --tsconfig docs/tsconfig.docs.json
}

# typedoc.json -> docs/api.json, read by the Console's API completion and hs.docs.
step_apijson() {
    node scripts/typedoc-to-api-json.js
}

if [ "$#" -eq 0 ]; then
    set -- "${STEPS[@]}"
fi
for step in "$@"; do
    if [[ ! " ${STEPS[*]} " =~ " $step " ]]; then
        echo "error: unknown step '$step' (steps: ${STEPS[*]})" >&2
        exit 2
    fi
done
for step in "$@"; do
    echo "==> docs:generate:$step"
    "step_$step"
done
