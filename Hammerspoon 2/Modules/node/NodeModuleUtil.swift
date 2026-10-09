//
//  NodeModuleUtil.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore
import JavaScriptCoreExtras

/// How ``NodeUtil/inspect(_:options:)`` lays out a value.
///
/// Every caller states all values; the presets below are the documented defaults.
struct InspectOptions {
    /// How many levels of nested objects/arrays are expanded before collapsing them to a
    /// placeholder like `[Object]`
    var depth: Int
    /// When an array, object, `Map` or `Set` has at least this many items, each item goes
    /// on its own line
    var multilineAtItemCount: Int
    /// How many items of an array, typed array, `Map` or `Set` are shown; the rest becomes
    /// `... 900 more items`
    var maxArrayLength: Int
    /// Whether a string at the top level is shown in quotes (`'Finder'`) or as it is (`Finder`)
    var quoteTopLevelStrings: Bool

    /// `hs.inspect()` and `util.inspect()` without options. `depth` matches Node's default;
    /// `maxArrayLength` is higher than Node's 100, so lists like all running apps stay whole.
    static let standard = InspectOptions(depth: 2, multilineAtItemCount: 10, maxArrayLength: 1000,
                                         quoteTopLevelStrings: true)

    /// `console.log()`: like ``standard``, but a string argument prints as it is
    static let consoleLog = InspectOptions(depth: 2, multilineAtItemCount: 10, maxArrayLength: 1000,
                                           quoteTopLevelStrings: false)

    /// Results of code typed in the Console or sent from hs2: two levels deeper than
    /// ``standard``, since a result is looked at on purpose
    static let runCode = InspectOptions(depth: 4, multilineAtItemCount: 10, maxArrayLength: 1000,
                                        quoteTopLevelStrings: true)

    /// Reads the options object JS passes to `hs.inspect()`/`util.inspect()`; a missing or
    /// unusable key keeps the value from `defaults`.
    /// - Parameters:
    ///   - dictionary: The JS options object, eg. `{ depth: 4 }`
    ///   - defaults: The values for keys the object doesn't set
    init(_ dictionary: [String: Any]?, defaults: InspectOptions) {
        self = defaults
        guard let dictionary else { return }
        if let depth = Self.count(dictionary["depth"]) { self.depth = depth }
        if let itemCount = Self.count(dictionary["multilineAtItemCount"]) { multilineAtItemCount = itemCount }
        if let maxLength = Self.count(dictionary["maxArrayLength"]) { maxArrayLength = maxLength }
        if let quote = Self.boolean(dictionary["quoteTopLevelStrings"]) { quoteTopLevelStrings = quote }
    }

    init(depth: Int, multilineAtItemCount: Int, maxArrayLength: Int, quoteTopLevelStrings: Bool) {
        self.depth = depth
        self.multilineAtItemCount = multilineAtItemCount
        self.maxArrayLength = maxArrayLength
        self.quoteTopLevelStrings = quoteTopLevelStrings
    }

    /// A JS `true`/`false`. Swift's `as? Bool` would also accept any number.
    private static func boolean(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, isBoolean(number) else { return nil }
        return number.boolValue
    }

    /// A non-negative whole number from JS; `Infinity` means "no limit"
    private static func count(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, !isBoolean(number) else { return nil }
        let double = number.doubleValue
        if double == .infinity { return Int.max }
        guard double.isFinite, double >= 0 else { return nil }
        return Int(double)
    }

    private static func isBoolean(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }
}

/// A partial re-implementation of Node.js's `util` module.
///
/// Hammerspoon 2 is expected to grow more of Node's standard library surface over time
/// (eg. `fs`, `path`, `events`); this "node" directory groups those re-implementations
/// together, separately from the `hs.*` module namespace.
enum NodeUtil {
    /// Formats a value for human-readable display, similar to Node's `util.inspect`.
    ///
    /// Values are recursively formatted the way Node/browser consoles render them: nested
    /// strings are quoted, objects render as `{ key: value }`, arrays as `[ item, item ]`,
    /// functions as `[Function: name]`, Hammerspoon objects by their own `toString()`
    /// (`<HSApplication: Finder (pid 674)>`), and so on.
    ///
    /// - Parameters:
    ///   - value: The value to format.
    ///   - options: Depth, line breaks and quoting of a top-level string.
    /// - Returns: A formatted string.
    /// A Hammerspoon type's, module's or `hs`'s own `toString()` (`<HSApplication: Finder (pid 674)>`),
    /// or nil for any other value. The `in` checks come first: they run no getters and spare plain
    /// objects the `toObject()` conversion.
    static func hammerspoonDescription(_ value: JSValue) -> String? {
        guard value.isObject, !value.isFunction,
              value.hasProperty("typeName") || value.hasProperty("moduleName") || value.hasProperty("inspect"),
              let object = value.toObject(),
              object is HSTypeAPI || object is HSModuleAPI || object is ModuleRoot else { return nil }
        return value.invokeMethod("toString", withArguments: [])?.toString()
    }

    /// `HSApplication` for a Hammerspoon type, `hs.application` for a module, `hs` for `hs` itself.
    static func hammerspoonTypeName(_ value: JSValue) -> String {
        switch value.toObject() {
        case let type as HSTypeAPI: return type.typeName
        case let module as HSModuleAPI: return module.moduleName
        default: return "hs"
        }
    }

    static func inspect(_ value: JSValue, options: InspectOptions) -> String {
        if value.isString, !options.quoteTopLevelStrings { return value.toString() ?? "" }
        return Formatter(options: options).format(value, depth: options.depth, indent: "")
    }

    /// Formats one value. A class, so the stack of objects being formatted (for spotting
    /// cycles) can be pushed and popped while recursing.
    private final class Formatter {
        let options: InspectOptions
        /// The objects/arrays/Maps/Sets currently being formatted, outermost first
        private var ancestors: [JSValue] = []

        init(options: InspectOptions) {
            self.options = options
        }

        func format(_ value: JSValue, depth: Int, indent: String) -> String {
            if value.isUndefined { return "undefined" }
            if value.isNull { return "null" }
            if value.isBoolean { return value.toBool() ? "true" : "false" }
            if value.isNumber { return formatNumber(value) }
            if value.isBigInt { return "\(value.toString() ?? "")n" }
            if value.isString { return quoted(value.toString() ?? "") }
            // A symbol can't be converted to a string implicitly; JSValue.toString() would throw
            if value.isSymbol { return value.invokeMethod("toString", withArguments: [])?.toString() ?? "Symbol()" }
            if value.isFunction { return formatFunction(value) }
            if isCircular(value) { return "[Circular]" }
            if value.isDate { return formatDate(value) }
            if value.isInstanceOf(className: "RegExp") {
                return value.invokeMethod("toString", withArguments: [])?.toString() ?? "RegExp"
            }
            if value.isInstanceOf(className: "Error") { return formatError(value, indent: indent) }
            // JavaScriptCore's public API can't read a promise's state or value synchronously
            if value.isInstanceOf(className: "Promise") { return "Promise { <unknown> }" }
            if value.isInstanceOf(className: "ArrayBuffer") { return formatArrayBuffer(value) }
            if isTypedArray(value) { return formatTypedArray(value, depth: depth, indent: indent) }
            if value.isSet { return nested(value) { formatSet(value, depth: depth, indent: indent) } }
            if value.isInstanceOf(className: "Map") { return nested(value) { formatMap(value, depth: depth, indent: indent) } }
            if value.isArray { return nested(value) { formatArray(value, depth: depth, indent: indent) } }
            // Hammerspoon objects have no own properties; without this they'd show as {}
            if let description = NodeUtil.hammerspoonDescription(value) { return description }
            if value.isObject { return nested(value) { formatObject(value, depth: depth, indent: indent) } }
            return value.toString() ?? "undefined"
        }

        /// Whether `value` is one of the objects it is nested in. Without this, a self-referencing
        /// object with `depth: Infinity` would recurse until the stack overflows.
        private func isCircular(_ value: JSValue) -> Bool {
            value.isObject && ancestors.contains { $0.isEqual(to: value) }
        }

        private func nested(_ value: JSValue, _ body: () -> String) -> String {
            ancestors.append(value)
            defer { ancestors.removeLast() }
            return body()
        }

        private func formatNumber(_ value: JSValue) -> String {
            let double = value.toDouble()
            if double == 0, double.sign == .minus { return "-0" }
            return value.toString() ?? "\(double)"
        }

        private func formatDate(_ value: JSValue) -> String {
            // `toISOString()` throws a RangeError for an invalid date instead of returning
            // anything, so check validity with `getTime()` (which just returns NaN) first.
            let time = value.invokeMethod("getTime", withArguments: [])?.toDouble() ?? .nan
            guard time.isFinite else { return "Invalid Date" }
            return value.invokeMethod("toISOString", withArguments: [])?.toString() ?? "Invalid Date"
        }

        /// `Error: message` and the stack below it, indented. Unlike V8, JavaScriptCore's
        /// `stack` holds only the frames (`name@file:line:column`), not the message.
        private func formatError(_ value: JSValue, indent: String) -> String {
            let name = stringProperty(value, "name") ?? "Error"
            let message = stringProperty(value, "message") ?? ""
            let header = message.isEmpty ? name : "\(name): \(message)"
            guard let stack = stringProperty(value, "stack"), !stack.isEmpty else { return header }
            if stack.hasPrefix(header) { return stack }
            let frames = stack.split(separator: "\n", omittingEmptySubsequences: true)
                .map { "\(indent)    at \($0)" }
            return ([header] + frames).joined(separator: "\n")
        }

        private func stringProperty(_ value: JSValue, _ key: String) -> String? {
            guard let property = value.objectForKeyedSubscript(key), property.isString else { return nil }
            return property.toString()
        }

        private func formatFunction(_ value: JSValue) -> String {
            let name = stringProperty(value, "name") ?? ""
            let isClass = (value.toString() ?? "").hasPrefix("class")
            if isClass { return name.isEmpty ? "[class (anonymous)]" : "[class \(name)]" }
            return name.isEmpty ? "[Function (anonymous)]" : "[Function: \(name)]"
        }

        /// Runs of holes in a sparse array show as `<2 empty items>`, as in Node.
        private func formatArray(_ value: JSValue, depth: Int, indent: String) -> String {
            guard depth >= 0 else { return "[Array]" }
            let length = Int(value.objectForKeyedSubscript("length")?.toInt32() ?? 0)
            guard length > 0 else { return "[]" }
            let objectConstructor = value.context.objectForKeyedSubscript("Object")
            var items: [String] = []
            var holes = 0
            func flushHoles() {
                guard holes > 0 else { return }
                items.append("<\(holes) empty item\(holes == 1 ? "" : "s")>")
                holes = 0
            }
            let shown = min(length, options.maxArrayLength)
            for index in 0..<shown {
                let key = String(index)
                guard value.hasProperty(key) else {
                    holes += 1
                    continue
                }
                flushHoles()
                items.append(formatProperty(value, key: key, depth: depth - 1, indent: indent + "  ",
                                            objectConstructor: objectConstructor))
            }
            flushHoles()
            appendRemainder(to: &items, total: length, shown: shown)
            return wrap(items, open: "[", close: "]", indent: indent)
        }

        /// `Uint8Array`, `Float64Array`, … (but not `DataView`, which is a view without items)
        private func isTypedArray(_ value: JSValue) -> Bool {
            guard let isView = value.context.objectForKeyedSubscript("ArrayBuffer")?
                    .invokeMethod("isView", withArguments: [value]), isView.toBool() else { return false }
            return !value.isInstanceOf(className: "DataView")
        }

        /// `Uint8Array(3) [ 1, 2, 3 ]`, as in Node
        private func formatTypedArray(_ value: JSValue, depth: Int, indent: String) -> String {
            let name = constructorPrefix(value).trimmingCharacters(in: .whitespaces)
            let typeName = name.isEmpty ? "TypedArray" : name
            guard depth >= 0 else { return "[\(typeName)]" }
            let length = Int(value.objectForKeyedSubscript("length")?.toInt32() ?? 0)
            guard length > 0 else { return "\(typeName)(0) []" }
            let shown = min(length, options.maxArrayLength)
            var items = (0..<shown).map { index in
                format(value.atIndex(index), depth: depth - 1, indent: indent + "  ")
            }
            appendRemainder(to: &items, total: length, shown: shown)
            return wrap(items, open: "\(typeName)(\(length)) [", close: "]", indent: indent)
        }

        /// The bytes of an `ArrayBuffer` can only be read through a view, so only its size is shown
        private func formatArrayBuffer(_ value: JSValue) -> String {
            let byteLength = value.objectForKeyedSubscript("byteLength")?.toInt32() ?? 0
            return "ArrayBuffer { byteLength: \(byteLength) }"
        }

        private func formatSet(_ value: JSValue, depth: Int, indent: String) -> String {
            let items = forEachValues(value)
            guard depth >= 0 else { return "[Set]" }
            guard !items.isEmpty else { return "Set(0) {}" }
            var formatted = items.prefix(options.maxArrayLength).map { format($0, depth: depth - 1, indent: indent + "  ") }
            appendRemainder(to: &formatted, total: items.count, shown: formatted.count)
            return wrap(formatted, open: "Set(\(items.count)) {", close: "}", indent: indent)
        }

        private func formatMap(_ value: JSValue, depth: Int, indent: String) -> String {
            guard depth >= 0 else { return "[Map]" }
            var entries: [(key: JSValue, value: JSValue)] = []
            let collect: @convention(block) (JSValue, JSValue) -> Void = { entryValue, entryKey in
                entries.append((entryKey, entryValue))
            }
            unsafe value.invokeMethod("forEach", withArguments: [unsafeBitCast(collect, to: JSValue.self)])
            guard !entries.isEmpty else { return "Map(0) {}" }
            let inner = indent + "  "
            var formatted = entries.prefix(options.maxArrayLength).map {
                "\(format($0.key, depth: depth - 1, indent: inner)) => \(format($0.value, depth: depth - 1, indent: inner))"
            }
            appendRemainder(to: &formatted, total: entries.count, shown: formatted.count)
            return wrap(formatted, open: "Map(\(entries.count)) {", close: "}", indent: indent)
        }

        /// `... 900 more items` for what ``InspectOptions/maxArrayLength`` cut off
        private func appendRemainder(to items: inout [String], total: Int, shown: Int) {
            let remaining = total - shown
            guard remaining > 0 else { return }
            items.append("... \(remaining) more item\(remaining == 1 ? "" : "s")")
        }

        private func forEachValues(_ value: JSValue) -> [JSValue] {
            var values: [JSValue] = []
            let collect: @convention(block) (JSValue) -> Void = { values.append($0) }
            unsafe value.invokeMethod("forEach", withArguments: [unsafeBitCast(collect, to: JSValue.self)])
            return values
        }

        private func formatObject(_ value: JSValue, depth: Int, indent: String) -> String {
            guard depth >= 0 else { return "[Object]" }
            let prefix = constructorPrefix(value)
            let objectConstructor = value.context.objectForKeyedSubscript("Object")
            let keysValue = objectConstructor?.invokeMethod("keys", withArguments: [value])
            let keys = (keysValue?.toArray() as? [String]) ?? []
            guard !keys.isEmpty else { return "\(prefix){}" }
            let entries = keys.map { key -> String in
                let formatted = formatProperty(value, key: key, depth: depth - 1, indent: indent + "  ",
                                               objectConstructor: objectConstructor)
                return "\(formatKey(key)): \(formatted)"
            }
            return wrap(entries, open: "\(prefix){", close: "}", indent: indent)
        }

        /// `[ a, b ]` on one line, or one item per line once there are
        /// ``InspectOptions/multilineAtItemCount`` items.
        private func wrap(_ items: [String], open: String, close: String, indent: String) -> String {
            guard items.count >= options.multilineAtItemCount else {
                return "\(open) \(items.joined(separator: ", ")) \(close)"
            }
            let inner = indent + "  "
            let lines = items.map { inner + $0 }.joined(separator: ",\n")
            return "\(open)\n\(lines)\n\(indent)\(close)"
        }

        /// Formats a single own property without invoking user-defined getters: Node's
        /// `util.inspect` doesn't execute getters by default, since merely logging an object
        /// shouldn't be able to run arbitrary code, mutate state, or throw. A getter (or
        /// getter/setter pair) is shown as a placeholder instead of being read.
        private func formatProperty(
            _ value: JSValue,
            key: String,
            depth: Int,
            indent: String,
            objectConstructor: JSValue?
        ) -> String {
            // Reading a key of a JS `undefined` throws, so only look into a real descriptor
            if let descriptor = objectConstructor?.invokeMethod("getOwnPropertyDescriptor", withArguments: [value, key]),
               descriptor.isObject,
               let getter = descriptor.objectForKeyedSubscript("get"), getter.isFunction {
                let hasSetter = descriptor.objectForKeyedSubscript("set")?.isFunction ?? false
                return hasSetter ? "[Getter/Setter]" : "[Getter]"
            }
            return format(value.objectForKeyedSubscript(key), depth: depth, indent: indent)
        }

        /// `Foo { … }` for an instance of class `Foo`; nothing for plain objects. Objects without
        /// a prototype (`Object.create(null)`) have no `constructor` at all, and bridged Swift
        /// objects have one without a `name`.
        private func constructorPrefix(_ value: JSValue) -> String {
            guard let constructor = value.objectForKeyedSubscript("constructor"), constructor.isObject,
                  let name = stringProperty(constructor, "name"),
                  !name.isEmpty, name != "Object"
            else { return "" }
            return "\(name) "
        }

        private func formatKey(_ key: String) -> String {
            let isValidIdentifier = key.range(of: "^[A-Za-z_$][A-Za-z0-9_$]*$", options: .regularExpression) != nil
            return isValidIdentifier ? key : quoted(key)
        }

        private func quoted(_ string: String) -> String {
            let escaped = string
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: "\\n")
            return "'\(escaped)'"
        }
    }
}

// MARK: - JSExport

/// The JS-facing surface of Node's `util` module, reachable as `require('util')`.
@objc protocol NodeUtilModuleAPI: JSExport {
    /// Returns a string representation of a value, intended for debugging.
    ///
    /// Objects, arrays, `Map`/`Set`, functions, dates, errors and Hammerspoon objects are
    /// formatted the way Node/browser consoles render them. Same as `hs.inspect()`.
    /// - Parameter value: The value to format.
    /// - Parameter options?: {{depth?: number, multilineAtItemCount?: number, maxArrayLength?: number, quoteTopLevelStrings?: boolean}} Defaults: `depth` 2, `multilineAtItemCount` 10, `maxArrayLength` 1000, `quoteTopLevelStrings` true.
    /// - Returns: A formatted string.
    /// - Example: `util.inspect({ a: 1, b: [1, 2, 3] }) // "{ a: 1, b: [ 1, 2, 3 ] }"`
    @objc func inspect(_ value: JSValue, _ options: [String: Any]?) -> String
}

/// Backs the `util` object returned by `require('util')`. See ``NodeUtil`` for the
/// underlying formatting logic.
@objc class NodeUtilModule: NSObject, NodeUtilModuleAPI {
    @objc func inspect(_ value: JSValue, _ options: [String: Any]?) -> String {
        NodeUtil.inspect(value, options: InspectOptions(options, defaults: .standard))
    }
}
