//
//  ConsoleCompletionKind.swift
//  Hammerspoon 2
//

import Foundation

/// What a completion candidate is, so inputs can show a matching icon.
/// Part of the layer between inputs and engines (see `ConsoleCompletionProviding`).
enum ConsoleCompletionKind {
    case function
    case property
    case variable
    case module
    case classType
    case interface
    case enumType
    case keyword

    /// Maps TypeScript's `ScriptElementKind` (`"method"`, `"const"`, …); `nil` for kinds without an icon.
    init?(typeScriptKind kind: String) {
        switch kind {
        case "method", "function", "local function", "constructor", "construct":
            self = .function
        case "property", "getter", "setter", "accessor", "enum member":
            self = .property
        case "var", "let", "const", "local var", "using", "await using", "parameter":
            self = .variable
        case "module", "external module name":
            self = .module
        case "class", "local class":
            self = .classType
        case "interface", "type", "alias", "primitive type", "type parameter":
            self = .interface
        case "enum":
            self = .enumType
        case "keyword":
            self = .keyword
        default:
            return nil
        }
    }

    /// A rough guess from the inserted text, for engines that don't know the kind
    /// (api.json + reflection): `hs.window.` is a module, `find(hint)` a function.
    init(guessingFrom completion: String) {
        if completion.hasSuffix(".") {
            self = .module
        } else if completion.contains("(") {
            self = .function
        } else {
            self = .property
        }
    }
}
