//
//  ConsoleSession.swift
//  Hammerspoon 2
//

import Foundation

/// The code evaluated without errors in the Console and in `hs2` sessions (via `hs.ipc`) since the
/// JS context was created, so the engines know variables from earlier lines (`const win = …`,
/// then `w` → `win`). One session for all of them, since their code runs in the same JS context.
///
/// - The TypeScript engine gets the code as a file next to the input, so it also knows their
///   types (`win.` → the members of `HSWindow`).
/// - The api.json + reflection engine gets the declared names: top-level `const`, `let` and
///   `class` don't live on `globalThis`, so reflection can't list them.
///
/// Emptied when the JS context is recreated (reload), since its variables are gone then.
final class ConsoleSession {
    static let shared = ConsoleSession()

    /// Bumped on every change, so engines can tell whether they have the current code. Also
    /// checks for a new JS context first: the engines read this before `source`, so after a
    /// reload they otherwise kept the old Console lines.
    var version: Int {
        resetIfContextChanged()
        return storedVersion
    }
    private var storedVersion = 0

    private var entries: [String] = []
    private var contextID: UUID?
    private let maxEntries = 200

    private init() {}

    /// Records `code` that was evaluated without an exception.
    func record(_ code: String) {
        resetIfContextChanged()
        guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // `?name` asks for documentation; it isn't code and would break the session for TypeScript
        guard JSEngine.helpIdentifier(in: code) == nil else { return }
        entries.append(code)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        storedVersion += 1
    }

    /// All recorded code, one entry per statement block.
    var source: String {
        resetIfContextChanged()
        return entries.joined(separator: "\n;\n")
    }

    /// Names declared by the recorded code (`const`, `let`, `var`, `class`, `function`),
    /// in order of their first declaration.
    var declaredNames: [String] {
        resetIfContextChanged()
        var names: [String] = []
        for entry in entries {
            let range = NSRange(entry.startIndex..., in: entry)
            for match in Self.declaration.matches(in: entry, range: range) {
                guard let nameRange = Range(match.range(at: 1), in: entry) else { continue }
                let name = String(entry[nameRange])
                if !names.contains(name) { names.append(name) }
            }
        }
        return names
    }

    /// A declaration at the start of a statement; destructuring is not covered.
    private static let declaration = try! NSRegularExpression(
        pattern: #"(?:^|[;{}\n])\s*(?:export\s+)?(?:const|let|var|class|(?:async\s+)?function\*?)\s+([A-Za-z_$][A-Za-z0-9_$]*)"#
    )

    private func resetIfContextChanged() {
        let current = JSEngine.shared.id
        guard contextID != current else { return }
        contextID = current
        if !entries.isEmpty {
            entries = []
            storedVersion += 1
        }
    }
}
