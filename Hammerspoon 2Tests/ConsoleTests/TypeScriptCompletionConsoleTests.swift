//
//  TypeScriptCompletionConsoleTests.swift
//  Hammerspoon 2Tests
//

import Testing
import Foundation
import SwiftUI
@testable import Hammerspoon_2

/// The TypeScript engine needs typescript.js and the ES libraries in the host app's bundle,
/// which scripts/docs/generate-docs-if-needed.sh installs when Node.js is available.
private nonisolated func isTypeScriptBundled() -> Bool {
    Bundle.main.url(forResource: "typescript", withExtension: "js", subdirectory: "TypeScript") != nil
}

@Suite("Console TypeScript completion tests")
struct TypeScriptCompletionConsoleTests {

    // MARK: - Shared helpers in ConsoleCompletionResult

    @Suite("ConsoleCompletionResult stem and narrowing")
    struct ResultHelperTests {

        @Test("stem is the partial identifier at the end of the text", arguments: [
            ("hs.application.fro", "fro"),
            ("hs.application.", ""),
            ("const win = hs.app", "app"),
            ("foo(", ""),
            ("$el", "$el"),
            ("", ""),
        ])
        func testStem(text: String, expected: String) {
            #expect(ConsoleCompletionResult.stem(of: text) == expected)
        }

        private func makeResult() -> ConsoleCompletionResult {
            ConsoleCompletionResult(
                inputPrefix: "hs.application.",
                prefix: "",
                stem: "f",
                candidates: [
                    .init(name: "find", completion: "find(hint)"),
                    .init(name: "frontmost", completion: "frontmost()"),
                ]
            )
        }

        // Diagnostics before this point keep their marks while typing (no blinking).
        @Test("finds where an edit starts", arguments: [
            ("hs.hashing.md5(\"ha\")", "hs.hashing.md5(\"hab\")", 18),
            ("abc", "abc", 3),
            ("abc", "ab", 2),
            ("abc", "xabc", 0),
            ("'😀' + x", "'😀' + y", 7),
        ])
        @MainActor
        func testChangeStart(old: String, new: String, expected: Int) {
            #expect(ConsoleCodeEditorBridge.changeStart(from: old, to: new) == expected)
        }

        @Test("narrowing keeps the candidates matching the longer stem")
        func testNarrowing() {
            let narrowed = makeResult().narrowed(to: "hs.application.FRO")
            #expect(narrowed?.candidates.map(\.name) == ["frontmost"])
            #expect(narrowed?.stem == "FRO")
        }

        @Test("narrowing to a shorter stem gives nil, since the list would have to grow")
        func testNarrowingShorterStem() {
            let longer = ConsoleCompletionResult(
                inputPrefix: "hs.", prefix: "", stem: "applicatio",
                candidates: [.init(name: "application", completion: "application.")]
            )
            #expect(longer.narrowed(to: "hs.app") == nil)
        }

        @Test("narrowing to a different expression or without matches gives nil")
        func testNarrowingMismatch() {
            #expect(makeResult().narrowed(to: "hs.window.f") == nil)
            #expect(makeResult().narrowed(to: "hs.application.x") == nil)
        }
    }

    // MARK: - Console session

    @Suite("ConsoleSession declarations")
    struct SessionTests {
        @Test("finds top-level declarations in recorded code")
        func testDeclaredNames() {
            ConsoleSession.shared.record("const declTestA = 1; let declTestB = 2\nfunction declTestC() {}")
            let names = ConsoleSession.shared.declaredNames
            #expect(names.contains("declTestA"))
            #expect(names.contains("declTestB"))
            #expect(names.contains("declTestC"))
        }
    }

    // MARK: - TypeScript language service

    @Suite("TypeScript engine", .serialized, .enabled(if: isTypeScriptBundled(), "typescript.js not bundled"))
    struct EngineTests {

        private func names(for input: String) async -> [String] {
            await TypeScriptCompletionEngine.shared.complete(input: input)?.candidates.map(\.name) ?? []
        }

        @Test("module members come from hammerspoon.d.ts")
        func testModuleMembers() async {
            let names = await names(for: "hs.window.")
            #expect(names.contains("allWindows"))
            #expect(names.contains("focusedWindow"))
        }

        @Test("follows a return type without evaluating the call")
        func testReturnType() async {
            let names = await names(for: "hs.application.frontmost().")
            #expect(names.contains("bundleID"))
            #expect(names.contains("activate"))
        }

        @Test("knows variables declared earlier in the same input")
        func testVariableInInput() async {
            let names = await names(for: "const app = hs.application.frontmost(); app.")
            #expect(names.contains("bundleID"))
        }

        @Test("filters by the typed stem and formats methods with their parameters")
        func testStemAndFormatting() async {
            let result = await TypeScriptCompletionEngine.shared.complete(input: "hs.application.front")
            #expect(result?.stem == "front")
            #expect(result?.base == "hs.application.")
            #expect(result?.candidates.map(\.completion) == ["frontmost()"])

            let withParameter = await TypeScriptCompletionEngine.shared.complete(input: "hs.application.fromP")
            #expect(withParameter?.candidates.map(\.completion) == ["fromPID(pid)"])
        }

        @Test("carries the signature and doc comment from hammerspoon.d.ts")
        func testSignatureAndDocumentation() async {
            let result = await TypeScriptCompletionEngine.shared.complete(input: "hs.application.front")
            let frontmost = result?.candidates.first
            #expect(frontmost?.signature?.contains("frontmost") == true)
            #expect(frontmost?.documentation?.isEmpty == false)
        }

        // `@deprecated` in the ES library: `escape` (a global) and `String.prototype.substr` (a
        // member); hammerspoon.d.ts gets it from `@available(*, deprecated)` the same way.
        @Test("marks @deprecated entries and puts the reason first in their docs")
        func testDeprecated() async {
            let globals = await TypeScriptCompletionEngine.shared.complete(input: "escap")
            let escape = globals?.candidates.first { $0.name == "escape" }
            #expect(escape?.isDeprecated == true)
            #expect(escape?.documentation?.hasPrefix("**Deprecated**: ") == true)

            let members = await TypeScriptCompletionEngine.shared.complete(input: "\"a\".subs")
            #expect(members?.candidates.first { $0.name == "substr" }?.isDeprecated == true)
            #expect(members?.candidates.first { $0.name == "substring" }?.isDeprecated == false)
        }

        // jskeywords.d.ts, which scripts/docs/generate-docs-if-needed.sh installs next to typescript.js
        @Test("documents keywords with their forms and Console notes")
        func testKeywordDocumentation() async throws {
            let whileKeyword = try #require(await TypeScriptCompletionEngine.shared.complete(input: "whil")?.candidates.first { $0.name == "while" })
            #expect(whileKeyword.signature == "while (condition) { … }")
            #expect(whileKeyword.type == "JS keyword · loop")
            #expect(whileKeyword.documentation?.isEmpty == false)

            let awaitKeyword = try #require(await TypeScriptCompletionEngine.shared.complete(input: "awai")?.candidates.first { $0.name == "await" })
            #expect(awaitKeyword.documentation?.contains("**Console:** ") == true)
        }

        // jsglobals.d.ts, which scripts/docs/generate-docs-if-needed.sh installs next to typescript.js
        @Test("documents the built-in globals the library leaves undocumented", arguments: ["Intl", "Reflect", "globalThis", "Array"])
        func testGlobalDocumentation(name: String) async throws {
            let global = try #require(await TypeScriptCompletionEngine.shared.complete(input: String(name.prefix(name.count - 1)))?.candidates.first { $0.name == name })
            #expect(global.documentation?.isEmpty == false)
        }

        @Test("offers only the keywords JavaScript has", arguments: ["as", "satisfies", "asserts", "accessor", "package"])
        func testTypeScriptOnlyKeywords(keyword: String) async {
            let names = await names(for: String(keyword.prefix(keyword.count - 1)))
            #expect(names.contains(keyword) == false)
        }

        @Test("hs2 gets the deprecation with the candidate")
        @MainActor
        func testDeprecatedOverIPC() async {
            let reply = await HSIPCCompletionReply.make(for: "\"a\".subs", isExplicit: true, engine: TypeScriptCompletionEngine.shared)
            #expect(reply.candidates.first { $0.name == "substr" }?.deprecated == true)
            #expect(reply.candidates.first { $0.name == "substring" }?.deprecated == nil)
        }

        @Test("hs2 gets a keyword marked as one, with its group as the type")
        @MainActor
        func testKeywordOverIPC() async throws {
            let reply = await HSIPCCompletionReply.make(for: "supe", isExplicit: true, engine: TypeScriptCompletionEngine.shared)
            let keyword = try #require(reply.candidates.first { $0.name == "super" })
            #expect(keyword.keyword == true)
            #expect(keyword.type == "JS keyword · class")
            #expect(reply.candidates.first { $0.name != "super" }?.keyword == nil)
        }

        @Test("knows variables from earlier Console lines, with their type")
        func testSessionVariables() async {
            ConsoleSession.shared.record("const sessionTestApp = hs.application.frontmost()")
            #expect(await names(for: "sessionTest").first == "sessionTestApp")
            #expect(await names(for: "sessionTestApp.").contains("bundleID"))
        }

        @Test("orders a bare name: own variables, then namespaces, then built-ins and keywords")
        func testBareNameOrder() async {
            ConsoleSession.shared.record("const hsOrderTest = 1")
            let ordered = await names(for: "h")
            #expect(ordered.first == "hsOrderTest")
            #expect(ordered.dropFirst().first == "hs")
            #expect(await names(for: "wh").contains("while"))
        }

        @Test("every entry, not only the first ones, gets a signature and a type (namespaces: no type)")
        func testDetailsForAllEntries() async {
            let candidates = await TypeScriptCompletionEngine.shared.complete(input: "")?.candidates ?? []
            let withoutDetails = candidates.filter {
                $0.kind != .keyword && ($0.signature == nil || ($0.type == nil && $0.kind != .module))
            }
            #expect(candidates.count > 30)
            #expect(withoutDetails.map(\.name) == [])
        }

        @Test("documents a namespace only with its own comment, not with those of all its sub-namespaces")
        func testNamespaceDocumentation() async {
            let candidates = await TypeScriptCompletionEngine.shared.complete(input: "")?.candidates ?? []
            #expect(candidates.first { $0.name == "hs" }?.documentation == "Root Hammerspoon namespace")
            let modules = await TypeScriptCompletionEngine.shared.complete(input: "hs.")?.candidates ?? []
            #expect(modules.first { $0.name == "application" }?.documentation?.isEmpty == false)
        }

        @Test("types runtime globals by their class, or by typeof as the fallback")
        func testRuntimeGlobals() async {
            await TypeScriptCompletionEngine.shared.setRuntimeGlobals([
                .init(name: "runtimeTestKey", typeName: "HSHotkey", typeOf: "object"),
                .init(name: "runtimeTestCount", typeName: "", typeOf: "number"),
            ])
            let members = await TypeScriptCompletionEngine.shared.complete(input: "runtimeTestKey.")?.candidates ?? []
            let enable = members.first { $0.name == "enable" }
            #expect(enable?.type == "boolean")
            #expect(enable?.documentation?.isEmpty == false)
            #expect(await names(for: "runtimeTestCount.toFi").contains("toFixed"))
        }

        @Test("shows a member's parameters, return value and examples, not only its description")
        func testDocumentationTags() async {
            let candidates = await TypeScriptCompletionEngine.shared.complete(input: "hs.application.runningApp")?.candidates ?? []
            let docs = candidates.first { $0.name == "runningApplications" }?.documentation ?? ""
            #expect(docs.contains("**Returns:**"))
            #expect(docs.contains("```js"))
            #expect(!docs.contains("[Source]"))
        }

        @Test("warns about an unknown name once the runtime globals are known")
        func testUnknownNames() async {
            await TypeScriptCompletionEngine.shared.setRuntimeGlobals([.init(name: "unknownNameTestKnown", typeName: "", typeOf: "number")])
            let issues = await TypeScriptCompletionEngine.shared.diagnostics(in: "Math.max(unknownNameTestPattern)")
            #expect(issues.contains { $0.code == 2304 && $0.isWarning })
            #expect(await TypeScriptCompletionEngine.shared.diagnostics(in: "unknownNameTestKnown + 1").isEmpty)
        }

        @Test("names the receiver's type after a call")
        func testSignatureAfterCall() async {
            let result = await TypeScriptCompletionEngine.shared.complete(input: "hs.application.frontmost().act")
            #expect(result?.candidates.first?.signature?.hasPrefix("HSApplication.activate(") == true)
            #expect(result?.candidates.first?.type == "void")
        }

        @Test("finds a name declared again, also against earlier Console lines")
        func testRedeclarations() async {
            ConsoleSession.shared.record("const redeclTest = 1")
            let issues = await TypeScriptCompletionEngine.shared.diagnostics(in: "const redeclTest = 2")
            #expect(issues.map(\.code) == [2451])
            #expect(issues.map(\.location) == [6])
            #expect(issues.first?.length == 10)
            #expect(await TypeScriptCompletionEngine.shared.diagnostics(in: "const otherRedeclTest = 2").isEmpty)
        }

        @Test("flags a mistyped member, a wrong argument count, calling a non-function and a wrong argument type")
        func testOtherDiagnostics() async {
            let typo = await TypeScriptCompletionEngine.shared.diagnostics(in: "hs.application.frontmst()")
            #expect(typo.map(\.code) == [2551])
            #expect(typo.first?.message.contains("frontmost") == true)
            let arguments = await TypeScriptCompletionEngine.shared.diagnostics(in: "hs.application.fromPID()")
            #expect(arguments.map(\.code) == [2554])
            let notCallable = await TypeScriptCompletionEngine.shared.diagnostics(in: "hs.application.frontmost().title()")
            #expect(notCallable.map(\.code) == [2349])
            let argumentType = await TypeScriptCompletionEngine.shared.diagnostics(in: "hs.application.frontmost().findMenuItemByPath(1)")
            #expect(argumentType.map(\.code) == [2345])
            #expect(argumentType.first?.isWarning == true)
            #expect(notCallable.first?.isWarning == false)
        }

        // TypeScript reports these only as suggestions; the ES library marks `escape` and `substr`.
        @Test("flags uses of something deprecated as warnings, with the reason")
        func testDeprecationDiagnostics() async throws {
            let issues = await TypeScriptCompletionEngine.shared.diagnostics(in: "escape('a'); 'abc'.substr(1); 'abc'.substring(1)")
            #expect(issues.map(\.location) == [0, 19])
            #expect(issues.allSatisfy { $0.isDeprecated && $0.isWarning })
            let escape = try #require(issues.first)
            #expect(escape.message.hasPrefix("'escape' is deprecated: "))
            #expect(escape.length == 6)
        }

        @Test("a deprecated suggestion is struck through in the code editor's list")
        func testDeprecatedSuggestionLabel() throws {
            let deprecated = ConsoleCodeSuggestion(completion: "substr(from, length)", signature: nil, docComment: nil,
                                                   showsPreview: false, kind: .function, type: nil, isDeprecated: true)
            let label = try #require(deprecated.attributedLabel)
            #expect(label.strikethroughStyle == .single)
            #expect(String(label.characters) == "substr(from, length)")
            let current = ConsoleCodeSuggestion(completion: "substring(start, end)", signature: nil, docComment: nil,
                                                showsPreview: false, kind: .function, type: nil, isDeprecated: false)
            #expect(current.attributedLabel == nil)
        }

        @Test("knows ES2025 additions JavaScriptCore has, such as Math.f16round")
        func testES2025() async {
            #expect(await names(for: "Math.f16").contains("f16round"))
        }

        @Test("completes JavaScript built-ins")
        func testBuiltIns() async {
            #expect(await names(for: "[1, 2].ma").contains("map"))
        }

        @Test("completes a number's members after a wrapped integer or a decimal number",
              arguments: ["(1).", "1.2."])
        func testNumberMembers(input: String) async {
            #expect(await names(for: input).contains("toFixed"))
        }

        @Test("offers nothing for an unknown type instead of guessing names from the text")
        func testUnknownType() async {
            #expect(await names(for: "hs.noSuchModule.").isEmpty)
        }
    }
}
