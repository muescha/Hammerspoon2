//
//  ConsoleDocMarkdown.swift
//  Hammerspoon 2
//

import AppKit

/// Renders the Markdown in doc comments for `ConsoleCodeDocPanel`: code blocks (highlighted as
/// JavaScript, without the fences, in a box with line numbers and a copy button), `##` headings, `code` and
/// ``symbol`` spans, **bold**, and links (just their text). Anything else stays plain text; the
/// lines of a paragraph are joined (`DocMarkdown.joiningSoftBreaks`), and the panel wraps them.
@_documentation(visibility: private)
enum ConsoleDocMarkdown {
    /// Marks a code block; the value is a `CodeBlock`. The panel's text view draws the box, the
    /// line numbers and the copy button around each marked range.
    static let codeBlockKey = NSAttributedString.Key("hsCodeBlock")

    /// What the panel needs to draw around a code block.
    final class CodeBlock: NSObject {
        /// The source as written, without line numbers, for the copy button.
        let code: String
        /// The font of the line numbers, and the width of their column left of the code.
        let numberFont: NSFont
        let gutterWidth: CGFloat

        init(code: String, numberFont: NSFont, gutterWidth: CGFloat) {
            self.code = code
            self.numberFont = numberFont
            self.gutterWidth = gutterWidth
        }
    }
    /// Room inside the box: left and right of the code, and above and below it.
    static let codeBlockPadding = NSSize(width: 10, height: 6)
    /// Kept free right of the first line for the buttons, stacked at the box's top right.
    static let copyButtonWidth: CGFloat = 26

    /// `source` highlighted, indented inside its box past the line numbers, marked with
    /// `codeBlockKey`. Wrapped lines keep the indent, so only real lines start at a number.
    private static func codeBlock(_ source: String, fontSize: CGFloat) -> NSAttributedString {
        let code = NSMutableAttributedString(attributedString: ConsoleSignatureHighlighter.highlightedCode(source, fontSize: fontSize))
        let numberFont = NSFont.monospacedDigitSystemFont(ofSize: max(fontSize - 2, 8), weight: .regular)
        let digits = String(source.components(separatedBy: "\n").count).count
        let gutterWidth = ceil((String(repeating: "0", count: digits) as NSString).size(withAttributes: [.font: numberFont]).width) + 10
        let indent = codeBlockPadding.width + gutterWidth
        let whole = NSRange(location: 0, length: code.length)
        let text = code.string as NSString
        let firstParagraph = text.paragraphRange(for: NSRange(location: 0, length: 0))
        let lastParagraph = text.paragraphRange(for: NSRange(location: max(text.length - 1, 0), length: 0))
        text.enumerateSubstrings(in: whole, options: [.byParagraphs, .substringNotRequired]) { _, _, range, _ in
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = indent
            style.headIndent = indent
            style.tailIndent = -codeBlockPadding.width
            if range.location == firstParagraph.location {
                // Space above for the box's top padding, plus the gap to the text before it.
                style.paragraphSpacingBefore = codeBlockPadding.height * 2
                style.tailIndent = -(codeBlockPadding.width + copyButtonWidth)
            }
            if range.location == lastParagraph.location {
                // A one-line box grows to fit both stacked buttons; keep the gap below it.
                style.paragraphSpacing = codeBlockPadding.height * 2 + (firstParagraph == lastParagraph ? 2 * fontSize : 0)
            }
            code.addAttribute(.paragraphStyle, value: style, range: range)
        }
        code.addAttribute(codeBlockKey, value: CodeBlock(code: source, numberFont: numberFont, gutterWidth: gutterWidth), range: whole)
        return code
    }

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

        for line in DocMarkdown.joiningSoftBreaks(markdown).components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = codeLines {
                    appendLine(codeBlock(lines.joined(separator: "\n"), fontSize: fontSize))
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
            appendLine(codeBlock(lines.joined(separator: "\n"), fontSize: fontSize))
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
