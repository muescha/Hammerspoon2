//
//  HammerspoonLogColor+NSColor.swift
//  Hammerspoon 2
//

import AppKit

extension HammerspoonLogColor {
    /// The Console's color for a log level. System colors, so they follow light and dark mode.
    var nsColor: NSColor {
        switch self {
        case .muted:        return .secondaryLabelColor
        case .info:         return .systemBlue
        case .warning:      return .systemOrange
        case .error:        return .systemRed
        case .javaScript:   return .systemGreen
        case .input:        return .systemPurple
        case .autocomplete: return .systemTeal
        case .help:         return .systemIndigo
        }
    }
}
