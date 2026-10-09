#!/usr/bin/env node

/**
 * Appends each compiled enhancement's source map to its hs.<mod>.js as a data
 * URL, so a debugger attached to the JSContext (Safari Web Inspector) shows
 * and stops in hs.<mod>.ts instead of the generated JavaScript. The same for
 * the engine's engine.js and require.js (tsconfig.engine.json).
 *
 * tsc can inline the map itself (--inlineSourceMap), but that does not work
 * for a JSContext:
 *
 *   - Safari does not load a separate .map file for a JSContext, so the map
 *     has to be a data URL, with the TypeScript source embedded (the .ts files
 *     are not in the app bundle).
 *   - tsc base64-encodes the UTF-8 map, which Safari decodes as Latin-1:
 *     non-ASCII characters in the source (→, –, ü) come out garbled. Escaping
 *     them as \uXXXX first keeps the map plain ASCII.
 *
 * So tsc writes hs.<mod>.js.map (sourceMap + inlineSources in
 * tsconfig.enhancements.json) and this script moves it into the .js. `sources`
 * becomes the bare file name: the JS is evaluated with the bundle URL of
 * hs.<mod>.js, so the debugger shows hs.<mod>.ts next to it.
 *
 * Usage: node scripts/docs/generate/inline-enhancement-source-maps.js [<dir>]
 *        (default: build/generated/enhancements/js; build/generated/engine/js for the engine)
 */

const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..', '..');
const dir = path.resolve(ROOT, process.argv[2] || path.join('build', 'generated', 'enhancements', 'js'));

const MAPPING_URL = /\n\/\/# sourceMappingURL=\S+\s*$/;

function* mapFiles(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        const file = path.join(dir, entry.name);
        if (entry.isDirectory()) yield* mapFiles(file);
        else if (entry.name.endsWith('.js.map')) yield file;
    }
}

let count = 0;
for (const mapFile of mapFiles(dir)) {
    const jsFile = mapFile.slice(0, -'.map'.length);
    const map = JSON.parse(fs.readFileSync(mapFile, 'utf8'));
    map.sources = map.sources.map((source) => path.basename(source));
    delete map.sourceRoot;

    const ascii = JSON.stringify(map).replace(/[\u0080-￿]/g,
        (c) => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'));
    const js = fs.readFileSync(jsFile, 'utf8').replace(MAPPING_URL, '\n');
    fs.writeFileSync(jsFile, js + '//# sourceMappingURL=data:application/json;base64,'
        + Buffer.from(ascii, 'ascii').toString('base64') + '\n');
    fs.unlinkSync(mapFile);
    count++;
}
console.log(`Inlined ${count} source maps in ${path.relative(ROOT, dir)}`);
