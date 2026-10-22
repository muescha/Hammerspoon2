#!/bin/bash
# Regenerates docs/api.json, docs/hammerspoon.d.ts and docs/ts from
# the Swift sources (tools/dtsgen) and the TypeScript enhancements, but only
# when something they depend on has changed. This is run as an Xcode Run Script
# build phase on the "Hammerspoon 2" target, before Copy Bundle Resources, so
# the generated docs that get bundled into the app never need to be committed
# to git.
#
# The same scripts/docs/generate.sh also compiles the engine (Engine/engine.ts,
# Engine/require.ts -> engine.js, require.js) and the JavaScript enhancements
# (Modules/<mod>/hs.<mod>.ts -> hs.<mod>.js). Unlike the docs these are runtime
# code: the script copies them into the app bundle on every build, and a build
# without them fails (Debug builds may reuse an earlier compilation).
set -euo pipefail

cd "$(dirname "$0")/../.."

# Xcode Run Script phases use a minimal PATH; add the common places Node gets
# installed (Homebrew, then the newest mise install) so `npm` can be found.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
if ! command -v npm >/dev/null 2>&1 || ! node --version >/dev/null 2>&1; then
    for dir in $(ls -d "$HOME"/.local/share/mise/installs/node/*/bin 2>/dev/null | sort -V -r); do
        if "$dir/node" --version >/dev/null 2>&1; then
            export PATH="$dir:$PATH"
            break
        fi
    done
fi

# The paths that scripts/docs/generate.sh produces and that get bundled into
# the app. Tracked as a list so a failed or placeholder generation can be
# cleaned up without leaving any of them looking like current output.
GENERATED_PATHS=(docs/api.json docs/hammerspoon.d.ts docs/ts/html build/generated)

# tsc output for the JavaScript enhancements (see tsconfig.enhancements.json).
ENHANCEMENTS_JS="build/generated/enhancements/js"

# tsc output for the engine (see tsconfig.engine.json).
ENGINE_JS="build/generated/engine/js"
ENGINE_FILES=(engine.js require.js)

# Copies engine.js and require.js to the root of the app bundle's resources,
# where JSEngine.swift (and JSTestHarness in the tests) looks them up. They run
# before anything else in every JSContext, so a missing one is an error.
install_engine() {
    local file
    for file in "${ENGINE_FILES[@]}"; do
        if [ ! -f "$ENGINE_JS/$file" ]; then
            echo "${BASH_SOURCE[0]}:${LINENO}: error: $ENGINE_JS/$file is missing; it is built from Engine/${file%.js}.ts by scripts/docs/generate.sh (npm run docs:generate), which needs Node.js." >&2
            exit 1
        fi
    done
    if [ -n "${TARGET_BUILD_DIR:-}" ] && [ -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]; then
        local dest="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
        mkdir -p "$dest"
        for file in "${ENGINE_FILES[@]}"; do
            cp "$ENGINE_JS/$file" "$dest/"
        done
        echo "Installed ${ENGINE_FILES[*]} into $dest"
    fi
}

# Copies the compiled enhancements to the root of the app bundle's resources,
# where ModuleRoot.getOrCreate() looks up hs.<mod>.js. Outside Xcode (no
# TARGET_BUILD_DIR) there is no bundle to copy into.
install_enhancements() {
    local count
    count=$(find "$ENHANCEMENTS_JS" -name 'hs.*.js' 2>/dev/null | wc -l | tr -d ' ')
    if [ "$count" -eq 0 ]; then
        echo "${BASH_SOURCE[0]}:${LINENO}: error: no compiled JavaScript enhancements in $ENHANCEMENTS_JS; they are built from Modules/*/hs.*.ts by scripts/docs/generate.sh (npm run docs:generate), which needs Node.js." >&2
        exit 1
    fi
    if [ -n "${TARGET_BUILD_DIR:-}" ] && [ -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]; then
        local dest="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
        mkdir -p "$dest"
        find "$ENHANCEMENTS_JS" -name 'hs.*.js' -exec cp {} "$dest/" \;
        echo "Installed $count JavaScript enhancements into $dest"
    fi
}

# Copies the TypeScript compiler, its ES standard library declarations and the
# Console's keyword and built-in global descriptions (*keywords.d.ts,
# jsglobals.d.ts) into the app bundle's resources (TypeScript/), for the Console's "TypeScript
# language service" completion engine (TypeScriptLanguageService.swift), which
# runs typescript.js in its own JSContext together with hammerspoon.d.ts.
# Runtime code like the enhancements, so it is installed on every build. Without
# node_modules the engine finds no compiler and simply offers no completions.
TYPESCRIPT_LIB="node_modules/typescript/lib"
install_typescript_service() {
    if [ ! -f "$TYPESCRIPT_LIB/typescript.js" ]; then
        echo "${BASH_SOURCE[0]}:${LINENO}: warning: $TYPESCRIPT_LIB/typescript.js not found; the Console's TypeScript completion engine will offer no completions." >&2
        return 0
    fi
    if [ -n "${TARGET_BUILD_DIR:-}" ] && [ -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]; then
        local dest="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/TypeScript"
        mkdir -p "$dest"
        cp -p "$TYPESCRIPT_LIB/typescript.js" "$dest/"
        # The ES libraries only: no DOM, web worker or scripthost declarations.
        find "$TYPESCRIPT_LIB" -maxdepth 1 \( -name 'lib.es*.d.ts' -o -name 'lib.decorators*.d.ts' \) -exec cp -p {} "$dest/" \;
        # The keywords' descriptions (jskeywords.d.ts, tskeywords.d.ts), which TypeScript lacks
        cp -p "Hammerspoon 2/Windows/Console/Completion/TypeScript/"*keywords.d.ts "$dest/"
        # The descriptions of the built-in globals TypeScript leaves undocumented (Intl, Reflect, …)
        cp -p "Hammerspoon 2/Windows/Console/Completion/TypeScript/jsglobals.d.ts" "$dest/"
        echo "Installed the TypeScript language service into $dest"
    fi
}

# Marks output written by the placeholder fallback below, so that once real
# documentation can be generated again the next build always regenerates for
# real instead of trusting the placeholder as current.
PLACEHOLDER_MARKER="docs/.placeholder-docs"

# A Release build (Archive/distribution) must never ship placeholder
# documentation, so fail hard rather than silently bundling empty docs. A
# Debug build falls back to placeholder docs (leaving any already-generated
# real docs in place) so local iteration isn't blocked by missing Node.js or
# an unreachable npm registry.
fail_or_use_placeholder() {
    local reason="$1"
    if [ "${CONFIGURATION:-}" = "Release" ]; then
        echo "${BASH_SOURCE[0]}:${LINENO}: error: ${reason} cannot generate documentation for a Release build." >&2
        exit 1
    fi
    echo "${BASH_SOURCE[0]}:${LINENO}: warning: ${reason} skipping documentation generation for this Debug build."
    # Make sure the bundle resources Xcode expects at these paths exist, even
    # if empty, so the build doesn't fail on a missing folder/file reference.
    # Existing real docs from an earlier successful generation are left as-is.
    mkdir -p docs/ts/html
    [ -f docs/api.json ] || echo '{}' > docs/api.json
    [ -f docs/hammerspoon.d.ts ] || : > docs/hammerspoon.d.ts
    [ -f docs/ts/html/index.html ] || : > docs/ts/html/index.html
    : > "$PLACEHOLDER_MARKER"
    # The engine and the enhancements are runtime code, not docs: reuse an
    # earlier compilation if there is one, otherwise fail.
    install_engine
    install_enhancements
    install_typescript_service
    exit 0
}

if ! command -v npm >/dev/null 2>&1; then
    fail_or_use_placeholder "npm not found on PATH;"
fi

if [ ! -d node_modules ]; then
    echo "node_modules missing, running npm install..."
    if ! npm install; then
        fail_or_use_placeholder "npm install failed (offline, or the npm registry is unreachable);"
    fi
fi

STAMP="docs/api.json"
NEEDS_GENERATE=0

# A Release build must always ship documentation generated from its own
# source, never output left over from a previous build, so it skips the
# staleness check below and regenerates unconditionally.
if [ "${CONFIGURATION:-}" = "Release" ]; then
    NEEDS_GENERATE=1
elif [ ! -f "$STAMP" ] || [ ! -d docs/ts/html ] || [ ! -d "$ENHANCEMENTS_JS" ] || [ ! -d "$ENGINE_JS" ] || [ -f "$PLACEHOLDER_MARKER" ]; then
    NEEDS_GENERATE=1
elif find "Hammerspoon 2" scripts tools/dtsgen/Sources tools/dtsgen/Package.swift docs/*.md \
          docs/tsconfig.docs.json docs/typedoc-theme tsconfig.base.json tsconfig.engine.json tsconfig.enhancements.json package.json \
        \( -name "*.swift" -o -name "*.js" -o -name "*.mjs" -o -name "*.ts" -o -name "*.md" -o -name "*.css" -o -name "*.sh" \
           -o -name "package.json" -o -name "tsconfig.*.json" -o -name "Package.swift" \) \
        -newer "$STAMP" -print -quit | grep -q .; then
    NEEDS_GENERATE=1
fi

if [ "$NEEDS_GENERATE" -eq 1 ]; then
    echo "Documentation is stale or missing, regenerating..."
    # Run with a clean environment: Xcode's build settings (SDKROOT, ...) leak
    # into `swift build` for tools/dtsgen and can break it.
    if ! env -i HOME="$HOME" PATH="$PATH" USER="${USER:-}" TMPDIR="${TMPDIR:-/tmp}" LANG="${LANG:-en_US.UTF-8}" \
            bash scripts/docs/generate.sh; then
        # Each step overwrites its own output, so a failure partway through
        # leaves fresh output next to stale output that a later build would
        # trust as current.
        echo "${BASH_SOURCE[0]}:${LINENO}: error: documentation generation failed; removing partial output so it isn't mistaken for current on the next build." >&2
        rm -rf "${GENERATED_PATHS[@]}" "$PLACEHOLDER_MARKER"
        exit 1
    fi
    # `-f` makes this a no-op (exit 0) when no placeholder marker exists; a
    # bare `[ -f ... ] && rm ...` would instead trip `set -e` on that case.
    rm -f "$PLACEHOLDER_MARKER"
else
    echo "Documentation is up to date, skipping generation."
fi

install_engine
install_enhancements
install_typescript_service
