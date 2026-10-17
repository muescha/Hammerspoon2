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
        /// The declaration, e.g. `(method) HSApplication.activate(allWindows?: boolean): void`,
        /// for inputs that can show it. `nil` when the engine doesn't know it.
        var signature: String? = nil
        /// The doc comment, for inputs that can show it.
        var documentation: String? = nil
        /// What the candidate is, for an icon. `nil` when the engine doesn't know it.
        var kind: ConsoleCompletionKind? = nil
        /// The value's type, or a function's return type (`HSWindow[]`, `void`).
        var type: String? = nil
        /// Marked `@deprecated`; the reason is in `documentation`.
        var isDeprecated = false
    }

    /// Text that precedes the expression being completed (e.g. `"var x = "`).
    /// Must be prepended when writing back to the input field.
    let inputPrefix: String
    /// The object expression plus a trailing dot (e.g. `"hs.screen."`).
    let prefix: String
    let stem: String
    let candidates: [Candidate]

    var isUnique: Bool { candidates.count == 1 }

    /// Longest common prefix across the candidate *names* that start with the stem (always ≥
    /// stem). Names that only contain the stem are left out: filling in their common prefix
    /// would delete what was typed.
    var longestCommonPrefix: String {
        let prefixed = candidates.filter { Self.matchTier(of: $0.name, for: stem) == 0 }
        guard let first = prefixed.first else { return stem }
        var lcp = first.name
        for c in prefixed.dropFirst() {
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

    /// How `name` matches `stem`, ignoring case: 0 starts with it, 1 contains it, 2 has its
    /// letters in this order (`fwi` → `focusedWindow`); `nil` no match.
    static func matchTier(of name: String, for stem: String) -> Int? {
        guard !stem.isEmpty else { return 0 }
        let name = name.lowercased(), stem = stem.lowercased()
        if name.hasPrefix(stem) { return 0 }
        if name.contains(stem) { return 1 }
        var rest = Substring(stem)
        for character in name where character == rest.first {
            rest = rest.dropFirst()
            if rest.isEmpty { return 2 }
        }
        return nil
    }

    /// The candidates matching `stem`: those starting with it first, then those containing it,
    /// then those with its letters in order — each group in the given order.
    static func ranked(_ candidates: [Candidate], for stem: String) -> [Candidate] {
        var tiers: [[Candidate]] = [[], [], []]
        for candidate in candidates {
            if let tier = matchTier(of: candidate.name, for: stem) { tiers[tier].append(candidate) }
        }
        return tiers.flatMap { $0 }
    }

    /// The partial identifier at the end of `text` — what a completion replaces (`"fro"` in
    /// `"hs.application.fro"`, `""` right after a dot).
    static func stem(of text: String) -> String {
        String(text.reversed().prefix(while: { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }).reversed())
    }

    /// Whether the end of `text` is in a number, where there is no name to complete: in its digits
    /// (`1 + 2`, `1.5` — a JS name can't start with a digit, and the stem `2` would offer
    /// `Float32Array` and the like, which contain it), or after the decimal point of an integer
    /// (`1.`, `1.to`, see `integerBeforeDot(in:)`). After `1.2.` or `0x1F.` the dot can only reach
    /// members, so that is not in a number.
    static func isInNumber(_ text: String) -> Bool {
        stem(of: text).first?.isNumber == true || integerBeforeDot(in: text) != nil
    }

    /// Whether completion may start by itself for `text` (the list opening while typing, `hs2`'s
    /// menu on `.` and its hints): while a name is being typed, or right after a dot — not
    /// behind `)`, a space or other punctuation, where everything would be offered (e.g. all
    /// globals after `hs.application.frontmost()`), and not in a number (see `isInNumber(_:)`;
    /// `1.` usually goes on as `1.5`). Asked for explicitly (Esc, ⌃Space, Tab), it still
    /// completes anywhere but in a number's digits; after `1.` with the number's members (see
    /// `wrappingIntegerBeforeDot(_:)`).
    static func completesByItself(_ text: String) -> Bool {
        guard !isInNumber(text) else { return false }
        return !stem(of: text).isEmpty || text.hasSuffix(".")
    }

    /// The integer whose dot the stem follows, where that dot is its decimal point (`1` in `1.`,
    /// `12` in `x = 12.to`); `nil` for any other dot (`1.2.`, `0x1F.`, `10n.`, `hs.`). Wrapped in
    /// parentheses (`(1).`), the dot reaches the number's members.
    static func integerBeforeDot(in text: String) -> String? {
        let stem = stem(of: text)
        // `1.3`: the `3` is a decimal digit, not a member name.
        guard stem.first?.isNumber != true else { return nil }
        let beforeStem = text.dropLast(stem.count)
        guard beforeStem.hasSuffix(".") else { return nil }
        let literal = String(beforeStem.dropLast().reversed()
            .prefix(while: { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" || $0 == "." })
            .reversed())
        guard literal.first?.isNumber == true, literal.allSatisfy({ $0.isNumber || $0 == "_" }) else { return nil }
        return literal
    }

    /// `text` with the integer before its decimal point wrapped (`1.to` → `(1).to`, see
    /// `integerBeforeDot(in:)`), which is what to ask an engine for that number's members;
    /// otherwise `text` itself.
    static func wrappingIntegerBeforeDot(_ text: String) -> String {
        guard let integer = integerBeforeDot(in: text) else { return text }
        let stemCount = stem(of: text).count
        return text.dropLast(stemCount + 1 + integer.count) + "(" + integer + ")." + text.suffix(stemCount)
    }

    /// This result narrowed to candidates matching `stem` (see `ranked(_:for:)`), for
    /// refiltering while the user keeps typing without asking the engine again. `nil` when `text`
    /// no longer continues this result (different base), the stem got shorter (deleting: the
    /// list would have to grow, which narrowing can't do) or nothing matches.
    func narrowed(to text: String) -> ConsoleCompletionResult? {
        let newStem = Self.stem(of: text)
        guard String(text.dropLast(newStem.count)) == base,
              newStem.lowercased().hasPrefix(stem.lowercased()) else { return nil }
        let matching = Self.ranked(candidates, for: newStem)
        guard !matching.isEmpty else { return nil }
        return ConsoleCompletionResult(inputPrefix: inputPrefix, prefix: prefix, stem: newStem, candidates: matching)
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
