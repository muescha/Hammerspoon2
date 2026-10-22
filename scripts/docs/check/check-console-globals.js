#!/usr/bin/env node
// Checks the Console's descriptions of the built-in globals (Hammerspoon 2/Windows/Console/
// Completion/TypeScript/jsglobals.d.ts) against the globals TypeScript's library leaves
// undocumented.
//
// TypeScriptLanguageService.swift shows a global's description from jsglobals.d.ts when the
// library has none. So a TypeScript update that brings a new undocumented global fails here until
// it has a description, instead of showing up in the completion without one; and an entry whose
// global gained documentation of its own (or went away) fails until it is removed.

const ts = require('typescript');
const fs = require('fs');
const path = require('path');

const NAME = 'jsglobals.d.ts';
const FILE = path.join(__dirname, '../../../Hammerspoon 2/Windows/Console/Completion/TypeScript', NAME);

/** The globals TypeScript offers at the start of an empty `console.js` without documentation. */
function undocumentedGlobals() {
    const libDir = path.dirname(require.resolve('typescript'));
    const file = 'console.js';
    const read = name => name === file ? '' : fs.existsSync(path.join(libDir, name)) ? fs.readFileSync(path.join(libDir, name), 'utf8') : undefined;
    const service = ts.createLanguageService({
        getScriptFileNames: () => [file],
        getScriptVersion: () => '1',
        getScriptSnapshot: name => { const text = read(name); return text === undefined ? undefined : ts.ScriptSnapshot.fromString(text); },
        getCurrentDirectory: () => '/',
        // As in TypeScriptLanguageService.swift
        getCompilationSettings: () => ({ target: ts.ScriptTarget.ES2022, lib: ['lib.es2025.d.ts'], allowJs: true, checkJs: true, noEmit: true, types: [] }),
        getDefaultLibFileName: () => 'lib.es2025.d.ts',
        fileExists: name => read(name) !== undefined,
        readFile: read,
    });
    const names = new Set();
    for (const entry of service.getCompletionsAtPosition(file, 0, {})?.entries ?? []) {
        if (entry.kind === 'keyword') continue;
        const details = service.getCompletionEntryDetails(file, 0, entry.name, {}, entry.source, {}, entry.data);
        if (!ts.displayPartsToString(details?.documentation ?? []).trim()) names.add(entry.name);
    }
    return names;
}

/** The entries of `interface __HSGlobals` in jsglobals.d.ts, with problems found. */
function entries() {
    const text = fs.readFileSync(FILE, 'utf8');
    const source = ts.createSourceFile(NAME, text, ts.ScriptTarget.ES2022, true);
    const problems = source.parseDiagnostics.map(d => `${NAME}: ${ts.flattenDiagnosticMessageText(d.messageText, ' ')}`);
    const declaration = source.statements.find(s => ts.isInterfaceDeclaration(s) && s.name.text === '__HSGlobals');
    if (!declaration) return { names: [], problems: [...problems, `${NAME}: no interface __HSGlobals`] };
    const names = [];
    for (const member of declaration.members) {
        const name = member.name.getText(source);
        if (names.includes(name)) problems.push(`${NAME}: "${name}" twice`);
        names.push(name);
        if (!ts.getJSDocCommentsAndTags(member).some(doc => ts.isJSDoc(doc) && doc.comment)) problems.push(`${NAME}: "${name}" has no description`);
        // A link makes the docs panel as wide as the URL.
        if (ts.getJSDocTags(member).some(tag => tag.tagName.text === 'see')) problems.push(`${NAME}: "${name}" has a @see, which the docs panel can't fit`);
    }
    return { names, problems };
}

const undocumented = undocumentedGlobals();
const { names, problems } = entries();
for (const name of [...undocumented].filter(n => !names.includes(n)).sort()) {
    problems.push(`${NAME}: TypeScript has no documentation for the global "${name}", and it has no entry (add one)`);
}
for (const name of names.filter(n => !undocumented.has(n))) {
    problems.push(`${NAME}: "${name}" is not an undocumented global TypeScript offers (any more); remove its entry`);
}
for (const problem of problems) console.log(`❌ ${problem}`);
if (!problems.length) console.log(`✓ ${NAME}: ${names.length} globals, every one TypeScript leaves undocumented described`);
process.exit(problems.length ? 1 : 0);
