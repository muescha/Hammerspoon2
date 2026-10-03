//
//  ConsoleCompletionResult.swift
//  Hammerspoon 2
//

import Foundation

/// What a completion engine returns: the text around the completed expression and the candidates.
/// Part of the layer between inputs and engines (see `ConsoleCompletionProviding`).
struct ConsoleCompletionResult {
    struct Candidate {
        /// Bare name, used for stem filtering and LCP computation.
        let name: String
        /// What gets inserted into the input field.
        let completion: String
    }

    /// Text that precedes the expression being completed (e.g. `"var x = "`).
    /// Must be prepended when writing back to the input field.
    let inputPrefix: String
    /// The object expression plus a trailing dot (e.g. `"hs.screen."`).
    let prefix: String
    let stem: String
    let candidates: [Candidate]

    var isUnique: Bool { candidates.count == 1 }

    /// Longest common prefix across all candidate *names* (always ≥ stem).
    var longestCommonPrefix: String {
        guard let first = candidates.first else { return stem }
        var lcp = first.name
        for c in candidates.dropFirst() {
            while !c.name.hasPrefix(lcp) { lcp = String(lcp.dropLast()) }
            if lcp.isEmpty { break }
        }
        return lcp
    }

    /// Space-separated list of completions, suitable for printing to the console.
    var displayString: String {
        candidates.map(\.completion).joined(separator: "  ")
    }
}

extension ConsoleCompletionResult {
    /// Everything before the completed name: the text before the expression plus the object
    /// expression (e.g. `"var x = hs.screen."`).
    var base: String { inputPrefix + prefix }

    /// The full text before the cursor once `candidate` is inserted.
    func replacement(for candidate: Candidate) -> String {
        base + candidate.completion
    }

    /// The range to select after inserting a completion that starts at UTF-16 `offset` in `text`:
    /// the first parameter of a call, so the user can type its value right away; otherwise an
    /// empty range at the end of `text`.
    static func firstParameterRange(in text: NSString, from offset: Int) -> NSRange {
        let end = NSRange(location: text.length, length: 0)
        guard offset <= text.length else { return end }
        let open = text.range(of: "(", range: NSRange(location: offset, length: text.length - offset))
        guard open.location != NSNotFound else { return end }
        let paramStart = open.location + 1
        guard paramStart < text.length, text.character(at: paramStart) != UInt16(UInt8(ascii: ")")) else { return end }
        let separators = CharacterSet(charactersIn: ",)")
        let close = text.rangeOfCharacter(from: separators, range: NSRange(location: paramStart, length: text.length - paramStart))
        let paramEnd = close.location == NSNotFound ? text.length : close.location
        return NSRange(location: paramStart, length: paramEnd - paramStart)
    }
}
