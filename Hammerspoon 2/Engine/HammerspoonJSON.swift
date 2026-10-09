//
//  HammerspoonJSON.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

/// The object a Hammerspoon type's, module's or `hs`'s `toJSON()` returns, which
/// `JSON.stringify` serializes in its place:
///
/// ```json
/// { "__type": "HSApplication", "title": "Finder", "pid": 674, "__description": "<HSApplication: Finder (pid 674)>" }
/// ```
///
/// `__type` comes first, then the type's own fields in the given order, `__description` last. The
/// meta keys are on every Hammerspoon object, with or without fields of its own, so scripts can
/// rely on them (`jq -r '.__description'`); their `__` prefix keeps them apart from real fields
/// (`HSEventTapEvent.type`). `hs.jsonData()` and `hs2 --json-data` leave them out.
///
/// A `JSValue` rather than a dictionary, so the keys keep this order.
/// - Parameters:
///   - type: `typeName` of a type, `moduleName` of a module, `hs` for the root
///   - description: The object's `toString()`
///   - fields: The type's own fields, in order; `NSNull()` for a missing value gives `null`
///   - context: The context to create the object in: the one calling `toJSON()`
/// - Returns: The object, or nil without a context
func hammerspoonJSONObject(type: String, description: String, fields: KeyValuePairs<String, Any>,
                           in context: JSContext?) -> JSValue? {
    guard let context, let object = JSValue(newObjectIn: context) else { return nil }
    object.setValue(type, forProperty: "__type")
    for (key, value) in fields {
        object.setValue(value, forProperty: key)
    }
    object.setValue(description, forProperty: "__description")
    return object
}

extension HSTypeAPI {
    /// What `toJSON()` returns: the meta keys around the type's own `fields` (see
    /// ``hammerspoonJSONObject(type:description:fields:in:)``).
    /// - Parameters:
    ///   - fields: The type's own fields, in order; none for just the meta keys
    ///   - context: Defaults to the context calling `toJSON()`
    func hammerspoonJSON(_ fields: KeyValuePairs<String, Any> = [:],
                         in context: JSContext? = JSContext.current()) -> JSValue? {
        hammerspoonJSONObject(type: typeName, description: toString(), fields: fields, in: context)
    }
}

extension HSModuleAPI {
    /// What `toJSON()` returns: the meta keys around the module's own `fields` (see
    /// ``hammerspoonJSONObject(type:description:fields:in:)``).
    /// - Parameters:
    ///   - fields: The module's own fields, in order; none for just the meta keys
    ///   - context: Defaults to the context calling `toJSON()`
    func hammerspoonJSON(_ fields: KeyValuePairs<String, Any> = [:],
                         in context: JSContext? = JSContext.current()) -> JSValue? {
        hammerspoonJSONObject(type: moduleName, description: toString(), fields: fields, in: context)
    }
}
