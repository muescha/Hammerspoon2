//
//  TypeScriptLanguageService.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

/// One completion from the TypeScript language service.
nonisolated struct TypeScriptCompletionEntry: Sendable {
    let name: String
    /// TypeScript's `ScriptElementKind`, e.g. `method`, `property`, `module`, `const`.
    let kind: String
    /// Parameter names for functions and methods, `nil` for everything else.
    let parameters: [String]?
    /// The declaration as TypeScript shows it, e.g. `(method) HSApplication.activate(): void`.
    let signature: String?
    /// The doc comment from `hammerspoon.d.ts` or the ES library, if any.
    let documentation: String?
}

/// The TypeScript language service (`typescript.js`, TS 6.0) running in its own `JSContext`,
/// with the bundled `hammerspoon.d.ts` and the ES standard library declarations.
///
/// An actor, so the service never runs on the main thread: loading `typescript.js` takes about
/// 130 ms and the first completion about 650 ms while TypeScript builds its program; after that a
/// completion takes 3–15 ms. Signatures and docs cost about 1 ms per entry, so they are only
/// fetched for the first entries (and for functions, which need their parameter names). The context is separate from the user's JS runtime and never
/// evaluates user code; it only analyses the text it is given.
///
/// The compiler and libraries are copied into the bundle's `TypeScript/` folder by
/// `scripts/generate-docs-if-needed.sh`. Without them the service offers no completions.
actor TypeScriptLanguageService {
    static let shared = TypeScriptLanguageService()

    private var context: JSContext?
    private var completeFunction: JSValue?
    private var didTryLoading = false

    /// Loads the compiler and builds the program once, so the first real request is fast.
    func prewarm() {
        _ = completions(for: "", stem: "")
    }

    /// Replaces the code from earlier Console lines (`session.js`), whose declarations the
    /// completed text can use: both files are scripts, so they share the global scope.
    func setSession(_ source: String) {
        guard loadIfNeeded() != nil else { return }
        context?.objectForKeyedSubscript("__hsSetFile").call(withArguments: ["session.js", source])
    }

    /// Completions at the end of `text` whose names start with `stem` (case-insensitive),
    /// in TypeScript's order. `nil` when the service isn't available.
    func completions(for text: String, stem: String) -> [TypeScriptCompletionEntry]? {
        guard let completeFunction = loadIfNeeded(),
              let result = completeFunction.call(withArguments: [text, stem]),
              !result.isUndefined, !result.isNull,
              let entries = result.toArray() as? [[String: Any]] else { return nil }
        return entries.compactMap { entry in
            guard let name = entry["name"] as? String, let kind = entry["kind"] as? String else { return nil }
            return TypeScriptCompletionEntry(
                name: name,
                kind: kind,
                parameters: entry["parameters"] as? [String],
                signature: (entry["signature"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                documentation: (entry["documentation"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            )
        }
    }

    // MARK: - Loading

    private func loadIfNeeded() -> JSValue? {
        if let completeFunction { return completeFunction }
        guard !didTryLoading else { return nil }
        didTryLoading = true

        guard let compilerURL = Bundle.main.url(forResource: "typescript", withExtension: "js", subdirectory: "TypeScript"),
              let declarationsURL = Bundle.main.url(forResource: "hammerspoon", withExtension: "d.ts") else {
            log(warning: "Console: TypeScript language service not bundled; no TypeScript completions")
            return nil
        }
        do {
            let context = JSContext()!
            context.name = "Console TypeScript language service"
            context.exceptionHandler = { _, exception in
                let message = exception?.toString() ?? "unknown error"
                Task { @MainActor in AKError("Console: TypeScript language service: \(message)") }
            }
            // typescript.js is a CommonJS module.
            context.evaluateScript("var module = { exports: {} }; var exports = module.exports;")
            context.evaluateScript(try String(contentsOf: compilerURL, encoding: .utf8), withSourceURL: compilerURL)
            context.evaluateScript("var ts = module.exports;")
            context.evaluateScript(Self.hostScript)

            let setFile = context.objectForKeyedSubscript("__hsSetFile")!
            let libraryFolder = compilerURL.deletingLastPathComponent()
            for name in try FileManager.default.contentsOfDirectory(atPath: libraryFolder.path) where name.hasPrefix("lib.") {
                setFile.call(withArguments: [name, try String(contentsOf: libraryFolder.appendingPathComponent(name), encoding: .utf8)])
            }
            setFile.call(withArguments: ["hammerspoon.d.ts", try String(contentsOf: declarationsURL, encoding: .utf8)])

            self.context = context
            completeFunction = context.objectForKeyedSubscript("__hsComplete")
            return completeFunction
        } catch {
            log(error: "Console: could not load the TypeScript language service: \(error)")
            return nil
        }
    }

    /// The AK log functions are MainActor-isolated.
    private nonisolated func log(warning message: String) {
        Task { @MainActor in AKWarning(message) }
    }

    private nonisolated func log(error message: String) {
        Task { @MainActor in AKError(message) }
    }

    /// An in-memory `LanguageServiceHost` over the library files, `hammerspoon.d.ts`,
    /// `session.js` (earlier Console lines) and `console.js` holding the text being completed.
    private static let hostScript = #"""
    var __hsFiles = {};
    var __hsVersions = {};
    function __hsSetFile(name, text) {
        __hsFiles[name] = text;
        __hsVersions[name] = (__hsVersions[name] || 0) + 1;
    }
    var __hsHost = {
        getScriptFileNames: function () {
            return Object.keys(__hsFiles).filter(function (name) { return name.indexOf("lib.") !== 0; });
        },
        getScriptVersion: function (name) { return String(__hsVersions[name] || 0); },
        getScriptSnapshot: function (name) {
            var text = __hsFiles[name];
            return text === undefined ? undefined : ts.ScriptSnapshot.fromString(text);
        },
        getCurrentDirectory: function () { return "/"; },
        getCompilationSettings: function () {
            return { target: ts.ScriptTarget.ES2022, lib: ["lib.es2022.d.ts"], allowJs: true, checkJs: false, noEmit: true, types: [] };
        },
        getDefaultLibFileName: function () { return "lib.es2022.d.ts"; },
        fileExists: function (name) { return __hsFiles[name] !== undefined; },
        readFile: function (name) { return __hsFiles[name]; }
    };
    var __hsService = null;
    var __hsFunctionKinds = { "method": true, "function": true, "local function": true, "constructor": true };
    var __hsDetailLimit = 30;

    function __hsComplete(text, stem) {
        __hsSetFile("console.js", text);
        if (!__hsService) {
            __hsService = ts.createLanguageService(__hsHost, ts.createDocumentRegistry());
        }
        var completions = __hsService.getCompletionsAtPosition("console.js", text.length, {});
        if (!completions) { return []; }
        var lowerStem = stem.toLowerCase();
        return completions.entries
            // "warning" entries are just names seen in the file, offered when the type is unknown.
            .filter(function (e) { return e.kind !== "warning" && e.name.toLowerCase().indexOf(lowerStem) === 0; })
            .sort(function (a, b) { return a.sortText < b.sortText ? -1 : a.sortText > b.sortText ? 1 : (a.name < b.name ? -1 : 1); })
            .slice(0, 200)
            .map(function (e, index) {
                // Details (signature, docs, parameters) cost about 1 ms per entry: 160 globals took
                // 160 ms. Fetch them for the first entries — what the list shows and a little
                // scrolling — and for functions, whose parameter names the completion inserts.
                var needsDetails = index < __hsDetailLimit || __hsFunctionKinds[e.kind];
                var details = needsDetails
                    ? __hsService.getCompletionEntryDetails("console.js", text.length, e.name, {}, e.source, {}, e.data)
                    : null;
                var displayParts = details && details.displayParts || [];
                var parameters = null;
                if (__hsFunctionKinds[e.kind]) {
                    parameters = displayParts
                        .filter(function (part) { return part.kind === "parameterName"; })
                        .map(function (part) { return part.text; });
                }
                return {
                    name: e.name,
                    kind: e.kind,
                    parameters: parameters,
                    signature: ts.displayPartsToString(displayParts),
                    documentation: ts.displayPartsToString(details && details.documentation || [])
                };
            });
    }
    """#
}
