#!/usr/bin/env node
// C2b check: run an enhancement's original assignment-form JS and the transpiled namespace-form
// TS against a stub `hs`, and compare which properties each writes onto hs.<mod> (and with
// which typeof), plus which globals it defines.
// Usage: node c2b-check.js <orig.js> <new.ts>    (exit 1 on mismatch)
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");
const ts = require("typescript");

function stubFn() {
    const f = function () { return stubFn(); };
    return new Proxy(f, {
        get: (t, k) => (k in t ? t[k] : k === Symbol.toPrimitive ? () => "" : stubFn()),
        construct: () => stubFn(),
    });
}

function run(code, mod) {
    const writes = {};
    const modObj = new Proxy({}, {
        set(t, k, v) { writes[k] = typeof v; t[k] = v; return true; },
        get(t, k) { return k in t ? t[k] : stubFn(); },
    });
    const hsProxy = new Proxy({}, { get: (t, k) => (k === mod.split(".")[1] ? modObj : stubFn()) });
    const stubs = {};
    let ctx, before;
    for (let i = 0; i < 50; i++) {
        for (const k of Object.keys(writes)) delete writes[k];
        ctx = { console, hs: hsProxy, ...stubs };
        vm.createContext(ctx);
        before = new Set(Object.getOwnPropertyNames(ctx));
        try { vm.runInContext(code, ctx); break; }
        catch (e) {
            const m = /^(\w+) is not defined/.exec(e.message);
            if (!m) throw e;
            stubs[m[1]] = stubFn();
        }
    }
    const globals = Object.getOwnPropertyNames(ctx).filter(k => !before.has(k)).sort();
    return { writes, globals };
}

const [orig, neu] = process.argv.slice(2);
const mod = path.basename(neu).replace(/\.ts$/, "");
const js = ts.transpileModule(fs.readFileSync(neu, "utf8"), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.None, removeComments: false },
}).outputText;
const a = run(fs.readFileSync(orig, "utf8"), mod);
const b = run(js, mod);
const fmt = r => JSON.stringify(Object.keys(r.writes).sort().map(k => `${k}:${r.writes[k]}`));
let ok = fmt(a) === fmt(b);
// `hs` itself is a var in the transpiled output; a global class that stays global must remain global.
const ga = a.globals.join(","), gb = b.globals.filter(g => g !== "hs").join(",");
console.log(`${mod}: writes ${ok ? "same" : "DIFFER"} (${Object.keys(a.writes).length}); globals orig=[${ga}] new=[${gb}]`);
if (!ok) { console.log("  orig:", fmt(a)); console.log("  new: ", fmt(b)); }
process.exit(ok ? 0 : 1);
