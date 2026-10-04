//
//  APIReflectionCompletionEngine.swift
//  Hammerspoon 2
//

import Foundation

/// api.json for the documented API, reflection for everything else.
///
/// | Input shape                    | Strategy                                          |
/// |-------------------------------|---------------------------------------------------|
/// | `scr`                         | reflection: the user's globals                    |
/// | `hs.`                         | reflection on `hs` (dynamic namespace object)     |
/// | `hs.screen.`                  | api.json module-level items for `hs.screen`       |
/// | `win.` (an `HSWindow`)        | reflection finds its `typeName`, api.json members |
/// | `hs.screen.primary().`        | api.json return-type lookup → HSScreen instances  |
/// | `hs.screen.primary().next().` | No completion (nested call, too risky)            |
@MainActor final class APIReflectionCompletionEngine: ConsoleCompletionProviding {
    static let shared = APIReflectionCompletionEngine()
    private init() {}

    typealias Result = ConsoleCompletionResult

    private var api: APICompletionEngine { .shared }
    private var reflection: ReflectionCompletionEngine { .shared }

    func complete(input: String) -> Result? {
        guard let parsed = ConsoleCompletionInput(input) else { return nil }
        switch parsed.target {
        case .global:
            return reflection.globalResult(inputPrefix: parsed.inputPrefix, stem: parsed.stem)
        case .member(_, .some):
            // A call: only api.json's return types, never evaluated.
            return api.complete(input: input)
        case .member(let object, nil):
            let result = { (candidates: [Result.Candidate]) in
                Result(inputPrefix: parsed.inputPrefix, prefix: object + ".", stem: parsed.stem, candidates: candidates)
            }
            // api.json — authoritative for modules, no prototype noise.
            if let candidates = api.moduleCandidates(object, stem: parsed.stem), !candidates.isEmpty {
                return result(candidates)
            }
            // A Hammerspoon object: its typeName gives api.json's members with their parameters.
            if let typeName = reflection.typeName(of: object),
               let candidates = api.instanceCandidates(ofType: typeName, stem: parsed.stem), !candidates.isEmpty {
                return result(candidates)
            }
            // Anything else (e.g. `hs.` root): whatever exists at runtime.
            return reflection.memberResult(of: object, stem: parsed.stem, inputPrefix: parsed.inputPrefix, isModule: api.isModule)
        }
    }
}
