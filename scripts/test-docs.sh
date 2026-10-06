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

# Run the full documentation pipeline
echo
echo "Running documentation generation..."
npm run docs:generate

# Check api.json
if [ ! -f "docs/api.json" ]; then
    echo "❌ api.json not generated"
    exit 1
fi
MODULE_COUNT=$(node -e 'console.log(require("./docs/api.json").modules.length)')
if [ "$MODULE_COUNT" -eq 0 ]; then
    echo "❌ api.json contains no modules"
    exit 1
fi
echo "✓ api.json generated"
echo "  Found $MODULE_COUNT modules"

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
echo "  - API data: docs/api.json"
echo "  - Declarations: docs/hammerspoon.d.ts"
echo "  - HTML: docs/ts/html/index.html"
echo
echo "To view HTML documentation:"
echo "  open docs/ts/html/index.html"
