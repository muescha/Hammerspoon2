# Docs migration (temporary)

Tooling for moving the documentation from the regex pipeline (`extract-docs.js`,
`generate-html.js`) to the AST pipeline (`tools/dtsgen`, TypeDoc). It compares the generated
documentation of a base ref (default `upstream/main`, Chris' pipeline) with the working tree, so regressions show up
as differences in the output rather than in the sources.

**Delete this directory once the migration has landed.** Nothing outside it depends on it,
apart from the `docs:diff`, `docs:diff:api` and `docs:diff:api:test`
entries in `package.json` and the `out/` line in `.gitignore`.

| File | Purpose |
|---|---|
| `docs-diff.sh` | Builds both sides and runs the checks below; writes `out/report.html` |
| `api-diff.js` | K1/K4: semantic diff of two `hammerspoon.d.ts` (gate) |
| `api-diff.allow.json` | Accepted K1 deviations, each with a reason |
| `api-diff.test.js`, `fixtures/` | Self-test of `api-diff.js` |
| `html-diff.js` | K5: normalised text diff of two TypeDoc sites |
| `docs-diff-report.js` | Renders `out/report.html` |
| `tsconfig.docs-plain.json` | TypeDoc's default layout, used by K5 |

```bash
npm run docs:diff                       # against upstream/main
npm run docs:diff -- <ref> --with-tests # against <ref>, plus xcodebuild test (K3)
npm run docs:diff:api:test
```

The base side is generated in a worktree of the base ref with that ref's own scripts, so the
old pipeline does not need to exist on this branch. `out/` is gitignored.
