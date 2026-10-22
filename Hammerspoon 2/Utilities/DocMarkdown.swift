//
//  DocMarkdown.swift
//  Hammerspoon 2
//

import Foundation

/// The Markdown of doc comments, as the docs renderers (`ConsoleDocMarkdown` for the Console's docs
/// panel, `HSDocsText` for the log and hs2) read it.
@_documentation(visibility: private)
nonisolated enum DocMarkdown {
    /// `markdown` with the lines of each paragraph joined by a space, as Markdown reads a single
    /// line break (a soft break): doc comments are wrapped to fit the source, not to break the
    /// text there. Blank lines, headings, code blocks, list items, quotes and table rows stay on
    /// lines of their own, and a line ending in two spaces or a `\` (a hard break) keeps its break,
    /// without the marker.
    static func joiningSoftBreaks(_ markdown: String) -> String {
        var lines: [String] = []
        var isInCode = false
        // Whether the last line in `lines` takes the next one
        var takesNext = false
        for line in markdown.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                isInCode.toggle()
                lines.append(line)
                takesNext = false
                continue
            }
            if isInCode {
                lines.append(line)
                continue
            }
            if takesNext, !startsBlock(trimmed), let last = lines.popLast() {
                lines.append(last + " " + trimmed)
            } else {
                lines.append(line)
            }
            let current = lines[lines.count - 1]
            if let marker = hardBreakMarker(current) {
                lines[lines.count - 1] = String(current.dropLast(marker)).replacing(#/\s+$/#, with: "")
                takesNext = false
            } else {
                takesNext = !trimmed.isEmpty && !isHeading(trimmed) && !trimmed.hasPrefix("|")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Whether a (trimmed) line starts a block of its own rather than continuing a paragraph.
    private static func startsBlock(_ trimmed: String) -> Bool {
        trimmed.isEmpty || isHeading(trimmed) || trimmed.hasPrefix(">") || trimmed.hasPrefix("|")
            || trimmed.wholeMatch(of: #/([-*+]|\d+[.)])(\s.*)?/#) != nil
    }

    private static func isHeading(_ trimmed: String) -> Bool {
        let hashes = trimmed.prefix { $0 == "#" }.count
        return (1...6).contains(hashes) && trimmed.dropFirst(hashes).first == " "
    }

    /// The length of a hard break's marker at the end of `line`: two or more spaces, or a `\`.
    private static func hardBreakMarker(_ line: String) -> Int? {
        if line.hasSuffix("\\") { return 1 }
        let spaces = line.reversed().prefix { $0 == " " }.count
        return spaces >= 2 && spaces < line.count ? spaces : nil
    }
}
