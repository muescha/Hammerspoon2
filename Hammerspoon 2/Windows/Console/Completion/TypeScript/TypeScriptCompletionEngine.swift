//
//  TypeScriptCompletionEngine.swift
//  Hammerspoon 2
//

import Foundation

/// Completion from the TypeScript language service with the bundled `hammerspoon.d.ts`.
///
/// Purely static: it analyses the input text and never evaluates it, so it follows return types
/// (`hs.application.frontmost().`), call chains with arguments and variables declared in the same
/// input (`const win = hs.application.frontmost(); win.`), and completes JavaScript built-ins.
/// It does not know values that exist only at runtime, such as variables from earlier Console
/// lines; the Combined engine adds those from reflection.
final class TypeScriptCompletionEngine: ConsoleCompletionProviding {
    static let shared = TypeScriptCompletionEngine()

    private init() {
        // Building TypeScript's program takes about 650 ms; do it before the first request.
        Task { await TypeScriptLanguageService.shared.prewarm() }
    }

    func complete(input: String) async -> ConsoleCompletionResult? {
        let stem = ConsoleCompletionResult.stem(of: input)
        guard let entries = await TypeScriptLanguageService.shared.completions(for: input, stem: stem),
              !entries.isEmpty else { return nil }
        return ConsoleCompletionResult(
            inputPrefix: String(input.dropLast(stem.count)),
            prefix: "",
            stem: stem,
            candidates: entries.map {
                .init(name: $0.name, completion: Self.completion(for: $0), signature: $0.signature, documentation: $0.documentation)
            }
        )
    }

    /// Functions and methods as `name(p1, p2)`, like the api.json engine, so the inputs can
    /// select the first parameter after inserting.
    private static func completion(for entry: TypeScriptCompletionEntry) -> String {
        guard let parameters = entry.parameters else { return entry.name }
        return "\(entry.name)(\(parameters.joined(separator: ", ")))"
    }
}
