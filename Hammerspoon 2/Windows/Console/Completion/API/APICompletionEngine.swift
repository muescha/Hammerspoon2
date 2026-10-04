//
//  APICompletionEngine.swift
//  Hammerspoon 2
//

import Foundation

/// Completion from api.json alone: static, never evaluates anything.
///
/// | Input shape             | Candidates                                     |
/// |-------------------------|------------------------------------------------|
/// | `hs`                    | `hs`                                           |
/// | `hs.screen.`            | module-level items of `hs.screen`              |
/// | `hs.screen.primary().`  | return type from api.json → `HSScreen` members |
///
/// Formatting from api.json: properties as the bare name, methods as `name()` or
/// `name(p1, p2, …)` with their parameter names.
@MainActor final class APICompletionEngine: ConsoleCompletionProviding {
    static let shared = APICompletionEngine()
    private init() {}

    typealias Result = ConsoleCompletionResult

    // MARK: - Startup

    /// Loads api.json on a background thread and stores the result.
    /// Call once at startup so the first Tab press never blocks the main thread.
    func prewarm() {
        Task {
            let data = await APICompletionEngine.loadFromDisk()
            await MainActor.run { APICompletionEngine.shared.apiData = data }
        }
    }

    /// Reads and parses api.json. `@concurrent nonisolated` so it may run on any thread.
    @concurrent
    nonisolated private static func loadFromDisk() async -> APICompletionData? {
        if let url = Bundle.main.url(forResource: "api", withExtension: "json") {
            return APICompletionData(url: url)
        }
        // Dev fallback: walk up from the bundle to find docs/api.json in the source tree.
        var dir = URL(fileURLWithPath: Bundle.main.bundlePath)
        for _ in 0..<10 {
            dir = dir.deletingLastPathComponent()
            let candidate = dir.appendingPathComponent("docs/api.json")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return APICompletionData(url: candidate)
            }
        }
        return nil
    }

    // MARK: - API data

    private var apiData: APICompletionData? = nil

    // MARK: - Entry point

    func complete(input: String) -> Result? {
        guard let parsed = ConsoleCompletionInput(input) else { return nil }
        switch parsed.target {
        case .global:
            // api.json knows no globals besides the `hs` root.
            guard parsed.stem.isEmpty || "hs".range(of: parsed.stem, options: [.caseInsensitive, .anchored]) != nil else { return nil }
            return Result(inputPrefix: parsed.inputPrefix, prefix: "", stem: parsed.stem, candidates: [.init(name: "hs", completion: "hs")])
        case .member(let object, let callee):
            let candidates = callee.map { afterCallCandidates(callee: $0, stem: parsed.stem) }
                ?? moduleCandidates(object, stem: parsed.stem)
            guard let candidates, !candidates.isEmpty else { return nil }
            return Result(inputPrefix: parsed.inputPrefix, prefix: object + ".", stem: parsed.stem, candidates: candidates)
        }
    }

    // MARK: - Lookups (also used by APIReflectionCompletionEngine)

    /// The module-level items of `module` (`hs.screen`), or `nil` if it is no module.
    func moduleCandidates(_ module: String, stem: String) -> [Result.Candidate]? {
        apiData?.moduleItems[module].map { candidates(from: $0, stem: stem) }
    }

    /// The instance items of the type `typeName` (`HSScreen`), or `nil` if unknown.
    func instanceCandidates(ofType typeName: String, stem: String) -> [Result.Candidate]? {
        apiData?.instanceItems[typeName].map { candidates(from: $0, stem: stem) }
    }

    func isModule(_ name: String) -> Bool {
        apiData?.moduleItems[name] != nil
    }

    /// After `hs.screen.primary()`: the members of the method's return type in api.json.
    private func afterCallCandidates(callee: String, stem: String) -> [Result.Candidate]? {
        // callee: "hs.screen.primary" → module + method
        guard let dotIdx = callee.lastIndex(of: ".") else { return nil }
        let moduleName = String(callee[callee.startIndex..<dotIdx])
        let methodName = String(callee[callee.index(after: dotIdx)...])
        guard let returnType = apiData?.returnTypes["\(moduleName).\(methodName)"] else { return nil }
        return instanceCandidates(ofType: returnType, stem: stem)
    }

    private func candidates(from items: [APICompletionItem],
                            stem: String) -> [Result.Candidate] {
        items
            .filter { stem.isEmpty || $0.name.range(of: stem, options: [.caseInsensitive, .anchored]) != nil }
            .sorted { $0.name < $1.name }
            .map { Result.Candidate(name: $0.name, completion: $0.formattedCompletion) }
    }
}

// MARK: - Internal API data model

struct APICompletionItem {
    let name: String
    let paramNames: [String]
    let isProperty: Bool

    var formattedCompletion: String {
        if isProperty          { return name }
        if paramNames.isEmpty  { return "\(name)()" }
        return "\(name)(\(paramNames.joined(separator: ", ")))"
    }
}

nonisolated struct APICompletionData {
    /// Module-level items keyed by module name (e.g. `"hs.screen"`).
    let moduleItems: [String: [APICompletionItem]]
    /// Instance-level items keyed by Swift type name (e.g. `"HSScreen"`).
    let instanceItems: [String: [APICompletionItem]]
    /// Return-type map: `"hs.screen.primary"` → `"HSScreen"`.
    let returnTypes: [String: String]

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let modules = json["modules"] as? [[String: Any]] else { return nil }

        var modItems:  [String: [APICompletionItem]] = [:]
        var instItems: [String: [APICompletionItem]] = [:]
        var retTypes:  [String: String] = [:]

        for module in modules {
            guard let moduleName = module["name"] as? String else { continue }

            let methods    = module["methods"]    as? [[String: Any]] ?? []
            let properties = module["properties"] as? [[String: Any]] ?? []

            for method in methods {
                guard let name     = method["name"]     as? String,
                      let filePath = method["filePath"] as? String else { continue }

                let params = (method["params"] as? [[String: Any]] ?? [])
                    .compactMap { $0["name"] as? String }
                let item = APICompletionItem(name: name, paramNames: params, isProperty: false)

                if Self.isModuleLevel(filePath) {
                    modItems[moduleName, default: []].append(item)
                } else {
                    instItems[Self.typeName(from: filePath), default: []].append(item)
                }

                // Record return type for instance-completion lookup
                if let returns    = method["returns"]  as? [String: Any],
                   let returnType = returns["type"]    as? String {
                    let normalized = Self.normalizeType(returnType)
                    if !normalized.isEmpty {
                        retTypes["\(moduleName).\(name)"] = normalized
                    }
                }
            }

            for prop in properties {
                guard let name     = prop["name"]     as? String,
                      let filePath = prop["filePath"] as? String else { continue }

                let item = APICompletionItem(name: name, paramNames: [], isProperty: true)
                if Self.isModuleLevel(filePath) {
                    modItems[moduleName, default: []].append(item)
                } else {
                    instItems[Self.typeName(from: filePath), default: []].append(item)
                }
            }
        }

        self.moduleItems  = modItems
        self.instanceItems = instItems
        self.returnTypes  = retTypes
    }

    /// Files from `*Module.swift` or JS enhancements (`hs.<mod>.ts`, formerly `.js`) are
    /// module-level; everything else is instance-level.
    private static func isModuleLevel(_ filePath: String) -> Bool {
        let filename = URL(fileURLWithPath: filePath).lastPathComponent
        return filename.hasSuffix("Module.swift") || filename.hasSuffix(".ts") || filename.hasSuffix(".js")
    }

    /// `"…/HSScreen.swift"` → `"HSScreen"`.
    private static func typeName(from filePath: String) -> String {
        URL(fileURLWithPath: filePath).deletingPathExtension().lastPathComponent
    }

    /// Strips `?`, `[`, `]` and discards primitive types that aren't our HS types.
    private static func normalizeType(_ type: String) -> String {
        let t = type
            .replacingOccurrences(of: "?", with: "")
            .replacingOccurrences(of: "[", with: "")
            .replacingOccurrences(of: "]", with: "")
            .trimmingCharacters(in: .whitespaces)
        let primitives: Set<String> = [
            "Bool", "Int", "Double", "Float", "String", "Void",
            "JSPromise", "NSDictionary", "NSArray",
        ]
        return primitives.contains(t) ? "" : t
    }
}
