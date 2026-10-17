#!/usr/bin/env node

/**
 * Builds docs/api.json from TypeDoc's JSON model of docs/hammerspoon.d.ts.
 *
 * api.json is bundled into the app and read at runtime by the console's
 * completion engines (Windows/Console/Completion/API/APICompletionEngine.swift) and by hs.docs
 * (Modules/hs.docs/HSDocsModule.swift). This adapter keeps the schema they
 * expect - { modules: [{ name, description, methods, properties, types }],
 * types, generatedAt } - but derives it from the one source of truth instead
 * of from the old regex extractor.
 *
 * filePath/lineNumber come from the `@see [Source](…)` link dtsgen (and, for the
 * enhancements, merge-swift-and-typescript-declarations.js) puts on every member; the completion engine uses the file name to tell
 * module-level members (`*Module.swift`, enhancement files) from instance members.
 *
 * Usage: node scripts/docs/generate/generate-api-json-from-typedoc.js [<typedoc.json>] [<api.json>]
 */

const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..', '..');
const IN = process.argv[2] || path.join(ROOT, 'build', 'generated', 'typedoc.json');
const OUT = process.argv[3] || path.join(ROOT, 'docs', 'api.json');

const KIND = {
    Namespace: 4, Enum: 8, Variable: 32, Function: 64, Class: 128, Interface: 256,
    Constructor: 512, Property: 1024, Method: 2048, Accessor: 262144, TypeAlias: 2097152,
};

// Module folder → JavaScript module name (`hs.hash` → `hs.hashing`), which tools/dtsgen
// reads from ModuleRootAPI. Folders missing from it keep their own name.
const MODULE_NAMES_FILE = path.join(ROOT, 'build', 'generated', 'dts', 'module-names.json');
const MODULE_DIR_NAMES = fs.existsSync(MODULE_NAMES_FILE) ? JSON.parse(fs.readFileSync(MODULE_NAMES_FILE, 'utf8')) : {};

// ---------------------------------------------------------------------------
// Comments and types
// ---------------------------------------------------------------------------

const text = parts => (parts || []).map(p => p.text).join('').trim();

function blockTags(comment, tag) {
    return (comment?.blockTags || []).filter(t => t.tag === tag);
}

function source(comment) {
    for (const tag of blockTags(comment, '@see')) {
        const m = text(tag.content).match(/\]\(https?:\/\/[^/]+\/[^/]+\/[^/]+\/blob\/[^/]+\/([^)#]+)#L(\d+)\)/);
        if (m) return { filePath: decodeURIComponent(m[1]), lineNumber: Number(m[2]) };
    }
    return null;
}

/** `{ deprecated: reason }` for a `@deprecated` tag (reason may be ''), else nothing. */
function deprecation(comment) {
    const tag = blockTags(comment, '@deprecated')[0];
    return tag ? { deprecated: text(tag.content) } : {};
}

function examples(comment) {
    return blockTags(comment, '@example').map(tag => {
        const raw = text(tag.content);
        const fence = raw.match(/^```(\w*)\n([\s\S]*?)\n?```$/);
        return fence ? { lang: fence[1] || 'js', code: fence[2] } : { lang: 'js', code: raw };
    });
}

function typeToString(t) {
    if (!t) return 'any';
    switch (t.type) {
        case 'intrinsic': return t.name;
        case 'literal': return t.value === null ? 'null' : JSON.stringify(t.value);
        case 'reference': {
            const args = t.typeArguments?.length ? `<${t.typeArguments.map(typeToString).join(', ')}>` : '';
            return t.name + args;
        }
        case 'array': {
            const el = typeToString(t.elementType);
            return /[|&( ]/.test(el) ? `(${el})[]` : `${el}[]`;
        }
        case 'union': return t.types.map(typeToString).join(' | ');
        case 'intersection': return t.types.map(typeToString).join(' & ');
        case 'tuple': return `[${(t.elements || []).map(typeToString).join(', ')}]`;
        case 'optional': return `${typeToString(t.elementType)}?`;
        case 'rest': return `...${typeToString(t.elementType)}`;
        case 'query': return `typeof ${typeToString(t.queryType)}`;
        case 'typeOperator': return `${t.operator} ${typeToString(t.target)}`;
        case 'indexedAccess': return `${typeToString(t.objectType)}[${typeToString(t.indexType)}]`;
        case 'reflection': {
            const d = t.declaration;
            if (d.signatures?.length) {
                const s = d.signatures[0];
                return `(${(s.parameters || []).map(paramString).join(', ')}) => ${typeToString(s.type)}`;
            }
            const members = (d.children || []).map(c => `${c.name}${c.flags?.isOptional ? '?' : ''}: ${typeToString(c.type)}`);
            return `{ ${members.join('; ')} }`;
        }
        default: return 'any';
    }
}

function paramString(p) {
    return `${p.flags?.isRest ? '...' : ''}${p.name}${p.flags?.isOptional ? '?' : ''}: ${typeToString(p.type)}`;
}

/**
 * The completion engine strips `?`, `[` and `]` from return types and looks
 * the rest up as an HS type name, so keep return types in the shape it was
 * built for: `HSScreen | null` -> `HSScreen?`, and arrays as `Array<HSScreen>`,
 * which deliberately matches no type (an array has no HSScreen members).
 */
function completionReturnType(t) {
    if (t?.type === 'union') {
        const rest = t.types.filter(x => !(x.type === 'literal' && x.value === null));
        if (rest.length === 1 && rest.length < t.types.length) return `${completionReturnType(rest[0])}?`;
    }
    if (t?.type === 'array') return `Array<${completionReturnType(t.elementType)}>`;
    return typeToString(t);
}

// ---------------------------------------------------------------------------
// Members
// ---------------------------------------------------------------------------

function methodEntry(decl, fallbackFile) {
    const sig = decl.signatures?.[0];
    if (!sig) return null;
    const src = source(sig.comment) || { filePath: fallbackFile, lineNumber: 0 };
    const returnsVoid = sig.type?.type === 'intrinsic' && sig.type.name === 'void';
    return {
        name: decl.name,
        signature: `${decl.name}(${(sig.parameters || []).map(paramString).join(', ')}): ${typeToString(sig.type)}`,
        isStatic: !!decl.flags?.isStatic,
        description: text(sig.comment?.summary),
        params: (sig.parameters || []).map(p => ({
            name: p.name,
            type: typeToString(p.type),
            description: text(p.comment?.summary),
            optional: !!p.flags?.isOptional,
            ...(p.flags?.isRest ? { rest: true } : {}),
        })),
        returns: returnsVoid ? null : {
            type: completionReturnType(sig.type),
            description: text(blockTags(sig.comment, '@returns')[0]?.content),
        },
        notes: blockTags(sig.comment, '@remarks').map(t => text(t.content)),
        ...deprecation(sig.comment),
        examples: examples(sig.comment),
        source: src.filePath.endsWith('.swift') ? 'swift' : 'typescript',
        filePath: src.filePath,
        lineNumber: src.lineNumber,
    };
}

function propertyEntry(decl, fallbackFile) {
    const src = source(decl.comment) || { filePath: fallbackFile, lineNumber: 0 };
    const readonly = !!(decl.flags?.isReadonly || decl.flags?.isConst);
    return {
        name: decl.name,
        signature: `${readonly ? 'readonly ' : ''}${decl.name}: ${typeToString(decl.type)}`,
        type: typeToString(decl.type),
        readonly,
        description: text(decl.comment?.summary),
        notes: blockTags(decl.comment, '@remarks').map(t => text(t.content)),
        ...deprecation(decl.comment),
        examples: examples(decl.comment),
        source: src.filePath.endsWith('.swift') ? 'swift' : 'typescript',
        filePath: src.filePath,
        lineNumber: src.lineNumber,
    };
}

function typeEntry(decl) {
    const file = sourceFileOfType(decl);
    const members = decl.children || [];
    return {
        name: decl.name,
        type: decl.kind === KIND.Interface ? 'interface' : 'class',
        description: text(decl.comment?.summary),
        ...deprecation(decl.comment),
        methods: members.filter(c => c.kind === KIND.Method || c.kind === KIND.Constructor)
            .map(c => methodEntry(c, file)).filter(Boolean),
        properties: members.filter(c => c.kind === KIND.Property || c.kind === KIND.Accessor)
            .map(c => propertyEntry(c, file)),
    };
}

/** The Swift file a class comes from, via the first member with a source link. */
function sourceFileOfType(decl) {
    for (const c of decl.children || []) {
        const src = source(c.comment) || source(c.signatures?.[0]?.comment);
        if (src) return src.filePath;
    }
    return null;
}

/** "Hammerspoon 2/Modules/hs.filesystem/X.swift" -> "hs.fs"; Engine/Types -> null. */
function moduleOfFile(filePath) {
    const m = filePath?.match(/^Hammerspoon 2\/Modules\/([^/]+)\//);
    return m ? (MODULE_DIR_NAMES[m[1]] || m[1]) : null;
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------

function main() {
    const project = JSON.parse(fs.readFileSync(IN, 'utf8'));
    const modules = new Map();
    const moduleFor = name => {
        if (!modules.has(name)) modules.set(name, { name, description: '', methods: [], properties: [], types: [] });
        return modules.get(name);
    };
    const globalTypes = [];

    function visitNamespace(decl, prefix) {
        const name = prefix ? `${prefix}.${decl.name}` : decl.name;
        const mod = moduleFor(name);
        mod.description = text(decl.comment?.summary) || mod.description;
        Object.assign(mod, deprecation(decl.comment));
        // Members without a source link come from the enhancement file.
        const enhancementFile = `Hammerspoon 2/Modules/${name}/${name}.ts`;
        for (const child of decl.children || []) {
            if (child.kind === KIND.Namespace) visitNamespace(child, name);
            else if (child.kind === KIND.Function) {
                const m = methodEntry(child, enhancementFile);
                if (m) mod.methods.push(m);
            } else if (child.kind === KIND.Variable) mod.properties.push(propertyEntry(child, enhancementFile));
            else if (child.kind === KIND.Class || child.kind === KIND.Interface) mod.types.push(typeEntry(child));
        }
    }

    for (const decl of project.children || []) {
        if (decl.kind === KIND.Namespace) {
            visitNamespace(decl, '');
        } else if (decl.kind === KIND.Class || decl.kind === KIND.Interface) {
            const entry = typeEntry(decl);
            const mod = moduleOfFile(sourceFileOfType(decl));
            if (mod) moduleFor(mod).types.push(entry);
            else globalTypes.push(entry);
        }
    }

    // Same order as before: console, hs, then the modules by name.
    const rank = n => (n === 'console' ? 0 : n === 'hs' ? 1 : 2);
    const list = [...modules.values()]
        .filter(m => m.methods.length || m.properties.length || m.types.length)
        .sort((a, b) => rank(a.name) - rank(b.name) || a.name.localeCompare(b.name));

    const api = { modules: list, types: globalTypes, generatedAt: new Date().toISOString() };
    fs.writeFileSync(OUT, JSON.stringify(api, null, 2));
    const members = list.reduce((n, m) => n + m.methods.length + m.properties.length, 0);
    console.log(`generate-api-json-from-typedoc: ${list.length} modules, ${members} module members, ${globalTypes.length} global types -> ${path.relative(process.cwd(), OUT)}`);
}

main();
