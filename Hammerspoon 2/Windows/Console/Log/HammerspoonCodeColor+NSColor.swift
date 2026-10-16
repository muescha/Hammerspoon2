//
//  HammerspoonCodeColor+NSColor.swift
//  Hammerspoon 2
//

import AppKit

extension HammerspoonCodeColor {
    /// The Console editor theme's color for this kind of code (see `EditorTheme.console`).
    var nsColor: NSColor {
        switch self {
        case .keyword:       return .systemPink
        case .comment:       return .secondaryLabelColor
        case .identifier:    return .systemBlue
        case .number:        return .systemIndigo
        case .string:        return .systemRed
        case .type:          return .consoleType
        case .typeAlternate: return .systemBrown
        case .heading:       return .labelColor
        }
    }
}
