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
        ("undefined", "undefined"),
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
}
