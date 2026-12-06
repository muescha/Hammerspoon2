#!/usr/bin/env node
// C2c helper: move the {Type} markers of exported namespace functions out of their JSDoc and
// into the signatures. Only the mechanical part of C2c; other annotations are done by hand.
// Usage: node c2c-jsdoc-types.js <file> [<file> ...]   (rewrites in place)
//
//   @param {T} name - d     ->  name: T            (JSDoc: @param name - d)
//   @param {T} [name] - d   ->  name?: T           (JSDoc: @param name - d)
//   @returns {T} d          ->  ): T               (JSDoc: @returns d)
//   no @returns, no `return <expr>`  ->  ): void
"use strict";
const fs = require("fs");
const ts = require("typescript");

function splitBraced(s) {
    // s starts with "{": return [inner, rest]
    let depth = 0;
    for (let i = 0; i < s.length; i++) {
        if (s[i] === "{") depth++;
        else if (s[i] === "}" && --depth === 0) return [s.slice(1, i), s.slice(i + 1)];
    }
    return null;
}

function returnsValue(body) {
    let found = false;
    (function walk(n) {
        if (found) return;
        if (ts.isFunctionLike(n) && n !== body.parent) return; // nested functions don't count
        if (ts.isReturnStatement(n) && n.expression) { found = true; return; }
        ts.forEachChild(n, walk);
    })(body);
    return found;
}

for (const file of process.argv.slice(2)) {
    const text = fs.readFileSync(file, "utf8");
    const sf = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true);
    const edits = [];

    (function visit(node) {
        if (ts.isModuleBlock(node)) {
            for (const st of node.statements) {
                if (!ts.isFunctionDeclaration(st) || !st.body) continue;
                if (!st.modifiers?.some(m => m.kind === ts.SyntaxKind.ExportKeyword)) continue;
                const jsdoc = (st.jsDoc || [])[0];
                const params = {}, ret = {};
                if (jsdoc) {
                    // Rewrite the JSDoc text itself, line by line.
                    const start = jsdoc.getStart(sf), end = jsdoc.getEnd();
                    const lines = text.slice(start, end).split("\n").map(line => {
                        let m = line.match(/^(\s*\*\s*@param\s+)(\{.*)$/);
                        if (m) {
                            const sp = splitBraced(m[2]);
                            if (!sp) return line;
                            const [type, rest] = sp;
                            const nm = rest.match(/^\s+(\[?)([\w.]+)\]?(.*)$/);
                            if (!nm) return line;
                            if (!nm[2].includes(".")) params[nm[2]] = { type, optional: nm[1] === "[" };
                            if (nm[2].includes(".")) return line; // nested option fields keep their type
                            return `${m[1]}${nm[2]}${nm[3]}`;
                        }
                        m = line.match(/^(\s*\*\s*@returns?\s+)(\{.*)$/);
                        if (m) {
                            const sp = splitBraced(m[2]);
                            if (!sp) return line;
                            ret.type = sp[0];
                            return `${m[1]}${sp[1].trimStart()}`.replace(/\s+$/, "");
                        }
                        return line;
                    });
                    edits.push({ start, end, text: lines.join("\n") });
                }
                for (const p of st.parameters) {
                    if (p.type) continue;
                    const info = params[p.name.getText(sf)];
                    if (!info) continue;
                    const q = info.optional && !p.questionToken && !p.initializer ? "?" : "";
                    edits.push({ start: p.name.getEnd(), end: p.name.getEnd(), text: `${q}: ${info.type}` });
                }
                if (!st.type) {
                    const rt = ret.type || (returnsValue(st.body) ? null : "void");
                    if (rt) {
                        const close = text.lastIndexOf(")", st.body.getStart(sf));
                        edits.push({ start: close + 1, end: close + 1, text: `: ${rt}` });
                    }
                }
            }
        }
        ts.forEachChild(node, visit);
    })(sf);

    let out = text;
    for (const ed of edits.sort((a, b) => b.start - a.start)) {
        out = out.slice(0, ed.start) + ed.text + out.slice(ed.end);
    }
    fs.writeFileSync(file, out);
}
