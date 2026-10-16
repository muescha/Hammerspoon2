//
//  ConsoleLogFormat.swift
//  Hammerspoon 2
//

import AppKit

/// Renders log entries for the Console: `HammerspoonLogLine` decides what a line looks like,
/// this turns it into an attributed string with the Console's font and colors.
struct ConsoleLogFormat: Equatable {
    var fontSize: CGFloat
    var locale: Locale
    var timeZone: TimeZone
    var calendar: Calendar

    /// The entry as plain text, for copying and saving.
    func plainLine(_ entry: HammerspoonLogEntry) -> String {
        line(entry).plainText
    }

    /// The entry with colors and fonts, for the log view.
    func attributedLine(_ entry: HammerspoonLogEntry) -> NSAttributedString {
        let regular = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let bold = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        let result = NSMutableAttributedString()
        for segment in line(entry).segments {
            let text = NSMutableAttributedString(string: segment.text, attributes: [
                .font: segment.isBold ? bold : regular,
                .foregroundColor: segment.color?.nsColor ?? .labelColor,
            ])
            // Code is colored like the editor and the docs' code examples
            for span in segment.highlights where span.location >= 0 && span.location + span.length <= text.length {
                let range = NSRange(location: span.location, length: span.length)
                text.addAttribute(.foregroundColor, value: span.color.nsColor, range: range)
                if span.color == .heading {
                    text.addAttribute(.font, value: bold, range: range)
                }
            }
            result.append(text)
        }
        return result
    }

    private func line(_ entry: HammerspoonLogEntry) -> HammerspoonLogLine {
        HammerspoonLogLine(level: entry.logType, message: entry.msg, date: entry.date,
                           source: entry.source, isResult: entry.isResult, highlights: entry.highlights,
                           locale: locale, timeZone: timeZone, calendar: calendar)
    }
}
