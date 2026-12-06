//
//  docs-enhancements.js
//  Hammerspoon 2
//
//  Reads a module's JavaScript enhancement, Modules/<mod>/hs.<mod>.ts, for the docs scripts.
//  They parse it as JavaScript, so its type annotations are removed first with Node's
//  module.stripTypeScriptTypes() (Node 22.13+), which replaces them with whitespace: every
//  line and column stays where it was, so the line numbers in the docs still point at the
//  source on GitHub.
//

const fs = require('fs');
const { stripTypeScriptTypes } = require('module');

/**
 * Whether a file is a module's enhancement, hs.<mod>.ts (TypeScript, compiled by
 * scripts/compile-typescript.sh), rather than a declaration file.
 */
function isEnhancementFile(file) {
    return file.endsWith('.ts') && !file.endsWith('.d.ts');
}

/**
 * The source of an enhancement with its type annotations blanked out, as JavaScript.
 */
function readEnhancementSource(filePath) {
    const source = fs.readFileSync(filePath, 'utf8');
    // stripTypeScriptTypes() is still experimental and says so on stderr on every run (once
    // per process), which the Xcode build log and CI would show for every docs build. Only
    // that warning is dropped; any other passes through.
    const emitWarning = process.emitWarning;
    process.emitWarning = (warning, ...rest) => {
        const text = String(warning && warning.message || warning);
        if (!text.startsWith('stripTypeScriptTypes is an experimental feature')) emitWarning.call(process, warning, ...rest);
    };
    try {
        return stripTypeScriptTypes(source, { mode: 'strip' });
    } finally {
        process.emitWarning = emitWarning;
    }
}

module.exports = { isEnhancementFile, readEnhancementSource };
