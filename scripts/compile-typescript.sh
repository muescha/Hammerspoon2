#!/bin/bash
# Compiles the TypeScript that runs in JavaScriptCore to JavaScript and copies
# it into the app bundle. This is run as an Xcode Run Script build phase on the
# "Hammerspoon 2" target, before "Generate API Documentation" and Copy Bundle
# Resources.
#
#   Engine/engine.ts, Engine/require.ts  --tsconfig.engine.json-->  build/generated/engine/js
#
# Unlike the docs, this is runtime code: JSEngine.swift evaluates engine.js and
# require.js before anything else in every JSContext, so a build without them
# fails, in Debug as in Release. Outside Xcode (no TARGET_BUILD_DIR) it only
# compiles; `npm run build:ts` runs it that way.
set -euo pipefail

cd "$(dirname "$0")/.."

# Xcode Run Script phases use a minimal PATH; add the common places Node gets
# installed (Homebrew) so `npm` can be found.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"

ENGINE_JS="build/generated/engine/js"
ENGINE_FILES=(engine.js require.js)

if ! command -v npm >/dev/null 2>&1; then
    echo "${BASH_SOURCE[0]}:${LINENO}: error: npm not found on PATH; Node.js is needed to compile Engine/engine.ts and Engine/require.ts." >&2
    exit 1
fi

if [ ! -x node_modules/.bin/tsc ]; then
    echo "node_modules/.bin/tsc missing, running npm install..."
    npm install
fi

rm -rf "$ENGINE_JS"
node_modules/.bin/tsc -p tsconfig.engine.json

if [ -n "${TARGET_BUILD_DIR:-}" ] && [ -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]; then
    dest="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
    mkdir -p "$dest"
    for file in "${ENGINE_FILES[@]}"; do
        cp "$ENGINE_JS/$file" "$dest/"
    done
    echo "Installed ${ENGINE_FILES[*]} into $dest"
fi
