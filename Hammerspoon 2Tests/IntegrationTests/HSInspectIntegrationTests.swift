//
//  HSInspectIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// `hs.inspect()`, `util.inspect()` and `console.log()` share one formatter, `NodeUtil.inspect`.
@Suite("hs.inspect tests")
struct HSInspectTests {

    /// `hs` is the real `ModuleRoot`, so `hs.inspect` is the production entry point.
    private static func makeHarness() -> JSTestHarness {
        let harness = JSTestHarness()
        harness.loadModuleRoot()
        return harness
    }

    @Suite("hs.inspect API structure tests")
    struct HSInspectStructureTests {
        @Test("inspect is a function")
        func testInspectIsFunction() {
            #expect(HSInspectTests.makeHarness().evalTypeOf("hs.inspect") == "function")
        }
    }

    @Suite("Hammerspoon objects")
    struct HSInspectHammerspoonObjectTests {
        @Test("A type shows its toString() instead of {}")
        func testTypeUsesToString() {
            let harness = HSInspectTests.makeHarness()
            harness.eval("var point = new HSPoint(10, 20)")
            let expected = harness.evalString("String(point)")
            #expect(expected?.hasPrefix("<HSPoint") == true)
            #expect(harness.evalString("hs.inspect(point)") == expected)
            #expect(!harness.hasException)
        }

        @Test("An array of types shows each toString()")
        func testArrayOfTypes() {
            let harness = HSInspectTests.makeHarness()
            harness.eval("var a = new HSPoint(1, 2), b = new HSPoint(3, 4)")
            let first = harness.evalString("String(a)") ?? ""
            let second = harness.evalString("String(b)") ?? ""
            #expect(harness.evalString("hs.inspect([a, b])") == "[ \(first), \(second) ]")
        }

        @Test("A module shows its toString()")
        func testModuleUsesToString() throws {
            let harness = JSTestHarness()
            harness.loadModule(HSHashModule.self, as: "hashing")
            let module = try #require(harness.evalValue("hs.hashing"))
            let expected = harness.evalString("String(hs.hashing)")
            #expect(NodeUtil.inspect(module, options: .standard) == expected)
        }

        @Test("console.log() formatting doesn't print 'undefined {}' for a type")
        func testConsoleLogFormatting() throws {
            let harness = HSInspectTests.makeHarness()
            let point = try #require(harness.evalValue("new HSPoint(10, 20)"))
            let formatted = NodeUtil.inspect(point, options: .consoleLog)
            #expect(formatted == harness.evalString("String(new HSPoint(10, 20))"))
            #expect(!formatted.contains("undefined"))
        }

        @Test("hs itself shows how many modules are loaded")
        func testModuleRoot() {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect(hs)") == "<hs: 0 modules loaded>")
            #expect(harness.evalString("String(hs)") == "<hs: 0 modules loaded>")
        }

        @Test("A plain object with a typeName key stays a plain object")
        func testPlainObjectWithTypeName() {
            #expect(HSInspectTests.makeHarness().evalString("hs.inspect({ typeName: 'x' })") == "{ typeName: 'x' }")
        }
    }

    @Suite("Values")
    struct HSInspectValueTests {
        @Test("Values render like Node's util.inspect", arguments: [
            ("true", "true"),
            ("-0", "-0"),
            ("NaN", "NaN"),
            ("undefined", "undefined"),
            ("null", "null"),
            ("[]", "[]"),
            ("({})", "{}"),
            ("({ a: 1, b: [1, 2] })", "{ a: 1, b: [ 1, 2 ] }"),
            ("({ 'a-b': 'x' })", "{ 'a-b': 'x' }"),
            ("(function named() {})", "[Function: named]"),
            ("new Map([[1, 'one']])", "Map(1) { 1 => 'one' }"),
            ("new Set([1])", "Set(1) { 1 }"),
            ("(() => { class Foo {}; return new Foo() })()", "Foo {}"),
            ("({ get x() { throw new Error('ran') } })", "{ x: [Getter] }"),
            ("10n", "10n"),
            ("Symbol('s')", "Symbol(s)"),
            ("({ s: Symbol('s') })", "{ s: Symbol(s) }"),
            ("/ab+c/g", "/ab+c/g"),
            ("(class Foo {})", "[class Foo]"),
            ("(class {})", "[class (anonymous)]"),
            ("(() => {})", "[Function (anonymous)]"),
            ("Object.create(null)", "{}"),
            ("[1, , 3]", "[ 1, <1 empty item>, 3 ]"),
            ("[1, , , 4, ,]", "[ 1, <2 empty items>, 4, <1 empty item> ]"),
            ("(() => { const e = new Error('boom'); e.stack = ''; return e })()", "Error: boom"),
            ("(() => { const e = new TypeError(); e.stack = ''; return e })()", "TypeError"),
            ("Promise.resolve(1)", "Promise { <unknown> }"),
            ("new Uint8Array([1, 2])", "Uint8Array(2) [ 1, 2 ]"),
            ("new Float64Array(0)", "Float64Array(0) []"),
            ("new BigInt64Array([5n])", "BigInt64Array(1) [ 5n ]"),
            ("({ bytes: new Uint8Array([7]) })", "{ bytes: Uint8Array(1) [ 7 ] }"),
            ("new ArrayBuffer(8)", "ArrayBuffer { byteLength: 8 }"),
            ("new DataView(new ArrayBuffer(2))", "DataView {}"),
        ])
        func testValue(expression: String, expected: String) {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect(\(expression))") == expected)
            #expect(!harness.hasException)
        }
    }

    @Suite("Errors and cycles")
    struct HSInspectErrorAndCycleTests {
        @Test("An error shows name and message, then its stack frames indented")
        func testErrorWithStack() throws {
            let harness = HSInspectTests.makeHarness()
            let text = try #require(harness.evalString("hs.inspect(new Error('boom'))"))
            let lines = text.split(separator: "\n")
            #expect(lines.first == "Error: boom")
            #expect(lines.count > 1)
            #expect(lines.dropFirst().allSatisfy { $0.hasPrefix("    at ") })
            #expect(!harness.hasException)
        }

        @Test("An error inside an object keeps its message")
        func testNestedError() throws {
            let harness = HSInspectTests.makeHarness()
            let text = try #require(harness.evalString("hs.inspect({ e: new RangeError('too big') })"))
            #expect(text.hasPrefix("{ e: RangeError: too big"))
        }

        @Test("A cycle shows as [Circular], even without a depth limit", arguments: [
            ("(() => { const a = {}; a.self = a; return a })()", "{ self: [Circular] }"),
            ("(() => { const a = []; a.push(a); return a })()", "[ [Circular] ]"),
            ("(() => { const m = new Map(); m.set('me', m); return m })()", "Map(1) { 'me' => [Circular] }"),
            ("(() => { const a = { b: {} }; a.b.a = a; return a })()", "{ b: { a: [Circular] } }"),
        ])
        func testCycle(expression: String, expected: String) {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect(\(expression), { depth: Infinity })") == expected)
            #expect(!harness.hasException)
        }

        @Test("The same object twice side by side is not a cycle")
        func testSharedObjectIsNotCircular() {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("(() => { const o = { x: 1 }; return hs.inspect([o, o]) })()") == "[ { x: 1 }, { x: 1 } ]")
        }
    }

    @Suite("Options")
    struct HSInspectOptionTests {
        @Test("A top-level string is quoted by default")
        func testTopLevelStringQuoted() {
            #expect(HSInspectTests.makeHarness().evalString("hs.inspect('Finder')") == "'Finder'")
        }

        @Test("quoteTopLevelStrings: false returns the string as it is")
        func testTopLevelStringUnquoted() {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect('Finder', { quoteTopLevelStrings: false })") == "Finder")
        }

        @Test("A nested string is always quoted")
        func testNestedStringQuoted() {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect(['Finder'], { quoteTopLevelStrings: false })") == "[ 'Finder' ]")
        }

        @Test("Nesting collapses below the given depth", arguments: [
            ("undefined", "{ a: { b: { c: [Object] } } }"),
            ("{ depth: 0 }", "{ a: [Object] }"),
            ("{ depth: Infinity }", "{ a: { b: { c: { d: 1 } } } }"),
        ])
        func testDepth(options: String, expected: String) {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect({ a: { b: { c: { d: 1 } } } }, \(options))") == expected)
        }

        @Test("Ten items go one per line by default, nine stay on one line")
        func testDefaultMultilineItemCount() {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect([1, 2, 3, 4, 5, 6, 7, 8, 9])") == "[ 1, 2, 3, 4, 5, 6, 7, 8, 9 ]")
            let lines = (1...10).map { "  \($0)" }.joined(separator: ",\n")
            #expect(harness.evalString("hs.inspect([1, 2, 3, 4, 5, 6, 7, 8, 9, 10])") == "[\n\(lines)\n]")
        }

        @Test("multilineAtItemCount sets where one item per line starts")
        func testMultilineItemCount() {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect([1, 2], { multilineAtItemCount: 3 })") == "[ 1, 2 ]")
            #expect(harness.evalString("hs.inspect({ a: 1, b: 2, c: 3 }, { multilineAtItemCount: 3 })")
                    == "{\n  a: 1,\n  b: 2,\n  c: 3\n}")
        }

        @Test("A nested multi-line list is indented one level deeper")
        func testNestedMultilineIndent() {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect({ list: [1, 2, 3] }, { multilineAtItemCount: 3 })")
                    == "{ list: [\n    1,\n    2,\n    3\n  ] }")
        }

        @Test("maxArrayLength cuts long lists and says how many items are left", arguments: [
            ("[1, 2, 3, 4]", "{ maxArrayLength: 2 }", "[ 1, 2, ... 2 more items ]"),
            ("[1, 2, 3]", "{ maxArrayLength: 2 }", "[ 1, 2, ... 1 more item ]"),
            ("[1, 2]", "{ maxArrayLength: 2 }", "[ 1, 2 ]"),
            ("[1, 2]", "{ maxArrayLength: 0 }", "[ ... 2 more items ]"),
            ("new Uint8Array([1, 2, 3])", "{ maxArrayLength: 1 }", "Uint8Array(3) [ 1, ... 2 more items ]"),
            ("new Set([1, 2, 3])", "{ maxArrayLength: 1 }", "Set(3) { 1, ... 2 more items }"),
            ("new Map([[1, 'a'], [2, 'b']])", "{ maxArrayLength: 1 }", "Map(2) { 1 => 'a', ... 1 more item }"),
            ("[1, , 3, 4]", "{ maxArrayLength: 2 }", "[ 1, <1 empty item>, ... 2 more items ]"),
        ])
        func testMaxArrayLength(expression: String, options: String, expected: String) {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect(\(expression), \(options))") == expected)
        }

        @Test("By default 1000 items are shown, the rest is counted")
        func testDefaultMaxArrayLength() throws {
            let harness = HSInspectTests.makeHarness()
            let text = try #require(harness.evalString("hs.inspect(Array.from({ length: 1050 }, (_, i) => i))"))
            let lines = text.split(separator: "\n")
            #expect(lines.count == 1003)   // "[", 1000 items, the remainder, "]"
            #expect(lines[1000] == "  999,")
            #expect(lines[1001] == "  ... 50 more items")
            // Infinity shows all 1050: "[", 1050 items, "]"
            #expect(harness.evalInt("hs.inspect(Array.from({ length: 1050 }, (_, i) => i), { maxArrayLength: Infinity }).split('\\n').length") == 1052)
        }

        @Test("Unusable option values keep the defaults")
        func testUnusableOptions() {
            let harness = HSInspectTests.makeHarness()
            #expect(harness.evalString("hs.inspect('x', { depth: -1, multilineAtItemCount: 'many', quoteTopLevelStrings: 'no' })")
                    == "'x'")
            #expect(harness.evalString("hs.inspect({ a: { b: { c: {} } } }, { depth: true })") == "{ a: { b: { c: [Object] } } }")
        }

        @Test("util.inspect() takes the same options")
        func testUtilInspectOptions() throws {
            let harness = HSInspectTests.makeHarness()
            let value = try #require(harness.evalValue("({ a: { b: 1 } })"))
            #expect(NodeUtilModule().inspect(value, ["depth": 0]) == "{ a: [Object] }")
            let string = try #require(harness.evalValue("'Finder'"))
            #expect(NodeUtilModule().inspect(string, nil) == "'Finder'")
        }
    }
}
