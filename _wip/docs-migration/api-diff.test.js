#!/usr/bin/env node

/**
 * Self-test for api-diff.js (K1).
 *
 *  1. old vs old must yield 0 deviations (fixture, plus a full .d.ts if present).
 *  2. Targeted manipulations of a fixed pre-AST excerpt (fixtures/api-diff-base.d.ts)
 *     must each be detected with the right class.
 *  3. Synthetic fixtures cover what the current .d.ts doesn't contain (@example, @see)
 *     and the normalisation that must NOT be reported (union order, Array<T>).
 *  4. The allowlist marks matching deviations and reports unused entries.
 *
 * Usage: node _wip/docs-migration/api-diff.test.js [path/to/hammerspoon.d.ts for the extra old-vs-old check]
 */

const fs = require('fs');
const path = require('path');
const assert = require('assert');
const { buildModel, diffModels, applyAllowlist } = require('./api-diff');

// The manipulations below target a fixed excerpt of the pre-AST .d.ts, so the
// self-test does not depend on what the current pipeline generates.
const fixturePath = path.join(__dirname, 'fixtures', 'api-diff-base.d.ts');
const original = fs.readFileSync(fixturePath, 'utf8');
// "old vs old" additionally runs on a full generated file when one is available.
const fullPath = process.argv[2] || path.join(__dirname, '..', '..', 'docs', 'hammerspoon.d.ts');
const full = fs.existsSync(fullPath) ? fs.readFileSync(fullPath, 'utf8') : null;

let passed = 0;
let failed = 0;
function test(name, fn) {
    try {
        fn();
        passed += 1;
        console.log(`  ✓ ${name}`);
    } catch (err) {
        failed += 1;
        console.log(`  ✗ ${name}\n      ${err.message.split('\n').join('\n      ')}`);
    }
}

const diff = (oldText, newText) => diffModels(buildModel('old.d.ts', oldText), buildModel('new.d.ts', newText));

/** Applies one exact, unique replacement, failing loudly if the anchor isn't found. */
function replaceOnce(text, from, to) {
    const idx = text.indexOf(from);
    assert.ok(idx >= 0, `Anker nicht gefunden: ${from}`);
    assert.strictEqual(text.indexOf(from, idx + 1), -1, `Anker nicht eindeutig: ${from}`);
    return text.slice(0, idx) + to + text.slice(idx + from.length);
}

function expectDiff(diffs, fqn, cls, aspect) {
    const hit = diffs.find(d => d.fqn === fqn && d.class === cls && (!aspect || d.aspect === aspect));
    assert.ok(hit, `erwartet ${cls}${aspect ? ` (${aspect})` : ''} für ${fqn}, gefunden:\n`
        + diffs.filter(d => d.fqn === fqn).map(d => `${d.class} ${d.aspect} ${d.old} → ${d.new}`).join('\n') || '(nichts)');
    return hit;
}

console.log(`api-diff Selbsttest (Fixture ${path.relative(process.cwd(), fixturePath)})`);

console.log('\n1. alt gegen alt');
test('Fixture: 0 Abweichungen', () => {
    const diffs = diff(original, original);
    assert.strictEqual(diffs.length, 0, diffs.slice(0, 5).map(d => `${d.fqn} ${d.class}`).join('\n'));
});
if (full) {
    test(`${path.relative(process.cwd(), fullPath)}: 0 Abweichungen`, () => {
        const diffs = diff(full, full);
        assert.strictEqual(diffs.length, 0, diffs.slice(0, 5).map(d => `${d.fqn} ${d.class}`).join('\n'));
    });
}

console.log('\n2. Manipulationen der echten .d.ts');
const mutations = [
    {
        name: 'findByTitle(title: any) → string  ⇒ any → konkret ✅',
        from: 'function findByTitle(title: any): HSWindow[];',
        to: 'function findByTitle(title: string): HSWindow[];',
        fqn: 'hs.window.findByTitle', cls: 'from-any', aspect: 'param title',
    },
    {
        name: 'currentWindows entfernt  ⇒ fehlt in neu ❌',
        from: '    function currentWindows(): HSWindow[];\n',
        to: '',
        fqn: 'hs.window.currentWindows', cls: 'missing',
    },
    {
        name: 'HSColor.hex(hex: string) → any  ⇒ konkret → any ❌',
        from: 'static hex(hex: string): HSColor;',
        to: 'static hex(hex: any): HSColor;',
        fqn: 'HSColor.hex', cls: 'to-any', aspect: 'param hex',
    },
    {
        name: 'Rückgabe HSWindow[] → any  ⇒ konkret → any ❌',
        from: 'function orderedWindows(): HSWindow[];',
        to: 'function orderedWindows(): any;',
        fqn: 'hs.window.orderedWindows', cls: 'to-any', aspect: 'returns',
    },
    {
        name: 'allWindows(): HSWindow[] → HSWindow[] | null  ⇒ Typ geändert ⚠️',
        from: 'function allWindows(): HSWindow[];',
        to: 'function allWindows(): HSWindow[] | null;',
        fqn: 'hs.window.allWindows', cls: 'type-changed', aspect: 'returns',
    },
    {
        name: 'snapshotForID keepTransparency? → pflicht  ⇒ Signatur ⚠️',
        from: 'function snapshotForID(id: number, keepTransparency?: boolean)',
        to: 'function snapshotForID(id: number, keepTransparency: boolean)',
        fqn: 'hs.window.snapshotForID', cls: 'signature-changed', aspect: 'param keepTransparency optional',
    },
    {
        name: 'HSWindow.title readonly entfernt  ⇒ Signatur ⚠️',
        from: '    readonly title: string | null;\n\n    /**\n     * The application',
        to: '    title: string | null;\n\n    /**\n     * The application',
        fqn: 'HSWindow.title', cls: 'signature-changed', aspect: 'readonly',
        optionalAnchor: true,
    },
    {
        name: 'windowsOnScreen Parameter umbenannt  ⇒ Signatur ⚠️',
        from: 'function windowsOnScreen(screenIndex: number)',
        to: 'function windowsOnScreen(index: number)',
        fqn: 'hs.window.windowsOnScreen', cls: 'signature-changed', aspect: 'param screenIndex',
    },
    {
        name: 'Beschreibung entfernt  ⇒ Doku weg ❌',
        from: '     * Get ordered windows (front to back)\n',
        to: '',
        fqn: 'hs.window.orderedWindows', cls: 'doc-lost', aspect: 'description',
    },
    {
        name: '@param-Text entfernt  ⇒ Doku weg ❌',
        from: '     * @param screenIndex The screen index (0 for main screen)\n',
        to: '',
        fqn: 'hs.window.windowsOnScreen', cls: 'doc-lost', aspect: '@param screenIndex',
    },
    {
        name: '@returns entfernt  ⇒ Doku weg ❌',
        from: '     * @returns An array of windows in z-order\n',
        to: '',
        fqn: 'hs.window.orderedWindows', cls: 'doc-lost', aspect: '@returns',
    },
    {
        name: 'Beschreibung umformuliert  ⇒ Doku geändert ⚠️',
        from: '     * Get all visible (not minimized) windows\n',
        to: '     * Get every visible (non-minimized) window\n',
        fqn: 'hs.window.visibleWindows', cls: 'doc-changed', aspect: 'description',
    },
    {
        name: 'neues Member  ⇒ neu in neu ✅',
        from: '    function currentWindows(): HSWindow[];\n',
        to: '    function currentWindows(): HSWindow[];\n\n    /** Tiling presets. */\n    const tiling: { left(win?: HSWindow): boolean };\n',
        fqn: 'hs.window.tiling', cls: 'added',
    },
];

for (const m of mutations) {
    test(m.name, () => {
        let mutated;
        if (m.optionalAnchor && original.indexOf(m.from) < 0) {
            // Fallback when the surrounding doc text differs: mutate the
            // HSWindow class's first `readonly title`.
            const start = original.indexOf('declare class HSWindow {');
            const idx = original.indexOf('readonly title:', start);
            mutated = original.slice(0, idx) + original.slice(idx + 'readonly '.length);
        } else {
            mutated = replaceOnce(original, m.from, m.to);
        }
        const diffs = diff(original, mutated);
        expectDiff(diffs, m.fqn, m.cls, m.aspect);
    });
}

test('alle Manipulationen zusammen: jede Klasse genau erkannt, nichts Fremdes', () => {
    let mutated = original;
    for (const m of mutations.filter(m => !m.optionalAnchor && m.cls !== 'added' && m.fqn !== 'hs.window.currentWindows')) {
        mutated = replaceOnce(mutated, m.from, m.to);
    }
    const diffs = diff(original, mutated);
    const fqns = new Set(diffs.map(d => d.fqn));
    const expected = new Set(mutations.filter(m => !m.optionalAnchor && m.cls !== 'added' && m.fqn !== 'hs.window.currentWindows').map(m => m.fqn));
    assert.deepStrictEqual([...fqns].sort(), [...expected].sort());
});

console.log('\n3. Synthetische Fixtures');
const base = `
declare namespace hs.demo {
    /**
     * Does a thing.
     * @param a First
     * @returns Something
     * @example
     * \`\`\`js
     * hs.demo.thing(1)
     * \`\`\`
     * @example
     * \`\`\`js
     * hs.demo.thing(2)
     * \`\`\`
     * @see [Source](https://example.com/Demo.swift#L10)
     */
    function thing(a: number): string | null;
    /** A list */
    const items: Array<string | number>;
}
declare class HSDemo {
    /** Width */
    width: number;
    /** Created */
    constructor(name: string);
}
`;

test('Normalisierung: Union-Reihenfolge, Array<T>, Whitespace ⇒ 0 Abweichungen', () => {
    const variant = base
        .replace('string | null;', 'null   |   string;')
        .replace('Array<string | number>', '(number | string)[]');
    assert.strictEqual(diff(base, variant).length, 0);
});

test('@example entfernt ⇒ Doku weg ❌ (2× → 1×)', () => {
    const variant = base.replace(/     \* @example\n     \* ```js\n     \* hs\.demo\.thing\(2\)\n     \* ```\n/, '');
    const d = expectDiff(diff(base, variant), 'hs.demo.thing', 'doc-lost', '@example');
    assert.strictEqual(d.old, '2×');
    assert.strictEqual(d.new, '1×');
});

test('@example hinzugefügt ⇒ Doku gewonnen ✅', () => {
    expectDiff(diff(base.replace(/     \* @example\n     \* ```js\n     \* hs\.demo\.thing\(2\)\n     \* ```\n/, ''), base),
        'hs.demo.thing', 'doc-gained', '@example');
});

test('@see entfernt ⇒ Doku weg ❌', () => {
    expectDiff(diff(base, base.replace(/     \* @see .*\n/, '')), 'hs.demo.thing', 'doc-lost', '@see');
});

test('@see-Ziel geändert (Zeilennummer) ⇒ Doku geändert ⚠️', () => {
    expectDiff(diff(base, base.replace('#L10', '#L12')), 'hs.demo.thing', 'doc-changed', '@see');
});

test('Property-Typ string|number → any ⇒ konkret → any ❌', () => {
    expectDiff(diff(base, base.replace('Array<string | number>', 'any')), 'hs.demo.items', 'to-any', 'type');
});

test('Teilweise any: Array<string|number> → any[] ⇒ konkret → any ❌', () => {
    expectDiff(diff(base, base.replace('Array<string | number>', 'any[]')), 'hs.demo.items', 'to-any', 'type');
});

test('Konstruktor-Parameter optional ⇒ Signatur ⚠️', () => {
    expectDiff(diff(base, base.replace('constructor(name: string)', 'constructor(name?: string)')),
        'HSDemo.constructor', 'signature-changed', 'param name optional');
});

test('const → function ⇒ Signatur ⚠️ (kind)', () => {
    expectDiff(diff(base, base.replace('const items: Array<string | number>;', 'function items(): Array<string | number>;')),
        'hs.demo.items', 'signature-changed', 'kind');
});

test('Parameter hinzugefügt ⇒ Signatur ⚠️', () => {
    expectDiff(diff(base, base.replace('function thing(a: number)', 'function thing(a: number, b?: string)')),
        'hs.demo.thing', 'signature-changed', 'param b');
});

console.log('\n4. Allowlist');
test('Treffer wird markiert, unbenutzter Eintrag gemeldet', () => {
    const diffs = diff(base, base.replace('string | null;', 'string;'));
    const allow = [
        { fqn: 'hs.demo.*', class: 'type-changed', reason: 'nie null' },
        { fqn: 'hs.nothing', reason: 'unbenutzt' },
    ].map(a => ({ ...a, _fqn: new RegExp('^' + a.fqn.replace(/\./g, '\\.').replace(/\*/g, '.*') + '$'), _aspect: null }));
    const unused = applyAllowlist(diffs, allow);
    const d = expectDiff(diffs, 'hs.demo.thing', 'type-changed', 'returns');
    assert.strictEqual(d.allowed, 'nie null');
    assert.strictEqual(unused.length, 1);
    assert.strictEqual(unused[0].fqn, 'hs.nothing');
});

console.log(`\n${passed} bestanden, ${failed} fehlgeschlagen`);
process.exit(failed ? 1 : 0);
