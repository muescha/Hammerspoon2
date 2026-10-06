#!/usr/bin/env node

/**
 * Lists the values each JavaScript enhancement (Hammerspoon 2/Modules/<mod>/hs.<mod>.ts)
 * exports into its `namespace hs.<mod> { ... }`, read with the TypeScript compiler API.
 *
 * Swift pre-declares these as storage slots (see issue #185), so the module protocol
 * has a matching `@objc var <name>: JSFunction?`. dtsgen uses this list to leave
 * those slots out: the TypeScript declaration, with its real signature, wins.
 *
 * Usage: node scripts/docs/generate/collect-typescript-export-names.js <out.json>
 */

const fs = require('fs');
const path = require('path');
const ts = require('typescript');

const MODULES_DIR = path.join(__dirname, '..', '..', '..', 'Hammerspoon 2', 'Modules');

function exportsOf(file) {
    const sf = ts.createSourceFile(file, fs.readFileSync(file, 'utf8'), ts.ScriptTarget.Latest, true);
    const result = {};
    const isExported = node => !!node.modifiers?.some(m => m.kind === ts.SyntaxKind.ExportKeyword);

    for (const st of sf.statements) {
        if (!ts.isModuleDeclaration(st)) continue;
        const names = [st.name.text];
        let body = st.body;
        while (body && ts.isModuleDeclaration(body)) {
            names.push(body.name.text);
            body = body.body;
        }
        if (!body || !ts.isModuleBlock(body)) continue;
        const ns = names.join('.');
        const list = (result[ns] ||= []);
        for (const member of body.statements) {
            if (!isExported(member)) continue;
            if (ts.isFunctionDeclaration(member) || ts.isClassDeclaration(member) || ts.isEnumDeclaration(member)) {
                list.push(member.name.text);
            } else if (ts.isVariableStatement(member)) {
                for (const decl of member.declarationList.declarations) list.push(decl.name.getText(sf));
            }
        }
    }
    return result;
}

function main() {
    const out = process.argv[2];
    if (!out) {
        console.error('Usage: node scripts/docs/generate/collect-typescript-export-names.js <out.json>');
        process.exit(2);
    }
    const all = {};
    for (const dir of fs.readdirSync(MODULES_DIR).sort()) {
        const file = path.join(MODULES_DIR, dir, `${dir}.ts`);
        if (!fs.existsSync(file)) continue;
        for (const [ns, names] of Object.entries(exportsOf(file))) {
            all[ns] = [...new Set([...(all[ns] || []), ...names])].sort();
        }
    }
    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.writeFileSync(out, JSON.stringify(all, null, 2) + '\n');
    const count = Object.values(all).reduce((n, l) => n + l.length, 0);
    console.log(`collect-typescript-export-names: ${count} exports in ${Object.keys(all).length} namespaces -> ${path.relative(process.cwd(), out)}`);
}

main();
