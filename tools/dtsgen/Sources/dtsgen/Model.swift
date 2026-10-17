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
    /// From `@available(*, deprecated, …)`: `nil` when not deprecated, else the reason (may be empty).
    var deprecation: String?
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
    /// From `@available(*, deprecated, …)` on the protocol: the whole type or module.
    var deprecation: String?
    var members: [Member]
    var file: String

    /// HSWindowAPI -> HSWindow
    var typeName: String {
        name.hasSuffix("API") ? String(name.dropLast(3)) : name
    }
}

/// A Swift `enum X: String`: the names a string parameter may have. Emitted as
/// `type X = "a" | "b"` when a `{X}` type annotation names it, so the list is written
/// once, in Swift, and the signatures stay short.
struct StringEnum {
    var name: String
    /// The raw values, in declaration order
    var cases: [String]
    var doc: DocComment
    var file: String
    var line: Int
}

/// Everything generated under one JavaScript namespace.
struct Namespace {
    var name: String
    var description: String = ""
    /// Set when the module's protocol is deprecated.
    var deprecation: String?
    var methods: [Member] = []
    var properties: [Member] = []
    var types: [ProtocolInfo] = []

    var isEmpty: Bool { methods.isEmpty && properties.isEmpty && types.isEmpty }
}
