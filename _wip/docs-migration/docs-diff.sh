#!/bin/bash
# Compares the generated documentation of <base-ref> with the current working
# tree. Documentation output isn't committed (see generate-docs-if-needed.sh),
# so a branch diff only ever shows sources - this script builds both sides and
# compares the output instead:
#
#   K1  semantic API diff of hammerspoon.d.ts   (api-diff.js, gate)
#   K4  member / documented-member counts       (api-diff.js)
#   K5  normalised TypeDoc HTML text diff       (html-diff.js), using the
#       plain TypeDoc layout (tsconfig.docs-plain.json) where a side has it
#       + sorted api.json diff and a plain hammerspoon.d.ts text diff
#
# Everything lands in _wip/docs-migration/out/ (gitignored), with out/report.html as
# the single self-contained summary. Both rendered sites sit next to it.
#
# Usage:
#   _wip/docs-migration/docs-diff.sh [<base-ref>] [--skip-generate] [--with-tests]
#
#   <base-ref>        commit/branch to compare against (default: upstream/main)
#   --skip-generate   reuse out/base and out/head from a previous run
#   --with-tests      also run `xcodebuild test` on the working tree (K3)
#
# Environment: DOCS_DIFF_OUT (output dir, default _wip/docs-migration/out/),
#              API_DIFF_ALLOW (allowlist, default api-diff.allow.json next to this script)
#
# Exit code: non-zero if K1 has open ❌ deviations (or K3 ran and failed).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
cd "$ROOT"

BASE_REF="upstream/main"
SKIP_GENERATE=0
WITH_TESTS=0
for arg in "$@"; do
    case "$arg" in
        --skip-generate) SKIP_GENERATE=1 ;;
        --with-tests) WITH_TESTS=1 ;;
        -h|--help) sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) echo "unknown option: $arg" >&2; exit 2 ;;
        *) BASE_REF="$arg" ;;
    esac
done

OUT="${DOCS_DIFF_OUT:-$HERE/out}"
ALLOW="${API_DIFF_ALLOW:-$HERE/api-diff.allow.json}"

# Node: the mise shim isn't always resolvable from scripts, so fall back to the
# newest mise-installed Node, then to Homebrew.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
if ! node --version >/dev/null 2>&1; then
    for dir in $(ls -d "$HOME"/.local/share/mise/installs/node/*/bin 2>/dev/null | sort -V -r); do
        if "$dir/node" --version >/dev/null 2>&1; then
            export PATH="$dir:$PATH"
            break
        fi
    done
fi
node --version >/dev/null 2>&1 || { echo "error: node not found" >&2; exit 2; }

collect_output() {
    # $1 = repo dir that just ran docs:generate, $2 = destination side dir
    local src="$1/docs" dest="$2"
    mkdir -p "$dest"
    [ -f "$src/hammerspoon.d.ts" ] && cp "$src/hammerspoon.d.ts" "$dest/"
    [ -f "$src/api.json" ] && cp "$src/api.json" "$dest/"
    # K5 compares TypeDoc's plain layout where a side has one (the default
    # site uses the Hammerspoon theme, whose page structure differs), so the
    # HTML diff shows content changes rather than theme changes.
    rm -rf "$dest/html"
    if [ -d "$src/ts/html-plain" ]; then
        cp -R "$src/ts/html-plain" "$dest/html"
        echo "plain" > "$dest/html.variant"
    elif [ -d "$src/ts/html" ]; then
        cp -R "$src/ts/html" "$dest/html"
        echo "default" > "$dest/html.variant"
    fi
    return 0
}

generate() {
    # $1 = repo dir, $2 = destination side dir
    local dir="$1" dest="$2" status=0
    mkdir -p "$dest"
    local start=$SECONDS
    (cd "$dir" && npm run docs:generate) > "$dest/generate.log" 2>&1 || status=$?
    # Sides that have the plain TypeDoc variant also render it, for K5
    # (docs:tshtml:plain on revisions before docs:generate:<step>).
    if [ "$status" -eq 0 ]; then
        for script in docs:generate:html-plain docs:tshtml:plain; do
            if grep -q "\"$script\"" "$dir/package.json"; then
                (cd "$dir" && npm run "$script") >> "$dest/generate.log" 2>&1 || status=$?
                break
            fi
        done
    fi
    echo "  docs:generate ${dest##*/}: $((SECONDS - start)) s (exit $status)"
    echo "$status" > "$dest/generate.status"
    if [ "$status" -ne 0 ]; then
        echo "  warning: docs:generate failed (exit $status), see ${dest/#$ROOT/.}/generate.log" >&2
    fi
    collect_output "$dir" "$dest"
}

BASE_SHA="$(git rev-parse --verify "$BASE_REF^{commit}")"
HEAD_SHA="$(git rev-parse HEAD)"
DIRTY="false"
git diff --quiet HEAD -- . ':!_wip/docs-migration/out' 2>/dev/null || DIRTY="true"

if [ "$SKIP_GENERATE" -eq 0 ]; then
    rm -rf "$OUT"
    mkdir -p "$OUT"
    WORKTREE="$(mktemp -d)/base"
    cleanup() { git -C "$ROOT" worktree remove --force "$WORKTREE" >/dev/null 2>&1 || true; }
    trap cleanup EXIT

    echo "Base: $BASE_REF ($BASE_SHA)"
    git worktree add --detach "$WORKTREE" "$BASE_SHA" >/dev/null 2>&1
    # Reuse the working tree's node_modules when the locked dependencies match
    # (package.json alone may differ just by its scripts).
    if git diff --quiet "$BASE_SHA" -- package-lock.json && [ -d node_modules ]; then
        ln -s "$ROOT/node_modules" "$WORKTREE/node_modules"
    else
        echo "  dependencies differ from $BASE_REF, running npm ci in the worktree"
        (cd "$WORKTREE" && npm ci --silent)
    fi
    echo "Head: working tree ($HEAD_SHA, dirty=$DIRTY)"
    [ -d node_modules ] || npm install --silent

    # Both sides generate into their own checkout, so they can run in parallel.
    generate "$WORKTREE" "$OUT/base" &
    BASE_PID=$!
    generate "$ROOT" "$OUT/head"
    wait "$BASE_PID"
fi

cat > "$OUT/meta.json" <<EOF
{
  "baseRef": "$BASE_REF",
  "baseSha": "$BASE_SHA",
  "headRef": "$(git rev-parse --abbrev-ref HEAD)",
  "headSha": "$HEAD_SHA",
  "headSubject": $(git log -1 --format=%s | node -e 'process.stdout.write(JSON.stringify(require("fs").readFileSync(0,"utf8").trim()))'),
  "dirty": $DIRTY,
  "generated": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "baseGenerateStatus": $(cat "$OUT/base/generate.status" 2>/dev/null || echo null),
  "headGenerateStatus": $(cat "$OUT/head/generate.status" 2>/dev/null || echo null)
}
EOF

echo
K1_STATUS=0
if [ -f "$OUT/base/hammerspoon.d.ts" ] && [ -f "$OUT/head/hammerspoon.d.ts" ]; then
    node "$HERE/api-diff.js" "$OUT/base/hammerspoon.d.ts" "$OUT/head/hammerspoon.d.ts" \
        --json "$OUT/k1.json" --allow "$ALLOW" --quiet || K1_STATUS=$?
    diff -u --label base/hammerspoon.d.ts --label head/hammerspoon.d.ts \
        "$OUT/base/hammerspoon.d.ts" "$OUT/head/hammerspoon.d.ts" > "$OUT/dts.diff" || true
else
    echo "K1: hammerspoon.d.ts fehlt auf einer Seite" >&2
    K1_STATUS=1
fi

# api.json (or, once the new pipeline lands, its TypeDoc-derived replacement):
# key-sorted, without the volatile timestamp, then a plain text diff.
sort_json() {
    node -e '
        const fs = require("fs");
        const sortKeys = v => Array.isArray(v) ? v.map(sortKeys)
            : v && typeof v === "object"
                ? Object.fromEntries(Object.keys(v).filter(k => k !== "generatedAt").sort().map(k => [k, sortKeys(v[k])]))
                : v;
        process.stdout.write(JSON.stringify(sortKeys(JSON.parse(fs.readFileSync(process.argv[1], "utf8"))), null, 1) + "\n");
    ' "$1"
}
if [ -f "$OUT/base/api.json" ] && [ -f "$OUT/head/api.json" ]; then
    sort_json "$OUT/base/api.json" > "$OUT/base/api.sorted.json"
    sort_json "$OUT/head/api.json" > "$OUT/head/api.sorted.json"
    diff -u --label base/api.json --label head/api.json \
        "$OUT/base/api.sorted.json" "$OUT/head/api.sorted.json" > "$OUT/apijson.diff" || true
    echo "api.json: $(grep -c '^[-+][^-+]' "$OUT/apijson.diff" || true) geänderte Zeilen (sortiert)"
fi

K5_START=$SECONDS
node "$HERE/html-diff.js" "$OUT/base/html" "$OUT/head/html" "$OUT/k5" --json "$OUT/k5.json"
echo "  … $((SECONDS - K5_START)) s"

K3_STATUS=0
if [ "$WITH_TESTS" -eq 1 ]; then
    echo "K3: xcodebuild test …"
    xcodebuild test -target "Hammerspoon 2" -scheme "Development" -destination 'platform=macOS' \
        > "$OUT/k3.log" 2>&1 || K3_STATUS=$?
    echo "$K3_STATUS" > "$OUT/k3.status"
    grep -E "Executed [0-9]+ tests?|Test run with [0-9]+ tests|\*\* TEST (SUCCEEDED|FAILED) \*\*" "$OUT/k3.log" | tail -3 || true
fi

node "$HERE/docs-diff-report.js" "$OUT"
echo "Report: ${OUT/#$ROOT/.}/report.html"

if [ "$K1_STATUS" -ne 0 ] || [ "$K3_STATUS" -ne 0 ]; then
    exit 1
fi
