//
//  ConsoleCodeEditorDocPlacement.swift
//  Hammerspoon 2
//

import Foundation

/// Where the code editor shows the signature and docs of the selected suggestion.
enum ConsoleCodeEditorDocPlacement: String, CaseIterable, Identifiable {
    var id: Self { self }

    case belowList
    case besideList
    case aboveInput
    case off

    var displayName: String {
        switch self {
        case .belowList:
            return "Below the list"
        case .besideList:
            return "Beside the list"
        case .aboveInput:
            return "Above the input"
        case .off:
            return "Off"
        }
    }

    var detail: String {
        switch self {
        case .belowList:
            return "CodeEditSourceEditor's built-in preview; makes the list taller."
        case .besideList:
            return "Next to the list, like Xcode's Quick Help."
        case .aboveInput:
            return "Above the input field, the list stays below it."
        case .off:
            return "No docs, only the list."
        }
    }
}
