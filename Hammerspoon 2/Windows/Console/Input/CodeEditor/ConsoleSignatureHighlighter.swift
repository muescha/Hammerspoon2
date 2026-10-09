//
//  ConsoleSignatureHighlighter.swift
//  Hammerspoon 2
//

import AppKit
import SwiftTreeSitter
import CodeEditLanguages
import CodeEditSourceEditor

/// Syntax-highlights a TypeScript signature and the docs' code examples for
/// `ConsoleCodeDocPanel`, the same way CodeEditSourceEditor highlights its own preview below the
/// list: Tree-sitter with the grammars and highlight queries from CodeEditLanguages. The library's helper for this
/// (`TreeSitterClient.quickHighlight`) and its theme mapping aren't public, so this rebuilds them
/// with the colors of the Console editor's theme.
@_documentation(visibility: private)
enum ConsoleSignatureHighlighter {
    /// `signature` is what the TypeScript engine shows, e.g.
    /// `HSApplication.activate(allWindows?: boolean): void (+1 overload)`. That isn't valid
    /// TypeScript on its own, so the member part is parsed inside an interface; the container
    /// (`HSApplication.`) is colored as a type, a trailing overload note as a comment.
    static func highlighted(_ signature: String, fontSize: CGFloat) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        func colored(_ text: String, _ color: NSColor) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        }
        var text = signature
        var overloadNote = ""
        if let range = text.range(of: #" \(\+\d+ overloads?\)$"#, options: .regularExpression) {
            overloadNote = String(text[range])
            text.removeSubrange(range)
        }

        let result = NSMutableAttributedString()
        if text.hasPrefix("namespace ") {
            result.append(colored("namespace", .systemPink))
            result.append(colored(String(text.dropFirst("namespace".count)), .labelColor))
            result.append(colored(overloadNote, .secondaryLabelColor))
            return result
        }

        // Split `HSApplication.activate(…): void` at the last dot before the parameters.
        let head = text.firstIndex(of: "(").map { text[..<$0] } ?? text[...]
        let containerEnd = head.lastIndex(of: ".").map { text.index(after: $0) } ?? text.startIndex
        let container = String(text[..<containerEnd])
        let member = String(text[containerEnd...])

        if !container.isEmpty {
            result.append(colored(String(container.dropLast()), .consoleType))
            result.append(colored(".", .secondaryLabelColor))
        }
        result.append(highlightedMember(member, font: font))
        result.append(colored(overloadNote, .secondaryLabelColor))
        return result
    }

    /// Parses `activate(allWindows?: boolean): void` as a member of `interface _ { … }`.
    private static func highlightedMember(_ member: String, font: NSFont) -> NSAttributedString {
        let prefix = "interface _ { "
        return highlight(member, in: prefix + member + " }", at: (prefix as NSString).length, language: .typescript, font: font)
    }

    /// Highlights a code example from the docs (a Markdown code block), as JavaScript.
    static func highlightedCode(_ code: String, fontSize: CGFloat) -> NSAttributedString {
        highlight(code, in: code, at: 0, language: .javascript, font: .monospacedSystemFont(ofSize: fontSize, weight: .regular))
    }

    /// The syntax colors of `code` (JavaScript), for log lines: Input lines and results. Used
    /// by the Console and sent to `hs2`, so both color the same code the same way.
    static func codeSpans(_ code: String) -> [HammerspoonCodeSpan] {
        captures(in: code, language: .javascript).compactMap { range, name in
            codeColor(for: name).map { HammerspoonCodeSpan(location: range.location, length: range.length, color: $0) }
        }
    }

    /// Like ``codeSpans(_:)``, for a result as `inspect` writes it: its placeholders in angle
    /// brackets (`<HSApplication: Finder (pid 674)>`, `<unknown>`, `<2 empty items>`) are
    /// descriptions, not code, so nothing inside them is colored. They are blanked out before
    /// parsing, so the parser sees valid JavaScript and colors what follows them too; the
    /// replacement has the same UTF-16 length, so the spans fit the original text.
    static func resultSpans(_ result: String) -> [HammerspoonCodeSpan] {
        let placeholders = placeholderRanges(in: result)
        guard !placeholders.isEmpty else { return codeSpans(result) }
        var units = Array(result.utf16)
        for range in placeholders {
            for index in range.location..<NSMaxRange(range) { units[index] = 0x20 }   // space
        }
        return codeSpans(String(decoding: units, as: UTF16.self))
    }

    /// The `<…>` parts of a result, outside its quoted strings, as UTF-16 ranges.
    private static func placeholderRanges(in result: String) -> [NSRange] {
        let units = Array(result.utf16)
        var ranges: [NSRange] = []
        var quote: UInt16?
        var start: Int?
        var index = 0
        while index < units.count {
            let unit = units[index]
            if let open = quote {
                if unit == 0x5C { index += 1 } else if unit == open { quote = nil }   // backslash, or the closing quote
            } else if let opened = start {
                if unit == 0x3E {   // >
                    ranges.append(NSRange(location: opened, length: index - opened + 1))
                    start = nil
                }
            } else if unit == 0x27 || unit == 0x22 {   // ' or "
                quote = unit
            } else if unit == 0x3C {   // <
                start = index
            }
            index += 1
        }
        return ranges
    }

    /// Colors `text`, which sits at UTF-16 offset `offset` in `source`, by parsing `source`.
    private static func highlight(_ text: String, in source: String, at offset: Int, language codeLanguage: CodeLanguage, font: NSFont) -> NSAttributedString {
        let attributed = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        let textLength = (text as NSString).length
        for (range, name) in captures(in: source, language: codeLanguage) {
            guard let color = codeColor(for: name) else { continue }
            let local = NSRange(location: range.location - offset, length: range.length)
            guard local.location >= 0, NSMaxRange(local) <= textLength else { continue }
            attributed.addAttribute(.foregroundColor, value: color.nsColor, range: local)
        }
        return attributed
    }

    /// The highlight captures in `source`, one per range.
    private static func captures(in source: String, language codeLanguage: CodeLanguage) -> [(range: NSRange, name: CaptureName)] {
        guard let language = codeLanguage.language,
              let query = TreeSitterModel.shared.query(for: codeLanguage.id) else {
            return []
        }
        let parser = Parser()
        guard (try? parser.setLanguage(language)) != nil, let tree = parser.parse(source) else {
            return []
        }

        // As in CodeEditSourceEditor: captures come in reverse order, lower indices win.
        var levels: [NSRange: Int] = [:]
        var result: [(range: NSRange, name: CaptureName)] = []
        for capture in query.execute(in: tree).resolve(with: .init(string: source)).flatMap(\.captures).reversed() {
            if let level = levels[capture.range], level <= capture.index { continue }
            guard let name = CaptureName.fromString(capture.name) else { continue }
            levels[capture.range] = capture.index
            result.append((capture.range, name))
        }
        return result
    }

    /// The Console editor theme's colors (see `EditorTheme.console`), mapped like
    /// CodeEditSourceEditor's `EditorTheme.mapCapture`; `nil` for the default text color.
    private static func codeColor(for capture: CaptureName) -> HammerspoonCodeColor? {
        switch capture {
        case .include, .constructor, .keyword, .boolean, .variableBuiltin,
             .keywordReturn, .keywordFunction, .repeat, .conditional, .tag:
            return .keyword
        case .comment: return .comment
        case .variable, .property, .function, .method, .parameter: return .identifier
        case .number, .float: return .number
        case .string: return .string
        case .type: return .type
        case .typeAlternate: return .typeAlternate
        default: return nil
        }
    }
}

extension NSColor {
    /// Types in the Console editor, its docs and error messages. Xcode's color for type names:
    /// `systemTeal` was too pale to read on the light docs panel.
    static let consoleType = NSColor(name: "consoleType") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.36, green: 0.85, blue: 1.0, alpha: 1)
            : NSColor(srgbRed: 0.04, green: 0.31, blue: 0.47, alpha: 1)
    }
}
