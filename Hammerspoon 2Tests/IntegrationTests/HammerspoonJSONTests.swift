//
//  HammerspoonJSONTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// `hammerspoonJSON(_:)` builds what Hammerspoon objects' `toJSON()` returns.
@Suite("hammerspoonJSON tests")
struct HammerspoonJSONTests {

    /// Puts `value` into the harness as `v`, so JS can look at it
    private func expose(_ value: JSValue?, in harness: JSTestHarness) {
        harness.context.setObject(value, forKeyedSubscript: "v" as NSString)
    }

    @Test("__type comes first, the fields in their order, __description last")
    func testKeyOrder() {
        let harness = JSTestHarness()
        let point = HSPoint(x: 1, y: 2)
        expose(point.hammerspoonJSON(["y": 2, "x": 1], in: harness.context), in: harness)
        #expect(harness.evalString("Object.keys(v).join(',')") == "__type,y,x,__description")
        #expect(harness.evalString("v.__type") == "HSPoint")
        #expect(harness.evalString("v.__description") == point.toString())
    }

    @Test("Without fields only the meta keys")
    func testMetaOnly() {
        let harness = JSTestHarness()
        expose(HSPoint(x: 1, y: 2).hammerspoonJSON(in: harness.context), in: harness)
        #expect(harness.evalString("JSON.stringify(v)") == "{\"__type\":\"HSPoint\",\"__description\":\"<HSPoint: (1.0, 2.0)>\"}")
    }

    @Test("A module's __type is its module name")
    func testModule() {
        let harness = JSTestHarness()
        let module = HSHashModule(engineID: UUID())
        expose(module.hammerspoonJSON(in: harness.context), in: harness)
        #expect(harness.evalString("v.__type") == "hs.hash")
        #expect(harness.evalString("v.__description") == module.toString())
    }

    @Test("Field values become JS values; NSNull gives null")
    func testFieldValues() {
        let harness = JSTestHarness()
        expose(HSPoint(x: 0, y: 0).hammerspoonJSON(
            ["text": "a", "number": 1.5, "flag": true, "missing": NSNull(), "list": [1, 2], "nested": ["k": "v"]],
            in: harness.context), in: harness)
        #expect(harness.evalString("JSON.stringify(v, (k, x) => k.startsWith('__') ? undefined : x)")
                == "{\"text\":\"a\",\"number\":1.5,\"flag\":true,\"missing\":null,\"list\":[1,2],\"nested\":{\"k\":\"v\"}}")
    }

    @Test("Without a context there is no object")
    func testNoContext() {
        #expect(HSPoint(x: 0, y: 0).hammerspoonJSON(in: nil) == nil)
    }
}
