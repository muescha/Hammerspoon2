#!/usr/bin/env node

/**
 * Documentation Coverage Report
 *
 * Analyzes build/generated/typedoc.json (TypeDoc's model of docs/hammerspoon.d.ts,
 * written by `npm run docs:generate`) to show coverage statistics and identify
 * areas that need better documentation. A module's counts include the members
 * of the types it defines (classes are assigned to a module by the Swift file
 * their `@see [Source]` links point to); the shared types are listed as their
 * own row.
 */

const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..', '..');
const TYPEDOC_FILE = path.join(ROOT, 'build', 'generated', 'typedoc.json');

const KIND = {
    Namespace: 4, Variable: 32, Function: 64, Class: 128, Interface: 256,
    Constructor: 512, Property: 1024, Method: 2048, Accessor: 262144,
};

// Module folder → JavaScript module name (`hs.hash` → `hs.hashing`), which tools/dtsgen
// reads from ModuleRootAPI. Folders missing from it keep their own name.
const MODULE_NAMES_FILE = path.join(ROOT, 'build', 'generated', 'dts', 'module-names.json');
const MODULE_DIR_NAMES = fs.existsSync(MODULE_NAMES_FILE) ? JSON.parse(fs.readFileSync(MODULE_NAMES_FILE, 'utf8')) : {};

const text = parts => (parts || []).map(p => p.text).join('').trim();

/** A method's description is on its first signature, a property's on the declaration. */
function isDocumented(decl) {
    const comment = decl.signatures ? decl.signatures[0]?.comment : decl.comment;
    return text(comment?.summary).length > 0;
}

/** The Swift file a class comes from, via the first member with a source link. */
function sourceFileOfType(decl) {
    for (const c of decl.children || []) {
        for (const comment of [c.comment, c.signatures?.[0]?.comment]) {
            for (const tag of (comment?.blockTags || []).filter(t => t.tag === '@see')) {
                const m = text(tag.content).match(/\]\(https?:\/\/[^/]+\/[^/]+\/[^/]+\/blob\/[^/]+\/([^)#]+)#L\d+\)/);
                if (m) return decodeURIComponent(m[1]);
            }
        }
    }
    return null;
}

/** "Hammerspoon 2/Modules/hs.filesystem/X.swift" -> "hs.fs"; Engine/Types -> null. */
function moduleOfFile(filePath) {
    const m = filePath?.match(/^Hammerspoon 2\/Modules\/([^/]+)\//);
    return m ? (MODULE_DIR_NAMES[m[1]] || m[1]) : null;
}

function emptyStats(name) {
    return { name, methods: { total: 0, documented: 0 }, properties: { total: 0, documented: 0 } };
}

function add(stats, kind, decl) {
    if (kind === 'methods' && !decl.signatures?.length) return;
    stats[kind].total += 1;
    if (isDocumented(decl)) stats[kind].documented += 1;
}

function addType(stats, decl) {
    for (const c of decl.children || []) {
        if (c.kind === KIND.Method || c.kind === KIND.Constructor) add(stats, 'methods', c);
        else if (c.kind === KIND.Property || c.kind === KIND.Accessor) add(stats, 'properties', c);
    }
}

function collect(project) {
    const modules = new Map();
    const moduleFor = name => {
        if (!modules.has(name)) modules.set(name, { stats: emptyStats(name), hasContent: false });
        return modules.get(name);
    };
    const shared = { stats: emptyStats('(shared types)'), hasContent: false };

    function visitNamespace(decl, prefix) {
        const name = prefix ? `${prefix}.${decl.name}` : decl.name;
        const mod = moduleFor(name);
        for (const child of decl.children || []) {
            if (child.kind === KIND.Namespace) visitNamespace(child, name);
            else if (child.kind === KIND.Function) { add(mod.stats, 'methods', child); mod.hasContent = true; }
            else if (child.kind === KIND.Variable) { add(mod.stats, 'properties', child); mod.hasContent = true; }
            else if (child.kind === KIND.Class || child.kind === KIND.Interface) { addType(mod.stats, child); mod.hasContent = true; }
        }
    }

    for (const decl of project.children || []) {
        if (decl.kind === KIND.Namespace) {
            visitNamespace(decl, '');
        } else if (decl.kind === KIND.Class || decl.kind === KIND.Interface) {
            const name = moduleOfFile(sourceFileOfType(decl));
            const owner = name ? moduleFor(name) : shared;
            addType(owner.stats, decl);
            owner.hasContent = true;
        }
    }

    // console, hs, then the modules by name; namespaces without members are left out.
    const rank = n => (n === 'console' ? 0 : n === 'hs' ? 1 : 2);
    const list = [...modules.values()]
        .filter(m => m.hasContent)
        .map(m => m.stats)
        .sort((a, b) => rank(a.name) - rank(b.name) || a.name.localeCompare(b.name));
    if (shared.hasContent) list.push(shared.stats);
    return list;
}

function calculateCoverage(documented, total) {
    if (total === 0) return 100;
    return Math.round((documented / total) * 100);
}

function format({ documented, total }) {
    return `${documented}/${total} (${calculateCoverage(documented, total)}%)`;
}

function main() {
    console.log('Documentation Coverage Report');
    console.log('============================\n');

    if (!fs.existsSync(TYPEDOC_FILE)) {
        console.error('Error: Documentation not generated. Run: npm run docs:generate');
        process.exit(1);
    }

    const allStats = collect(JSON.parse(fs.readFileSync(TYPEDOC_FILE, 'utf8')));

    const totals = {
        methods: { total: 0, documented: 0 },
        properties: { total: 0, documented: 0 },
    };
    for (const stats of allStats) {
        for (const kind of ['methods', 'properties']) {
            totals[kind].total += stats[kind].total;
            totals[kind].documented += stats[kind].documented;
        }
    }

    console.log('Module Breakdown:');
    console.log('-'.repeat(80));
    console.log('Module              Methods          Properties');
    console.log('-'.repeat(80));
    for (const stats of allStats) {
        console.log(`${stats.name.padEnd(20)} ${format(stats.methods).padEnd(16)} ${format(stats.properties)}`);
    }

    console.log('-'.repeat(80));
    console.log('\nOverall Summary:');
    console.log('-'.repeat(80));
    console.log(`Methods:     ${format(totals.methods)}`);
    console.log(`Properties:  ${format(totals.properties)}`);

    const overallCov = calculateCoverage(
        totals.methods.documented + totals.properties.documented,
        totals.methods.total + totals.properties.total
    );
    console.log(`\nTotal:       ${totals.methods.documented + totals.properties.documented}/${totals.methods.total + totals.properties.total} (${overallCov}%)`);
    console.log('-'.repeat(80));

    if (overallCov < 80) {
        console.log('\n⚠️  Documentation coverage is below 80%');
        console.log('Consider adding documentation to:');
        for (const stats of allStats) {
            const modCov = calculateCoverage(
                stats.methods.documented + stats.properties.documented,
                stats.methods.total + stats.properties.total
            );
            if (modCov < 70) {
                console.log(`  - ${stats.name} (${modCov}% coverage)`);
            }
        }
    } else {
        console.log('\n✅ Good documentation coverage!');
    }
}

main();
