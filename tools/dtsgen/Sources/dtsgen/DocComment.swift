import Foundation

/// The `///` documentation conventions used throughout the Swift sources.
///
/// These rules are ported one-to-one from the former regex extractor
/// (scripts/extract-docs.js) so that the generated declarations stay
/// comparable (success criterion K1, _wip/docs-migration/api-diff.js). Only the *structure* now comes from the
/// syntax tree; the prose conventions inside the comments are unchanged.
struct DocComment {
    /// Comment lines with `///` and one following whitespace character removed.
    let lines: [String]

    init(lines: [String]) {
        self.lines = lines
    }

    var isEmpty: Bool { lines.allSatisfy { $0.trimmed.isEmpty } }

    /// `SKIP_DOCS` on a line of its own excludes a declaration from the docs.
    var skipDocs: Bool { lines.contains { $0.trimmed == "SKIP_DOCS" } }

    /// `VARIADIC(name: type)` documents a method that is variadic in JavaScript
    /// although its JSExport signature can only declare one parameter.
    var variadic: (name: String, type: String)? {
        for line in lines {
            let t = line.trimmed
            guard t.hasPrefix("VARIADIC("), t.hasSuffix(")") else { continue }
            let inner = t.dropFirst("VARIADIC(".count).dropLast()
            guard let colon = inner.firstIndex(of: ":") else { continue }
            let name = inner[..<colon].trimmingCharacters(in: .whitespaces)
            let type = inner[inner.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }) {
                return (name, type)
            }
        }
        return nil
    }

    /// The comment without `VARIADIC(...)` lines.
    var withoutVariadicMarker: DocComment {
        DocComment(lines: lines.filter { !$0.trimmed.hasPrefix("VARIADIC(") })
    }

    /// The prose description: everything before `- Returns:`/`- Example:`,
    /// without parameter lists, notes and other `- ` bullets.
    var description: String {
        var result: [String] = []
        var inParamsList = false
        var inCodeBlock = false
        for line in lines {
            let t = line.trimmed
            if t.hasPrefix("```") {
                inCodeBlock.toggle()
                result.append(line)
                continue
            }
            if inCodeBlock {
                result.append(line)
                continue
            }
            if t.hasPrefix("- Parameters:") || t.hasPrefix("Parameters:") {
                inParamsList = true
                continue
            }
            if t.hasPrefix("- Returns:") || t.hasPrefix("Returns:")
                || ["- Example:", "- Example", "Example:", "Example"].contains(t) {
                break
            }
            if inParamsList, t.matches(#"^-\s+\w+:"#) { continue }
            if inParamsList, !t.hasPrefix("-") { inParamsList = false }
            if t.hasPrefix("- Note:") || t.hasPrefix("Note:") { continue }
            if !t.hasPrefix("-"), !t.isEmpty, !t.hasSuffix(":") {
                result.append(t)
            }
        }
        return result.joined(separator: "\n")
    }

    struct ParamDoc {
        var description: String
        var optional: Bool
        var tsType: String?
    }

    /// `- Parameter name: …` and `- Parameters:` lists. A `?` after the name
    /// marks the parameter optional; a leading `{Type}` overrides its type.
    var parameters: [String: ParamDoc] {
        var result: [String: ParamDoc] = [:]
        var inParams = false
        for line in lines {
            let t = line.trimmed
            if ["- Parameters:", "- Parameters", "Parameters:", "Parameters"].contains(t) {
                inParams = true
                continue
            }
            if let m = t.firstMatch(#"^-?\s*Parameter\s+(\w+)(\?)?\s*:\s*(.+)$"#) {
                let (desc, tsType) = Self.splitTypeAnnotation(m[3]!)
                result[m[1]!] = ParamDoc(description: desc, optional: m[2] != nil, tsType: tsType)
                continue
            }
            if inParams {
                if let m = t.firstMatch(#"^-\s+(\w+)(\?)?\s*:\s*(.+)$"#) {
                    let (desc, tsType) = Self.splitTypeAnnotation(m[3]!)
                    result[m[1]!] = ParamDoc(description: desc, optional: m[2] != nil, tsType: tsType)
                    continue
                }
                if (t.hasPrefix("- ") && !t.matches(#"^-\s+\w+\s*:"#))
                    || t.hasPrefix("Returns:") || t.hasPrefix("- Returns:") {
                    inParams = false
                }
            }
        }
        return result
    }

    struct ReturnsDoc {
        var description: String
        /// `{Promise<T>}`: the element type of a returned JSPromise.
        var promiseType: String?
        /// Any other `{T}`: replaces the Swift-derived return type.
        var typeOverride: String?
    }

    /// The first `- Returns:` line.
    var returns: ReturnsDoc? {
        for line in lines {
            guard let m = line.trimmed.firstMatch(#"^-?\s*Returns?\s*:\s*(?:\{([^}]+)\}\s+)?(.*)$"#) else { continue }
            var doc = ReturnsDoc(description: m[2]!.trimmed, promiseType: nil, typeOverride: nil)
            if let annotation = m[1] {
                if let p = annotation.firstMatch(#"^Promise<(.+)>$"#) {
                    doc.promiseType = p[1]
                } else {
                    doc.typeOverride = annotation
                }
            }
            return doc
        }
        return nil
    }

    /// `- Note:` lines.
    var notes: [String] {
        lines.compactMap { $0.trimmed.firstMatch(#"^-\s*Note:\s*(.+)$"#)?[1]?.trimmed }
    }

    struct Example {
        var lang: String
        var code: String
    }

    /// Fenced code blocks following `- Example:`.
    var examples: [Example] {
        var result: [Example] = []
        var inExample = false
        var inFence = false
        var lang = "js"
        var code: [String] = []
        for line in lines {
            let t = line.trimmed
            if !inExample {
                if ["- Example:", "- Example", "Example:", "Example"].contains(t) { inExample = true }
                continue
            }
            if !inFence, t.hasPrefix("```") {
                inFence = true
                let l = t.dropFirst(3).trimmingCharacters(in: .whitespaces)
                lang = l.isEmpty ? "js" : l
                code = []
                continue
            }
            if inFence {
                if t == "```" {
                    result.append(Example(lang: lang, code: code.joined(separator: "\n")))
                    inFence = false
                } else {
                    code.append(line)
                }
            }
        }
        return result
    }

    /// A first line starting with `{Type}` overrides a property's type.
    func splittingLeadingTypeAnnotation() -> (DocComment, String?) {
        guard let first = lines.first else { return (self, nil) }
        let (desc, tsType) = Self.splitTypeAnnotation(first)
        guard let tsType else { return (self, nil) }
        return (DocComment(lines: [desc] + lines.dropFirst()), tsType)
    }

    /// Splits `"{(path: string) => void} Called when done"` into the
    /// description and the braced TypeScript type (brace depth aware).
    static func splitTypeAnnotation(_ raw: String) -> (description: String, tsType: String?) {
        let t = raw.trimmed
        guard t.hasPrefix("{") else { return (t, nil) }
        var depth = 0
        for (i, ch) in t.enumerated() {
            if ch == "{" { depth += 1 }
            if ch == "}" {
                depth -= 1
                if depth == 0 {
                    let typeEnd = t.index(t.startIndex, offsetBy: i)
                    let tsType = String(t[t.index(after: t.startIndex)..<typeEnd]).trimmed
                    let desc = String(t[t.index(after: typeEnd)...]).trimmed
                    return (desc, tsType)
                }
            }
        }
        return (t, nil)
    }

    /// Collects the `///` lines directly above `offset` in `source`, walking
    /// backwards over blank lines and `//` comments, exactly like the regex
    /// extractor did. With `skipAttributes`, lines starting with `@` are
    /// skipped too (attributes between a doc comment and its declaration).
    static func collect(above offset: Int, in source: [UInt8], skipAttributes: Bool) -> DocComment {
        let before = String(decoding: source[..<offset], as: UTF8.self)
        var collected: [String] = []
        for line in before.split(separator: "\n", omittingEmptySubsequences: false).reversed() {
            let t = line.trimmed
            if t.hasPrefix("///") {
                collected.insert(stripMarker(String(line)), at: 0)
            } else if skipAttributes, t.hasPrefix("@") {
                continue
            } else if !t.isEmpty, !t.hasPrefix("//") {
                break
            }
        }
        return DocComment(lines: collected)
    }

    /// Removes leading whitespace, `///`, and exactly one whitespace character.
    static func stripMarker(_ line: String) -> String {
        var s = Substring(line)
        while let c = s.first, c == " " || c == "\t" { s = s.dropFirst() }
        guard s.hasPrefix("///") else { return String(s) }
        s = s.dropFirst(3)
        if let c = s.first, c.isWhitespace, c != "\n" { s = s.dropFirst() }
        return String(s)
    }
}

extension StringProtocol {
    var trimmed: String { trimmingCharacters(in: .whitespaces) }

    func matches(_ pattern: String) -> Bool {
        String(self).range(of: pattern, options: .regularExpression) != nil
    }

    /// Capture groups of the first match (index 0 = whole match); nil for groups that didn't participate.
    func firstMatch(_ pattern: String) -> [String?]? {
        let s = String(self)
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            guard r.location != NSNotFound, let range = Range(r, in: s) else { return nil }
            return String(s[range])
        }
    }
}
