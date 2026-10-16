//
//  HammerspoonCodeColor.swift
//  Hammerspoon 2
//

import Foundation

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
    /// Not code: a heading or **bold** text in documentation, shown bold in the default color.
    case heading
}
