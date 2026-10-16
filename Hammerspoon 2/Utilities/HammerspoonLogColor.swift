//
//  HammerspoonLogColor.swift
//  Hammerspoon 2
//

import Foundation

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
    case help
}
