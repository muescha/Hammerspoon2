//
//  IPCCompletionConsoleTests.swift
//  Hammerspoon 2Tests
//

import Testing
import Foundation
@testable import Hammerspoon_2

/// `hs2`'s completion through `hs.ipc`: the Console's rules applied on the app side, and the
/// reply's JSON.
@Suite("hs2 IPC completion tests")
struct IPCCompletionConsoleTests {

    @Suite("Requests by itself (menu on `.`, hints)")
    struct AutomaticTests {
        @Test("offers nothing where every name would match or in a number, without asking the engine", arguments: [
            "hs.application.frontmost()",
            "x = ",
            "foo(",
            "1 + 2",
            "1.",
            "1.to",
        ])
        func testNothingByItself(text: String) async {
            let engine = MockCompletionEngine()
            let reply = await HSIPCCompletionReply.make(for: text, isExplicit: false, engine: engine)
            #expect(reply == .empty)
            #expect(engine.inputs.isEmpty)
        }

        @Test("completes after a dot and while a name is typed")
        func testAfterDot() async {
            let engine = MockCompletionEngine()
            let reply = await HSIPCCompletionReply.make(for: "var a = hs.application.fr", isExplicit: false, engine: engine)
            #expect(engine.inputs == ["var a = hs.application.fr"])
            #expect(reply.base == "var a = hs.application.")
            #expect(reply.candidates.map(\.name) == ["frontmost"])
        }

        @Test("carries name, completion, signature and type")
        func testCandidateFields() async {
            let reply = await HSIPCCompletionReply.make(for: "hs.application.fi", isExplicit: false, engine: MockCompletionEngine())
            #expect(reply.candidates == [
                .init(name: "find", completion: "find(hint)", signature: "(method) find(hint: string): HSApplication", type: "HSApplication"),
            ])
        }
    }

    @Suite("Requests by Tab")
    struct ExplicitTests {
        @Test("completes behind `)` too")
        func testAfterCall() async {
            let engine = MockCompletionEngine()
            let reply = await HSIPCCompletionReply.make(for: "foo(", isExplicit: true, engine: engine)
            #expect(engine.inputs == ["foo("])
            #expect(reply.base == "foo(")
            #expect(reply.candidates.count == 2)
        }

        @Test("asks for the number's members after an integer's decimal point and wraps the base")
        func testWrapsInteger() async {
            let engine = MockCompletionEngine()
            let reply = await HSIPCCompletionReply.make(for: "x = 12.f", isExplicit: true, engine: engine)
            #expect(engine.inputs == ["x = (12).f"])
            #expect(reply.base == "x = (12).")
        }

        @Test("offers nothing in a number's digits")
        func testDigits() async {
            let engine = MockCompletionEngine()
            #expect(await HSIPCCompletionReply.make(for: "1 + 2", isExplicit: true, engine: engine) == .empty)
            #expect(await HSIPCCompletionReply.make(for: "1.5", isExplicit: true, engine: engine) == .empty)
            #expect(engine.inputs.isEmpty)
        }
    }

    @Suite("Reply JSON")
    struct JSONTests {
        @Test("round-trips through its JSON")
        func testRoundTrip() {
            let reply = HSIPCCompletionReply(base: "(1).", candidates: [
                .init(name: "toFixed", completion: "toFixed(fractionDigits)", signature: "toFixed(fractionDigits?: number): string", type: "string"),
                .init(name: "constructor", completion: "constructor"),
            ])
            #expect(HSIPCCompletionReply(json: reply.json) == reply)
        }

        @Test("rejects text that isn't a reply")
        func testInvalid() {
            #expect(HSIPCCompletionReply(json: "connected") == nil)
        }
    }
}
