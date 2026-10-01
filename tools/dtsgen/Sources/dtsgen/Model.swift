/// One parameter of a bridged method, as read from the Swift signature.
struct Param {
    var name: String
    var swiftType: String
    var doc: DocComment.ParamDoc?
    /// The implementation declares a default value (`= …`), so JavaScript may omit it.
    var hasImplDefault = false
    var isRest = false
    /// Set for `VARIADIC(name: type)` params: already a TypeScript type.
    var tsTypeOverride: String?
}

/// A method, initializer or property of a JSExport protocol.
struct Member {
    enum Kind { case method, initializer, property }

    var kind: Kind
    var name: String
    var isStatic = false
    var params: [Param] = []
    var swiftReturnType: String?
    /// Properties: `{ get set }`.
    var isWritable = false
    /// Properties: `{Type}` on the first doc line.
    var propertyTSType: String?
    var doc: DocComment
    var file: String
    var line: Int

    var skipDocs: Bool { doc.skipDocs }
}

/// A JSExport protocol: either a module API (members of `hs.<module>`) or a
/// bridged type (`HSTypeAPI`, emitted as `declare class`).
struct ProtocolInfo {
    var name: String
    var isType: Bool
    var doc: DocComment
    var members: [Member]
    var file: String

    /// HSWindowAPI -> HSWindow
    var typeName: String {
        name.hasSuffix("API") ? String(name.dropLast(3)) : name
    }
}

/// Everything generated under one JavaScript namespace.
struct Namespace {
    var name: String
    var description: String = ""
    var methods: [Member] = []
    var properties: [Member] = []
    var types: [ProtocolInfo] = []

    var isEmpty: Bool { methods.isEmpty && properties.isEmpty && types.isEmpty }
}
