//
//  HSDocsIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import Foundation
import JavaScriptCore
@testable import Hammerspoon_2

/// Documentation from the TypeScript language service (`HSDocsLookup`), written into the log by
/// `hs.docs.help()` and `?name` (`HSDocsHelp`), and returned by `hs.docs.get()`.
///
/// The lookups use the test host's bundled `hammerspoon.d.ts`; the first one waits for TypeScript
/// to build its program. Log entries are picked out by this test's own `origin`, or by their text.
@Suite("hs.docs tests", .serialized)
@MainActor
struct HSDocsIntegrationTests {
    /// A session identity of this test's own, standing in for an hs2 connection
    private let session = NSObject()
    private var origin: ObjectIdentifier { ObjectIdentifier(session) }

    // MARK: - Lookup

    @Test("A function has its declaration and doc comment")
    func lookupFunction() async throws {
        guard case .found(let documentation) = await HSDocsLookup.documentation(for: "hs.camera.all") else {
            Issue.record("hs.camera.all not found")
            return
        }
        let signature = try #require(documentation.signature)
        #expect(signature.contains("all(): HSCamera[]"))
        #expect(documentation.body.contains("All video camera devices"))
        #expect(documentation.markdown.hasPrefix("# `\(signature)`\n\n"))
    }

    @Test("A namespace has its doc comment and a list of its members")
    func lookupNamespace() async {
        guard case .found(let documentation) = await HSDocsLookup.documentation(for: "hs.camera") else {
            Issue.record("hs.camera not found")
            return
        }
        #expect(documentation.signature == nil)
        #expect(documentation.body.contains("**Members:** "))
        #expect(documentation.body.contains("`all()`"))
        #expect(documentation.markdown.hasPrefix("# hs.camera\n\n"))
    }

    @Test("A class member is found through a value of the class")
    func lookupClassMember() async {
        guard case .found(let documentation) = await HSDocsLookup.documentation(for: "HSCamera.name") else {
            Issue.record("HSCamera.name not found")
            return
        }
        // The camera's name, not the class's own `Function.name`
        #expect(documentation.signature?.contains("HSCamera.name") == true)
        #expect(documentation.signature?.contains("Function") == false)
        #expect(!documentation.body.isEmpty)
    }

    @Test("Unknown names are not found", arguments: ["hs.nope", "hs.camera.nope", "HSCamera.nope"])
    func lookupUnknown(name: String) async {
        guard case .notFound(let notFound) = await HSDocsLookup.documentation(for: name) else {
            Issue.record("\(name) should not be found")
            return
        }
        #expect(notFound == name)
    }

    @Test("Names are trimmed of spaces, a call and trailing dots", arguments: [
        ("hs.camera.all", "hs.camera.all"),
        (" hs.camera.all() ", "hs.camera.all"),
        ("hs.hashing.md5(", "hs.hashing.md5"),
        ("hs.hashing.md5(\"hello\")", "hs.hashing.md5"),
        ("hs.camera.", "hs.camera"),
        ("", "hs"),
    ])
    func normalized(input: String, expected: String) {
        #expect(HSDocsLookup.normalized(input) == expected)
    }

    // MARK: - Markdown as log text

    @Test("Markdown becomes plain text with colors")
    func renderedMarkdown() {
        let (text, spans) = HSDocsText.rendered(markdown: "# Title\nSee `all` and **this** [link](https://x)\n```js\nlet a = 1\n```")
        #expect(text == "Title\nSee all and this link\n\n    let a = 1")
        let nsText = text as NSString
        func parts(_ color: HammerspoonCodeColor) -> [String] {
            spans.filter { $0.color == color }.map { nsText.substring(with: NSRange(location: $0.location, length: $0.length)) }
        }
        #expect(parts(.heading) == ["Title", "this"])
        #expect(parts(.type) == ["all"])
        #expect(parts(.keyword) == ["let"])
    }

    @Test("A blank line comes before every heading but the first line")
    func blankLineBeforeHeadings() {
        #expect(HSDocsText.rendered(markdown: "Text\n## Heading\nMore").text == "Text\n\nHeading\nMore")
        #expect(HSDocsText.rendered(markdown: "Text\n\n## Heading").text == "Text\n\nHeading")
        #expect(HSDocsText.rendered(markdown: "## Heading\nText").text == "Heading\nText")
    }

    @Test("A blank line comes before and after a code block")
    func blankLinesAroundCode() {
        let markdown = "## Enumerating\n```js\nlet a = 1\nlet b = 2\n```\n## Finding\nText\n\n```js\nc()\n```\n\nMore"
        #expect(HSDocsText.rendered(markdown: markdown).text
            == "Enumerating\n\n    let a = 1\n    let b = 2\n\nFinding\nText\n\n    c()\n\nMore")
    }

    @Test("The heading colors stay on the heading after the blank line")
    func headingSpanAfterBlankLine() {
        let (text, spans) = HSDocsText.rendered(markdown: "Text\n## Heading")
        let heading = spans.first { $0.color == .heading }.map { (text as NSString).substring(with: NSRange(location: $0.location, length: $0.length)) }
        #expect(heading == "Heading")
    }

    // MARK: - ?name and hs.docs.help()

    @Test("?name logs the input and the documentation, and returns it for piped hs2")
    func helpLineWaits() async {
        let before = HammerspoonLog.shared.latestSequence
        let (text, isError) = await JSEngine.shared.runCodeAndWait("?hs.camera.all", origin: origin, source: "test", output: .plain)
        let entries = HammerspoonLog.shared.entries(after: before).filter { $0.origin == origin }
        #expect(!isError)
        #expect(entries.map(\.logType) == [.input, .help])
        #expect(entries.first?.msg == "?hs.camera.all")
        // In the log below a blank line, with a blank line after it
        #expect(entries.last?.msg == "\n" + (text ?? "") + "\n")
        #expect(text?.hasPrefix("\nDocumentation: hs.camera.all\n") == true)
        #expect(text?.contains("all(): HSCamera[]") == true)
        #expect(entries.last?.highlights.isEmpty == false)
    }

    @Test("?name from the Console logs the documentation once it was looked up")
    func helpLineConsole() async {
        let before = HammerspoonLog.shared.latestSequence
        let (text, isError) = JSEngine.shared.runCode("?hs.camera", origin: origin, source: "test", output: .plain)
        #expect(text == nil)
        #expect(!isError)
        let harness = JSTestHarness()
        let logged = await harness.waitForAsync(timeout: 10) {
            HammerspoonLog.shared.entries(after: before).contains { $0.origin == origin && $0.logType == .help }
        }
        #expect(logged)
    }

    @Test("The log text starts with a heading, then the declaration and the doc comment")
    func renderedDocumentation() {
        let function = HSDocsLookup.Documentation(name: "hs.x.f", signature: "hs.x.f(): void", body: "Does it.")
        #expect(HSDocsHelp.rendered(function).text == "Documentation: hs.x.f\n\nhs.x.f(): void\n\nDoes it.")
        let namespace = HSDocsLookup.Documentation(name: "hs.x", signature: nil, body: "A module.")
        let (text, spans) = HSDocsHelp.rendered(namespace)
        #expect(text == "Documentation: hs.x\n\nA module.")
        #expect(spans.first == HammerspoonCodeSpan(location: 0, length: 19, color: .heading))
    }

    @Test("An unknown name logs that there is no documentation")
    func helpUnknown() async {
        let text = await HSDocsHelp.log("hs.nope", origin: origin)
        #expect(text == "\nNo documentation for hs.nope")
    }

    @Test("hs.docs.help() writes the documentation into the log")
    func helpFromJS() async {
        let harness = JSTestHarness()
        harness.loadModule(HSDocsModule.self, as: "docs")
        let before = HammerspoonLog.shared.latestSequence
        harness.eval("hs.docs.help('hs.camera.findByUID')")
        let logged = await harness.waitForAsync(timeout: 10) {
            HammerspoonLog.shared.entries(after: before).contains {
                $0.logType == .help && $0.msg.contains("findByUID(uid: string)")
            }
        }
        #expect(logged)
    }

    @Test("hs.docs.get() resolves to Markdown, or null for unknown names")
    func getFromJS() async {
        let harness = JSTestHarness()
        harness.loadModule(HSDocsModule.self, as: "docs")
        harness.eval("""
            hs.docs.get('hs.camera.all').then(text => { globalThis.found = text })
            hs.docs.get('hs.nope').then(text => { globalThis.missing = text })
            """)
        let settled = await harness.waitForAsync(timeout: 10) {
            harness.eval("globalThis.found !== undefined && globalThis.missing !== undefined") as? Bool == true
        }
        #expect(settled)
        #expect((harness.eval("globalThis.found") as? String)?.hasPrefix("# `") == true)
        #expect(harness.eval("globalThis.missing === null") as? Bool == true)
    }

    // MARK: - Around it

    @Test("The help level is above every other level, so every filter shows it")
    func helpLevelIsHighest() {
        #expect(HammerspoonLogType.allCases.max { $0.rawValue < $1.rawValue } == .help)
        #expect(HammerspoonLogType(name: "help") == .help)
    }

    @Test("A help line keeps its colors")
    func helpLineHighlights() {
        let spans = [HammerspoonCodeSpan(location: 0, length: 5, color: .heading)]
        let line = HammerspoonLogLine(level: .help, message: "Title\nText", date: Date(), highlights: spans)
        #expect(line.segments.last?.text == "Title\nText")
        #expect(line.segments.last?.highlights == spans)
    }

    // MARK: - Line breaks

    @Test("A paragraph's lines are joined, blocks and hard breaks keep their own lines")
    func softBreaksJoined() {
        let markdown = """
            The first
            paragraph.

            - an item
              continued
            1. numbered
            ## Heading
            Text with a hard break\\
            after it\u{20}\u{20}
            and two spaces.
            ```
            let a = 1
            let b = 2
            ```
            > quote
            | table |
            """
        #expect(DocMarkdown.joiningSoftBreaks(markdown) == """
            The first paragraph.

            - an item continued
            1. numbered
            ## Heading
            Text with a hard break
            after it
            and two spaces.
            ```
            let a = 1
            let b = 2
            ```
            > quote
            | table |
            """)
    }

    @Test("hs2 breaks long lines at spaces, under a list item's text, and leaves code alone")
    func wrappedToWidth() {
        let text = "one two three four\n- alpha beta gamma\n    code code code code\nlongword"
        #expect(HammerspoonLogLine.wrapped(text, highlights: [], width: 10).text
                == "one two\nthree four\n- alpha\n  beta\n  gamma\n    code code code code\nlongword")
    }

    @Test("Colors move with the text when a broken line gets an indent")
    func wrappedMovesHighlights() {
        // `- aaa bbb ccc`: "ccc" moves to its own line, indented by two
        let spans = [HammerspoonCodeSpan(location: 10, length: 3, color: .type),
                     HammerspoonCodeSpan(location: 2, length: 7, color: .heading)]
        let (text, moved) = HammerspoonLogLine.wrapped("- aaa bbb ccc", highlights: spans, width: 9)
        #expect(text == "- aaa bbb\n  ccc")
        #expect(moved[0] == HammerspoonCodeSpan(location: 12, length: 3, color: .type))
        #expect(moved[1] == HammerspoonCodeSpan(location: 2, length: 7, color: .heading))
    }

    @Test("A ?name line isn't recorded for the completion")
    func helpLineNotRecorded() {
        let before = ConsoleSession.shared.source
        ConsoleSession.shared.record("?hs.camera")
        #expect(ConsoleSession.shared.source == before)
    }

    @Test("The engine from the settings still has signatures and docs, also after ?")
    func wrappedEngineKeepsDocumentation() async throws {
        let engine = ConsoleCompletionSource.typeScript.engine
        for input in ["hs.camera.al", "?hs.camera.al"] {
            let result = try #require(await engine.complete(input: input))
            let all = try #require(result.candidates.first { $0.name == "all" })
            #expect(all.signature?.contains("all(): HSCamera[]") == true)
            #expect(all.documentation?.contains("All video camera devices") == true)
        }
    }

    @Test("The name in a ?name line is completed like code")
    func helpLineCompletion() async {
        let base = RecordingCompletion()
        let completion = ConsoleHelpLineCompletion(base: base)
        let result = await completion.complete(input: "?hs.cam")
        #expect(base.inputs == ["hs.cam"])
        #expect(result?.base == "?hs.")
        _ = await completion.complete(input: "a ? b")
        #expect(base.inputs == ["hs.cam", "a ? b"])
    }
}

/// Answers every completion with `camera` after the last dot, and remembers what it was asked.
private final class RecordingCompletion: ConsoleCompletionProviding {
    private(set) var inputs: [String] = []

    func complete(input: String) async -> ConsoleCompletionResult? {
        inputs.append(input)
        let base = input.lastIndex(of: ".").map { String(input[...$0]) } ?? ""
        return ConsoleCompletionResult(inputPrefix: base, prefix: "", stem: String(input.dropFirst(base.count)),
                                       candidates: [.init(name: "camera", completion: "camera")])
    }
}
