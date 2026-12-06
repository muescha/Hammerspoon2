#!/usr/bin/env node

/**
 * Renders out/report.html from the results docs-diff.sh leaves in
 * its output directory (meta.json, k1.json, k5.json, *.diff, logs). The report
 * is a single self-contained file: all data, CSS and JS are inlined; it only
 * links out to the two rendered TypeDoc sites lying next to it (base/html,
 * head/html).
 *
 * Usage: node _wip/docs-migration/docs-diff-report.js <out-dir>
 */

const fs = require('fs');
const path = require('path');

const MAX_DIFF_LINES = 4000;

function readJson(file, fallback = null) {
    try {
        return JSON.parse(fs.readFileSync(file, 'utf8'));
    } catch {
        return fallback;
    }
}

function readText(file) {
    try {
        return fs.readFileSync(file, 'utf8');
    } catch {
        return null;
    }
}

function truncate(text) {
    if (text === null) return null;
    const lines = text.split('\n');
    if (lines.length <= MAX_DIFF_LINES) return { text, truncated: 0 };
    return { text: lines.slice(0, MAX_DIFF_LINES).join('\n'), truncated: lines.length - MAX_DIFF_LINES };
}

function typedocWarnings(log) {
    if (!log) return null;
    // eslint-disable-next-line no-control-regex
    const plain = log.replace(/\x1b\[[0-9;]*m/g, '');
    return {
        warnings: (plain.match(/\[warning\]/g) || []).length,
        errors: (plain.match(/\[error\]/g) || []).length,
    };
}

function lamp(color, text) {
    return { color, text };
}

function evaluate(data) {
    const k = {};
    const { k1, k5, meta, k3 } = data;

    if (!k1) {
        k.K1 = lamp('red', 'kein Ergebnis');
    } else if (k1.summary.openErrors > 0) {
        k.K1 = lamp('red', `${k1.summary.openErrors} offene ❌, ${k1.summary.openWarnings} offene ⚠️`);
    } else if (k1.summary.openWarnings > 0) {
        k.K1 = lamp('yellow', `0 ❌, ${k1.summary.openWarnings} offene ⚠️`);
    } else {
        k.K1 = lamp('green', `0 offene Abweichungen (${k1.summary.total} gesamt)`);
    }

    k.K2 = lamp('grey', 'noch nicht implementiert (folgt mit §10/§12)');

    if (!k3) k.K3 = lamp('grey', 'nicht ausgeführt (--with-tests)');
    else k.K3 = k3.status === 0 ? lamp('green', k3.summary || 'Tests grün') : lamp('red', k3.summary || `xcodebuild test exit ${k3.status}`);

    if (!k1) {
        k.K4 = lamp('grey', 'kein Ergebnis');
    } else {
        const down = k1.counts.filter(c => !c.ok);
        const old = k1.counts.reduce((s, c) => s + c.old.members, 0);
        const neu = k1.counts.reduce((s, c) => s + c.new.members, 0);
        k.K4 = down.length
            ? lamp('red', `${down.length} Module mit weniger Membern/Doku`)
            : lamp('green', `${old} → ${neu} Member, kein Modul gesunken`);
    }

    const tw = data.typedoc;
    if (meta && (meta.headGenerateStatus !== 0 || meta.baseGenerateStatus !== 0)) {
        k.K5 = lamp('red', `docs:generate fehlgeschlagen (base ${meta.baseGenerateStatus}, head ${meta.headGenerateStatus})`);
    } else if (tw.head && tw.base && (tw.head.errors > 0 || tw.head.warnings > tw.base.warnings)) {
        k.K5 = lamp('yellow', `TypeDoc: ${tw.head.warnings} Warnungen (base ${tw.base.warnings}), ${tw.head.errors} Fehler`);
    } else if (k5) {
        const n = k5.textChanged + k5.added + k5.removed;
        k.K5 = lamp(n ? 'yellow' : 'green', `${n} Seiten mit Textänderung (roh ${k5.rawChanged}, nach hl-N ${k5.hlNormalizedChanged})`);
    } else {
        k.K5 = lamp('grey', 'kein Ergebnis');
    }

    const colors = Object.values(k).map(l => l.color);
    const overall = colors.includes('red') ? 'red' : colors.includes('yellow') ? 'yellow' : 'green';
    return { lamps: k, overall };
}

function main() {
    const dir = process.argv[2];
    if (!dir) {
        console.error('Usage: node _wip/docs-migration/docs-diff-report.js <out-dir>');
        process.exit(2);
    }
    const k3status = readText(path.join(dir, 'k3.status'));
    const k3log = readText(path.join(dir, 'k3.log'));
    const data = {
        meta: readJson(path.join(dir, 'meta.json'), {}),
        k1: readJson(path.join(dir, 'k1.json')),
        k5: readJson(path.join(dir, 'k5.json')),
        k3: k3status === null ? null : {
            status: Number(k3status.trim()),
            summary: (k3log || '').split('\n').filter(l => /Executed \d+ tests?|Test run with \d+ tests|\*\* TEST/.test(l)).slice(-2).join(' · '),
        },
        dtsDiff: truncate(readText(path.join(dir, 'dts.diff'))),
        apiJsonDiff: truncate(readText(path.join(dir, 'apijson.diff'))),
        htmlVariant: {
            base: (readText(path.join(dir, 'base', 'html.variant')) || 'default').trim(),
            head: (readText(path.join(dir, 'head', 'html.variant')) || 'default').trim(),
        },
        typedoc: {
            base: typedocWarnings(readText(path.join(dir, 'base', 'generate.log'))),
            head: typedocWarnings(readText(path.join(dir, 'head', 'generate.log'))),
        },
    };
    if (data.k5) {
        for (const p of data.k5.details) p.diff = truncate(p.diff).text;
    }
    data.eval = evaluate(data);

    const json = JSON.stringify(data).replace(/</g, '\\u003c');
    const html = TEMPLATE.replace('/*__DATA__*/null', json);
    fs.writeFileSync(path.join(dir, 'report.html'), html);
}

const TEMPLATE = String.raw`<!doctype html>
<html lang="de">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Docs-Diff Report</title>
<style>
:root {
  --bg: #fbfbfa; --panel: #ffffff; --text: #1d1d1f; --muted: #6b6b70; --line: #e4e4e7;
  --red: #c62828; --red-bg: #fdecea; --yellow: #a15c00; --yellow-bg: #fff4dc;
  --green: #2e7d32; --green-bg: #e8f5e9; --grey: #77777c; --grey-bg: #f0f0f2;
  --del: #fde7e7; --del-strong: #f6b8b8; --ins: #e3f6e5; --ins-strong: #a9e2b0;
  --mono: ui-monospace, SFMono-Regular, Menlo, monospace;
}
@media (prefers-color-scheme: dark) {
  :root {
    --bg: #161618; --panel: #1f1f22; --text: #ececee; --muted: #9a9aa1; --line: #333338;
    --red: #ff8a80; --red-bg: #3a1d1d; --yellow: #ffcc66; --yellow-bg: #3a2f17;
    --green: #81c784; --green-bg: #1b3220; --grey: #a0a0a6; --grey-bg: #2a2a2e;
    --del: #3d2224; --del-strong: #6e2e33; --ins: #1d3523; --ins-strong: #2f5f39;
  }
}
* { box-sizing: border-box; }
body { margin: 0; background: var(--bg); color: var(--text); font: 14px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
main { max-width: 1280px; margin: 0 auto; padding: 24px 16px 64px; }
h1 { font-size: 22px; margin: 0 0 4px; }
h2 { font-size: 17px; margin: 32px 0 10px; padding-top: 8px; border-top: 1px solid var(--line); }
.sub { color: var(--muted); margin: 0 0 16px; }
code, .mono { font-family: var(--mono); font-size: 12.5px; }
.cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 10px; }
.card { background: var(--panel); border: 1px solid var(--line); border-radius: 8px; padding: 10px 12px; }
.card b { display: flex; align-items: center; gap: 8px; }
.card span { color: var(--muted); font-size: 13px; }
.dot { width: 11px; height: 11px; border-radius: 50%; display: inline-block; flex: none; }
.dot.red { background: var(--red); } .dot.yellow { background: var(--yellow); } .dot.green { background: var(--green); } .dot.grey { background: var(--grey); }
.overall { display: inline-flex; align-items: center; gap: 8px; padding: 4px 10px; border-radius: 999px; font-weight: 600; margin-bottom: 14px; }
.overall.red { background: var(--red-bg); color: var(--red); } .overall.yellow { background: var(--yellow-bg); color: var(--yellow); } .overall.green { background: var(--green-bg); color: var(--green); }
.toolbar { display: flex; flex-wrap: wrap; gap: 8px 14px; align-items: center; margin: 8px 0 12px; }
.chip { border: 1px solid var(--line); background: var(--panel); color: var(--text); border-radius: 999px; padding: 3px 10px; cursor: pointer; font: inherit; font-size: 13px; }
.chip[aria-pressed="false"] { opacity: .45; }
select, input[type=search] { font: inherit; padding: 4px 8px; border: 1px solid var(--line); border-radius: 6px; background: var(--panel); color: var(--text); }
details.mod { background: var(--panel); border: 1px solid var(--line); border-radius: 8px; margin-bottom: 8px; }
details.mod > summary { cursor: pointer; padding: 8px 12px; font-weight: 600; display: flex; gap: 10px; align-items: center; flex-wrap: wrap; }
.counts { font-weight: 400; color: var(--muted); font-size: 13px; }
.table-wrap { overflow-x: auto; }
table { border-collapse: collapse; width: 100%; }
th, td { text-align: left; vertical-align: top; padding: 6px 10px; border-top: 1px solid var(--line); }
th { font-size: 12px; color: var(--muted); font-weight: 600; }
td.sig { font-family: var(--mono); font-size: 12.5px; word-break: break-word; min-width: 220px; }
.badge { display: inline-block; font-size: 12px; border-radius: 4px; padding: 1px 6px; white-space: nowrap; }
.badge.error { background: var(--red-bg); color: var(--red); } .badge.warn { background: var(--yellow-bg); color: var(--yellow); } .badge.ok { background: var(--green-bg); color: var(--green); }
.allowed { display: block; margin-top: 4px; font-size: 12px; color: var(--green); }
.aspect { color: var(--muted); font-size: 12px; display: block; }
del { background: var(--del-strong); text-decoration: none; border-radius: 2px; }
ins { background: var(--ins-strong); text-decoration: none; border-radius: 2px; }
.caption { display: block; color: var(--muted); font-size: 11.5px; margin-top: 3px; }
button.copy { font: inherit; font-size: 12px; border: 1px solid var(--line); background: var(--bg); color: var(--text); border-radius: 5px; padding: 2px 8px; cursor: pointer; }
pre.diff { background: var(--panel); border: 1px solid var(--line); border-radius: 6px; padding: 8px 0; overflow-x: auto; font: 12px/1.4 var(--mono); margin: 6px 0; max-height: 640px; }
pre.diff span { display: block; padding: 0 10px; white-space: pre; }
pre.diff .a { background: var(--ins); } pre.diff .d { background: var(--del); } pre.diff .h { color: var(--muted); }
details.block { margin: 8px 0; } details.block > summary { cursor: pointer; }
.empty { color: var(--muted); font-style: italic; }
.num { text-align: right; font-variant-numeric: tabular-nums; }
tr.down td { background: var(--red-bg); }
.pos { color: var(--green); } .neg { color: var(--red); }
</style>
</head>
<body>
<main id="app"></main>
<script id="data" type="application/json">/*__DATA__*/null</script>
<script>
const DATA = JSON.parse(document.getElementById('data').textContent);
const app = document.getElementById('app');
const esc = s => String(s ?? '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const ICON = { error: '❌', warn: '⚠️', ok: '✅' };
const LAMP_LABEL = { K1: 'API-Diff', K2: 'Beispiele', K3: 'Tests', K4: 'Zählung', K5: 'Darstellung' };

// Token-level LCS diff for the old/new columns.
function tokenDiff(a, b) {
  const ta = String(a ?? '').match(/\w+|\s+|[^\w\s]/g) || [];
  const tb = String(b ?? '').match(/\w+|\s+|[^\w\s]/g) || [];
  if (ta.length * tb.length > 250000) return [esc(a), esc(b)];
  const m = ta.length, n = tb.length;
  const dp = Array.from({ length: m + 1 }, () => new Uint16Array(n + 1));
  for (let i = m - 1; i >= 0; i--) for (let j = n - 1; j >= 0; j--)
    dp[i][j] = ta[i] === tb[j] ? dp[i + 1][j + 1] + 1 : Math.max(dp[i + 1][j], dp[i][j + 1]);
  let i = 0, j = 0, oa = '', ob = '';
  while (i < m && j < n) {
    if (ta[i] === tb[j]) { oa += esc(ta[i]); ob += esc(tb[j]); i++; j++; }
    else if (dp[i + 1][j] >= dp[i][j + 1]) { oa += '<del>' + esc(ta[i++]) + '</del>'; }
    else { ob += '<ins>' + esc(tb[j++]) + '</ins>'; }
  }
  while (i < m) oa += '<del>' + esc(ta[i++]) + '</del>';
  while (j < n) ob += '<ins>' + esc(tb[j++]) + '</ins>';
  return [oa.replace(/<\/del><del>/g, ''), ob.replace(/<\/ins><ins>/g, '')];
}

function renderDiff(text) {
  if (!text) return '<p class="empty">keine Unterschiede</p>';
  return '<pre class="diff">' + text.split('\n').map(l => {
    const c = l.startsWith('+++') || l.startsWith('---') || l.startsWith('@@') ? 'h' : l[0] === '+' ? 'a' : l[0] === '-' ? 'd' : '';
    return '<span class="' + c + '">' + esc(l) + '</span>';
  }).join('') + '</pre>';
}

const SIGNATURE_CLASSES = new Set(['missing', 'added', 'to-any', 'from-any', 'type-changed', 'signature-changed']);

function rowCells(d) {
  if (d.class === 'missing') return ['<span>' + esc(d.oldSig) + '</span>', '<span class="empty">—</span>'];
  if (d.class === 'added') return ['<span class="empty">—</span>', '<span>' + esc(d.newSig) + '</span>'];
  if (SIGNATURE_CLASSES.has(d.class)) {
    const [a, b] = tokenDiff(d.oldSig, d.newSig);
    if (d.oldSig !== d.newSig) return [a, b];
  }
  const [a, b] = tokenDiff(d.old, d.new);
  const cap = '<span class="caption">' + esc(d.newSig || d.oldSig) + '</span>';
  return [(a || '<span class="empty">∅</span>') + cap, (b || '<span class="empty">∅</span>')];
}

function allowSnippet(d) {
  const o = { fqn: d.fqn, class: d.class, aspect: d.aspect };
  if (d.old !== null && d.old.length < 120) o.old = d.old;
  if (d.new !== null && d.new.length < 120) o.new = d.new;
  o.reason = 'TODO: Begründung';
  return JSON.stringify(o, null, 2);
}

function header() {
  const m = DATA.meta || {};
  const ev = DATA.eval;
  const label = { red: 'Gate rot', yellow: 'Gate grün, Review offen', green: 'alles grün' }[ev.overall];
  let html = '<h1>Docs-Diff Report</h1>';
  html += '<p class="sub"><code>' + esc(m.baseRef) + '</code> (' + esc((m.baseSha || '').slice(0, 9)) + ') ↔ <code>' + esc(m.headRef) + '</code> ('
    + esc((m.headSha || '').slice(0, 9)) + (m.dirty ? ', <b>mit lokalen Änderungen</b>' : '') + ') · ' + esc(m.headSubject || '') + ' · ' + esc(m.generated || '') + '</p>';
  html += '<div class="overall ' + ev.overall + '"><span class="dot ' + ev.overall + '"></span>' + label + '</div>';
  html += '<div class="cards">' + Object.entries(ev.lamps).map(([k, l]) =>
    '<div class="card"><b><span class="dot ' + l.color + '"></span>' + k + ' · ' + LAMP_LABEL[k] + '</b><span>' + esc(l.text) + '</span></div>').join('') + '</div>';
  return html;
}

const state = { classes: null, module: '', onlyOpen: true, query: '' };

function k1Section() {
  const k1 = DATA.k1;
  if (!k1) return '<h2>K1 · Semantischer API-Diff</h2><p class="empty">kein Ergebnis</p>';
  if (!state.classes) state.classes = new Set(Object.keys(k1.classes));
  let html = '<h2 id="k1">K1 · Semantischer API-Diff</h2>';
  html += '<p class="sub">Alle Member beider <code>hammerspoon.d.ts</code> nach vollqualifiziertem Namen verglichen. Reihenfolge und Formatierung sind ohne Einfluss. Gate: keine offenen ❌.</p>';
  html += '<div class="toolbar">' + Object.entries(k1.classes).map(([cls, meta]) => {
    const s = k1.summary.byClass[cls];
    return '<button class="chip" data-cls="' + cls + '" aria-pressed="' + state.classes.has(cls) + '">' + ICON[meta.severity] + ' ' + esc(meta.label) + ' <b>' + s.total + '</b>' + (s.total !== s.open ? ' <small>(' + (s.total - s.open) + ' erlaubt)</small>' : '') + '</button>';
  }).join('') + '</div>';
  const modules = [...new Set(k1.diffs.map(d => d.module))].sort();
  html += '<div class="toolbar"><select id="mod"><option value="">alle Module</option>' + modules.map(m => '<option' + (m === state.module ? ' selected' : '') + '>' + esc(m) + '</option>').join('') + '</select>'
    + '<label><input type="checkbox" id="open"' + (state.onlyOpen ? ' checked' : '') + '> nur offene</label>'
    + '<input type="search" id="q" placeholder="Member filtern…" value="' + esc(state.query) + '"></div>';
  html += '<div id="k1rows"></div>';
  if (k1.unusedAllow && k1.unusedAllow.length) {
    html += '<p>ℹ️ Allowlist-Einträge ohne Treffer:</p><pre class="diff">' + k1.unusedAllow.map(a => '<span>' + esc(JSON.stringify(a)) + '</span>').join('') + '</pre>';
  }
  return html;
}

function renderK1Rows() {
  const k1 = DATA.k1;
  const host = document.getElementById('k1rows');
  if (!k1 || !host) return;
  const q = state.query.toLowerCase();
  const rows = k1.diffs.filter(d => state.classes.has(d.class)
    && (!state.module || d.module === state.module)
    && (!state.onlyOpen || (!d.allowed && d.severity !== 'ok'))
    && (!q || d.fqn.toLowerCase().includes(q)));
  if (!rows.length) { host.innerHTML = '<p class="empty">' + (k1.diffs.length ? 'keine Abweichungen für diesen Filter' : 'keine Abweichungen') + '</p>'; return; }
  const byMod = new Map();
  for (const d of rows) (byMod.get(d.module) || byMod.set(d.module, []).get(d.module)).push(d);
  let html = '';
  for (const [mod, list] of [...byMod].sort((a, b) => a[0].localeCompare(b[0]))) {
    const c = { error: 0, warn: 0, ok: 0 };
    list.forEach(d => c[d.severity]++);
    html += '<details class="mod"' + (byMod.size <= 6 || c.error ? ' open' : '') + '><summary>' + esc(mod) + '<span class="counts">' + (c.error ? '❌ ' + c.error + ' ' : '') + (c.warn ? '⚠️ ' + c.warn + ' ' : '') + (c.ok ? '✅ ' + c.ok : '') + '</span></summary>'
      + '<div class="table-wrap"><table><thead><tr><th>Klasse</th><th>Member</th><th>alt</th><th>neu</th><th></th></tr></thead><tbody>';
    for (const d of list.slice(0, 500)) {
      const [a, b] = rowCells(d);
      const idx = k1.diffs.indexOf(d);
      html += '<tr><td><span class="badge ' + d.severity + '">' + ICON[d.severity] + ' ' + esc(k1.classes[d.class].label) + '</span>'
        + (d.allowed ? '<span class="allowed">✓ erlaubt: ' + esc(d.allowed) + '</span>' : '') + '</td>'
        + '<td class="sig">' + esc(d.fqn) + '<span class="aspect">' + esc(d.aspect) + '</span></td>'
        + '<td class="sig">' + a + '</td><td class="sig">' + b + '</td>'
        + '<td>' + (d.severity !== 'ok' && !d.allowed ? '<button class="copy" data-idx="' + idx + '">Allowlist-JSON</button>' : '') + '</td></tr>';
    }
    if (list.length > 500) html += '<tr><td colspan="5" class="empty">… ' + (list.length - 500) + ' weitere, Filter verwenden</td></tr>';
    html += '</tbody></table></div></details>';
  }
  host.innerHTML = html;
}

function k4Section() {
  const k1 = DATA.k1;
  let html = '<h2 id="k4">K4 · Zählung</h2><p class="sub">Member und dokumentierte Member pro Modul. Die Werte dürfen nur steigen.</p>';
  if (!k1) return html + '<p class="empty">kein Ergebnis</p>';
  const changed = k1.counts.filter(c => c.delta.members || c.delta.documented);
  html += '<details class="block"' + (changed.length ? ' open' : '') + '><summary>' + changed.length + ' von ' + k1.counts.length + ' Modulen verändert (alle anzeigen)</summary>';
  const fmt = n => n > 0 ? '<span class="pos">+' + n + '</span>' : n < 0 ? '<span class="neg">' + n + '</span>' : '0';
  const tot = k1.counts.reduce((s, c) => ({ om: s.om + c.old.members, od: s.od + c.old.documented, nm: s.nm + c.new.members, nd: s.nd + c.new.documented }), { om: 0, od: 0, nm: 0, nd: 0 });
  html += '<div class="table-wrap"><table><thead><tr><th>Modul</th><th class="num">Member alt</th><th class="num">neu</th><th class="num">Δ</th><th class="num">dokumentiert alt</th><th class="num">neu</th><th class="num">Δ</th></tr></thead><tbody>';
  const rows = (changed.length ? [...changed, ...k1.counts.filter(c => !changed.includes(c))] : k1.counts);
  for (const c of rows) {
    html += '<tr class="' + (c.ok ? '' : 'down') + '"><td>' + esc(c.module) + '</td><td class="num">' + c.old.members + '</td><td class="num">' + c.new.members + '</td><td class="num">' + fmt(c.delta.members) + '</td><td class="num">' + c.old.documented + '</td><td class="num">' + c.new.documented + '</td><td class="num">' + fmt(c.delta.documented) + '</td></tr>';
  }
  html += '<tr><td><b>Summe</b></td><td class="num">' + tot.om + '</td><td class="num">' + tot.nm + '</td><td class="num">' + fmt(tot.nm - tot.om) + '</td><td class="num">' + tot.od + '</td><td class="num">' + tot.nd + '</td><td class="num">' + fmt(tot.nd - tot.od) + '</td></tr>';
  return html + '</tbody></table></div></details>';
}

function k5Section() {
  const k5 = DATA.k5;
  const tw = DATA.typedoc;
  let html = '<h2 id="k5">K5 · Darstellung (TypeDoc-HTML, normalisiert)</h2>';
  html += '<p class="sub">Seiten ohne <code>assets/</code>, mit <code>hl-[0-9]+</code> → <code>hl-N</code> normalisiert und per <code>textutil -convert txt</code> in Text umgewandelt. Dieser Vergleich zeigt nur Render-Probleme. API-Regressionen erkennt K1.</p>';
  if (DATA.htmlVariant) html += '<p>Verglichene TypeDoc-Variante: base <code>' + esc(DATA.htmlVariant.base) + '</code>, head <code>' + esc(DATA.htmlVariant.head) + '</code> (plain = <code>_wip/docs-migration/tsconfig.docs-plain.json</code>, default = TypeDoc-Standard ohne Hammerspoon-Theme).</p>';
  if (tw && tw.base && tw.head) html += '<p>TypeDoc-Warnungen: base ' + tw.base.warnings + ', head ' + tw.head.warnings + ' · Fehler: base ' + tw.base.errors + ', head ' + tw.head.errors + '</p>';
  if (!k5) return html + '<p class="empty">kein Ergebnis</p>';
  html += '<div class="table-wrap"><table><tbody>'
    + '<tr><td>Seiten base → head</td><td class="num">' + k5.pages.base + ' → ' + k5.pages.head + '</td></tr>'
    + '<tr><td>roh verschieden</td><td class="num">' + k5.rawChanged + '</td></tr>'
    + '<tr><td>nach <code>hl-N</code>-Normalisierung verschieden</td><td class="num">' + k5.hlNormalizedChanged + '</td></tr>'
    + '<tr><td>als Text geändert / neu / entfernt</td><td class="num">' + k5.textChanged + ' / ' + k5.added + ' / ' + k5.removed + '</td></tr>'
    + '<tr><td>nur Markup (Text identisch)</td><td class="num">' + k5.markupOnly + '</td></tr>'
    + '</tbody></table></div>';
  const pages = k5.details.filter(p => p.status !== 'markup-only');
  if (!pages.length) return html + '<p class="empty">keine Textänderungen</p>';
  for (const p of pages.slice(0, 300)) {
    const links = (p.status !== 'added' ? '<a href="base/html/' + esc(p.page) + '">alt</a>' : '') + (p.status === 'changed' ? ' · ' : '') + (p.status !== 'removed' ? '<a href="head/html/' + esc(p.page) + '">neu</a>' : '');
    html += '<details class="block"><summary><code>' + esc(p.page) + '</code> · ' + esc(p.status) + ' · ' + links + '</summary>' + renderDiff(p.diff) + '</details>';
  }
  if (pages.length > 300) html += '<p class="empty">… ' + (pages.length - 300) + ' weitere Seiten</p>';
  return html;
}

function rawSection(title, id, d) {
  let html = '<h2 id="' + id + '">' + title + '</h2>';
  if (!d) return html + '<p class="empty">nicht vorhanden</p>';
  const n = (d.text.match(/^[-+](?![-+]{2} )/gm) || []).length;
  html += '<details class="block"><summary>' + n + ' geänderte Zeilen' + (d.truncated ? ' (gekürzt, ' + d.truncated + ' Zeilen ausgelassen)' : '') + '</summary>' + renderDiff(d.text) + '</details>';
  return html;
}

function otherSections() {
  let html = '<h2 id="k2">K2 · Beispiele gegen die neuen Typen</h2><p class="empty">' + esc(DATA.eval.lamps.K2.text) + '</p>';
  html += '<h2 id="k3">K3 · Laufzeit (xcodebuild test)</h2><p' + (DATA.k3 ? '' : ' class="empty"') + '>' + esc(DATA.eval.lamps.K3.text) + '</p>';
  return html;
}

function render() {
  app.innerHTML = header() + k1Section() + otherSections() + k4Section() + k5Section()
    + rawSection('hammerspoon.d.ts · Text-Diff', 'dts', DATA.dtsDiff)
    + rawSection('api.json · sortiert', 'apijson', DATA.apiJsonDiff);
  renderK1Rows();
}

app.addEventListener('click', e => {
  const chip = e.target.closest('.chip');
  if (chip) {
    const cls = chip.dataset.cls;
    state.classes.has(cls) ? state.classes.delete(cls) : state.classes.add(cls);
    chip.setAttribute('aria-pressed', state.classes.has(cls));
    renderK1Rows();
  }
  const copy = e.target.closest('button.copy');
  if (copy) {
    const text = allowSnippet(DATA.k1.diffs[Number(copy.dataset.idx)]);
    const done = () => { copy.textContent = 'kopiert ✓'; setTimeout(() => (copy.textContent = 'Allowlist-JSON'), 1500); };
    (navigator.clipboard ? navigator.clipboard.writeText(text).then(done, () => prompt('Allowlist-Eintrag', text)) : prompt('Allowlist-Eintrag', text));
  }
});
app.addEventListener('change', e => {
  if (e.target.id === 'mod') { state.module = e.target.value; renderK1Rows(); }
  if (e.target.id === 'open') { state.onlyOpen = e.target.checked; renderK1Rows(); }
});
app.addEventListener('input', e => {
  if (e.target.id === 'q') { state.query = e.target.value; renderK1Rows(); }
});
render();
</script>
</body>
</html>
`;

main();
