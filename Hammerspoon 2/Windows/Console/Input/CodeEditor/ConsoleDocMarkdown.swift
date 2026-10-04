//
//  ConsoleDocMarkdown.swift
//  Hammerspoon 2
//

import AppKit

/// Renders the Markdown in doc comments for `ConsoleCodeDocPanel`: code blocks (highlighted as
/// JavaScript, without the fences), `##` headings, `code` and ``symbol`` spans, **bold**, and
/// links (just their text). Anything else stays plain text.
@_documentation(visibility: private)
enum ConsoleDocMarkdown {
    static func rendered(_ markdown: String, fontSize: CGFloat) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var codeLines: [String]?

        func appendLine(_ line: NSAttributedString, paragraphSpacingBefore: CGFloat = 0) {
            if result.length > 0 {
                result.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: fontSize)]))
            }
            let start = result.length
            result.append(line)
            if paragraphSpacingBefore > 0 {
                let style = NSMutableParagraphStyle()
                style.paragraphSpacingBefore = paragraphSpacingBefore
                result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: start, length: result.length - start))
            }
        }

        for line in markdown.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = codeLines {
                    let code = NSMutableAttributedString(attributedString: ConsoleSignatureHighlighter.highlightedCode(lines.joined(separator: "\n"), fontSize: fontSize))
                    let style = NSMutableParagraphStyle()
                    style.headIndent = 8
                    style.firstLineHeadIndent = 8
                    style.paragraphSpacingBefore = 2
                    code.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: code.length))
                    appendLine(code)
                    codeLines = nil
                } else {
                    codeLines = []
                }
                continue
            }
            if codeLines != nil {
                codeLines?.append(line)
                continue
            }
            let hashes = trimmed.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).first == " " {
                let text = inline(String(trimmed.dropFirst(hashes + 1)), fontSize: fontSize)
                text.addAttribute(.font, value: NSFont.systemFont(ofSize: fontSize, weight: .semibold), range: NSRange(location: 0, length: text.length))
                appendLine(text, paragraphSpacingBefore: 6)
                continue
            }
            appendLine(inline(line, fontSize: fontSize))
        }
        // An unclosed code block still shows as code.
        if let lines = codeLines, !lines.isEmpty {
            appendLine(ConsoleSignatureHighlighter.highlightedCode(lines.joined(separator: "\n"), fontSize: fontSize))
        }
        return result
    }

    /// ``symbol`` (DocC), `code`, **bold** and [text](url) within one line.
    private static func inline(_ line: String, fontSize: CGFloat) -> NSMutableAttributedString {
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor.labelColor]
        let code: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular), .foregroundColor: NSColor.consoleType]
        let bold: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: fontSize, weight: .semibold), .foregroundColor: NSColor.labelColor]

        let result = NSMutableAttributedString()
        var rest = Substring(line)
        let pattern = #/``(.+?)``|`([^`]+)`|\*\*(.+?)\*\*|\[([^\]]+)\]\([^)]*\)/#
        while let match = rest.firstMatch(of: pattern) {
            result.append(NSAttributedString(string: String(rest[..<match.range.lowerBound]), attributes: plain))
            if let symbol = match.1 ?? match.2 {
                result.append(NSAttributedString(string: String(symbol), attributes: code))
            } else if let text = match.3 {
                result.append(NSAttributedString(string: String(text), attributes: bold))
            } else if let text = match.4 {
                result.append(NSAttributedString(string: String(text), attributes: plain))
            }
            rest = rest[match.range.upperBound...]
        }
        result.append(NSAttributedString(string: String(rest), attributes: plain))
        return result
    }
}
