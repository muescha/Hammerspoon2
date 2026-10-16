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

    case api
    case apiReflection
    case typeScript
    /// Stored as "combined" before it was renamed; `storedConsoleCompletionSource()` maps that.
    case typeScriptReflection

    var displayName: String {
        switch self {
        case .api:
            return "api.json"
        case .apiReflection:
            return "api.json + reflection"
        case .typeScript:
            return "TypeScript language service"
        case .typeScriptReflection:
            return "TypeScript language service + reflection"
        }
    }

    var detail: String {
        switch self {
        case .api:
            return "Module data from api.json only. Static."
        case .apiReflection:
            return "Module data from api.json, live objects via reflection."
        case .typeScript:
            return "Embedded typescript.js with hammerspoon.d.ts: return types, call chains, built-ins. Static only."
        case .typeScriptReflection:
            return "TypeScript for types, plus reflection for runtime values such as globals from your config."
        }
    }

    var isAvailable: Bool {
        switch self {
        case .api, .apiReflection, .typeScript, .typeScriptReflection:
            return true
        }
    }

    /// The engine behind this source, shared by the Console's inputs and `hs2` (via `hs.ipc`),
    /// which also completes the name in a `?name` line (`ConsoleHelpLineCompletion`).
    var engine: any ConsoleCompletionProviding {
        ConsoleHelpLineCompletion(base: baseEngine)
    }

    private var baseEngine: any ConsoleCompletionProviding {
        switch self {
        case .api:
            return APICompletionEngine.shared
        case .apiReflection:
            return APIReflectionCompletionEngine.shared
        case .typeScript:
            return TypeScriptCompletionEngine.shared
        case .typeScriptReflection:
            return TypeScriptReflectionCompletionEngine.shared
        }
    }

    /// Gets the engine ready for its first request, e.g. when an `hs2` session connects. Costs
    /// nothing if the Console already did: TypeScript builds its program once, when
    /// `TypeScriptCompletionEngine.shared` is created; api.json is loaded at app launch.
    func prewarm() {
        switch self {
        case .api, .apiReflection:
            break
        case .typeScript, .typeScriptReflection:
            _ = TypeScriptCompletionEngine.shared
        }
    }
}
