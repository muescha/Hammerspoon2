//
//  HSDocsLookup.swift
//  Hammerspoon 2
//

import Foundation

/// The documentation of a name such as `hs.camera.all`, from the TypeScript language service
/// with the bundled `hammerspoon.d.ts`: the same signature and doc comment the Console's doc
/// panel shows.
///
/// A lookup is a completion at the name's last dot (`hs.camera.` with the stem `all`), keeping
/// the entry with exactly that name. Members of a class (`HSCamera.name`) are found through a
/// value of that type before its static members. The first lookup can take about a second while TypeScript builds its
/// program, unless the Console already prewarmed it.
@_documentation(visibility: private)
enum HSDocsLookup {
    struct Documentation: Sendable {
        /// The name as looked up, e.g. `hs.camera.all`.
        let name: String
        /// The declaration, e.g. `hs.camera.all(): HSCamera[]`; `nil` for a namespace.
        let signature: String?
        /// The doc comment as Markdown, with parameters, return value and examples.
        let body: String

        /// The whole documentation as Markdown, as `hs.docs.get()` returns it.
        var markdown: String {
            let title = signature.map { "`\($0)`" } ?? name
            return body.isEmpty ? "# \(title)" : "# \(title)\n\n\(body)"
        }
    }

    enum Outcome: Sendable {
        case found(Documentation)
        /// Nothing is declared with that name.
        case notFound(name: String)
        /// The TypeScript language service couldn't be loaded.
        case unavailable
    }

    /// The name as it is looked up: without spaces, a call (`(`, `()` or `("hello")`) or a trailing
    /// `.`; empty means `hs`.
    nonisolated static func normalized(_ identifier: String) -> String {
        let call = identifier.firstIndex(of: "(") ?? identifier.endIndex
        var name = identifier[..<call].trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasSuffix(".") { name.removeLast() }
        return name.isEmpty ? "hs" : name
    }

    static func documentation(for identifier: String) async -> Outcome {
        let name = normalized(identifier)
        let service = TypeScriptLanguageService.shared
        let dot = name.lastIndex(of: ".")
        let base = dot.map { String(name[...$0]) } ?? ""
        let stem = dot.map { String(name[name.index(after: $0)...]) } ?? name

        // `HSCamera.name`: an instance member, which `HSCamera.` (the class itself) doesn't offer;
        // it would find the class's own `Function.name`. So for a class, a value of that type comes
        // first, through a JSDoc cast in the plain JavaScript TypeScript analyses, then its statics.
        var entry: TypeScriptCompletionEntry?
        if let first = name.first, first.isUppercase, let typeEnd = name.firstIndex(of: ".") {
            let type = name[..<typeEnd]
            let member = name[name.index(after: typeEnd)...]
            let castBase = "/** @type {\(type)} */ (null)."
            entry = await service.completions(for: castBase + member, stem: stem)?.first { $0.name == stem }
        }
        if entry == nil {
            guard let entries = await service.completions(for: base + stem, stem: stem) else { return .unavailable }
            entry = entries.first { $0.name == stem }
        }
        guard let entry else { return .notFound(name: name) }

        if entry.kind == "module" {
            let members = await service.completions(for: name + ".", stem: "") ?? []
            return .found(Documentation(name: name, signature: nil,
                                        body: join(entry.documentation, membersMarkdown(members))))
        }
        return .found(Documentation(name: name, signature: entry.signature ?? name, body: entry.documentation ?? ""))
    }

    /// `**Members:** `all()`, `on()`, …`: a namespace's doc comment doesn't list them.
    private static func membersMarkdown(_ members: [TypeScriptCompletionEntry]) -> String? {
        guard !members.isEmpty else { return nil }
        let functionKinds: Set<String> = ["function", "method"]
        let names: [String] = members.sorted { $0.name < $1.name }.map { member in
            let parentheses = functionKinds.contains(member.kind) ? "()" : ""
            return "`\(member.name)\(parentheses)`"
        }
        return "**Members:** \(names.joined(separator: ", "))"
    }

    private static func join(_ parts: String?...) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
