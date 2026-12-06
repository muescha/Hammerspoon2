# Enhancement codemods

Scripts that redo the mechanical steps of the JavaScript-to-TypeScript conversion of the
enhancements (`Hammerspoon 2/Modules/<mod>/hs.<mod>.ts`), so the same steps can be applied to enhancements
that upstream adds or changes later. Each codemod rewrites files in place; each check verifies a
step the way its commit message describes. Run them from the repository root, so `typescript` resolves from
`node_modules`.

| Step | Script | What it does |
|---|---|---|
| C2a | `c2a-jsdoc.js <file>...` | `///` doc comments → JSDoc; `SKIP_DOCS` → `@internal` |
| C2b | `c2b-namespace.js [--global=HSHotkeyModal] <file>...` | assignment form → `namespace hs.<mod> { export … }` |
| C2b | `c2b-check.js <orig.js> <new.ts>` | both write the same properties onto `hs.<mod>` |
| C2c | `c2c-jsdoc-types.js <file>...` | `{Type}` from the JSDoc into the signatures; `: void` where nothing is returned |
| C2c | `c2c-check.js [<rev>]` | transpiled JavaScript is unchanged against `<rev>` |

On the original commits the codemods reproduce C2a and C2b byte for byte (C2b: all files but
`hs.task`, whose IIFE was rewritten by hand). C2c is only partly mechanical: types that the
JSDoc never had, named option types, `declare` fields and `@internal` markers are added by
hand, then checked with `tsc -p tsconfig.enhancements.json` (strict) and `c2c-check.js`.

## Apply to new or changed upstream enhancements

When upstream adds a module with an enhancement, or changes one, bring it to the state of the
other enhancements with the same steps, each checked before the next:

```bash
git mv "Hammerspoon 2/Modules/hs.foo/hs.foo.js" "Hammerspoon 2/Modules/hs.foo/hs.foo.ts"
node scripts/codemods/c2a-jsdoc.js "Hammerspoon 2/Modules/hs.foo/hs.foo.ts"
cp "Hammerspoon 2/Modules/hs.foo/hs.foo.ts" /tmp/hs.foo.before.ts
node scripts/codemods/c2b-namespace.js "Hammerspoon 2/Modules/hs.foo/hs.foo.ts"
node scripts/codemods/c2b-check.js /tmp/hs.foo.before.ts "Hammerspoon 2/Modules/hs.foo/hs.foo.ts"
node scripts/codemods/c2c-jsdoc-types.js "Hammerspoon 2/Modules/hs.foo/hs.foo.ts"
node scripts/codemods/c2c-check.js HEAD     # transpiled JavaScript unchanged
```

Each commit that ran a codemod names the command in its message, so the step can be repeated
on files that arrive later.
