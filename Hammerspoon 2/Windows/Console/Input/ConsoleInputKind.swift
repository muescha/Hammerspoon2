//
//  ConsoleInputKind.swift
//  Hammerspoon 2
//

import Foundation

/// The editor component used for the Console's input field.
///
/// New editors are added as a case here; `isAvailable` keeps a case visible in Settings
/// (but not selectable) until it is implemented.
enum ConsoleInputKind: String, CaseIterable, Identifiable {
    var id: Self { self }

    case textField
    case nsTextView
    case stTextView
    case codeEditor

    var displayName: String {
        switch self {
        case .textField:
            return "Text field"
        case .nsTextView:
            return "NSTextView"
        case .stTextView:
            return "STTextView (experimental)"
        case .codeEditor:
            return "Code editor"
        }
    }

    var detail: String {
        switch self {
        case .textField:
            return "SwiftUI text field, Tab cycles through completions. No dependencies."
        case .nsTextView:
            return "AppKit text view with the built-in completion list (Tab, Esc). No dependencies."
        case .stTextView:
            return "Completion popup (Tab, Esc or ⌃Space)."
        case .codeEditor:
            return "CodeEditSourceEditor: syntax highlighting, suggestion window with icons. Depends on CodeEditSourceEditor."
        }
    }

    var isAvailable: Bool {
        switch self {
        case .textField, .nsTextView, .stTextView, .codeEditor:
            return true
        }
    }
}
