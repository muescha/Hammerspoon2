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

    /// Colors `text`, which sits at UTF-16 offset `offset` in `source`, by parsing `source`.
    private static func highlight(_ text: String, in source: String, at offset: Int, language codeLanguage: CodeLanguage, font: NSFont) -> NSAttributedString {
        let plain = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        let textLength = (text as NSString).length

        guard let language = codeLanguage.language,
              let query = TreeSitterModel.shared.query(for: codeLanguage.id) else {
            return plain
        }
        let parser = Parser()
        guard (try? parser.setLanguage(language)) != nil, let tree = parser.parse(source) else {
            return plain
        }

        // As in CodeEditSourceEditor: captures come in reverse order, lower indices win.
        var levels: [NSRange: Int] = [:]
        var colors: [(range: NSRange, color: NSColor)] = []
        for capture in query.execute(in: tree).resolve(with: .init(string: source)).flatMap(\.captures).reversed() {
            if let level = levels[capture.range], level <= capture.index { continue }
            guard let name = CaptureName.fromString(capture.name) else { continue }
            levels[capture.range] = capture.index
            colors.append((capture.range, color(for: name)))
        }

        let attributed = NSMutableAttributedString(attributedString: plain)
        for (range, color) in colors {
            let local = NSRange(location: range.location - offset, length: range.length)
            guard local.location >= 0, NSMaxRange(local) <= textLength else { continue }
            attributed.addAttribute(.foregroundColor, value: color, range: local)
        }
        return attributed
    }

    /// The Console editor theme's colors (see `EditorTheme.console`), mapped like
    /// CodeEditSourceEditor's `EditorTheme.mapCapture`.
    private static func color(for capture: CaptureName) -> NSColor {
        switch capture {
        case .include, .constructor, .keyword, .boolean, .variableBuiltin,
             .keywordReturn, .keywordFunction, .repeat, .conditional, .tag:
            return .systemPink
        case .comment: return .secondaryLabelColor
        case .variable, .property, .function, .method, .parameter: return .systemBlue
        case .number, .float: return .systemIndigo
        case .string: return .systemRed
        case .type: return .consoleType
        case .typeAlternate: return .systemBrown
        default: return .labelColor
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
