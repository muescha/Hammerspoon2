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
    }

    let segments: [Segment]

    init(level: HammerspoonLogType,
         message: String,
         date: Date,
         locale: Locale = .current,
         timeZone: TimeZone = .current,
         calendar: Calendar = .current) {
        let time = date.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            locale: locale, timeZone: timeZone, calendar: calendar
        ))
        segments = [
            Segment(text: time + "  ", color: .muted, isBold: false),
            Segment(text: level.marker, color: level.color, isBold: level != .Garbage),
            Segment(text: "  " + message, color: level.colorsMessage ? level.color : nil, isBold: false),
        ]
    }

    /// The line without colors, for copying and saving.
    var plainText: String {
        segments.map(\.text).joined()
    }
}
