//
//  IPCDiagnosticsConsoleTests.swift
//  Hammerspoon 2Tests
//

import Testing
import Foundation
@testable import Hammerspoon_2

/// The TypeScript engine needs typescript.js in the host app's bundle (see
/// TypeScriptCompletionConsoleTests).
private nonisolated func isTypeScriptBundled() -> Bool {
    Bundle.main.url(forResource: "typescript", withExtension: "js", subdirectory: "TypeScript") != nil
}

/// `hs2`'s errors while typing through `hs.ipc`: the reply of `diagnostics(input:withReply:)`.
@Suite("hs2 IPC diagnostics tests")
struct IPCDiagnosticsConsoleTests {

    @Suite("Reply")
    struct ReplyTests {
        private static let redeclaration = TypeScriptDiagnostic(
            code: 2451, location: 6, length: 1, message: "Cannot redeclare block-scoped variable 'a'.")

        @Test("asks nothing for an empty input or when switched off", arguments: [("", true), ("  ", true), ("const a = 2", false)])
        func testNothing(text: String, isEnabled: Bool) async {
            var asked = false
            let reply = await HSIPCDiagnosticsReply.make(for: text, isEnabled: isEnabled) { _ in
                asked = true
                return [Self.redeclaration]
            }
            #expect(reply == .empty)
            #expect(!asked)
        }

        @Test("says where a name declared again may come from, like the Console")
        func testRedeclarationMessage() async {
            let reply = await HSIPCDiagnosticsReply.make(for: "const a = 2", isEnabled: true) { _ in [Self.redeclaration] }
            #expect(reply.diagnostics == [.init(
                location: 6, length: 1,
                message: "Cannot redeclare block-scoped variable 'a'. It is already defined in an earlier Console or hs2 line or above.",
                isWarning: false)])
        }

        @Test("marks a use of something deprecated, and only that")
        func testDeprecation() async throws {
            let deprecation = TypeScriptDiagnostic(code: 6387, location: 0, length: 6,
                                                   message: "'escape' is deprecated.", isDeprecated: true)
            let reply = await HSIPCDiagnosticsReply.make(for: "escape('a'); const a = 2", isEnabled: true) { _ in
                [deprecation, Self.redeclaration]
            }
            #expect(reply.diagnostics.map(\.isDeprecated) == [true, nil])
            #expect(reply.diagnostics.first?.isWarning == true)
            #expect(try #require(String(data: JSONEncoder().encode(reply.diagnostics[1]), encoding: .utf8)).contains("isDeprecated") == false)
        }

        @Test("round-trips through its JSON")
        func testRoundTrip() {
            let reply = HSIPCDiagnosticsReply(diagnostics: [.init(location: 3, length: 2, message: "m", isWarning: true)])
            #expect(HSIPCDiagnosticsReply(json: reply.json) == reply)
            #expect(HSIPCDiagnosticsReply(json: "connected") == nil)
        }
    }

    @Suite("UTF-16 to characters")
    struct RangeTests {
        @Test("converts UTF-16 ranges to character ranges", arguments: [
            ("const a = 2", 6, 1, 6..<7),
            // 😀 is two UTF-16 code units but one character
            ("'😀'; const a = 2", 12, 1, 11..<12),
            ("'😀'", 1, 2, 1..<2),
            // starting inside the surrogate pair grows to the whole emoji
            ("'😀'", 2, 1, 1..<2),
        ])
        func testRanges(text: String, location: Int, length: Int, expected: Range<Int>) {
            let diagnostic = HSIPCDiagnosticsReply.Diagnostic(location: location, length: length, message: "", isWarning: false)
            #expect(diagnostic.characterRange(in: text) == expected)
        }

        @Test("rejects empty ranges and ranges past the end", arguments: [(0, 0), (5, 3), (-1, 1)])
        func testInvalid(location: Int, length: Int) {
            let diagnostic = HSIPCDiagnosticsReply.Diagnostic(location: location, length: length, message: "", isWarning: false)
            #expect(diagnostic.characterRange(in: "abcdef") == nil)
        }
    }

    @Suite("TypeScript engine", .serialized, .enabled(if: isTypeScriptBundled(), "typescript.js not bundled"))
    struct EngineTests {
        private func diagnose(_ text: String) async -> HSIPCDiagnosticsReply {
            await HSIPCDiagnosticsReply.make(for: text, isEnabled: true) {
                await TypeScriptCompletionEngine.shared.diagnostics(in: $0)
            }
        }

        @Test("flags a const declared in an earlier line of the shared session")
        func testRedeclarationFromSession() async {
            ConsoleSession.shared.record("const ipcDiagnosticsTest = 1")
            let reply = await diagnose("const ipcDiagnosticsTest = 2")
            #expect(reply.diagnostics.count == 1)
            #expect(reply.diagnostics.first?.location == 6)
            #expect(reply.diagnostics.first?.length == 18)
            #expect(reply.diagnostics.first?.isWarning == false)
            #expect(reply.diagnostics.first?.message.hasSuffix("earlier Console or hs2 line or above.") == true)
            #expect(await diagnose("const otherIpcDiagnosticsTest = 2") == .empty)
        }

        @Test("flags an unknown member of hs or a module as an error", arguments: [
            ("hs.afe.go()", 3, 3),
            ("hs.application.fooBar()", 15, 6),
        ])
        func testUnknownMemberOfNamespace(text: String, location: Int, length: Int) async {
            let reply = await diagnose(text)
            #expect(reply.diagnostics.map(\.location) == [location])
            #expect(reply.diagnostics.map(\.length) == [length])
            #expect(reply.diagnostics.map(\.isWarning) == [false])
        }

        @Test("only warns about an unknown member of other objects, which may be attached at runtime", arguments: [
            "hs.application.frontmost().fooBar()",
            "const ipcUnknownMemberTest = { a: 1 }; ipcUnknownMemberTest.b",
        ])
        func testUnknownMemberOfObject(text: String) async {
            let reply = await diagnose(text)
            #expect(reply.diagnostics.map(\.isWarning) == [true])
        }

        @Test("checks an unknown member at runtime: nothing if the object has it, an error if not")
        func testUnknownMemberCheckedAtRuntime() async {
            // TypeScript knows the object from the session as `{ a: number }`; at runtime a
            // method was attached since
            ConsoleSession.shared.record("var ipcReflectionTest = { a: 1 }")
            JSEngine.shared.evalSilently("var ipcReflectionTest = { a: 1, attached: function () {} }")
            #expect(await diagnose("ipcReflectionTest.attached()") == .empty)
            let missing = await diagnose("ipcReflectionTest.missing()")
            #expect(missing.diagnostics.map(\.location) == [18])
            #expect(missing.diagnostics.map(\.isWarning) == [false])
        }

        @Test("flags nothing in correct code", arguments: ["hs.application.frontmost()", "hs.application.runningApplications().length"])
        func testCorrectCode(text: String) async {
            #expect(await diagnose(text) == .empty)
        }

        @Test("warns about a wrong argument type")
        func testArgumentTypeWarning() async {
            let reply = await diagnose("hs.application.frontmost().findMenuItemByPath(1)")
            #expect(reply.diagnostics.map(\.isWarning) == [true])
        }
    }
}
