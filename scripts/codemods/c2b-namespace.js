#!/usr/bin/env node
// C2b codemod: convert an enhancement from assignment form to `namespace hs.<mod> { ... }`.
// Usage: node c2b-namespace.js [--global=Name,...] <file> [<file> ...]
//        (rewrites in place; needs `typescript` resolvable from the cwd)
//
// Rules (from the C2b commit message):
//   hs.foo.bar = function(...) {...};   ->   export function bar(...) {...}
//   hs.foo.baz = expr;                  ->   export const baz = expr;
// Everything after the header comment, "use strict" and a file-level comment block moves into
// the namespace, indented by 4 spaces (template literal contents are left untouched).
// --global=Name keeps that top-level class/function global, between two namespace blocks
// (C2b does this for HSHotkeyModal, the public return type of hs.hotkey.createModal()).
// hs.task's IIFE was rewritten by hand in C2b and is not handled here.
"use strict";
const fs = require("fs");
const path = require("path");
const ts = require("typescript");

function parse(text) {
    return ts.createSourceFile("x.ts", text, ts.ScriptTarget.Latest, true);
}

// Rewrites hs.<mod>.x = ... statements in a run of complete statements and indents it.
function namespaceBlock(text, mod) {
    const sf = parse(text);
    const edits = [];
    for (const st of sf.statements) {
        if (!ts.isExpressionStatement(st)) continue;
        const e = st.expression;
        if (!ts.isBinaryExpression(e) || e.operatorToken.kind !== ts.SyntaxKind.EqualsToken) continue;
        if (!ts.isPropertyAccessExpression(e.left) || e.left.expression.getText(sf) !== mod) continue;
        const name = e.left.name.text;
        const rhs = e.right;
        const start = st.getStart(sf), end = st.getEnd();
        if (ts.isFunctionExpression(rhs) && !rhs.name && !rhs.asteriskToken) {
            const params = text.slice(rhs.parameters.pos, rhs.parameters.end);
            const asyncKw = rhs.modifiers?.some(m => m.kind === ts.SyntaxKind.AsyncKeyword) ? "async " : "";
            edits.push({ start, end, text: `export ${asyncKw}function ${name}(${params}) ${rhs.body.getText(sf)}` });
        } else {
            const semi = text[end - 1] === ";" ? ";" : "";
            edits.push({ start, end, text: `export const ${name} = ${rhs.getText(sf)}${semi}` });
        }
    }
    let out = text;
    for (const ed of edits.sort((a, b) => b.start - a.start)) {
        out = out.slice(0, ed.start) + ed.text + out.slice(ed.end);
    }

    const spans = [];
    (function walk(node) {
        if (ts.isNoSubstitutionTemplateLiteral(node) || ts.isTemplateExpression(node)) {
            spans.push([node.getStart(), node.getEnd()]);
        }
        ts.forEachChild(node, walk);
    })(parse(out));

    const lead = out.match(/^\n*/)[0];
    let pos = lead.length;
    const lines = out.slice(lead.length).replace(/\s+$/, "").split("\n").map(line => {
        const inside = spans.some(([s, e]) => pos > s && pos < e);
        pos += line.length + 1;
        return inside || line === "" ? line : "    " + line;
    });
    return `${lead}namespace ${mod} {\n${lines.join("\n")}\n}\n`;
}

function convert(file, globals) {
    const text = fs.readFileSync(file, "utf8");
    const mod = path.basename(file).replace(/\.ts$/, "");
    const sf = parse(text);
    const stmts = sf.statements;

    let first = 0;
    if (stmts.length && ts.isExpressionStatement(stmts[0]) && ts.isStringLiteral(stmts[0].expression)
        && stmts[0].expression.text === "use strict") first = 1;
    if (first >= stmts.length) return;

    // A file-level comment block, separated from the first statement by a blank line, stays outside.
    let bodyStart = stmts[first].getFullStart();
    const trivia = text.slice(bodyStart, stmts[first].getStart(sf));
    const lastBlank = trivia.replace(/\n[ \t]*$/, "").lastIndexOf("\n\n");
    if (lastBlank > 0 && /\S/.test(trivia.slice(0, lastBlank))) bodyStart += lastBlank + 1;

    // Split the body at statements that stay global.
    let out = text.slice(0, bodyStart);
    let segStart = bodyStart;
    for (const st of stmts.slice(first)) {
        if (!((ts.isClassDeclaration(st) || ts.isFunctionDeclaration(st)) && st.name && globals.has(st.name.text))) continue;
        out += namespaceBlock(text.slice(segStart, st.getFullStart()), mod);
        out += "\n" + text.slice(st.getFullStart(), st.getEnd()).replace(/^\n+/, "") + "\n";
        segStart = st.getEnd();
    }
    out += segStart === bodyStart ? namespaceBlock(text.slice(segStart), mod)
        : namespaceBlock(text.slice(segStart).replace(/^\n+/, "\n"), mod);
    fs.writeFileSync(file, out);
}

const args = process.argv.slice(2);
const globals = new Set(args.filter(a => a.startsWith("--global=")).flatMap(a => a.slice(9).split(",")));
for (const f of args.filter(a => !a.startsWith("--"))) convert(f, globals);
