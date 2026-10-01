/// Swift type (as written in the signature) -> TypeScript type.
/// Same mapping as scripts/generate-typescript.js's swiftTypeToTS.
enum TypeMapper {
    private static let scalars: [String: String] = [
        "String": "string",
        "Int": "number",
        "Double": "number",
        "Float": "number",
        "Bool": "boolean",
        "TimeInterval": "number",
        "UInt32": "number",
        "Int32": "number",
        "Int64": "number",
        "UInt16": "number",
        "UInt64": "number",
        "NSNumber": "number",
        "NSDate": "Date",
        "Any": "any",
        "Void": "void",
        // A JSValue that isn't a JSFunction/JSPromise is a deliberately dynamic
        // value with no single concrete type.
        "JSValue": "any",
        // Untyped Foundation collections bridged from JavaScript arrays/objects.
        "NSArray": "any[]",
        "NSDictionary": "Record<string, any>",
    ]

    static func ts(_ swiftType: String?, promiseType: String? = nil) -> String {
        guard let swiftType, !swiftType.trimmed.isEmpty else { return "any" }
        let s = swiftType.trimmed

        // JSFunction? must be parenthesised before `| null`, or TypeScript reads
        // it as a function returning `any | null`.
        if s == "JSFunction" || s == "JSFunction?" {
            let fn = "(...args: any[]) => any"
            return s.hasSuffix("?") ? "(\(fn)) | null" : fn
        }

        // JSPromise is a JSValue at runtime; its element type comes from a
        // `{Promise<T>}` annotation (or is unknown).
        if s == "JSPromise" || s == "JSPromise?" {
            return "Promise<\(promiseType.map { ts($0) } ?? "any")>"
        }

        // Swift nil bridges to JS null (not undefined).
        if s.hasSuffix("?") {
            return "\(ts(String(s.dropLast()))) | null"
        }

        if s.hasPrefix("["), s.hasSuffix("]") {
            let inner = String(s.dropFirst().dropLast()).trimmed
            if let colon = topLevelColon(inner) {
                let key = String(inner[..<colon]).trimmed
                let value = String(inner[inner.index(after: colon)...]).trimmed
                return "Record<\(ts(key)), \(ts(value))>"
            }
            return "\(ts(inner))[]"
        }

        return scalars[s] ?? s
    }

    /// The first `:` at bracket depth 0 (distinguishes `[K: V]` from `[[K: V]]`).
    private static func topLevelColon(_ s: String) -> String.Index? {
        var depth = 0
        for i in s.indices {
            switch s[i] {
            case "[": depth += 1
            case "]": depth -= 1
            case ":" where depth == 0: return i
            default: break
            }
        }
        return nil
    }
}
