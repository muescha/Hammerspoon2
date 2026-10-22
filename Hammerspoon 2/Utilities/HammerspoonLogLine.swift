//
//  HammerspoonLogLine.swift
//  Hammerspoon 2
//

import Foundation

/// A log entry split into its parts, the one place that decides how a log line looks:
/// `2026-10-06 13:06:07  [ERROR  ]  message`, the same in the Console and in `hs2`. The Console
/// renders the parts as an attributed string, `hs2` with terminal colors, saving and copying as
/// plain text.
///
/// Shared with the `hs2` target, so it only uses Foundation.
@_documentation(visibility: private)
nonisolated struct HammerspoonLogLine {
    struct Segment {
        let text: String
        /// `nil` for the default text color.
        let color: HammerspoonLogColor?
        let isBold: Bool
        /// Syntax colors inside `text`, for JavaScript: the code of an Input line, or the value
        /// of a result.
        var highlights: [HammerspoonCodeSpan] = []
    }

    let segments: [Segment]

    /// - Parameters:
    ///   - source: Who typed an Input line: the name of an `hs2` session, `nil` for the Console.
    ///   - isResult: The message is the result of evaluated code, not `console.log()` output.
    ///   - highlights: Syntax colors in `message`, for Input lines, results and documentation.
    init(level: HammerspoonLogType,
         message: String,
         date: Date,
         source: String? = nil,
         isResult: Bool = false,
         highlights: [HammerspoonCodeSpan] = [],
         locale: Locale = .current,
         timeZone: TimeZone = .current,
         calendar: Calendar = .current) {
        let time = date.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            locale: locale, timeZone: timeZone, calendar: calendar
        ))
        var segments = [
            Segment(text: time + "  ", color: .muted, isBold: false),
            Segment(text: level.marker, color: level.color, isBold: level != .garbage),
        ]
        if level == .input {
            segments.append(Segment(text: "  " + Self.prompt(for: source), color: .muted, isBold: false))
            segments.append(Segment(text: message, color: nil, isBold: false, highlights: highlights))
        } else if isResult || level == .help {
            segments.append(Segment(text: "  ", color: nil, isBold: false))
            segments.append(Segment(text: message, color: nil, isBold: false, highlights: highlights))
        } else {
            segments.append(Segment(text: "  " + message, color: level.colorsMessage ? level.color : nil, isBold: false))
        }
        self.segments = segments
    }

    /// The prompt before typed code: `> ` for the Console, `<name>> ` for an `hs2` session.
    static func prompt(for source: String?) -> String {
        source.map { "\($0)> " } ?? "> "
    }

    /// The line without colors, for copying and saving.
    var plainText: String {
        segments.map(\.text).joined()
    }

    /// `text` with each line longer than `width` broken at spaces, for a terminal, which would
    /// break it anywhere, mid-word too. A broken line continues under its text: below a list
    /// item's text, not its `- `. Lines indented by four spaces (code) and words longer than
    /// `width` stay as they are. `highlights` (UTF-16 ranges in `text`) move with the text.
    static func wrapped(_ text: String, highlights: [HammerspoonCodeSpan], width: Int)
        -> (text: String, highlights: [HammerspoonCodeSpan]) {
        guard width > 0 else { return (text, highlights) }
        var result = ""
        // Where an indent went in, as (UTF-16 offset in `text`, its length)
        var insertions: [(location: Int, length: Int)] = []
        var lineStart = 0
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            if index > 0 { result += "\n" }
            defer { lineStart += line.utf16.count + 1 }
            guard line.count > width, !line.hasPrefix("    ") else {
                result += line
                continue
            }
            let leading = line.prefix { $0 == " " }.count
            let marker = line.dropFirst(leading).firstMatch(of: #/^([-*+]|\d+[.)]) /#)?.output.0.count ?? 0
            let indent = String(repeating: " ", count: min(leading + marker, width / 2))
            var column = 0
            var location = lineStart
            for (wordIndex, word) in line.components(separatedBy: " ").enumerated() {
                if wordIndex > 0 {
                    // The space before `word` becomes the line break, the indent comes after it
                    if column > indent.count, column + 1 + word.count > width {
                        result += "\n" + indent
                        insertions.append((location, indent.utf16.count))
                        column = indent.count
                    } else {
                        result += " "
                        column += 1
                    }
                }
                result += word
                column += word.count
                location += word.utf16.count + 1
            }
        }
        let moved = highlights.map { span in
            let before = insertions.filter { $0.location <= span.location }.reduce(0) { $0 + $1.length }
            let inside = insertions.filter { span.location < $0.location && $0.location < span.location + span.length }
                .reduce(0) { $0 + $1.length }
            return HammerspoonCodeSpan(location: span.location + before, length: span.length + inside, color: span.color)
        }
        return (result, moved)
    }
}
