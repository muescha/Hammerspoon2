//
//  ConsoleCompletionInput.swift
//  Hammerspoon 2
//

import Foundation

/// The Console input as the api.json and reflection engines see it: the partial name being
/// typed (`stem`), the expression before the last dot it is a member of (if any), and what
/// precedes that expression (`inputPrefix`, e.g. `var x = ` in `var x = hs.screen.pri`).
@_documentation(visibility: private)
struct ConsoleCompletionInput {
    enum Target {
        /// No dot: a global name (`scr`).
        case global
        /// A member of `object`: a pure property chain (`hs.screen`) or one ending in a single
        /// call without arguments (`hs.screen.primary()`, `callee` is `hs.screen.primary`).
        case member(object: String, callee: String?)
    }

    let target: Target
    let inputPrefix: String
    let stem: String

    /// `nil` when nothing can be completed: nested calls, calls with arguments, broken or
    /// partial expressions.
    init?(_ input: String) {
        guard let dotIdx = input.lastIndex(of: ".") else {
            let isIdentChar: (Character) -> Bool = { $0.isLetter || $0.isNumber || $0 == "_" }
            if let lastSep = input.lastIndex(where: { !isIdentChar($0) }) {
                inputPrefix = String(input[...lastSep])
                stem = String(input[input.index(after: lastSep)...])
            } else {
                inputPrefix = ""
                stem = input
            }
            target = .global
            return
        }

        let stem = String(input[input.index(after: dotIdx)...])

        // Extract only the expression fragment that ends at the last dot.
        // Walk backward to find the first character that cannot be part of an
        // expression chain (letter, digit, _, ., (, )) — everything after that
        // separator is the object expression. This lets completion work when the
        // input field contains a larger statement like "var x = hs.screen.pri".
        let beforeDot = String(input[input.startIndex..<dotIdx])
        let isExprChar: (Character) -> Bool = {
            $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." || $0 == "(" || $0 == ")"
        }
        let objectExpr: String
        let inputPrefix: String
        if let lastSep = beforeDot.lastIndex(where: { !isExprChar($0) }) {
            inputPrefix = String(beforeDot[...lastSep])
            objectExpr = String(beforeDot[beforeDot.index(after: lastSep)...])
        } else {
            inputPrefix = ""
            objectExpr = beforeDot
        }

        // Stem must look like a partial identifier — no brackets.
        guard !stem.contains("("), !stem.contains(")") else { return nil }
        guard !objectExpr.isEmpty else { return nil }
        // An empty member (`win.` before the last dot when typing `win..`, `.foo`, `a..b`) is a
        // syntax error. Reflection evaluates objectExpr, and JSC reports syntax errors while
        // parsing, before any try/catch in that script can catch them — so they ended up as
        // "JavaScript Exception" log lines on every keystroke.
        guard !objectExpr.hasPrefix("."), !objectExpr.hasSuffix("."), !objectExpr.contains("..") else { return nil }
        // The walk above stops at characters it doesn't know, such as a quote: in
        // `hs.camera.findByName("FaceTime HD-Kamera").na` it left just `)`. Only an expression
        // that starts with a name and has balanced parentheses can be evaluated.
        guard let first = objectExpr.first, first.isLetter || first == "_" || first == "$",
              Self.hasBalancedParentheses(objectExpr) else { return nil }

        let callee: String?
        if !objectExpr.contains("(") {
            callee = nil
        } else if objectExpr.hasSuffix("()"), !objectExpr.dropLast(2).contains("(") {
            callee = String(objectExpr.dropLast(2))
        } else {
            // Nested calls, calls with arguments, etc. — don't complete.
            return nil
        }
        self.target = .member(object: objectExpr, callee: callee)
        self.inputPrefix = inputPrefix
        self.stem = stem
    }

    private static func hasBalancedParentheses(_ expression: String) -> Bool {
        var depth = 0
        for character in expression {
            if character == "(" { depth += 1 }
            if character == ")" { depth -= 1 }
            if depth < 0 { return false }
        }
        return depth == 0
    }
}
