#!/usr/bin/env node

/**
 * Normalised comparison of two TypeDoc HTML sites (success criterion K5).
 *
 * TypeDoc output can't be diffed directly: every page is ~2 lines long, and
 * the syntax-highlight classes (hl-0, hl-1, ...) are renumbered globally as
 * soon as a new token kind appears anywhere. So, per site:
 *
 *   1. copy every page except the static assets,
 *   2. replace hl-<n> with hl-N,
 *   3. convert each page to plain text with `textutil -convert txt` (macOS),
 *
 * and then diff the text. Only pages that still differ after hl-N
 * normalisation (plus added/removed ones) go through textutil, which is slow
 * (~0.1 s per page). Raw and hl-normalised file counts are recorded too, to
 * show how much of the raw difference is just noise.
 *
 * Usage: node _wip/docs-migration/html-diff.js <base-html-dir> <head-html-dir> <work-dir> [--json <out>]
 */

const fs = require('fs');
const path = require('path');
const { execFileSync, spawnSync } = require('child_process');

const EXCLUDED_DIRS = new Set(['assets']);
const EXCLUDED_FILES = new Set(['.nojekyll']);

function listPages(root) {
    const out = [];
    const walk = dir => {
        for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
            const full = path.join(dir, entry.name);
            const rel = path.relative(root, full);
            if (entry.isDirectory()) {
                if (!EXCLUDED_DIRS.has(rel)) walk(full);
            } else if (!EXCLUDED_FILES.has(entry.name)) {
                out.push(rel);
            }
        }
    };
    if (fs.existsSync(root)) walk(root);
    return out.sort();
}

const normalizeHtml = html => html.replace(/\bhl-[0-9]+\b/g, 'hl-N');

/** Writes hl-normalised copies of every page and converts the .html ones to .txt. */
function textify(srcRoot, pages, destRoot) {
    fs.rmSync(destRoot, { recursive: true, force: true });
    const htmlFiles = [];
    for (const rel of pages) {
        const dest = path.join(destRoot, rel);
        fs.mkdirSync(path.dirname(dest), { recursive: true });
        fs.writeFileSync(dest, normalizeHtml(fs.readFileSync(path.join(srcRoot, rel), 'utf8')));
        if (rel.endsWith('.html')) htmlFiles.push(dest);
    }
    // textutil accepts many files at once and writes <name>.txt next to each.
    for (let i = 0; i < htmlFiles.length; i += 200) {
        execFileSync('textutil', ['-convert', 'txt', ...htmlFiles.slice(i, i + 200)], { stdio: 'ignore' });
    }
    for (const f of htmlFiles) fs.rmSync(f);
}

const txtName = rel => (rel.endsWith('.html') ? rel.replace(/\.html$/, '.txt') : rel);

function unifiedDiff(a, b, labelA, labelB) {
    const r = spawnSync('diff', ['-u', '--label', labelA, '--label', labelB, a, b], { encoding: 'utf8' });
    return r.stdout;
}

function compare(baseDir, headDir, workDir) {
    const basePages = listPages(baseDir);
    const headPages = listPages(headDir);
    const all = [...new Set([...basePages, ...headPages])].sort();
    const inBase = new Set(basePages);
    const inHead = new Set(headPages);

    let rawChanged = 0;
    let hlChanged = 0;
    const changedCandidates = [];
    for (const rel of all) {
        if (!inBase.has(rel) || !inHead.has(rel)) continue;
        const a = fs.readFileSync(path.join(baseDir, rel), 'utf8');
        const b = fs.readFileSync(path.join(headDir, rel), 'utf8');
        if (a !== b) {
            rawChanged += 1;
            if (normalizeHtml(a) !== normalizeHtml(b)) {
                hlChanged += 1;
                changedCandidates.push(rel);
            }
        }
    }

    const baseText = path.join(workDir, 'base-text');
    const headText = path.join(workDir, 'head-text');
    const changed = new Set(changedCandidates);
    textify(baseDir, basePages.filter(p => changed.has(p) || !inHead.has(p)), baseText);
    textify(headDir, headPages.filter(p => changed.has(p) || !inBase.has(p)), headText);

    const pages = [];
    for (const rel of all) {
        const t = txtName(rel);
        const a = path.join(baseText, t);
        const b = path.join(headText, t);
        if (!inHead.has(rel)) {
            pages.push({ page: rel, status: 'removed', diff: unifiedDiff(a, '/dev/null', `base/${rel}`, '/dev/null') });
        } else if (!inBase.has(rel)) {
            pages.push({ page: rel, status: 'added', diff: unifiedDiff('/dev/null', b, '/dev/null', `head/${rel}`) });
        } else if (changed.has(rel)) {
            const d = unifiedDiff(a, b, `base/${rel}`, `head/${rel}`);
            pages.push({ page: rel, status: d ? 'changed' : 'markup-only', diff: d });
        }
    }

    return {
        base: baseDir,
        head: headDir,
        pages: { base: basePages.length, head: headPages.length },
        rawChanged,
        hlNormalizedChanged: hlChanged,
        textChanged: pages.filter(p => p.status === 'changed').length,
        added: pages.filter(p => p.status === 'added').length,
        removed: pages.filter(p => p.status === 'removed').length,
        markupOnly: pages.filter(p => p.status === 'markup-only').length,
        details: pages,
    };
}

function main() {
    const args = process.argv.slice(2);
    const jsonIdx = args.indexOf('--json');
    const json = jsonIdx >= 0 ? args.splice(jsonIdx, 2)[1] : null;
    if (args.length !== 3) {
        console.error('Usage: node _wip/docs-migration/html-diff.js <base-html-dir> <head-html-dir> <work-dir> [--json <out>]');
        process.exit(2);
    }
    const [baseDir, headDir, workDir] = args;
    fs.mkdirSync(workDir, { recursive: true });
    const result = compare(baseDir, headDir, workDir);
    if (json) fs.writeFileSync(json, JSON.stringify(result, null, 2));
    console.log(`K5 HTML: ${result.pages.base} → ${result.pages.head} Seiten; roh verschieden ${result.rawChanged}, `
        + `nach hl-N ${result.hlNormalizedChanged}, als Text ${result.textChanged} geändert, `
        + `${result.added} neu, ${result.removed} entfernt, ${result.markupOnly} nur Markup`);
}

module.exports = { compare, normalizeHtml };

if (require.main === module) main();
