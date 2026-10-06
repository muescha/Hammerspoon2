#!/usr/bin/env node

/**
 * Runs after `npm install`. When the Swift-bridged declarations that the
 * JavaScript enhancements are type-checked against are missing (a fresh clone
 * that has not been built yet), prints how to generate them. It deliberately
 * does not generate them itself: that compiles tools/dtsgen with `swift build`.
 *
 * npm (7+) hides the output of lifecycle scripts unless they fail, so the hint
 * is written to the terminal directly, falling back to stderr without one.
 */

const fs = require('fs');
const path = require('path');

const SWIFT_DTS = path.join(__dirname, '..', '..', 'build', 'generated', 'dts', 'swift.d.ts');

if (!fs.existsSync(SWIFT_DTS)) {
    const hint =
        '\nbuild/generated/dts/swift.d.ts is missing, so editors cannot type the hs.* API in\n' +
        'Modules/*/hs.*.ts. Run `npm run types` to generate it (builds tools/dtsgen with Swift),\n' +
        'or build the app in Xcode once.\n\n';
    try {
        fs.writeFileSync('/dev/tty', hint);
    } catch {
        process.stderr.write(hint);
    }
}
