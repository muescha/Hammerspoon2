#!/usr/bin/env node

/**
 * Semantic API diff between two hammerspoon.d.ts files (success criterion K1).
 *
 * Both files are parsed with the TypeScript compiler API into a model of every
 * member, keyed by its fully qualified name (hs.window.findByTitle,
 * HSWindow.title, HSColor.rgb [static], ...). Order, formatting and rendering
 * are irrelevant - only the API and its documentation are compared. Every
 * deviation is classified:
 *
 *   missing            ❌  member lost
 *   to-any             ❌  concrete type became `any`
 *   doc-lost           ❌  description / @param / @returns / @example / @see lost
 *   from-any           ✅  `any` became a concrete type
 *   added              ✅  new member
 *   doc-gained         ✅  documentation added
 *   type-changed       ⚠️  type X -> Y
 *   signature-changed  ⚠️  optional <-> required, readonly, params added/removed/renamed, kind
 *   doc-changed        ⚠️  documentation text changed
 *
 * Deviations can be accepted with a reason in api-diff.allow.json.
 * The K4 member counts are derived from the same model.
 *
 * Usage:
 *   node _wip/docs-migration/api-diff.js <old.d.ts> <new.d.ts> [--allow <file>] [--json <out>]
 *                            [--strict] [--quiet]
 *
 * Exit code: 1 if there are open (not allowlisted) ❌ deviations, or open ⚠️
 * deviations with --strict; 2 on usage errors; 0 otherwise.
 */

const fs = require('fs');
const path = require('path');
const ts = require('typescript');

const CLASSES = {
    'missing':           { severity: 'error', label: 'fehlt in neu' },
    'to-any':            { severity: 'error', label: 'konkret → any' },
    'doc-lost':          { severity: 'error', label: 'Doku weg' },
    'from-any':          { severity: 'ok',    label: 'any → konkret' },
    'added':             { severity: 'ok',    label: 'neu in neu' },
    'doc-gained':        { severity: 'ok',    label: 'Doku gewonnen' },
    'type-changed':      { severity: 'warn',  label: 'Typ geändert' },
    'signature-changed': { severity: 'warn',  label: 'Signatur geändert' },
    'doc-changed':       { severity: 'warn',  label: 'Doku geändert' },
};

const SEVERITY_ICON = { error: '❌', warn: '⚠️', ok: '✅' };

// ---------------------------------------------------------------------------
// Type normalisation
// ---------------------------------------------------------------------------

const printer = ts.createPrinter({ removeComments: true, newLine: ts.NewLineKind.LineFeed });

/**
 * Prints a type node in a canonical form, so that purely cosmetic differences
 * (union order, Array<T> vs T[], whitespace, trailing separators) don't show up
 * as API changes.
 */
function normalizeType(typeNode, sourceFile) {
    if (!typeNode) return 'any';
    const result = ts.transform(typeNode, [context => {
        const visit = node => {
            node = ts.visitEachChild(node, visit, context);
            if (ts.isParenthesizedTypeNode(node) && !needsParens(node.parent)) {
                return node.type;
            }
            if (ts.isTypeReferenceNode(node) && ts.isIdentifier(node.typeName)
                && node.typeName.text === 'Array' && node.typeArguments?.length === 1) {
                return ts.factory.createArrayTypeNode(wrapForArray(node.typeArguments[0]));
            }
            if (ts.isArrayTypeNode(node)) {
                return ts.factory.createArrayTypeNode(wrapForArray(node.elementType));
            }
            if (ts.isUnionTypeNode(node) || ts.isIntersectionTypeNode(node)) {
                const sorted = [...node.types]
                    .map(t => ({ t, s: printNode(t, sourceFile) }))
                    .sort((a, b) => a.s.localeCompare(b.s))
                    .map(x => x.t);
                return ts.isUnionTypeNode(node)
                    ? ts.factory.createUnionTypeNode(sorted)
                    : ts.factory.createIntersectionTypeNode(sorted);
            }
            return node;
        };
        return root => ts.visitNode(root, visit);
    }]);
    const text = printNode(result.transformed[0], sourceFile);
    result.dispose();
    return collapse(text).replace(/;\s*}/g, ' }').replace(/{\s*}/g, '{}');
}

function needsParens(parent) {
    return parent && (ts.isArrayTypeNode(parent) || ts.isUnionTypeNode(parent)
        || ts.isIntersectionTypeNode(parent) || ts.isTypeOperatorNode(parent));
}

function wrapForArray(t) {
    if (ts.isParenthesizedTypeNode(t)) t = t.type;
    if (ts.isUnionTypeNode(t) || ts.isIntersectionTypeNode(t)
        || ts.isFunctionTypeNode(t) || ts.isConstructorTypeNode(t)) {
        return ts.factory.createParenthesizedType(t);
    }
    return t;
}

function printNode(node, sourceFile) {
    return printer.printNode(ts.EmitHint.Unspecified, node, sourceFile);
}

function collapse(s) {
    return (s || '').replace(/\s+/g, ' ').trim();
}

function countAny(type) {
    return (type.match(/\bany\b/g) || []).length;
}

// ---------------------------------------------------------------------------
// Documentation extraction
// ---------------------------------------------------------------------------

function emptyDoc() {
    return { description: '', params: {}, returns: null, examples: 0, see: [], tags: {} };
}

function jsDocText(comment) {
    return collapse(ts.getTextOfJSDocComment(comment) || '');
}

/** Reads the last JSDoc block attached to `node` (falls back to its parent chain for nested namespaces). */
function readDoc(node) {
    const doc = emptyDoc();
    const blocks = node.jsDoc;
    if (!blocks || blocks.length === 0) return doc;
    const block = blocks[blocks.length - 1];
    doc.description = jsDocText(block.comment);
    for (const tag of block.tags || []) {
        const name = tag.tagName.text;
        const text = jsDocText(tag.comment).replace(/^-\s+/, '');
        if (ts.isJSDocParameterTag(tag)) {
            doc.params[tag.name.getText()] = text;
        } else if (name === 'returns' || name === 'return') {
            doc.returns = text;
        } else if (name === 'example') {
            doc.examples += 1;
        } else if (name === 'see') {
            const ref = tag.name ? tag.name.getText() : '';
            doc.see.push(collapse([ref, text].filter(Boolean).join(' ')));
        } else {
            doc.tags['@' + name] = doc.tags['@' + name] ? doc.tags['@' + name] + ' ' + text : text;
        }
    }
    return doc;
}

function mergeDocs(a, b) {
    const pick = (x, y) => (x && y && x !== y ? `${x} ${y}` : x || y);
    return {
        description: pick(a.description, b.description),
        params: { ...b.params, ...a.params },
        returns: a.returns ?? b.returns,
        examples: a.examples + b.examples,
        see: [...a.see, ...b.see.filter(s => !a.see.includes(s))],
        tags: { ...b.tags, ...a.tags },
    };
}

function isDocumented(doc) {
    return !!doc && doc.description.length > 0;
}

// ---------------------------------------------------------------------------
// Model
// ---------------------------------------------------------------------------

/**
 * Builds the API model of a .d.ts file.
 * @returns {{ file: string, members: Map<string, object>, modules: string[] }}
 */
function buildModel(file, text) {
    if (text === undefined) text = fs.readFileSync(file, 'utf8');
    const sf = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true, ts.ScriptKind.TS);
    const members = new Map();
    const ctx = { module: '(global)' };

    const hasModifier = (node, kind) => !!node.modifiers?.some(m => m.kind === kind);
    const nameOf = node => (node.name ? node.name.getText(sf).replace(/^["']|["']$/g, '') : '');

    function add(entry) {
        const key = entry.fqn + (entry.static ? ' [static]' : '');
        entry.key = key;
        const existing = members.get(key);
        if (!existing) {
            members.set(key, entry);
        } else if (entry.signatures && existing.signatures) {
            existing.signatures.push(...entry.signatures);
        } else {
            // Declaration merging (namespace declared by Swift and by an
            // enhancement, interface merging, ...): keep one entry, merge docs.
            existing.doc = mergeDocs(existing.doc, entry.doc);
            if (existing.type === undefined) existing.type = entry.type;
        }
        return members.get(key);
    }

    function signatureOf(node, docNode) {
        return {
            typeParams: (node.typeParameters || []).map(tp => collapse(tp.getText(sf))),
            params: (node.parameters || []).map(p => ({
                name: p.name.getText(sf),
                type: normalizeType(p.type, sf),
                optional: !!p.questionToken || !!p.initializer,
                rest: !!p.dotDotDotToken,
            })),
            returns: ts.isConstructorDeclaration(node) || ts.isConstructSignatureDeclaration(node)
                ? '' : normalizeType(node.type, sf),
            doc: readDoc(docNode || node),
        };
    }

    function moduleFor(fqn) {
        const parts = fqn.split('.');
        if (parts[0] === 'hs') return parts.length > 1 ? `hs.${parts[1]}` : 'hs';
        return parts[0];
    }

    function visitStatements(statements, prefix, module) {
        for (const st of statements) visitStatement(st, prefix, module);
    }

    function visitStatement(st, prefix, module) {
        const q = name => (prefix ? `${prefix}.${name}` : name);

        if (ts.isModuleDeclaration(st)) {
            const names = [nameOf(st)];
            let cur = st;
            while (cur.body && ts.isModuleDeclaration(cur.body)) {
                cur = cur.body;
                names.push(nameOf(cur));
            }
            const fqn = q(names.join('.'));
            // `hs.camera` may be written nested (`namespace hs { namespace camera {} }`), so a
            // namespace under `hs` names its module itself rather than taking its parent's.
            const isHs = fqn === 'hs' || fqn.startsWith('hs.');
            const mod = !prefix || isHs ? moduleFor(fqn) : module;
            if (isHs) ctx.module = mod;
            add({ fqn, module: mod, kind: 'namespace', doc: readDoc(st) });
            if (cur.body && ts.isModuleBlock(cur.body)) visitStatements(cur.body.statements, fqn, mod);
            return;
        }

        if (ts.isClassDeclaration(st) || ts.isInterfaceDeclaration(st)) {
            const fqn = q(nameOf(st));
            const kind = ts.isClassDeclaration(st) ? 'class' : 'interface';
            add({
                fqn, module, kind,
                type: collapse((st.heritageClauses || []).map(h => h.getText(sf)).join(' ')),
                typeParams: (st.typeParameters || []).map(tp => collapse(tp.getText(sf))),
                doc: readDoc(st),
            });
            for (const m of st.members) visitMember(m, fqn, module, kind);
            return;
        }

        if (ts.isTypeAliasDeclaration(st)) {
            add({ fqn: q(nameOf(st)), module, kind: 'type', type: normalizeType(st.type, sf), doc: readDoc(st) });
            return;
        }

        if (ts.isFunctionDeclaration(st)) {
            add({ fqn: q(nameOf(st)), module, kind: 'function', signatures: [signatureOf(st)] });
            return;
        }

        if (ts.isVariableStatement(st)) {
            const flags = st.declarationList.flags;
            const declKind = flags & ts.NodeFlags.Const ? 'const' : flags & ts.NodeFlags.Let ? 'let' : 'var';
            for (const decl of st.declarationList.declarations) {
                add({
                    fqn: q(nameOf(decl)), module, kind: declKind,
                    type: normalizeType(decl.type, sf), readonly: declKind === 'const',
                    optional: false, doc: readDoc(st),
                });
            }
            return;
        }

        if (ts.isEnumDeclaration(st)) {
            const fqn = q(nameOf(st));
            add({ fqn, module, kind: 'enum', doc: readDoc(st) });
            for (const m of st.members) {
                add({
                    fqn: `${fqn}.${nameOf(m)}`, module, kind: 'enum-member',
                    type: m.initializer ? collapse(m.initializer.getText(sf)) : '', doc: readDoc(m),
                });
            }
        }
    }

    function visitMember(m, owner, module, ownerKind) {
        const isStatic = hasModifier(m, ts.SyntaxKind.StaticKeyword);
        const base = { module, static: isStatic };

        if (ts.isConstructorDeclaration(m) || ts.isConstructSignatureDeclaration(m)) {
            add({ ...base, fqn: `${owner}.constructor`, kind: 'constructor', signatures: [signatureOf(m)] });
        } else if (ts.isMethodDeclaration(m) || ts.isMethodSignature(m)) {
            add({ ...base, fqn: `${owner}.${nameOf(m)}`, kind: 'method', optional: !!m.questionToken, signatures: [signatureOf(m)] });
        } else if (ts.isCallSignatureDeclaration(m)) {
            add({ ...base, fqn: `${owner}.(call)`, kind: 'call', signatures: [signatureOf(m)] });
        } else if (ts.isPropertyDeclaration(m) || ts.isPropertySignature(m)) {
            add({
                ...base, fqn: `${owner}.${nameOf(m)}`, kind: 'property',
                type: normalizeType(m.type, sf),
                readonly: hasModifier(m, ts.SyntaxKind.ReadonlyKeyword),
                optional: !!m.questionToken, doc: readDoc(m),
            });
        } else if (ts.isGetAccessorDeclaration(m) || ts.isSetAccessorDeclaration(m)) {
            const fqn = `${owner}.${nameOf(m)}`;
            const key = fqn + (isStatic ? ' [static]' : '');
            const existing = members.get(key);
            const type = ts.isGetAccessorDeclaration(m) ? normalizeType(m.type, sf) : normalizeType(m.parameters[0]?.type, sf);
            if (existing && existing.kind === 'property') {
                existing.readonly = false;
                existing.doc = mergeDocs(existing.doc, readDoc(m));
            } else {
                add({ ...base, fqn, kind: 'property', type, readonly: ts.isGetAccessorDeclaration(m), optional: false, doc: readDoc(m) });
            }
        } else if (ts.isIndexSignatureDeclaration(m)) {
            add({
                ...base, fqn: `${owner}.[index]`, kind: 'index',
                type: normalizeType(m.type, sf) + ' @ ' + m.parameters.map(p => normalizeType(p.type, sf)).join(','),
                readonly: hasModifier(m, ts.SyntaxKind.ReadonlyKeyword), doc: readDoc(m),
            });
        }
    }

    for (const st of sf.statements) {
        visitStatement(st, '', ctx.module);
    }

    // Functions/methods: the member-level doc is that of the first signature,
    // so counts and descriptions work uniformly for every kind.
    for (const entry of members.values()) {
        if (entry.signatures) entry.doc = entry.signatures[0].doc;
    }

    const modules = [...new Set([...members.values()].map(e => e.module))].sort();
    return { file, members, modules };
}

// ---------------------------------------------------------------------------
// Rendering a member as a one-line signature (for the report)
// ---------------------------------------------------------------------------

function formatSignature(entry, sigIndex = 0) {
    if (!entry) return '';
    const name = entry.fqn.split('.').pop();
    const stat = entry.static ? 'static ' : '';
    const fmtParams = sig => sig.params
        .map(p => `${p.rest ? '...' : ''}${p.name}${p.optional ? '?' : ''}: ${p.type}`).join(', ');
    const tps = list => (list && list.length ? `<${list.join(', ')}>` : '');
    switch (entry.kind) {
        case 'function':
        case 'method':
        case 'call':
        case 'constructor': {
            const sig = entry.signatures[Math.min(sigIndex, entry.signatures.length - 1)];
            const kw = entry.kind === 'function' ? 'function ' : entry.kind === 'constructor' ? 'constructor' : '';
            const n = entry.kind === 'constructor' ? '' : entry.kind === 'call' ? '' : name;
            const ret = entry.kind === 'constructor' ? '' : `: ${sig.returns}`;
            return `${stat}${kw}${n}${entry.optional ? '?' : ''}${tps(sig.typeParams)}(${fmtParams(sig)})${ret}`;
        }
        case 'property':
            return `${stat}${entry.readonly ? 'readonly ' : ''}${name}${entry.optional ? '?' : ''}: ${entry.type}`;
        case 'const':
        case 'let':
        case 'var':
            return `${entry.kind} ${name}: ${entry.type}`;
        case 'type':
            return `type ${name} = ${entry.type}`;
        case 'class':
        case 'interface':
            return `${entry.kind} ${name}${tps(entry.typeParams)}${entry.type ? ' ' + entry.type : ''}`;
        case 'namespace':
            return `namespace ${entry.fqn}`;
        case 'index':
            return `[index]: ${entry.type}`;
        case 'enum':
            return `enum ${name}`;
        case 'enum-member':
            return `${name}${entry.type ? ' = ' + entry.type : ''}`;
        default:
            return `${entry.kind} ${name}`;
    }
}

// ---------------------------------------------------------------------------
// Diff
// ---------------------------------------------------------------------------

function classifyType(oldType, newType) {
    if (oldType === newType) return null;
    if (newType === 'any') return 'to-any';
    if (oldType === 'any') return 'from-any';
    const oa = countAny(oldType);
    const na = countAny(newType);
    if (na > oa) return 'to-any';
    if (na < oa) return 'from-any';
    return 'type-changed';
}

function diffModels(oldModel, newModel) {
    const diffs = [];
    const push = (entryOld, entryNew, cls, aspect, oldVal, newVal, sigIndex = 0) => {
        const e = entryOld || entryNew;
        diffs.push({
            key: e.key,
            fqn: e.fqn,
            module: e.module,
            kind: e.kind,
            class: cls,
            severity: CLASSES[cls].severity,
            aspect,
            old: oldVal === undefined ? null : oldVal,
            new: newVal === undefined ? null : newVal,
            oldSig: formatSignature(entryOld, sigIndex),
            newSig: formatSignature(entryNew, sigIndex),
        });
    };

    const compareText = (o, n, aspect, oldE, newE, sigIndex) => {
        o = o || '';
        n = n || '';
        if (o === n) return;
        if (o && !n) push(oldE, newE, 'doc-lost', aspect, o, n, sigIndex);
        else if (!o && n) push(oldE, newE, 'doc-gained', aspect, o, n, sigIndex);
        else push(oldE, newE, 'doc-changed', aspect, o, n, sigIndex);
    };

    const compareDoc = (od, nd, oldE, newE, paramPairs, sigIndex) => {
        compareText(od.description, nd.description, 'description', oldE, newE, sigIndex);
        for (const [oName, nName] of paramPairs) {
            compareText(od.params[oName], nName === null ? '' : nd.params[nName], `@param ${oName}`, oldE, newE, sigIndex);
        }
        // @returns: an explicitly present but empty tag still counts as present.
        if (od.returns !== null || nd.returns !== null) {
            if (od.returns !== null && nd.returns === null) {
                push(oldE, newE, 'doc-lost', '@returns', od.returns || '(leer)', null, sigIndex);
            } else {
                compareText(od.returns, nd.returns, '@returns', oldE, newE, sigIndex);
            }
        }
        if (nd.examples < od.examples) push(oldE, newE, 'doc-lost', '@example', `${od.examples}×`, `${nd.examples}×`, sigIndex);
        else if (nd.examples > od.examples) push(oldE, newE, 'doc-gained', '@example', `${od.examples}×`, `${nd.examples}×`, sigIndex);
        const lostSee = od.see.filter(s => !nd.see.includes(s));
        const gainedSee = nd.see.filter(s => !od.see.includes(s));
        if (nd.see.length < od.see.length) push(oldE, newE, 'doc-lost', '@see', od.see.join(' | '), nd.see.join(' | '), sigIndex);
        else if (lostSee.length) push(oldE, newE, 'doc-changed', '@see', lostSee.join(' | '), gainedSee.join(' | '), sigIndex);
        else if (gainedSee.length) push(oldE, newE, 'doc-gained', '@see', '', gainedSee.join(' | '), sigIndex);
        for (const tag of new Set([...Object.keys(od.tags), ...Object.keys(nd.tags)])) {
            compareText(od.tags[tag], nd.tags[tag], tag, oldE, newE, sigIndex);
        }
    };

    const compareType = (o, n, aspect, oldE, newE, sigIndex) => {
        const cls = classifyType(o, n);
        if (cls) push(oldE, newE, cls, aspect, o, n, sigIndex);
    };

    for (const [key, o] of oldModel.members) {
        const n = newModel.members.get(key);
        if (!n) {
            push(o, null, 'missing', 'member', formatSignature(o), null);
            continue;
        }
        if (o.kind !== n.kind) {
            push(o, n, 'signature-changed', 'kind', o.kind, n.kind);
        }
        if (o.type !== undefined || n.type !== undefined) {
            if (['class', 'interface'].includes(o.kind)) {
                if ((o.type || '') !== (n.type || '')) push(o, n, 'type-changed', 'heritage', o.type, n.type);
            } else if (o.type !== undefined && n.type !== undefined) {
                compareType(o.type, n.type, 'type', o, n);
            }
        }
        if (!!o.readonly !== !!n.readonly) push(o, n, 'signature-changed', 'readonly', String(!!o.readonly), String(!!n.readonly));
        if (!!o.optional !== !!n.optional) push(o, n, 'signature-changed', 'optional', String(!!o.optional), String(!!n.optional));

        if (o.signatures && n.signatures) {
            if (o.signatures.length !== n.signatures.length) {
                push(o, n, 'signature-changed', 'overloads', `${o.signatures.length}`, `${n.signatures.length}`);
            }
            const count = Math.min(o.signatures.length, n.signatures.length);
            for (let i = 0; i < count; i++) {
                const os = o.signatures[i];
                const ns = n.signatures[i];
                const sfx = o.signatures.length > 1 || n.signatures.length > 1 ? ` #${i + 1}` : '';
                const pairs = [];
                const max = Math.max(os.params.length, ns.params.length);
                for (let j = 0; j < max; j++) {
                    const op = os.params[j];
                    const np = ns.params[j];
                    if (op && !np) {
                        push(o, n, 'signature-changed', `param ${op.name}${sfx}`, 'vorhanden', 'entfernt', i);
                        pairs.push([op.name, null]);
                        continue;
                    }
                    if (!op && np) {
                        push(o, n, 'signature-changed', `param ${np.name}${sfx}`, 'fehlt', np.optional ? 'neu (optional)' : 'neu (pflicht)', i);
                        continue;
                    }
                    pairs.push([op.name, np.name]);
                    if (op.name !== np.name) push(o, n, 'signature-changed', `param ${op.name}${sfx}`, op.name, np.name, i);
                    compareType(op.type, np.type, `param ${op.name}${sfx}`, o, n, i);
                    if (op.optional !== np.optional) {
                        push(o, n, 'signature-changed', `param ${op.name}${sfx} optional`, String(op.optional), String(np.optional), i);
                    }
                    if (op.rest !== np.rest) {
                        push(o, n, 'signature-changed', `param ${op.name}${sfx} rest`, String(op.rest), String(np.rest), i);
                    }
                }
                if (o.kind !== 'constructor') compareType(os.returns, ns.returns, `returns${sfx}`, o, n, i);
                if (os.typeParams.join(',') !== ns.typeParams.join(',')) {
                    push(o, n, 'type-changed', `type params${sfx}`, os.typeParams.join(', '), ns.typeParams.join(', '), i);
                }
                compareDoc(os.doc, ns.doc, o, n, pairs, i);
            }
        } else {
            compareDoc(o.doc || emptyDoc(), n.doc || emptyDoc(), o, n, []);
        }
    }

    for (const [key, n] of newModel.members) {
        if (!oldModel.members.has(key)) push(null, n, 'added', 'member', null, formatSignature(n));
    }

    return diffs;
}

// ---------------------------------------------------------------------------
// Allowlist
// ---------------------------------------------------------------------------

function globToRegExp(glob) {
    const escaped = glob.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*').replace(/\?/g, '.');
    return new RegExp(`^${escaped}$`);
}

function loadAllowlist(file) {
    if (!file || !fs.existsSync(file)) return [];
    const data = JSON.parse(fs.readFileSync(file, 'utf8'));
    const entries = Array.isArray(data) ? data : data.allow || [];
    return entries.map((e, i) => {
        if (!e.reason) throw new Error(`${file}: Eintrag ${i} hat keine "reason"`);
        return { ...e, _fqn: globToRegExp(e.fqn || '*'), _aspect: e.aspect ? globToRegExp(e.aspect) : null };
    });
}

function applyAllowlist(diffs, allowlist) {
    const used = new Set();
    for (const d of diffs) {
        const hit = allowlist.findIndex(a =>
            a._fqn.test(d.fqn)
            && (!a.class || a.class === d.class)
            && (!a._aspect || a._aspect.test(d.aspect))
            && (a.old === undefined || a.old === d.old)
            && (a.new === undefined || a.new === d.new));
        if (hit >= 0) {
            d.allowed = allowlist[hit].reason;
            used.add(hit);
        }
    }
    return allowlist.filter((_, i) => !used.has(i)).map(({ _fqn, _aspect, ...rest }) => rest);
}

// ---------------------------------------------------------------------------
// K4 counts
// ---------------------------------------------------------------------------

const CONTAINER_KINDS = new Set(['namespace']);

function countModel(model) {
    const counts = {};
    for (const e of model.members.values()) {
        if (CONTAINER_KINDS.has(e.kind)) continue;
        const c = counts[e.module] || (counts[e.module] = { members: 0, documented: 0 });
        c.members += 1;
        if (isDocumented(e.doc)) c.documented += 1;
    }
    return counts;
}

function compareCounts(oldModel, newModel) {
    const o = countModel(oldModel);
    const n = countModel(newModel);
    const modules = [...new Set([...Object.keys(o), ...Object.keys(n)])].sort();
    return modules.map(module => {
        const a = o[module] || { members: 0, documented: 0 };
        const b = n[module] || { members: 0, documented: 0 };
        return {
            module,
            old: a,
            new: b,
            delta: { members: b.members - a.members, documented: b.documented - a.documented },
            ok: b.members >= a.members && b.documented >= a.documented,
        };
    });
}

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------

function summarize(diffs) {
    const byClass = {};
    for (const cls of Object.keys(CLASSES)) byClass[cls] = { total: 0, open: 0 };
    for (const d of diffs) {
        byClass[d.class].total += 1;
        if (!d.allowed) byClass[d.class].open += 1;
    }
    const open = sev => diffs.filter(d => d.severity === sev && !d.allowed).length;
    return { byClass, openErrors: open('error'), openWarnings: open('warn'), total: diffs.length };
}

function run(oldFile, newFile, options = {}) {
    const oldModel = buildModel(oldFile);
    const newModel = buildModel(newFile);
    const diffs = diffModels(oldModel, newModel);
    const allowlist = loadAllowlist(options.allow);
    const unusedAllow = applyAllowlist(diffs, allowlist);
    return {
        old: oldFile,
        new: newFile,
        classes: CLASSES,
        summary: summarize(diffs),
        diffs,
        counts: compareCounts(oldModel, newModel),
        unusedAllow,
    };
}

function parseArgs(argv) {
    const opts = { files: [], allow: path.join(__dirname, 'api-diff.allow.json') };
    for (let i = 0; i < argv.length; i++) {
        const a = argv[i];
        if (a === '--allow') opts.allow = argv[++i];
        else if (a === '--json') opts.json = argv[++i];
        else if (a === '--strict') opts.strict = true;
        else if (a === '--quiet') opts.quiet = true;
        else if (a === '-h' || a === '--help') opts.help = true;
        else opts.files.push(a);
    }
    return opts;
}

function main() {
    const opts = parseArgs(process.argv.slice(2));
    if (opts.help || opts.files.length !== 2) {
        console.error('Usage: node _wip/docs-migration/api-diff.js <old.d.ts> <new.d.ts> [--allow <file>] [--json <out>] [--strict] [--quiet]');
        process.exit(opts.help ? 0 : 2);
    }
    const result = run(opts.files[0], opts.files[1], opts);
    if (opts.json) fs.writeFileSync(opts.json, JSON.stringify(result, null, 2));

    const { summary } = result;
    console.log(`K1 API-Diff: ${path.relative(process.cwd(), opts.files[0])} ↔ ${path.relative(process.cwd(), opts.files[1])}`);
    for (const [cls, meta] of Object.entries(CLASSES)) {
        const s = summary.byClass[cls];
        if (s.total === 0) continue;
        const allowed = s.total - s.open;
        console.log(`  ${SEVERITY_ICON[meta.severity]} ${meta.label.padEnd(18)} ${String(s.total).padStart(5)}${allowed ? `  (${allowed} allowlisted)` : ''}`);
    }
    if (summary.total === 0) console.log('  keine Abweichungen');

    if (!opts.quiet) {
        const shown = result.diffs.filter(d => !d.allowed && d.severity !== 'ok');
        const limit = 40;
        for (const d of shown.slice(0, limit)) {
            const detail = d.class === 'missing' ? d.old : `${d.aspect}: ${d.old ?? '∅'} → ${d.new ?? '∅'}`;
            console.log(`  ${SEVERITY_ICON[d.severity]} ${d.fqn}  ${detail}`.slice(0, 220));
        }
        if (shown.length > limit) console.log(`  … ${shown.length - limit} weitere (siehe --json / Report)`);
    }
    for (const a of result.unusedAllow) console.log(`  ℹ️  Allowlist-Eintrag ohne Treffer: ${JSON.stringify(a)}`);

    const failed = summary.openErrors > 0 || (opts.strict && summary.openWarnings > 0);
    console.log(failed
        ? `K1: ROT (${summary.openErrors} offene ❌, ${summary.openWarnings} offene ⚠️)`
        : `K1: GRÜN (${summary.openWarnings} offene ⚠️)`);
    process.exit(failed ? 1 : 0);
}

module.exports = { buildModel, diffModels, applyAllowlist, loadAllowlist, compareCounts, run, formatSignature, CLASSES };

if (require.main === module) main();
