//
//  RunCodeTests.swift
//  Hammerspoon 2Tests
//

import Testing
import Foundation
@testable import Hammerspoon_2

/// `JSEngine.runCode` is the one path for code sent from the Console or hs2. It runs in the test
/// host's shared `JSEngine` and logs into the shared `HammerspoonLog`, so each test passes its own
/// `origin` and only looks at the entries carrying it; other suites' logging can't interfere.
/// Names defined in the shared context get a unique suffix, as `let` can't be declared twice.
@Suite("runCode tests", .serialized)
@MainActor
struct RunCodeTests {
    /// A session identity of this test's own, standing in for an hs2 connection
    private let session = NSObject()
    private var origin: ObjectIdentifier { ObjectIdentifier(session) }
    private let suffix = UUID().uuidString.prefix(8)

    /// Runs `code` as this test's session and returns what it logged, in order
    private func run(_ code: String, output: RunCodeOutput = .none)
        -> (text: String?, isError: Bool, entries: [HammerspoonLogEntry]) {
        let before = HammerspoonLog.shared.latestSequence
        let (text, isError) = JSEngine.shared.runCode(code, origin: origin, source: "test", output: output)
        let entries = HammerspoonLog.shared.entries(after: before).filter { $0.origin == origin }
        return (text, isError, entries)
    }

    @Test("Input and result are logged, the result formatted by inspect")
    func testLogsInputAndResult() {
        let (text, isError, entries) = run("({ a: 1, list: [1, 2] })")
        #expect(!isError)
        #expect(text == nil)
        #expect(entries.map(\.logType) == [.input, .javaScript])
        #expect(entries.first?.msg == "({ a: 1, list: [1, 2] })")
        #expect(entries.first?.source == "test")
        #expect(entries.last?.msg == "{ a: 1, list: [ 1, 2 ] }")
        #expect(entries.last?.isResult == true)
    }

    @Test("Results show as inspect shows them", arguments: [
        ("true", "true"),
        ("'Finder'", "'Finder'"),
        ("[new HSPoint(1, 2)]", "[ <HSPoint: (1.0, 2.0)> ]"),
        ("({ a: { b: { c: { d: { e: 1 } } } } })", "{ a: { b: { c: { d: { e: 1 } } } } }"),
    ])
    func testResultFormat(code: String, expected: String) {
        let (_, _, entries) = run(code)
        #expect(entries.last?.msg == expected)
    }

    @Test("An undefined result logs only the input")
    func testUndefinedResult() {
        let (_, isError, entries) = run("void 0")
        #expect(!isError)
        #expect(entries.map(\.logType) == [.input])
    }

    @Test(".plain returns a string result as it is and anything else as logged", arguments: [
        ("'Finder'", "Finder"),
        ("42", "42"),
        ("[1, 'a']", "[ 1, 'a' ]"),
        ("'undefined'", "undefined"),
    ])
    func testPlainOutput(code: String, expected: String) {
        #expect(run(code, output: .plain).text == expected)
    }

    @Test("let and const stay defined for the next input")
    func testLexicalDeclarationsPersist() {
        _ = run("let runCodeLet\(suffix) = 5; const runCodeConst\(suffix) = 6")
        let (text, isError, _) = run("runCodeLet\(suffix) + runCodeConst\(suffix)", output: .plain)
        #expect(!isError)
        #expect(text == "11")
    }

    @Test("An error is logged once, as coming from the session, without the exception handler's line")
    func testErrorLoggedOnce() async throws {
        let name = "runCodeMissing\(suffix)"
        let before = HammerspoonLog.shared.latestSequence
        let (text, isError, entries) = run(name, output: .plain)
        #expect(isError)
        #expect(text == "ReferenceError: Can't find variable: \(name)")
        #expect(entries.map(\.logType) == [.input, .error])
        #expect(entries.last?.msg == text)

        // The exception handler logs through a Task; give it the chance to show up if it did
        try await Task.sleep(for: .milliseconds(100))
        let handlerLines = HammerspoonLog.shared.entries(after: before)
            .filter { $0.msg.contains("JavaScript Exception") && $0.msg.contains(name) }
        #expect(handlerLines.isEmpty)
    }

    @Test("Without .plain an error returns no text")
    func testErrorWithoutOutput() {
        let (text, isError, _) = run("runCodeAlsoMissing\(suffix)")
        #expect(isError)
        #expect(text == nil)
    }

    @Test("Something thrown that isn't an Error is shown by inspect")
    func testThrownValue() {
        #expect(run("throw { code: 7 }", output: .plain).text == "{ code: 7 }")
        #expect(run("throw 'oops'", output: .plain).text == "'oops'")
    }

    @Test("Exceptions after runCode are logged by the exception handler again")
    func testHandlerResumesAfterRunCode() async throws {
        _ = run("runCodeMissingOnce\(suffix)")
        let name = "runCodeMissingTwice\(suffix)"
        let before = HammerspoonLog.shared.latestSequence
        JSEngine.shared.evalSilently(name)
        try await Task.sleep(for: .milliseconds(100))
        let handlerLines = HammerspoonLog.shared.entries(after: before)
            .filter { $0.msg.contains("JavaScript Exception") && $0.msg.contains(name) }
        #expect(handlerLines.count == 1)
    }

    @Test("A promise is logged as unknown, then its value once it settles")
    func testPromiseResolved() {
        let (_, _, entries) = run("Promise.resolve(7)")
        #expect(entries.map(\.msg).dropFirst() == ["Promise { <unknown> }", "Promise resolved: 7"])
    }

    @Test("A rejected promise logs its reason as an error")
    func testPromiseRejected() {
        let (_, isError, entries) = run("Promise.reject(new RangeError('no'))")
        #expect(!isError)
        #expect(entries.last?.logType == .error)
        #expect(entries.last?.msg == "Promise rejected: RangeError: no")
    }

    @Test("let, const and class at the top level may be declared again, as in a browser console")
    func testRedeclaration() {
        let code = "let runCodeAgainLet\(suffix) = 1; const runCodeAgainConst\(suffix) = 2; class RunCodeAgain\(suffix) {}"
        #expect(!run(code).isError)
        #expect(!run(code).isError)
        #expect(run("runCodeAgainLet\(suffix) + runCodeAgainConst\(suffix)", output: .plain).text == "3")
        #expect(run("typeof RunCodeAgain\(suffix)", output: .plain).text == "function")
    }

    @Test("Inside a block, let keeps its scope")
    func testBlockScopeUnchanged() {
        _ = run("{ let runCodeBlock\(suffix) = 1 }")
        #expect(run("typeof runCodeBlock\(suffix)", output: .plain).text == "undefined")
    }

    @Test("runCodeAndWait answers with a promise's value or rejection", arguments: [
        ("Promise.resolve(7)", "7", false),
        ("Promise.resolve('done')", "done", false),
        ("Promise.resolve({ a: 1 })", "{ a: 1 }", false),
        ("Promise.reject(new TypeError('no'))", "TypeError: no", true),
        ("42", "42", false),
    ])
    func testRunCodeAndWait(code: String, expected: String, expectedError: Bool) async {
        let (text, isError) = await JSEngine.shared.runCodeAndWait(code, origin: origin, output: .plain)
        #expect(text == expected)
        #expect(isError == expectedError)
    }

    @Test("Without .plain, runCodeAndWait doesn't wait")
    func testRunCodeAndWaitWithoutOutput() async {
        let (text, isError) = await JSEngine.shared.runCodeAndWait("new Promise(() => {})", origin: origin, output: .none)
        #expect(text == nil)
        #expect(!isError)
        #expect(JSEngine.shared.promiseWaiters.isEmpty)
    }

    @Test("A promise that settles later is answered then; one still pending when the context goes away gets an error")
    func testPendingPromise() async {
        let resolver = "runCodeResolve\(suffix)"
        let later = Task { await JSEngine.shared.runCodeAndWait("new Promise(r => { globalThis.\(resolver) = r })",
                                                                origin: origin, output: .plain) }
        for _ in 0..<100 where JSEngine.shared.promiseWaiters.isEmpty { await Task.yield() }
        _ = run("\(resolver)('later')")
        #expect(await later.value.text == "later")

        let abandoned = Task { await JSEngine.shared.runCodeAndWait("new Promise(() => {})", origin: origin, output: .plain) }
        for _ in 0..<100 where JSEngine.shared.promiseWaiters.isEmpty { await Task.yield() }
        JSEngine.shared.abandonPromiseWaiters()
        let result = await abandoned.value
        #expect(result.isError)
        #expect(result.text == "The JavaScript context was reset before the promise settled")
    }

    @Test("Placeholders in a result aren't colored as code", arguments: [
        ("<HSApplication: Finder (pid 674)>", ["<HSApplication: Finder (pid 674)>"]),
        ("Promise { <unknown> }", ["<unknown>"]),
        ("[ 1, <2 empty items>, 'x' ]", ["<2 empty items>"]),
        ("{ title: 'a < b', app: <HSApplication: O'Reilly (pid 1)> }", ["<HSApplication: O'Reilly (pid 1)>"]),
    ])
    func testResultPlaceholdersUncolored(result: String, placeholders: [String]) {
        let nsResult = result as NSString
        let ranges = placeholders.map { nsResult.range(of: $0) }
        for span in ConsoleSignatureHighlighter.resultSpans(result) {
            let range = NSRange(location: span.location, length: span.length)
            #expect(!ranges.contains { NSIntersectionRange($0, range).length > 0 },
                    "\(nsResult.substring(with: range)) is colored")
        }
    }

    @Test("What follows a placeholder is colored like the rest", arguments: [
        ("[ 1, <1 empty item>, 3 ]", "3"),
        ("[ <HSPoint: (1.0, 2.0)>, 'after' ]", "'after'"),
        ("{ app: <HSApplication: Finder (pid 674)>, n: 42 }", "42"),
    ])
    func testColoredAfterPlaceholder(result: String, after: String) {
        let target = (result as NSString).range(of: after, options: .backwards)
        let spans = ConsoleSignatureHighlighter.resultSpans(result)
        #expect(spans.contains { NSIntersectionRange(NSRange(location: $0.location, length: $0.length), target).length > 0 },
                "\(after) isn't colored")
    }

    @Test("Without placeholders, a result is colored like code")
    func testResultWithoutPlaceholders() {
        #expect(ConsoleSignatureHighlighter.resultSpans("[ 1, 'x' ]") == ConsoleSignatureHighlighter.codeSpans("[ 1, 'x' ]"))
        #expect(!ConsoleSignatureHighlighter.codeSpans("Promise { <unknown> }").isEmpty)
    }

    @Test(".plain gives no text for undefined, so it can't be mistaken for the string 'undefined'")
    func testPlainUndefined() {
        #expect(run("void 0", output: .plain).text == nil)
        #expect(run("typeof runCodeNotThere\(suffix)", output: .plain).text == "undefined")
    }

    @Test(".json gives JSON.stringify of the result", arguments: [
        ("({ a: 1, list: [true, null] })", "{\n  \"a\": 1,\n  \"list\": [\n    true,\n    null\n  ]\n}"),
        ("'Finder'", "\"Finder\""),
        ("42", "42"),
        ("[new HSPoint(1, 2)]", "[\n  {\n    \"__type\": \"HSPoint\",\n    \"x\": 1,\n    \"y\": 2,\n    \"__description\": \"<HSPoint: (1.0, 2.0)>\"\n  }\n]"),
        ("({ toJSON() { return 'own' } })", "\"own\""),
    ])
    func testJSONOutput(code: String, expected: String) {
        let (text, isError, _) = run(code, output: .json)
        #expect(!isError)
        #expect(text == expected)
    }

    @Test(".json gives no text for what JSON can't represent, and the error for what it can't serialize")
    func testJSONEdgeCases() {
        #expect(run("undefined", output: .json).text == nil)
        #expect(run("(() => 1)", output: .json).text == nil)
        let cycle = run("(() => { const a = {}; a.self = a; return a })()", output: .json)
        #expect(cycle.isError)
        #expect(cycle.text?.hasPrefix("TypeError") == true)
        // The log still shows the result through inspect
        #expect(cycle.entries.last?.msg == "{ self: [Circular] }")
    }

    @Test(".json waits for a promise like .plain")
    func testJSONPromise() async {
        let (text, isError) = await JSEngine.shared.runCodeAndWait("Promise.resolve({ ok: true })", origin: origin,
                                                                   output: .json)
        #expect(!isError)
        #expect(text == "{\n  \"ok\": true\n}")
    }

    @Test(".jsonData leaves out the __ meta keys at every level", arguments: [
        ("({ a: 1, __x: 2, inner: { __y: 3, b: [4] } })", "{\n  \"a\": 1,\n  \"inner\": {\n    \"b\": [\n      4\n    ]\n  }\n}"),
        ("[new HSPoint(1, 2)]", "[\n  {\n    \"x\": 1,\n    \"y\": 2\n  }\n]"),
        ("'Finder'", "\"Finder\""),
    ])
    func testJSONDataOutput(code: String, expected: String) {
        let (text, isError, _) = run(code, output: .jsonData)
        #expect(!isError)
        #expect(text == expected)
    }
}
