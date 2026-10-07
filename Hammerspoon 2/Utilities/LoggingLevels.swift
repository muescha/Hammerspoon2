//
//  HammerspoonLogType.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 31/08/2026.
//


/// A log level. Each level has one name everywhere: `name` for `hs2 --log-level` and the IPC
/// log push, `displayName` for the Console's filter, `marker` in log lines.
///
/// Shared with the `hs2` target.
@_documentation(visibility: private)
enum HammerspoonLogType: Int, CaseIterable, Identifiable {
    // Raw values are deliberately spaced out so future cases can be inserted
    // without reshuffling the severity ordering (or persisted @AppStorage values)
    // of existing cases.
    case garbage = 0
    case debug = 10
    case info = 20
    case warning = 30
    case error = 40
    /// `console.log()` output and the results of code evaluated in the Console or in `hs2`.
    case javaScript = 50
    /// Code typed in the Console or in `hs2`, logged before it runs.
    case input = 55
    /// The candidates of the Console's TextField input completion.
    case autocomplete = 60

    var id: Self { self }

    /// The level's name for `hs2 --log-level` and the IPC log push, e.g. `javascript`.
    nonisolated var name: String {
        switch self {
        case .garbage:      return "garbage"
        case .debug:        return "debug"
        case .info:         return "info"
        case .warning:      return "warning"
        case .error:        return "error"
        case .javaScript:   return "javascript"
        case .input:        return "input"
        case .autocomplete: return "autocomplete"
        }
    }

    /// The level's name in the Console's filter, e.g. `JavaScript`.
    nonisolated var displayName: String {
        switch self {
        case .garbage:      return "Garbage"
        case .debug:        return "Debug"
        case .info:         return "Info"
        case .warning:      return "Warning"
        case .error:        return "Error"
        case .javaScript:   return "JavaScript"
        case .input:        return "Input"
        case .autocomplete: return "Autocomplete"
        }
    }

    /// The level named `name` (any case), also accepting the older names `console`, `js` and
    /// `warn`.
    nonisolated init?(name: String) {
        switch name.lowercased() {
        case "console", "js": self = .javaScript
        case "warn":          self = .warning
        default:
            guard let level = Self.allCases.first(where: { $0.name == name.lowercased() }) else { return nil }
            self = level
        }
    }
}

/// The color a log level is shown in, by meaning. The Console maps it to an `NSColor`, `hs2`
/// to a terminal color, so both show the same level the same way.
@_documentation(visibility: private)
nonisolated enum HammerspoonLogColor {
    case muted
    case info
    case warning
    case error
    case javaScript
    case input
    case autocomplete
}

extension HammerspoonLogType {
    /// The fixed-width name in a log line's marker, e.g. `ERROR  ` in `[ERROR  ]`.
    nonisolated var label: String {
        switch self {
        case .garbage:      return "GARBAGE"
        case .debug:        return "DEBUG  "
        case .info:         return "INFO   "
        case .warning:      return "WARNING"
        case .error:        return "ERROR  "
        case .javaScript:   return "JS     "
        case .input:        return "INPUT  "
        case .autocomplete: return "SUGGEST"
        }
    }

    /// The marker before a log message, e.g. `[ERROR  ]`.
    nonisolated var marker: String { "[\(label)]" }

    /// The color of the marker.
    nonisolated var color: HammerspoonLogColor {
        switch self {
        case .garbage, .debug: return .muted
        case .info:            return .info
        case .warning:         return .warning
        case .error:           return .error
        case .javaScript:      return .javaScript
        case .input:           return .input
        case .autocomplete:    return .autocomplete
        }
    }

    /// Whether the message is shown in the marker's color too, not just the marker.
    nonisolated var colorsMessage: Bool {
        switch self {
        case .garbage, .warning, .error, .autocomplete: return true
        case .debug, .info, .javaScript, .input:        return false
        }
    }
}
