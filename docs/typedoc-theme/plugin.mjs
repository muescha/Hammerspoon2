// TypeDoc plugin for the Hammerspoon 2 API site (loaded via docs/tsconfig.docs.json).
//
// - Router "hs-inline" + theme "hammerspoon": the functions and variables of a
//   namespace (hs.window.findByTitle, ...) are rendered inline on the namespace
//   page, like the old docs/js/html site, instead of one page per member.
// - Guides: every docs/*.md is a project document (projectDocuments). Its YAML
//   frontmatter drives the site, so a new guide needs no list in code:
//       title    sidebar/page title (read by TypeDoc itself)
//       group    sidebar group ("Guides")
//       order    position in the sidebar and on the start page
//       card     tile heading on the start page (defaults to the title)
//       summary  tile text on the start page
//       guide    false = not a guide (excluded from the site)
// - Start page: tiles for the guides, the modules and the types, generated
//   from the frontmatter and the API, followed by the README.
// - Sidebar: the same three sections as a flat index (heading, then entries),
//   so nothing folds; modules without their members.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import {
    Converter, DefaultTheme, JSX, KindRouter, MarkdownEvent, ReflectionKind, RendererEvent,
} from "typedoc";

const DOCS_DIR = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");

const isNamespaceMember = target =>
    target?.kindOf?.(ReflectionKind.Function | ReflectionKind.Variable)
    && target.parent?.kindOf(ReflectionKind.Namespace);

/** Functions/variables inside a namespace get no page of their own. */
class InlineMembersRouter extends KindRouter {
    getPageKind(target) {
        return isNamespaceMember(target) ? undefined : super.getPageKind(target);
    }
}

const documentsOf = project => project.getReflectionsByKind(ReflectionKind.Document);

/** JS-facing name: hs.window, HSCanvas (TypeDoc's full names start with the entry point "hammerspoon."). */
function jsName(refl) {
    const parts = [];
    for (let r = refl; r && !r.isProject(); r = r.parent) {
        if (!r.kindOf(ReflectionKind.Module)) parts.unshift(r.name);
    }
    return parts.join(".");
}
const orderOf = doc => Number(doc.frontmatter?.order ?? Number.MAX_SAFE_INTEGER);

// ---------------------------------------------------------------------------
// Start page tiles
// ---------------------------------------------------------------------------

function tile(href, title, text) {
    return JSX.createElement("a", { href, class: "hs-tile" },
        JSX.createElement("h3", null, title),
        text ? JSX.createElement("p", null, text) : null);
}

function tileSection(title, intro, tiles) {
    if (!tiles.length) return null;
    return JSX.createElement(JSX.Fragment, null,
        JSX.createElement("h2", { class: "hs-tiles-heading" }, title),
        intro ? JSX.createElement("p", { class: "hs-tiles-intro" }, intro) : null,
        JSX.createElement("div", { class: "hs-tiles" }, ...tiles));
}

/** All namespaces, flattened: console, hs, hs.appinfo, …, util. */
function namespaces(project) {
    return project.getReflectionsByKind(ReflectionKind.Namespace)
        .map(ns => ({ ns, name: jsName(ns) }))
        .sort((a, b) => a.name.localeCompare(b.name));
}

function memberSummary(ns) {
    const children = ns.children || [];
    const fns = children.filter(c => c.kindOf(ReflectionKind.Function)).length;
    const vars = children.filter(c => c.kindOf(ReflectionKind.Variable)).length;
    const parts = [];
    if (fns) parts.push(`${fns} function${fns === 1 ? "" : "s"}`);
    if (vars) parts.push(`${vars} propert${vars === 1 ? "y" : "ies"}`);
    return parts.join(" · ");
}

function startPageTiles(context, project) {
    const guides = documentsOf(project).sort((a, b) => orderOf(a) - orderOf(b))
        .map(doc => tile(context.urlTo(doc), doc.frontmatter?.card || doc.name, doc.frontmatter?.summary));
    const modules = namespaces(project)
        .filter(({ ns }) => (ns.children || []).some(c => !c.kindOf(ReflectionKind.Namespace)))
        .map(({ ns, name }) => tile(context.urlTo(ns), name, memberSummary(ns)));
    const types = (project.children || [])
        .filter(c => c.kindOf(ReflectionKind.Class | ReflectionKind.Interface))
        .sort((a, b) => a.name.localeCompare(b.name))
        .map(c => tile(context.urlTo(c), c.name));
    return JSX.createElement("div", { class: "hs-start" },
        tileSection("Guides", null, guides),
        tileSection("Modules", "Modules are the main entry points for Hammerspoon functionality, accessible via the hs global.", modules),
        tileSection("Types", "Types represent objects that can be created and manipulated in Hammerspoon scripts.", types));
}

/**
 * The sidebar as a flat index like the start page's tiles: a heading per section (Guides,
 * Modules, Types) with its entries below, on one level, so nothing folds. Modules are listed
 * without their members; their pages show them.
 */
function sidebarNavigation(theme, project) {
    const router = theme.router;
    // No path: TypeDoc renders it as plain text (theme.css styles it as a heading).
    const heading = text => ({ text });
    const item = (reflection, text) => ({ text, path: router.getFullUrl(reflection), kind: reflection.kind });
    const guides = documentsOf(project).sort((a, b) => orderOf(a) - orderOf(b));
    const modules = namespaces(project)
        .filter(({ ns }) => (ns.children || []).some(c => !c.kindOf(ReflectionKind.Namespace)));
    const types = (project.children || [])
        .filter(c => c.kindOf(ReflectionKind.Class | ReflectionKind.Interface))
        .sort((a, b) => a.name.localeCompare(b.name));
    return [
        heading("Guides"), ...guides.map(doc => item(doc, doc.frontmatter?.card || doc.name)),
        heading("Modules"), ...modules.map(({ ns, name }) => item(ns, name)),
        heading("Types"), ...types.map(type => item(type, type.name)),
    ];
}

/** Namespace pages list every member in full; the start page gets tiles. */
class HammerspoonTheme extends DefaultTheme {
    buildNavigation(project) {
        return sidebarNavigation(this, project);
    }

    getRenderContext(page) {
        const context = super.getRenderContext(page);
        const summary = context.moduleReflection;
        context.moduleReflection = model => JSX.createElement(JSX.Fragment, null,
            summary(model),
            model.kindOf(ReflectionKind.Namespace) ? context.members(model) : null);
        const index = context.indexTemplate;
        context.indexTemplate = props => JSX.createElement(JSX.Fragment, null,
            startPageTiles(context, props.project ?? props.model),
            index(props));
        return context;
    }
}

// ---------------------------------------------------------------------------
// TEMPORARY: rewrite the guides' old `*.html` links
// ---------------------------------------------------------------------------
// The guides still link the way the old docs/js/html site needs them
// (`getting-started.html#…`, `HSCanvas.html`, `index.html`), so both sites keep
// working side by side while the old pipeline exists. This maps such links onto
// the TypeDoc pages.
// REMOVE once the old pipeline is gone (POC commit C4): rewrite the links in
// docs/*.md to `getting-started.md#…` / `{@link HSCanvas}` and delete this
// section (rewriteLegacyHtmlLinks + its registration in load()). Tracked as S-22
// in proposals/architecture-ast-docs-legacy-conventions-DE.md.

/** docs/<name>.md -> frontmatter title, to find the document reflection. */
function guideTitlesByFile() {
    const titles = new Map();
    for (const file of fs.readdirSync(DOCS_DIR).filter(f => f.endsWith(".md"))) {
        const m = fs.readFileSync(path.join(DOCS_DIR, file), "utf8").match(/^---\n[\s\S]*?^title:\s*(.+)$/m);
        if (m) titles.set(file.replace(/\.md$/, ""), m[1].trim());
    }
    return titles;
}

function rewriteLegacyHtmlLinks(app) {
    let targets = null;
    app.renderer.on(RendererEvent.BEGIN, event => {
        const project = event.project;
        const titles = guideTitlesByFile();
        targets = new Map([["index", project]]);
        for (const doc of documentsOf(project)) {
            for (const [file, title] of titles) if (title === doc.name) targets.set(file, doc);
        }
        for (const refl of project.getReflectionsByKind(ReflectionKind.Class | ReflectionKind.Interface | ReflectionKind.Namespace)) {
            targets.set(jsName(refl), refl);
        }
    });
    app.renderer.on(MarkdownEvent.PARSE, event => {
        if (!targets) return;
        const router = app.renderer.router;
        event.parsedText = event.parsedText.replace(/href="([\w.-]+)\.html(#[^"]*)?"/g, (whole, name, anchor = "") => {
            const target = targets.get(name);
            if (!target || !router?.hasUrl(target)) return whole;
            return `href="${router.relativeUrl(event.page.model, target)}${anchor.toLowerCase()}"`;
        });
    });
}

// ---------------------------------------------------------------------------

/** @param {import("typedoc").Application} app */
export function load(app) {
    app.renderer.defineRouter("hs-inline", InlineMembersRouter);
    app.renderer.defineTheme("hammerspoon", HammerspoonTheme);

    // Guides: drop documents marked `guide: false`, order the rest by `order`.
    app.converter.on(Converter.EVENT_RESOLVE_BEGIN, context => {
        const project = context.project;
        for (const doc of documentsOf(project)) {
            if (doc.frontmatter?.guide === false) project.removeReflection(doc);
        }
        // The navigation reads childrenIncludingDocuments; sort the documents in
        // both lists (stable sort, so all other children keep their order).
        const byOrder = (a, b) => (a.kindOf(ReflectionKind.Document) && b.kindOf(ReflectionKind.Document))
            ? orderOf(a) - orderOf(b) : 0;
        project.documents?.sort(byOrder);
        project.childrenIncludingDocuments?.sort(byOrder);
    });

    rewriteLegacyHtmlLinks(app);
}
