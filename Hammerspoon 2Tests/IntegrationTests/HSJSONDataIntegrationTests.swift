//
//  HSJSONDataIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// `hs.jsonData` is `JSON.stringify` without the `__` meta keys Hammerspoon objects add.
@Suite("hs.jsonData tests")
struct HSJSONDataTests {

    /// `hs` is the real `ModuleRoot`, so `hs.jsonData` is the production entry point.
    private static func makeHarness() -> JSTestHarness {
        let harness = JSTestHarness()
        harness.loadModuleRoot()
        return harness
    }

    @Test("jsonData is a function")
    func testIsFunction() {
        #expect(HSJSONDataTests.makeHarness().evalTypeOf("hs.jsonData") == "function")
    }

    @Test("Values serialize like JSON.stringify, without __ keys at any level", arguments: [
        ("{ a: 1, __x: 2 }", "{\"a\":1}"),
        ("{ list: [{ __type: 'X', v: 1 }], n: null }", "{\"list\":[{\"v\":1}],\"n\":null}"),
        ("[1, 'a', true]", "[1,\"a\",true]"),
        ("'Finder'", "\"Finder\""),
        ("{ toJSON() { return { __type: 'T', data: 2 } } }", "{\"data\":2}"),
    ])
    func testSerialize(value: String, expected: String) {
        let harness = HSJSONDataTests.makeHarness()
        #expect(harness.evalString("hs.jsonData(\(value))") == expected)
        #expect(!harness.hasException)
    }

    @Test("indent works like JSON.stringify's third argument")
    func testIndent() {
        let harness = HSJSONDataTests.makeHarness()
        #expect(harness.evalString("hs.jsonData({ a: [1], __m: 0 }, 2)") == "{\n  \"a\": [\n    1\n  ]\n}")
    }

    @Test("A value JSON has no form for gives undefined, as JSON.stringify does")
    func testNoForm() {
        let harness = HSJSONDataTests.makeHarness()
        #expect(harness.evalTypeOf("hs.jsonData(undefined)") == "undefined")
        #expect(harness.evalTypeOf("hs.jsonData(() => 1)") == "undefined")
    }

    @Test("What JSON.stringify can't serialize throws to the caller")
    func testThrows() {
        let harness = HSJSONDataTests.makeHarness()
        #expect(harness.evalString("""
            (() => {
                const a = {}; a.self = a
                try { hs.jsonData(a); return 'no error' } catch (e) { return e.name }
            })()
            """) == "TypeError")
        #expect(harness.evalString("(() => { try { hs.jsonData(10n); return 'no error' } catch (e) { return e.name } })()") == "TypeError")
    }
}
