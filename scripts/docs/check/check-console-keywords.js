#!/usr/bin/env node
// Checks the Console's keyword descriptions (Hammerspoon 2/Windows/Console/Completion/
// TypeScript/<ext>keywords.d.ts) against the keywords TypeScript offers for console.<ext>.
//
// The files are also the list of keywords the Console offers: one TypeScript suggests without
// an entry is left out. So a TypeScript update that brings a new keyword fails here until it
// has a description (or is listed below as deliberately left out), instead of silently
// disappearing from the completion.

const ts = require('typescript');
const fs = require('fs');
const path = require('path');

const DIR = path.join(__dirname, '../../../Hammerspoon 2/Windows/Console/Completion/TypeScript');

// Offered by TypeScript but without use in the input's language.
const LEFT_OUT = {
    js: ['accessor', 'as', 'asserts', 'package', 'satisfies'], // TypeScript only; reserved
    ts: ['package'], // reserved, no use in TypeScript either
};

// Places in the input where TypeScript offers different keywords.
const POSITIONS = [
    '', 'x = ', 'x ', 'class A { ', 'class A { constructor(', 'async function f() { ', 'function* g() { ',
    'switch (x) { ', 'for (const v ', 'let v: ', 'interface I { ', 'function f(x): ', 'type T<X> = X extends ',
];

/** The keywords TypeScript offers anywhere in POSITIONS for an input `console.<ext>`. */
function offeredKeywords(ext) {
    const libDir = path.dirname(require.resolve('typescript'));
    const file = `console.${ext}`;
    const files = { [file]: '' };
    const read = name => files[name] ?? (fs.existsSync(path.join(libDir, name)) ? fs.readFileSync(path.join(libDir, name), 'utf8') : undefined);
    let version = 0;
    const service = ts.createLanguageService({
        getScriptFileNames: () => [file],
        getScriptVersion: () => String(version),
        getScriptSnapshot: name => { const text = read(name); return text === undefined ? undefined : ts.ScriptSnapshot.fromString(text); },
        getCurrentDirectory: () => '/',
        // As in TypeScriptLanguageService.swift
        getCompilationSettings: () => ({ target: ts.ScriptTarget.ES2022, lib: ['lib.es2025.d.ts'], allowJs: true, checkJs: true, noEmit: true, types: [] }),
        getDefaultLibFileName: () => 'lib.es2025.d.ts',
        fileExists: name => read(name) !== undefined,
        readFile: read,
    });
    const keywords = new Set();
    for (const text of POSITIONS) {
        files[file] = text;
        version++;
        const completions = service.getCompletionsAtPosition(file, text.length, {});
        for (const entry of completions?.entries ?? []) {
            if (entry.kind === 'keyword') keywords.add(entry.name);
        }
    }
    return keywords;
}

/** The entries of `interface __HSKeywords` in `<ext>keywords.d.ts`, with problems found. */
function entries(ext) {
    const name = `${ext}keywords.d.ts`;
    const text = fs.readFileSync(path.join(DIR, name), 'utf8');
    const source = ts.createSourceFile(name, text, ts.ScriptTarget.ES2022, true);
    const problems = source.parseDiagnostics.map(d => `${name}: ${ts.flattenDiagnosticMessageText(d.messageText, ' ')}`);
    const declaration = source.statements.find(s => ts.isInterfaceDeclaration(s) && s.name.text === '__HSKeywords');
    if (!declaration) return { names: [], problems: [...problems, `${name}: no interface __HSKeywords`] };
    const names = [];
    for (const member of declaration.members) {
        const keyword = member.name.getText(source);
        if (names.includes(keyword)) problems.push(`${name}: "${keyword}" twice`);
        names.push(keyword);
        if (!ts.getJSDocCommentsAndTags(member).some(doc => ts.isJSDoc(doc) && doc.comment)) problems.push(`${name}: "${keyword}" has no description`);
        if (!ts.getJSDocTags(member).some(tag => tag.tagName.text === 'syntax')) problems.push(`${name}: "${keyword}" has no @syntax`);
        const categories = ts.getJSDocTags(member).filter(tag => tag.tagName.text === 'category' && tag.comment);
        if (categories.length !== 1) problems.push(`${name}: "${keyword}" needs one @category, has ${categories.length}`);
    }
    return { names, problems };
}

let failed = false;
for (const ext of ['js', 'ts']) {
    const { names, problems } = entries(ext);
    const missing = [...offeredKeywords(ext)].filter(k => !names.includes(k) && !LEFT_OUT[ext].includes(k)).sort();
    for (const keyword of missing) {
        problems.push(`${ext}keywords.d.ts: TypeScript offers "${keyword}" for console.${ext}, but it has no entry (add one, or list it in LEFT_OUT)`);
    }
    for (const problem of problems) console.log(`❌ ${problem}`);
    if (problems.length) failed = true;
    else console.log(`✓ ${ext}keywords.d.ts: ${names.length} keywords, every one TypeScript offers for console.${ext} described`);
}
process.exit(failed ? 1 : 0);
