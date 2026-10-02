// Prototype: TypeDoc plugin that renders the functions and variables of a
// namespace (hs.window.findByTitle, ...) inline on the namespace's page,
// like the old docs/js/html site, instead of one page per member.
import { DefaultTheme, JSX, KindRouter, ReflectionKind } from "typedoc";

const isNamespaceMember = target =>
    target?.kindOf?.(ReflectionKind.Function | ReflectionKind.Variable)
    && target.parent?.kindOf(ReflectionKind.Namespace);

/** Functions/variables inside a namespace get no page of their own. */
class InlineMembersRouter extends KindRouter {
    getPageKind(target) {
        return isNamespaceMember(target) ? undefined : super.getPageKind(target);
    }
}

/** Namespace pages: the usual summary, followed by every member in full. */
class HammerspoonTheme extends DefaultTheme {
    getRenderContext(page) {
        const context = super.getRenderContext(page);
        const summary = context.moduleReflection;
        context.moduleReflection = model => JSX.createElement(JSX.Fragment, null,
            summary(model),
            model.kindOf(ReflectionKind.Namespace) ? context.members(model) : null);
        return context;
    }
}

/** @param {import("typedoc").Application} app */
export function load(app) {
    app.renderer.defineRouter("hs-inline", InlineMembersRouter);
    app.renderer.defineTheme("hammerspoon", HammerspoonTheme);
}
