#!/usr/bin/env node
// C2a codemod: convert `///` doc comments in an enhancement file to JSDoc.
// Usage: node c2a-jsdoc.js <file> [<file> ...]   (rewrites in place)
//
// Rules (from the C2a commit message):
//   Parameters/Parameter x/Returns/Example  -> @param/@returns/@example
//   {Type} markers stay ({Type} moves before the name for @param)
//   nested option fields                    -> @param spec.field
//   [optional]                              -> [name]
//   SKIP_DOCS                               -> /** @internal */
"use strict";
const fs = require("fs");

function splitType(text) {
    // Returns { type, rest } for a leading balanced {...}, else { type: null, rest: text }.
    const t = text.trimStart();
    if (!t.startsWith("{")) return { type: null, rest: text.trim() };
    let depth = 0;
    for (let i = 0; i < t.length; i++) {
        if (t[i] === "{") depth++;
        else if (t[i] === "}") {
            depth--;
            if (depth === 0) return { type: t.slice(1, i), rest: t.slice(i + 1).trim() };
        }
    }
    return { type: null, rest: text.trim() };
}

function paramLine(name, text) {
    let { type, rest } = splitType(text);
    let optional = false;
    const m = rest.match(/^\[optional\]\s*(.*)$/);
    if (m) { optional = true; rest = m[1]; }
    const n = optional ? `[${name}]` : name;
    return `@param ${type !== null ? `{${type}} ` : ""}${n} - ${rest}`.replace(/ - $/, "");
}

function convertBlock(lines, indent) {
    const content = lines.map(l => l.replace(/^\s*\/\/\/ ?/, ""));
    if (content.length === 1 && content[0].trim() === "SKIP_DOCS") return [`${indent}/** @internal */`];
    const out = [];
    let section = "desc";
    let parents = []; // [{ level, name }]
    for (const raw of content) {
        let m;
        if ((m = raw.match(/^Parameters:\s*$/))) { section = "params"; parents = []; continue; }
        if ((m = raw.match(/^Parameter (\w+):\s*(.*)$/))) { section = "params"; out.push(paramLine(m[1], m[2])); continue; }
        if ((m = raw.match(/^Returns:\s*(.*)$/))) {
            section = "returns";
            if (m[1].trim()) out.push(`@returns ${m[1].trim()}`);
            continue;
        }
        if ((m = raw.match(/^Examples?:\s*$/))) { section = "example"; out.push("@example"); continue; }
        if (section === "params" && (m = raw.match(/^(\s*)- (\w+):\s*(.*)$/))) {
            const level = m[1].length;
            parents = parents.filter(p => p.level < level);
            const full = [...parents.map(p => p.name), m[2]].join(".");
            parents.push({ level, name: m[2] });
            out.push(paramLine(full, m[3]));
            continue;
        }
        if (section === "returns" && (m = raw.match(/^\s*- (.*)$/))) { out.push(`@returns ${m[1].trim()}`); continue; }
        out.push(raw);
    }
    return [`${indent}/**`, ...out.map(l => (l === "" ? `${indent} *` : `${indent} * ${l}`)), `${indent} */`];
}

for (const file of process.argv.slice(2)) {
    const src = fs.readFileSync(file, "utf8").split("\n");
    const out = [];
    for (let i = 0; i < src.length; ) {
        const m = src[i].match(/^(\s*)\/\/\//);
        if (!m) { out.push(src[i++]); continue; }
        const block = [];
        while (i < src.length && /^\s*\/\/\//.test(src[i])) block.push(src[i++]);
        out.push(...convertBlock(block, m[1]));
    }
    fs.writeFileSync(file, out.join("\n"));
}
