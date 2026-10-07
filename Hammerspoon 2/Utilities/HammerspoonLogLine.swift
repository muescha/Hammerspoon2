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
    ///   - highlights: Syntax colors in `message`, for Input lines and results.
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
        } else if isResult {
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
}

/// What a piece of JavaScript is, for syntax colors. The app finds the spans with Tree-sitter
/// when it logs the code; the Console maps them to `NSColor`, `hs2` to terminal colors.
@_documentation(visibility: private)
nonisolated enum HammerspoonCodeColor: String {
    case keyword
    case comment
    case identifier
    case number
    case string
    case type
    case typeAlternate
}

/// A syntax-colored range of a string, in UTF-16 offsets (as `NSRange`).
@_documentation(visibility: private)
nonisolated struct HammerspoonCodeSpan: Equatable, Hashable {
    let location: Int
    let length: Int
    let color: HammerspoonCodeColor

    /// `spans` as text for the IPC log push, `location,length,color;…`, so XPC needs no
    /// allowed-class setup for a collection.
    static func encode(_ spans: [HammerspoonCodeSpan]) -> String {
        spans.map { "\($0.location),\($0.length),\($0.color.rawValue)" }.joined(separator: ";")
    }

    /// The spans `encode(_:)` wrote; malformed parts are skipped.
    static func decode(_ text: String) -> [HammerspoonCodeSpan] {
        text.split(separator: ";").compactMap { part in
            let fields = part.split(separator: ",")
            guard fields.count == 3, let location = Int(fields[0]), let length = Int(fields[1]),
                  let color = HammerspoonCodeColor(rawValue: String(fields[2])) else { return nil }
            return HammerspoonCodeSpan(location: location, length: length, color: color)
        }
    }
}
