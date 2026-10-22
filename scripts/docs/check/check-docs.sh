#!/bin/bash
# Quick test script to verify documentation generation

set -e

echo "Testing Hammerspoon 2 Documentation System"
echo "==========================================="
echo

# Check Node.js is available
if ! command -v node &> /dev/null; then
    echo "❌ Node.js is not installed"
    exit 1
fi
echo "✓ Node.js is available: $(node --version)"

# Check npm is available
if ! command -v npm &> /dev/null; then
    echo "❌ npm is not installed"
    exit 1
fi
echo "✓ npm is available: $(npm --version)"

# Check if node_modules exists
if [ ! -d "node_modules" ]; then
    echo "⚠ node_modules not found, running npm install..."
    npm install
fi
echo "✓ Dependencies installed"

# dtsgen's own tests (how @available and doc conventions become declarations)
echo
echo "Running dtsgen tests..."
if ! swift test --package-path tools/dtsgen; then
    echo "❌ dtsgen tests failed"
    exit 1
fi
echo "✓ dtsgen tests passed"

# The Console's keyword descriptions against the keywords TypeScript offers
echo
echo "Checking the Console's keyword descriptions..."
if ! node scripts/docs/check/check-console-keywords.js; then
    echo "❌ Console keyword descriptions incomplete"
    exit 1
fi

# The Console's descriptions of the built-in globals TypeScript leaves undocumented
echo
echo "Checking the Console's built-in global descriptions..."
if ! node scripts/docs/check/check-console-globals.js; then
    echo "❌ Console built-in global descriptions incomplete"
    exit 1
fi

# Run the full documentation pipeline
echo
echo "Running documentation generation..."
npm run docs:generate

# Check the TypeDoc model (build/generated/typedoc.json)
TYPEDOC_JSON="build/generated/typedoc.json"
if [ ! -f "$TYPEDOC_JSON" ]; then
    echo "❌ typedoc.json not generated"
    exit 1
fi
# All namespaces (console, hs, hs.*, ...) and the hs.* modules among them
read -r NAMESPACE_COUNT MODULE_COUNT < <(node -e '
const p = require("./" + process.argv[1]);
const ns = d => (d.children || []).filter(c => c.kind === 4);
const all = [];
const walk = (d, prefix) => ns(d).forEach(c => { const n = prefix + c.name; all.push(n); walk(c, n + "."); });
walk(p, "");
console.log(all.length, all.filter(n => n.startsWith("hs.")).length);
' "$TYPEDOC_JSON")
if [ "${MODULE_COUNT:-0}" -eq 0 ]; then
    echo "❌ typedoc.json contains no hs.* namespaces"
    exit 1
fi
echo "✓ typedoc.json generated"
echo "  Found $NAMESPACE_COUNT namespaces, $MODULE_COUNT of them hs.* modules"

# Check TypeScript declarations
if [ ! -s "docs/hammerspoon.d.ts" ]; then
    echo "❌ hammerspoon.d.ts not generated"
    exit 1
fi
echo "✓ hammerspoon.d.ts generated"

# Check HTML output
if [ ! -f "docs/ts/html/index.html" ]; then
    echo "❌ index.html not generated"
    exit 1
fi
HTML_FILE_COUNT=$(find docs/ts/html -name "*.html" | wc -l)
echo "✓ HTML documentation generated"
echo "  Generated $HTML_FILE_COUNT HTML files"

# Summary
echo
echo "==========================================="
echo "✅ All tests passed!"
echo
echo "Documentation available at:"
echo "  - TypeDoc model: build/generated/typedoc.json"
echo "  - Declarations: docs/hammerspoon.d.ts"
echo "  - HTML: docs/ts/html/index.html"
echo
echo "To view HTML documentation:"
echo "  open docs/ts/html/index.html"
