//
//  TypeScriptReflectionCompletionEngine.swift
//  Hammerspoon 2
//

import Foundation

/// TypeScript for types, reflection for runtime values.
///
/// Asks the TypeScript engine and the reflection engine and merges their candidates:
/// TypeScript knows return types, call chains and built-ins; reflection knows what exists only at
/// runtime, such as variables from earlier Console lines (`win.` after `const win = …`) and
/// methods attached at runtime. Candidates are de-duplicated by name; where both know a name,
/// TypeScript's entry wins, since it carries the declared signature.
///
/// Reflection also tells TypeScript the runtime type of the globals the user's code created
/// (`var cahKey = hs.hotkey.bind(…)` in the config or a file it loads is an `HSHotkey`), so
/// `cahKey.` gets TypeScript's members with signatures and docs.
final class TypeScriptReflectionCompletionEngine: ConsoleCompletionProviding {
    static let shared = TypeScriptReflectionCompletionEngine()

    private init() {}

    func complete(input: String) async -> ConsoleCompletionResult? {
        await TypeScriptCompletionEngine.shared.setRuntimeGlobals(ReflectionCompletionEngine.shared.runtimeGlobals())
        let typeScript = await TypeScriptCompletionEngine.shared.complete(input: input)
        let reflection = ReflectionCompletionEngine.shared.complete(input: input)

        guard let typeScript else { return reflection }
        // Both replace the partial identifier at the end of the input, so their bases match;
        // if they ever don't, the results can't be merged.
        guard let reflection, reflection.base == typeScript.base else { return typeScript }

        let known = Set(typeScript.candidates.map(\.name))
        let runtimeOnly = reflection.candidates.filter { !known.contains($0.name) }
        return ConsoleCompletionResult(
            inputPrefix: typeScript.inputPrefix,
            prefix: typeScript.prefix,
            stem: typeScript.stem,
            candidates: typeScript.candidates + runtimeOnly
        )
    }
}
