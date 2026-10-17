import Foundation

// dtsgen --repo <root> --out <dir> [--exports <enhancement-exports.json>] [--source-url <base>]
//
// Writes <dir>/swift.d.ts (the Swift-bridged API) and <dir>/swift.internal.d.ts
// (SKIP_DOCS bridging helpers, only for type-checking the enhancements).

struct Options {
    var repo = FileManager.default.currentDirectoryPath
    var out = "build/generated/dts"
    var exports: String?
    var sourceURL = "https://github.com/cmsj/Hammerspoon2/blob/main"

    init(_ args: [String]) throws {
        var it = args.makeIterator()
        while let arg = it.next() {
            switch arg {
            case "--repo": repo = it.next() ?? repo
            case "--out": out = it.next() ?? out
            case "--exports": exports = it.next()
            case "--source-url": sourceURL = it.next() ?? sourceURL
            default: throw DtsgenError("unknown argument: \(arg)")
            }
        }
    }
}

struct DtsgenError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Directory names that differ from their public JS module names (see HSMIDIModule.swift).
let moduleNameOverrides = ["hs.filesystem": "hs.fs", "hs.midi_": "hs.midi"]
/// Protocols documented under a namespace other than their directory's (Modules/node/).
let protocolNamespaceOverrides = ["NodeUtilModuleAPI": "util"]

func swiftFiles(in dir: URL, recursive: Bool) -> [URL] {
    let fm = FileManager.default
    guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
    var result: [URL] = []
    for url in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        if isDir {
            if recursive { result += swiftFiles(in: url, recursive: true) }
        } else if url.pathExtension == "swift" {
            result.append(url)
        }
    }
    return result
}

func run() throws {
    let options = try Options(Array(CommandLine.arguments.dropFirst()))
    let repo = URL(fileURLWithPath: options.repo).standardizedFileURL
    let app = repo.appendingPathComponent("Hammerspoon 2")
    let relative = { (url: URL) in String(url.standardizedFileURL.path.dropFirst(repo.path.count + 1)) }

    // Pass 1: parse every Swift file of the app, so implementation defaults can
    // be resolved across files.
    let index = ImplementationIndex()
    var sources: [String: Extractor.Source] = [:]
    for url in swiftFiles(in: app, recursive: true) {
        let source = try Extractor.Source(url: url, relativePath: relative(url))
        index.record(source.tree)
        sources[source.relativePath] = source
    }
    var problems: [String] = []
    func parsed(_ url: URL) -> ParsedFile {
        let file = Extractor.parse(sources[relative(url)]!, index: index)
        problems += file.problems
        return file
    }

    var internalMembers: [String: [Member]] = [:]
    func split(_ members: [Member], into ns: String) -> [Member] {
        internalMembers[ns, default: []] += members.filter(\.skipDocs)
        return members.filter { !$0.skipDocs }
    }

    // Root `hs` namespace: only documented members (the module accessors are undocumented).
    var root = Namespace(name: "hs", description: "Root Hammerspoon namespace")
    for proto in parsed(app.appendingPathComponent("Engine/ModuleRoot.swift")).protocols where proto.name == "ModuleRootAPI" {
        let documented = proto.members.filter { !$0.skipDocs && !$0.doc.isEmpty }
        root.methods += documented.filter { $0.kind == .method }
        root.properties += documented.filter { $0.kind == .property }
    }

    // Modules
    var namespaces: [Namespace] = []
    let modulesDir = app.appendingPathComponent("Modules")
    let moduleDirs = ((try? FileManager.default.contentsOfDirectory(atPath: modulesDir.path)) ?? []).sorted()
    for dirName in moduleDirs {
        let dir = modulesDir.appendingPathComponent(dirName)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { continue }
        let moduleName = moduleNameOverrides[dirName] ?? dirName

        var byName: [String: Namespace] = [moduleName: Namespace(name: moduleName)]
        var order = [moduleName]
        var moduleDoc: DocComment?
        for url in swiftFiles(in: dir, recursive: true) {
            let file = parsed(url)
            if let doc = file.moduleDoc, moduleDoc == nil || url.lastPathComponent.contains("Module.swift") {
                moduleDoc = doc
            }
            for proto in file.protocols {
                if proto.isType {
                    byName[moduleName]!.types.append(proto)
                    continue
                }
                let target = protocolNamespaceOverrides[proto.name] ?? moduleName
                if byName[target] == nil {
                    byName[target] = Namespace(name: target)
                    order.append(target)
                }
                if target != moduleName, byName[target]!.description.isEmpty {
                    byName[target]!.description = proto.doc.description
                }
                if let deprecation = proto.deprecation { byName[target]!.deprecation = deprecation }
                let members = split(proto.members, into: target)
                byName[target]!.methods += members.filter { $0.kind == .method }
                byName[target]!.properties += members.filter { $0.kind == .property }
            }
        }
        if let moduleDoc { byName[moduleName]!.description = moduleDoc.description }
        namespaces += order.compactMap { byName[$0] }.filter { !$0.isEmpty }
    }
    // `hs` right after `console`, as before.
    let consoleIndex = namespaces.firstIndex { $0.name == "console" }.map { $0 + 1 } ?? 0
    namespaces.insert(root, at: consoleIndex)

    // Global types (Engine/Types)
    let types = swiftFiles(in: app.appendingPathComponent("Engine/Types"), recursive: false)
        .flatMap { parsed($0).protocols }

    // Every one at once, as `path:line: error: …`, which Xcode shows at the line.
    guard problems.isEmpty else {
        throw DtsgenError("unsupported declarations:\n" + problems.map { "\(repo.path)/\($0)" }.joined(separator: "\n"))
    }

    let typeNameProblems = index.typeNameProblems(declaredClasses: Set((types + namespaces.flatMap(\.types)).map(\.typeName)))
    guard typeNameProblems.isEmpty else {
        throw DtsgenError("typeName mismatch:\n  " + typeNameProblems.joined(separator: "\n  "))
    }

    var exports: [String: Set<String>] = [:]
    if let path = options.exports {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        exports = try JSONDecoder().decode([String: [String]].self, from: data).mapValues(Set.init)
    }

    let emitter = Emitter(sourceBaseURL: options.sourceURL, enhancementExports: exports)
    let out = URL(fileURLWithPath: options.out, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let stringEnums = sources.keys.sorted().flatMap { Extractor.stringEnums(in: sources[$0]!) }
    try emitter.publicDeclarations(types: types, namespaces: namespaces, stringEnums: stringEnums)
        .write(to: out.appendingPathComponent("swift.d.ts"), atomically: true, encoding: .utf8)
    try emitter.internalDeclarations(namespaces: namespaces, internalMembers: internalMembers)
        .write(to: out.appendingPathComponent("swift.internal.d.ts"), atomically: true, encoding: .utf8)

    let memberCount = namespaces.reduce(0) { $0 + $1.methods.count + $1.properties.count }
        + (types + namespaces.flatMap(\.types)).reduce(0) { $0 + $1.members.filter { !$0.skipDocs }.count }
    print("dtsgen: \(sources.count) Swift files, \(namespaces.count) namespaces, \(types.count + namespaces.flatMap(\.types).count) types, \(memberCount) members -> \(out.path)")
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("dtsgen: error: \(error)\n".utf8))
    exit(1)
}
