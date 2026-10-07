//
//  ConsoleLogFormat.swift
//  Hammerspoon 2
//

import AppKit

/// Renders log entries for the Console: `2026-10-06 13:06:07 - Error: message`, errors in red,
/// warnings in orange.
struct ConsoleLogFormat: Equatable {
    var fontSize: CGFloat
    var locale: Locale
    var timeZone: TimeZone
    var calendar: Calendar

    /// The entry as plain text, for copying and saving.
    func plainLine(_ entry: HammerspoonLogEntry) -> String {
        "\(timestamp(entry)) - \(entry.logType.asString): \(entry.msg)"
    }

    /// The entry with its color and font, for the log view.
    func attributedLine(_ entry: HammerspoonLogEntry) -> NSAttributedString {
        NSAttributedString(string: plainLine(entry), attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: color(for: entry.logType),
        ])
    }

    private func color(for logType: HammerspoonLogType) -> NSColor {
        switch logType {
        case .Error: return .systemRed
        case .Warning: return .systemOrange
        case .Autocomplete: return .systemTeal
        default: return .labelColor
        }
    }

    private func timestamp(_ entry: HammerspoonLogEntry) -> String {
        entry.date.formatted(
            .verbatim(
                "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
                locale: locale, timeZone: timeZone, calendar: calendar
            )
        )
    }
}
