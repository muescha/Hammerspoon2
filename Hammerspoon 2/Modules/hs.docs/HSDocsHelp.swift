//
//  HSDocsHelp.swift
//  Hammerspoon 2
//

import Foundation

/// Writes documentation into the log, for `hs.docs.help()` and `?name` in the Console and `hs2`.
///
/// The log entry has the level `help`, above every other level, so every filter shows it, and
/// like every log entry it reaches the Console, every `hs2` session and the log file. Its
/// Markdown is turned into plain text plus colors (`HammerspoonCodeSpan`) once, here: the
/// Console and `hs2` show those like any highlighted log line, without knowing Markdown.
@_documentation(visibility: private)
@MainActor
enum HSDocsHelp {
    /// Looks up `identifier` and logs its documentation, or why there is none.
    /// - Parameters:
    ///   - origin: The `hs2` session that asked, as for its Input line; `nil` for everyone else
    ///   - echoesToOrigin: Whether that session gets the entry back through the log
    /// - Returns: The documentation without colors after a blank line, for a caller that doesn't see the log
    @discardableResult
    static func log(_ identifier: String, origin: ObjectIdentifier? = nil, echoesToOrigin: Bool = true) async -> String {
        let (text, spans) = switch await HSDocsLookup.documentation(for: identifier) {
        case .found(let documentation):
            rendered(documentation)
        case .notFound(let name):
            HSDocsText.rendered(markdown: "No documentation for `\(name)`")
        case .unavailable:
            HSDocsText.rendered(markdown: "Documentation is not available: the TypeScript language service could not be loaded")
        }
        // In the log the documentation starts below the time and level after a blank line, and a
        // blank line follows it. A caller without the log gets the blank line above it too, which
        // separates one `?name` reply from the one before it.
        let shifted = spans.map { HammerspoonCodeSpan(location: $0.location + 2, length: $0.length, color: $0.color) }
        HammerspoonLog.shared.log(.help, "\n\n" + text + "\n", origin: origin, echoesToOrigin: echoesToOrigin,
                                  highlights: shifted)
        return "\n" + text
    }

    /// A heading `Documentation: hs.camera.all`, then the declaration highlighted like code (not
    /// for a namespace, whose name the heading already shows), then the doc comment, each after a
    /// blank line.
    static func rendered(_ documentation: HSDocsLookup.Documentation) -> (text: String, spans: [HammerspoonCodeSpan]) {
        var text = HSDocsText()
        text.append("Documentation: \(documentation.name)", color: .heading)
        if let signature = documentation.signature {
            text.append("\n\n")
            text.appendCode(signature)
        }
        if !documentation.body.isEmpty {
            text.append("\n\n")
            text.appendMarkdown(documentation.body)
        }
        return (text.string, text.spans)
    }
}

/// Plain text with colors, built from Markdown: what a doc comment looks like in the log.
///
/// Headings and **bold** become `heading` (bold), `code` and ``symbols`` the type color, links
/// their text. Code blocks lose their fences and are indented by four spaces, with syntax colors.
/// A blank line comes before every heading and before and after every code block. A paragraph is
/// one line (`DocMarkdown.joiningSoftBreaks`); hs2 wraps it to the terminal's width.
@_documentation(visibility: private)
@MainActor
struct HSDocsText {
    private(set) var string = ""
    private(set) var spans: [HammerspoonCodeSpan] = []
    /// `string`'s length in UTF-16 code units, the unit of the spans.
    private var length = 0

    static func rendered(markdown: String) -> (text: String, spans: [HammerspoonCodeSpan]) {
        var text = HSDocsText()
        text.appendMarkdown(markdown)
        return (text.string, text.spans)
    }

    mutating func append(_ part: String, color: HammerspoonCodeColor? = nil) {
        let partLength = part.utf16.count
        if let color, partLength > 0 {
            spans.append(HammerspoonCodeSpan(location: length, length: partLength, color: color))
        }
        string += part
        length += partLength
    }

    /// `code` with JavaScript syntax colors.
    mutating func appendCode(_ code: String) {
        let start = length
        append(code)
        spans += ConsoleSignatureHighlighter.codeSpans(code).map {
            HammerspoonCodeSpan(location: start + $0.location, length: $0.length, color: $0.color)
        }
    }

    mutating func appendMarkdown(_ markdown: String) {
        var isInCode = false
        var isFirstLine = true
        // Set at a code block's fences: like a heading, the next line gets a blank line before it,
        // unless there already is one
        var separatesNext = false
        for line in DocMarkdown.joiningSoftBreaks(markdown).components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                isInCode.toggle()
                separatesNext = true
                continue
            }
            let hashes = trimmed.prefix { $0 == "#" }.count
            let isHeading = !isInCode && (1...6).contains(hashes) && trimmed.dropFirst(hashes).first == " "
            if !isFirstLine { append("\n") }
            isFirstLine = false
            if (separatesNext || isHeading), !trimmed.isEmpty, !string.isEmpty, !string.hasSuffix("\n\n") {
                append("\n")
            }
            separatesNext = false
            if isInCode {
                append("    ")
                appendCode(line)
                continue
            }
            if isHeading {
                append(String(trimmed.dropFirst(hashes + 1)), color: .heading)
                continue
            }
            appendInline(line)
        }
    }

    /// ``symbol`` (DocC), `code`, **bold** and [text](url) within one line.
    private mutating func appendInline(_ line: String) {
        var rest = Substring(line)
        let pattern = #/``(.+?)``|`([^`]+)`|\*\*(.+?)\*\*|\[([^\]]+)\]\([^)]*\)/#
        while let match = rest.firstMatch(of: pattern) {
            append(String(rest[..<match.range.lowerBound]))
            if let symbol = match.1 ?? match.2 {
                append(String(symbol), color: .type)
            } else if let bold = match.3 {
                append(String(bold), color: .heading)
            } else if let text = match.4 {
                append(String(text))
            }
            rest = rest[match.range.upperBound...]
        }
        append(String(rest))
    }
}
