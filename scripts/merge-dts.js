#!/usr/bin/env node

/**
 * Merges the two halves of the public API into docs/hammerspoon.d.ts:
 *
 *   build/generated/dts/swift.d.ts            Swift-bridged API (tools/dtsgen)
 *   build/generated/enhancements/dts/**.d.ts  JavaScript enhancements (tsc --declaration)
 *
 * Both declare the namespace `hs.<mod>` (dtsgen nested as `namespace hs { namespace <mod> }`,
 * tsc in the dotted form); TypeScript merges them. Enhancements that only
 * keep internal state (watcher emitters) declare nothing public and are skipped.
 *
 * Usage: node scripts/merge-dts.js [<out>]   (default: docs/hammerspoon.d.ts)
 */

const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const SWIFT_DTS = path.join(ROOT, 'build', 'generated', 'dts', 'swift.d.ts');
const ENHANCEMENTS_DTS = path.join(ROOT, 'build', 'generated', 'enhancements', 'dts');

function findDts(dir) {
    if (!fs.existsSync(dir)) return [];
    return fs.readdirSync(dir, { withFileTypes: true }).flatMap(entry => {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) return findDts(full);
        return entry.name.endsWith('.d.ts') ? [full] : [];
    }).sort();
}

/** True when a declaration file has no content besides empty namespaces. */
function isEmpty(text) {
    return text.replace(/declare namespace [\w.]+ \{\s*\}/g, '').trim() === '';
}

function main() {
    const out = path.resolve(process.argv[2] || path.join(ROOT, 'docs', 'hammerspoon.d.ts'));
    if (!fs.existsSync(SWIFT_DTS)) {
        console.error(`${path.relative(ROOT, SWIFT_DTS)} is missing - run tools/dtsgen first`);
        process.exit(1);
    }

    let merged = fs.readFileSync(SWIFT_DTS, 'utf8').trimEnd() + '\n\n';
    merged += '// ========================================\n// JavaScript enhancements\n// ========================================\n\n';

    let used = 0;
    for (const file of findDts(ENHANCEMENTS_DTS)) {
        const text = fs.readFileSync(file, 'utf8');
        if (isEmpty(text)) continue;
        const rel = path.relative(ENHANCEMENTS_DTS, file).replace(/\.d\.ts$/, '.ts');
        merged += `// From Hammerspoon 2/Modules/${rel}\n${text.trimEnd()}\n\n`;
        used++;
    }

    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.writeFileSync(out, merged);
    console.log(`merge-dts: swift.d.ts + ${used} enhancement declarations -> ${path.relative(process.cwd(), out)}`);
}

main();
