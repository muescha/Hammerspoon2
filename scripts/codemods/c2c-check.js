#!/usr/bin/env node
// C2c check: type annotations must not change the emitted JavaScript. Transpiles every
// enhancement in the working tree and at <rev> (comments removed) and compares the output.
// Usage: node c2c-check.js [<rev>]    (default HEAD; exit 1 on mismatch)
"use strict";
const fs = require("fs");
const path = require("path");
const cp = require("child_process");
const ts = require("typescript");

const rev = process.argv[2] || "HEAD";
const dir = "Hammerspoon 2/Modules";
const opts = { compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ESNext, removeComments: true } };
const files = fs.readdirSync(dir).map(m => path.join(dir, m, `${m}.ts`)).filter(f => fs.existsSync(f));

let bad = 0;
for (const f of files) {
    const before = cp.execFileSync("git", ["show", `${rev}:${f}`], { encoding: "utf8" });
    const after = fs.readFileSync(f, "utf8");
    if (ts.transpileModule(before, opts).outputText !== ts.transpileModule(after, opts).outputText) {
        bad++;
        console.log(`DIFF ${f}`);
    }
}
console.log(`${files.length} files, ${bad} with different JavaScript`);
process.exit(bad ? 1 : 0);
