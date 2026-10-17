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
/// It also reads the earlier Console lines, so their variables are typed too. Globals that exist
/// only at runtime (from the config and the files it loads) come from the "+ reflection" engine,
/// as declarations from their runtime type (`setRuntimeGlobals(_:)`).
final class TypeScriptCompletionEngine: ConsoleCompletionProviding {
    static let shared = TypeScriptCompletionEngine()

    /// The `ConsoleSession` version last handed to the language service.
    private var sessionVersion = -1
    /// The runtime globals last handed to the language service.
    private var runtimeGlobals: [TypeScriptRuntimeGlobal] = []
    /// Set once runtime globals were declared: only then is an unknown name worth a warning.
    private var knowsRuntimeGlobals = false

    private init() {
        // Building TypeScript's program takes about 650 ms; do it before the first request.
        Task { await TypeScriptLanguageService.shared.prewarm() }
    }

    func complete(input: String) async -> ConsoleCompletionResult? {
        let session = ConsoleSession.shared
        await syncSession()

        let stem = ConsoleCompletionResult.stem(of: input)
        // All entries, filtered here: names that start with the stem first, then those that
        // contain it, then those with its letters in order (`ConsoleCompletionResult.ranked`).
        guard var entries = await TypeScriptLanguageService.shared.completions(for: input, stem: "") else { return nil }
        let base = input.dropLast(stem.count)
        if !base.hasSuffix(".") {
            entries = Self.prioritizedGlobals(entries, declared: Set(session.declaredNames))
        }
        let candidates = ConsoleCompletionResult.ranked(entries.map {
            ConsoleCompletionResult.Candidate(
                name: $0.name,
                completion: Self.completion(for: $0),
                signature: $0.signature,
                documentation: $0.documentation,
                kind: ConsoleCompletionKind(typeScriptKind: $0.kind),
                type: $0.type ?? Self.type(for: $0),
                isDeprecated: $0.isDeprecated
            )
        }, for: stem)
        guard !candidates.isEmpty else { return nil }
        return ConsoleCompletionResult(
            inputPrefix: String(input.dropLast(stem.count)),
            prefix: "",
            stem: stem,
            candidates: candidates
        )
    }

    /// The errors in `text` worth showing while typing (see
    /// `TypeScriptLanguageService.shownDiagnosticCodes`), also against earlier Console lines:
    /// e.g. `const win` a second time, which JavaScriptCore would reject on Return.
    /// A `?name` line asks for documentation and isn't code, so it has none.
    ///
    /// A property TypeScript doesn't know (2339) on an object that exists at runtime is checked
    /// there (`ReflectionCompletionEngine.hasMember(_:of:)`), since methods may be attached at
    /// runtime: no diagnostic when the object has it, an error when it doesn't. Only for a chain
    /// of names (`win.fooBar`): an object from a call would have to be created by running code,
    /// so `hs.application.frontmost().fooBar` stays a warning.
    func diagnostics(in text: String) async -> [TypeScriptDiagnostic] {
        guard JSEngine.helpIdentifier(in: text) == nil else { return [] }
        await syncSession()
        let issues = await TypeScriptLanguageService.shared.diagnostics(in: text, includingUnknownNames: knowsRuntimeGlobals)
        return issues.compactMap { issue in
            guard issue.code == 2339, !issue.isCertain, let receiver = issue.receiver else { return issue }
            let name = (text as NSString).substring(with: NSRange(location: issue.location, length: issue.length))
            switch ReflectionCompletionEngine.shared.hasMember(name, of: receiver) {
            case true?:
                return nil
            case false?:
                var missing = issue
                missing.isCertain = true
                return missing
            case nil:
                return issue
            }
        }
    }

    /// Declares globals that exist only at runtime (`var cahKey = hs.hotkey.bind(…)` in the
    /// config), so their members are completed with types and docs. Only resent on a change,
    /// since a changed file makes TypeScript rebuild its program.
    func setRuntimeGlobals(_ globals: [TypeScriptRuntimeGlobal]) async {
        knowsRuntimeGlobals = true
        guard globals != runtimeGlobals else { return }
        runtimeGlobals = globals
        await TypeScriptLanguageService.shared.setRuntimeGlobals(globals)
    }

    /// Hands the language service the current Console session, if it changed.
    private func syncSession() async {
        let session = ConsoleSession.shared
        guard session.version != sessionVersion else { return }
        sessionVersion = session.version
        await TypeScriptLanguageService.shared.setSession(session.source)
    }

    /// For a bare name (no dot): the user's own Console variables and constants first, then
    /// namespaces (`hs`), then everything else — JavaScript built-ins such as `WeakMap` and
    /// keywords such as `while` — each group in TypeScript's order.
    private static func prioritizedGlobals(_ entries: [TypeScriptCompletionEntry], declared: Set<String>) -> [TypeScriptCompletionEntry] {
        let own = entries.filter { declared.contains($0.name) }
        let namespaces = entries.filter { !declared.contains($0.name) && $0.kind == "module" }
        let rest = entries.filter { !declared.contains($0.name) && $0.kind != "module" }
        return own + namespaces + rest
    }

    /// Fallback for entries without a type from the checker pass: the type from TypeScript's
    /// signature, the return type of a function
    /// (`(method) HSApplication.activate(allWindows?: boolean): void` → `void`), otherwise the
    /// type after the name (`(property) HSApplication.allWindows: HSWindow[]` → `HSWindow[]`).
    /// `nil` when the signature has no type (modules, keywords).
    private static func type(for entry: TypeScriptCompletionEntry) -> String? {
        guard var signature = entry.signature else { return nil }
        // Overloaded functions end in " (+1 overload)".
        if let overloads = signature.range(of: #" \(\+\d+ overloads?\)$"#, options: .regularExpression) {
            signature.removeSubrange(overloads)
        }
        let separator = entry.parameters != nil
            ? signature.range(of: "): ", options: .backwards)
            : signature.range(of: ": ")
        guard let separator else { return nil }
        let type = signature[separator.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return type.isEmpty ? nil : type
    }

    /// Functions and methods as `name(p1, p2)`, like the api.json engine, so the inputs can
    /// select the first parameter after inserting.
    private static func completion(for entry: TypeScriptCompletionEntry) -> String {
        guard let parameters = entry.parameters else { return entry.name }
        return "\(entry.name)(\(parameters.joined(separator: ", ")))"
    }
}
