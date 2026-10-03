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
            return "Combined"
        }
    }

    var detail: String {
        switch self {
        case .apiReflection:
            return "Current engine: module data from api.json, live objects via reflection."
        case .typeScript:
            return "Embedded typescript.js with hammerspoon.d.ts — not available yet."
        case .combined:
            return "TypeScript for types, reflection for runtime values — not available yet."
        }
    }

    var isAvailable: Bool {
        switch self {
        case .apiReflection:
            return true
        case .typeScript, .combined:
            return false
        }
    }
}
