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
 * dtsgen links every Swift member to its source with `@see [Source](...)`; the
 * enhancement declarations get the same link to their `hs.<mod>.ts`, found by
 * matching each declaration's qualified name in the source file.
 *
 * Usage: node scripts/docs/generate/merge-swift-and-typescript-declarations.js [<out>] [--source-url <url>]
 *        (defaults: docs/hammerspoon.d.ts, the same base URL as tools/dtsgen)
 */

const fs = require('fs');
const path = require('path');
const ts = require('typescript');

const ROOT = path.join(__dirname, '..', '..', '..');
const SWIFT_DTS = path.join(ROOT, 'build', 'generated', 'dts', 'swift.d.ts');
const ENHANCEMENTS_DTS = path.join(ROOT, 'build', 'generated', 'enhancements', 'dts');
const MODULES_DIR = 'Hammerspoon 2/Modules';
const DEFAULT_SOURCE_URL = 'https://github.com/cmsj/Hammerspoon2/blob/main';

function findDts(dir) {
    if (!fs.existsSync(dir)) return [];
    return fs.readdirSync(dir, { withFileTypes: true }).flatMap(entry => {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) return findDts(full);
        return entry.name.endsWith('.d.ts') ? [full] : [];
    }).sort();
}

/** Declarations that get their own entry in the docs, with the name they are documented under. */
function declarationName(node) {
    if (ts.isVariableStatement(node)) {
        const decl = node.declarationList.declarations[0];
        return decl && ts.isIdentifier(decl.name) ? decl.name.text : undefined;
    }
    if (ts.isConstructorDeclaration(node) || ts.isConstructSignatureDeclaration(node)) return 'constructor';
    if (ts.isFunctionDeclaration(node) || ts.isClassDeclaration(node) || ts.isInterfaceDeclaration(node)
        || ts.isTypeAliasDeclaration(node) || ts.isEnumDeclaration(node) || ts.isMethodDeclaration(node)
        || ts.isMethodSignature(node) || ts.isPropertyDeclaration(node) || ts.isPropertySignature(node)
        || ts.isGetAccessorDeclaration(node) || ts.isSetAccessorDeclaration(node)) {
        return node.name && (ts.isIdentifier(node.name) || ts.isPrivateIdentifier(node.name)) ? node.name.text : undefined;
    }
    return undefined;
}

/**
 * Calls visit(node, qualifiedName) for every documented declaration, where the
 * qualified name joins the enclosing namespaces, classes and interfaces
 * (`hs.task.HSTaskBuilder.run`). Overloads share a name; the first one wins.
 */
function walkDeclarations(sourceFile, visit) {
    const walk = (node, scope) => {
        if (ts.isModuleDeclaration(node)) {
            const inner = [...scope, node.name.text];
            if (node.body) walk(node.body, inner);
            return;
        }
        if (ts.isModuleBlock(node)) {
            node.statements.forEach(s => walk(s, scope));
            return;
        }
        const name = declarationName(node);
        if (name === undefined) return;
        const qualified = [...scope, name].join('.');
        visit(node, qualified);
        if (ts.isClassDeclaration(node) || ts.isInterfaceDeclaration(node)) {
            node.members.forEach(m => walk(m, [...scope, name]));
        }
    };
    sourceFile.statements.forEach(s => walk(s, []));
}

/** Qualified name -> 1-based line of the declaration in an enhancement source file. */
function sourceLines(file) {
    const sf = ts.createSourceFile(file, fs.readFileSync(file, 'utf8'), ts.ScriptTarget.Latest, true);
    const lines = new Map();
    walkDeclarations(sf, (node, name) => {
        if (!lines.has(name)) lines.set(name, sf.getLineAndCharacterOfPosition(node.getStart(sf)).line + 1);
    });
    return lines;
}

/** Adds `@see [Source](<url>#L<line>)` to each declaration in `text` that `lines` knows. */
function addSourceLinks(text, dtsFile, lines, url) {
    const sf = ts.createSourceFile(dtsFile, text, ts.ScriptTarget.Latest, true);
    const edits = [];
    const seen = new Set();
    walkDeclarations(sf, (node, name) => {
        if (seen.has(name) || !lines.has(name)) return;
        seen.add(name);
        const see = `@see [Source](${url}#L${lines.get(name)})`;
        const start = node.getStart(sf);
        const indent = text.slice(text.lastIndexOf('\n', start - 1) + 1, start);
        const docs = node.jsDoc ?? [];
        if (docs.length > 0) {
            const doc = docs[docs.length - 1];
            const close = text.lastIndexOf('*/', doc.end);
            const single = !text.slice(doc.pos, close).includes('\n');
            edits.push(single
                ? { pos: doc.pos, end: doc.end, text: `/**\n${indent} * ${text.slice(doc.pos + 3, close).trim()}\n${indent} * ${see}\n${indent} */` }
                : { pos: close, end: close, text: `* ${see}\n${indent} ` });
        } else {
            edits.push({ pos: start, end: start, text: `/** ${see} */\n${indent}` });
        }
    });
    edits.sort((a, b) => b.pos - a.pos);
    for (const e of edits) text = text.slice(0, e.pos) + e.text + text.slice(e.end);
    return text;
}

/** True when a declaration file has no content besides empty namespaces. */
function isEmpty(text) {
    return text.replace(/declare namespace [\w.]+ \{\s*\}/g, '').trim() === '';
}

function main() {
    const args = process.argv.slice(2);
    const urlIndex = args.indexOf('--source-url');
    const sourceURL = urlIndex >= 0 ? args.splice(urlIndex, 2)[1] : DEFAULT_SOURCE_URL;
    const out = path.resolve(args[0] || path.join(ROOT, 'docs', 'hammerspoon.d.ts'));
    if (!fs.existsSync(SWIFT_DTS)) {
        console.error(`${path.relative(ROOT, SWIFT_DTS)} is missing - run tools/dtsgen first`);
        process.exit(1);
    }

    let merged = fs.readFileSync(SWIFT_DTS, 'utf8').trimEnd() + '\n\n';
    merged += '// ========================================\n// JavaScript enhancements\n// ========================================\n\n';

    let used = 0;
    for (const file of findDts(ENHANCEMENTS_DTS)) {
        let text = fs.readFileSync(file, 'utf8');
        if (isEmpty(text)) continue;
        const rel = path.relative(ENHANCEMENTS_DTS, file).replace(/\.d\.ts$/, '.ts');
        const source = `${MODULES_DIR}/${rel}`;
        const url = `${sourceURL}/${source.split('/').map(encodeURIComponent).join('/')}`;
        text = addSourceLinks(text, file, sourceLines(path.join(ROOT, source)), url);
        merged += `// From ${source}\n${text.trimEnd()}\n\n`;
        used++;
    }

    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.writeFileSync(out, merged);
    console.log(`merge-swift-and-typescript-declarations: swift.d.ts + ${used} enhancement declarations -> ${path.relative(process.cwd(), out)}`);
}

main();
