//
//  HammerspoonLogType.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 31/08/2026.
//


@_documentation(visibility: private)
enum HammerspoonLogType: Int, CaseIterable, Identifiable {
    // Raw values are deliberately spaced out so future cases can be inserted
    // without reshuffling the severity ordering (or persisted @AppStorage values)
    // of existing cases.
    case Garbage = 0
    case Debug = 10
    case Info = 20
    case Warning = 30
    case Error = 40
    case Console = 50
    /// Code typed in the Console or in `hs2`, logged before it runs.
    case Input = 55
    case Autocomplete = 60

    var id: Self { self }
    var asString: String {
        switch (self) {
        case .Garbage:
            return "Garbage"
        case .Debug:
            return "Debug"
        case .Info:
            return "Info"
        case .Warning:
            return "Warning"
        case .Error:
            return "Error"
        case .Console:
            return "JavaScript"
        case .Input:
            return "Input"
        case .Autocomplete:
            return "Autocomplete"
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
        case .Garbage: return "GARBAGE"
        case .Debug:   return "DEBUG  "
        case .Info:    return "INFO   "
        case .Warning: return "WARNING"
        case .Error:   return "ERROR  "
        case .Console: return "JS     "
        case .Input:   return "INPUT  "
        case .Autocomplete: return "AUTOCMPL"
        }
    }

    /// The marker before a log message, e.g. `[ERROR  ]`.
    nonisolated var marker: String { "[\(label)]" }

    /// The color of the marker.
    nonisolated var color: HammerspoonLogColor {
        switch self {
        case .Garbage, .Debug: return .muted
        case .Info:            return .info
        case .Warning:         return .warning
        case .Error:           return .error
        case .Console:         return .javaScript
        case .Input:           return .input
        case .Autocomplete:    return .autocomplete
        }
    }

    /// Whether the message is shown in the marker's color too, not just the marker.
    nonisolated var colorsMessage: Bool {
        switch self {
        case .Garbage, .Warning, .Error, .Autocomplete: return true
        case .Debug, .Info, .Console, .Input:           return false
        }
    }
}
