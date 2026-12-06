// The globals that Swift sets on the JSContext before Engine/engine.ts and Engine/require.ts
// run (JSEngine.swift: ConsoleModuleInstaller, NodeBuiltinModulesInstaller, RequireInstaller).
// Only for type-checking those two files (tsconfig.engine.json), which run before the hs
// object exists: the full Swift declarations (build/generated/dts/swift.d.ts) are deliberately
// not part of that project, so that a reference to hs fails to type-check there.

// console (Modules/console/ConsoleModule.swift); just the functions the engine uses.
declare namespace console {
    function log(...values: any[]): void;
    function error(...values: any[]): void;
}

// The require() primitives. require.ts captures them in its closure and deletes them from
// the global object, hence `| undefined`.
declare var _hs_readFile: ((path: string) => string | null) | undefined;
declare var _hs_fileExists: ((path: string) => boolean) | undefined;
declare var _hs_expandPath: ((path: string) => string) | undefined;
declare var _hs_eval: ((source: string, filename: string) => unknown) | undefined;
declare var _hs_configDir: string | undefined;
// Node built-in modules by name, e.g. `util` (Modules/node/NodeModuleRegistry.swift).
declare var _hs_node_builtins: Record<string, unknown> | undefined;
