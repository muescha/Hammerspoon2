//
//  ConsoleCompletionSource.swift
//  Hammerspoon 2
//

import Foundation

/// Where the Console's completion candidates come from.
///
/// New sources are added as a case here; `isAvailable` keeps a case visible in Settings
/// (but not selectable) until it is implemented.
enum ConsoleCompletionSource: String, CaseIterable, Identifiable {
    var id: Self { self }

    case apiReflection
    case typeScript
    case combined

    var displayName: String {
        switch self {
        case .apiReflection:
            return "api.json + reflection"
        case .typeScript:
            return "TypeScript language service"
        case .combined:
            return "TypeScript language service + reflection"
        }
    }

    var detail: String {
        switch self {
        case .apiReflection:
            return "Current engine: module data from api.json, live objects via reflection."
        case .typeScript:
            return "Embedded typescript.js with hammerspoon.d.ts: return types, call chains, built-ins. Static only."
        case .combined:
            return "TypeScript for types, plus reflection for runtime values such as earlier Console variables."
        }
    }

    var isAvailable: Bool {
        switch self {
        case .apiReflection, .typeScript, .combined:
            return true
        }
    }
}
