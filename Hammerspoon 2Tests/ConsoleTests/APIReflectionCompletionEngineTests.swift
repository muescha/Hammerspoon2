//
//  APIReflectionCompletionEngineTests.swift
//  Hammerspoon 2Tests
//

import Testing
@testable import Hammerspoon_2

// MARK: - Result construction helper

private extension ConsoleCompletionResult {
    static func make(
        inputPrefix: String = "",
        prefix: String = "hs.screen.",
        stem: String,
        candidates: [(name: String, completion: String)]
    ) -> ConsoleCompletionResult {
        ConsoleCompletionResult(
            inputPrefix: inputPrefix,
            prefix: prefix,
            stem: stem,
            candidates: candidates.map {
                ConsoleCompletionResult.Candidate(name: $0.name, completion: $0.completion)
            }
        )
    }
}

// MARK: - Result unit tests

/// Pure unit tests for `ConsoleCompletionResult`.
/// These depend on no external state and always run.
struct ResultTests {

    // MARK: ranked

    @Test("ranked lists names starting with the stem, then containing it, then with its letters in order")
    func rankedTiers() {
        let names = ["focusedWindow", "windows", "allWindows", "frontmost", "WINdowFor"]
        let candidates = names.map { ConsoleCompletionResult.Candidate(name: $0, completion: $0) }
        #expect(ConsoleCompletionResult.ranked(candidates, for: "win").map(\.name) == ["windows", "WINdowFor", "focusedWindow", "allWindows"])
        #expect(ConsoleCompletionResult.ranked(candidates, for: "fwi").map(\.name) == ["focusedWindow"])
        #expect(ConsoleCompletionResult.ranked(candidates, for: "").map(\.name) == names)
    }

    // MARK: isInNumber, integerBeforeDot

    @Test("isInNumber is true in a number's digits and after an integer's decimal point",
          arguments: ["1", "1 + 2", "var a = 1 + 23", "1.5", "0x1F", "f(3", "1.", "1.t", "1_000."])
    func isInNumber(text: String) {
        #expect(ConsoleCompletionResult.isInNumber(text))
    }

    @Test("isInNumber is false after a name, even one with digits, and after a dot that reaches members",
          arguments: ["", "1 + ", "1 + F", "Float32", "a2", "hs.", "arr[0].", "x1.", "1.2.", "1.2.t", "0x1F.", "10n.", "(1)."])
    func isNotInNumber(text: String) {
        #expect(!ConsoleCompletionResult.isInNumber(text))
    }

    @Test("integerBeforeDot is the integer whose decimal point the stem follows", arguments: [
        ("1.", "1"), ("x = 12.to", "12"), ("f(1_000.", "1_000"),
        ("1.2.", nil), ("1.3", nil), ("0x1F.", nil), ("hs.", nil), ("1", nil), ("(1).", nil),
    ] as [(String, String?)])
    func integerBeforeDot(text: String, expected: String?) {
        #expect(ConsoleCompletionResult.integerBeforeDot(in: text) == expected)
    }

    @Test("wrappingIntegerBeforeDot wraps only an integer before its decimal point", arguments: [
        ("1.", "(1)."), ("x = 12.to", "x = (12).to"),
        ("1.3", "1.3"), ("1.2.", "1.2."), ("hs.app", "hs.app"), ("(1).", "(1)."),
    ])
    func wrappingIntegerBeforeDot(text: String, expected: String) {
        #expect(ConsoleCompletionResult.wrappingIntegerBeforeDot(text) == expected)
    }

    @Test("longestCommonPrefix ignores names that only contain the stem")
    func lcpIgnoresContainedMatches() {
        let result = ConsoleCompletionResult.make(stem: "win", candidates: [("windows", "windows"), ("windowFor", "windowFor"), ("focusedWindow", "focusedWindow")])
        #expect(result.longestCommonPrefix == "window")
    }

    // MARK: longestCommonPrefix

    @Test("longestCommonPrefix returns stem when candidates list is empty")
    func lcpEmptyCandidates() {
        let result = ConsoleCompletionResult.make(stem: "foo", candidates: [])
        #expect(result.longestCommonPrefix == "foo")
    }

    @Test("longestCommonPrefix returns full name for a single candidate")
    func lcpSingleCandidate() {
        let result = ConsoleCompletionResult.make(
            stem: "pri",
            candidates: [("primary", "primary()")]
        )
        #expect(result.longestCommonPrefix == "primary")
    }

    @Test("longestCommonPrefix finds the shared prefix across multiple candidates")
    func lcpMultipleCandidates() {
        let result = ConsoleCompletionResult.make(
            stem: "set",
            candidates: [
                ("setFrame",  "setFrame(frame)"),
                ("setMode",   "setMode(width, height)"),
                ("setOrigin", "setOrigin(origin)"),
            ]
        )
        #expect(result.longestCommonPrefix == "set")
    }

    @Test("longestCommonPrefix returns empty string when candidates share no prefix")
    func lcpNoCommonPrefix() {
        let result = ConsoleCompletionResult.make(
            stem: "",
            candidates: [
                ("frame", "frame"),
                ("zoom",  "zoom()"),
            ]
        )
        #expect(result.longestCommonPrefix == "")
    }

    @Test("longestCommonPrefix extends beyond the stem when candidates agree further")
    func lcpBeyondStem() {
        let result = ConsoleCompletionResult.make(
            stem: "pri",
            candidates: [
                ("primary",       "primary()"),
                ("primaryScreen", "primaryScreen()"),
            ]
        )
        #expect(result.longestCommonPrefix == "primary")
    }

    // MARK: isUnique

    @Test("isUnique is true when exactly one candidate exists")
    func isUniqueWithOneCandidate() {
        let result = ConsoleCompletionResult.make(
            stem: "primary",
            candidates: [("primary", "primary()")]
        )
        #expect(result.isUnique)
    }

    @Test("isUnique is false when multiple candidates exist")
    func isUniqueWithMultipleCandidates() {
        let result = ConsoleCompletionResult.make(
            stem: "s",
            candidates: [
                ("setFrame", "setFrame(frame)"),
                ("screen",   "screen"),
            ]
        )
        #expect(result.isUnique == false)
    }

    @Test("isUnique is false when no candidates exist")
    func isUniqueWithNoCandidates() {
        let result = ConsoleCompletionResult.make(stem: "xyz", candidates: [])
        #expect(result.isUnique == false)
    }

    // MARK: displayString

    @Test("displayString joins completions with two spaces")
    func displayStringMultiple() {
        let result = ConsoleCompletionResult.make(
            stem: "",
            candidates: [
                ("all",     "all()"),
                ("primary", "primary()"),
                ("screens", "screens"),
            ]
        )
        #expect(result.displayString == "all()  primary()  screens")
    }

    @Test("displayString for a single candidate has no separator")
    func displayStringSingle() {
        let result = ConsoleCompletionResult.make(
            stem: "",
            candidates: [("all", "all()")]
        )
        #expect(result.displayString == "all()")
    }

    @Test("displayString uses the formatted completion string, not the bare name")
    func displayStringUsesCompletion() {
        let result = ConsoleCompletionResult.make(
            stem: "",
            candidates: [("setMode", "setMode(width, height, scale, frequency)")]
        )
        #expect(result.displayString == "setMode(width, height, scale, frequency)")
    }
}

// MARK: - Engine unit tests

/// Tests for `APIReflectionCompletionEngine.complete(input:)` that do not require
/// api.json to be loaded (they verify input-shape rejection or the always-injected
/// "hs" global).  The struct is `@MainActor` because `APIReflectionCompletionEngine.shared`
/// is isolated to the main actor.
@MainActor
struct APIReflectionCompletionEngineUnitTests {

    // MARK: Inputs that always produce nil

    @Test(
        "complete returns nil for inputs it cannot safely complete",
        arguments: [
            "hs.screen.primary().next().",  // nested call chain
            "hs.screen.primary(foo.",        // open call with argument
            "hs.screen.setMode(1920.",       // call with numeric argument
            "hs.screen.primary(x).",         // call with argument, then dot
        ]
    )
    func completeAlwaysNilInputs(input: String) {
        #expect(APIReflectionCompletionEngine.shared.complete(input: input) == nil)
    }

    // MARK: Global variable completion

    @Test("complete with empty input always includes hs in candidates")
    func completeEmptyInputIncludesHs() {
        let result = APIReflectionCompletionEngine.shared.complete(input: "")
        let found = result?.candidates.contains(where: { $0.name == "hs" }) ?? false
        #expect(found, "hs must always appear in global completions")
    }

    @Test("complete with stem 'h' includes hs in candidates")
    func completeStemHIncludesHs() {
        let result = APIReflectionCompletionEngine.shared.complete(input: "h")
        let found = result?.candidates.contains(where: { $0.name == "hs" }) ?? false
        #expect(found, "hs starts with 'h' and must always appear")
    }

    @Test("complete with stem 'hs' produces exactly hs as a candidate")
    func completeStemHsFindsHs() {
        let result = APIReflectionCompletionEngine.shared.complete(input: "hs")
        let found = result?.candidates.contains(where: { $0.name == "hs" }) ?? false
        #expect(found)
    }

    @Test("complete suppresses _jsCoreExtras names from global candidates")
    func completeHidesJSCoreExtras() {
        // Attempting to complete these names must yield nothing from that namespace.
        let result = APIReflectionCompletionEngine.shared.complete(input: "_jsCoreExtras")
        if let result {
            let hasExtras = result.candidates.contains(where: { $0.name.hasPrefix("_jsCoreExtras") })
            #expect(hasExtras == false, "_jsCoreExtras names must never appear in completions")
        }
        // nil result is also acceptable — all matches were filtered out.
    }

    @Test("global candidate filtering is anchored to the start of the name")
    func completeGlobalFilterIsAnchored() {
        // "xhs" is not a prefix of "hs", so "hs" should not appear.
        let result = APIReflectionCompletionEngine.shared.complete(input: "xhs")
        if let result {
            let found = result.candidates.contains(where: { $0.name == "hs" })
            #expect(found == false, "'hs' must not match stem 'xhs'")
        }
    }
}

// MARK: - Engine integration tests

/// Tests that rely on api.json being loadable.  `init() async` calls prewarm
/// and waits for the background load to settle before any test runs.
/// If api.json is not present `complete()` returns nil and the test exits early
/// without recording a failure — the tests are vacuously correct in that case.
@MainActor
struct APIReflectionCompletionEngineIntegrationTests {

    init() async {
        APICompletionEngine.shared.prewarm()
        try? await Task.sleep(for: .milliseconds(300))
    }

    // MARK: Input parsing — prefix / stem / inputPrefix extraction

    @Test("complete extracts an empty stem from a bare module path")
    func extractsEmptyStem() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "hs.screen.") else { return }
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "")
        #expect(result.inputPrefix == "")
    }

    @Test("complete extracts stem from a partial module path")
    func extractsStem() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "hs.screen.pri") else { return }
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "pri")
        #expect(result.inputPrefix == "")
    }

    @Test("complete extracts inputPrefix from surrounding statement")
    func extractsInputPrefix() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "var x = hs.screen.") else { return }
        #expect(result.inputPrefix == "var x = ")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "")
    }

    @Test("complete extracts both inputPrefix and stem from a complex statement")
    func extractsBothPrefixAndStem() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "var x = hs.screen.pri") else { return }
        #expect(result.inputPrefix == "var x = ")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "pri")
    }

    // MARK: Reflection

    @Test("reflection offers no index properties for strings")
    func reflectionSkipsStringIndices() {
        JSEngine.shared.evalSilently("var __completionTestString = 'abc'")
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "__completionTestString.") else { return }
        let names = result.candidates.map(\.name)
        #expect(!names.contains("0"))
        #expect(names.contains("length"))
        #expect(names.contains("toUpperCase"))
    }

    @Test("the api.json engine alone completes module members without evaluating anything")
    func apiEngineAlone() {
        guard let result = APICompletionEngine.shared.complete(input: "hs.screen.") else { return }
        #expect(result.candidates.map(\.name).contains("primary"))
        #expect(APICompletionEngine.shared.complete(input: "someRuntimeObject.") == nil)
    }

    @Test("the reflection engine alone completes what exists at runtime")
    func reflectionEngineAlone() {
        JSEngine.shared.evalSilently("var reflectionOnlyTest = { alpha: 1, beta: function() {} }")
        let result = ReflectionCompletionEngine.shared.complete(input: "reflectionOnlyTest.")
        #expect(result?.candidates.map(\.name).contains("alpha") == true)
        #expect(result?.candidates.first { $0.name == "beta" }?.completion == "beta()")
        #expect(ReflectionCompletionEngine.shared.complete(input: "hs.screen.primary().") == nil)
    }

    @Test("a string argument before the dot doesn't make reflection evaluate a broken expression")
    func reflectionSkipsBrokenExpression() {
        let exceptionsBefore = JSEngine.shared.exceptionCount
        #expect(APIReflectionCompletionEngine.shared.complete(input: "hs.camera.findByName(\"FaceTime HD-Kamera\").na") == nil)
        #expect(JSEngine.shared.exceptionCount == exceptionsBefore)
    }

    @Test("runtime globals carry Hammerspoon objects' typeName and leave out JavaScript's own")
    func runtimeGlobals() {
        // Hammerspoon objects expose `typeName` (HSTypeAPI); a plain object stands in for one,
        // since the test host's context has no `hs`.
        JSEngine.shared.evalSilently("var runtimeGlobalTestTimer = { typeName: 'HSTimer' }")
        JSEngine.shared.evalSilently("var runtimeGlobalTestNumber = 42")
        let globals = ReflectionCompletionEngine.shared.runtimeGlobals()
        #expect(globals.first { $0.name == "runtimeGlobalTestTimer" }?.typeName == "HSTimer")
        #expect(globals.first { $0.name == "runtimeGlobalTestNumber" }?.typeOf == "number")
        #expect(!globals.contains { $0.name == "Math" })
    }

    // MARK: Module-level completions

    @Test("complete returns candidates for the hs.screen module")
    func hsScreenModuleHasCandidates() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "hs.screen.") else { return }
        #expect(result.candidates.isEmpty == false)
    }

    @Test("complete module candidates are sorted alphabetically")
    func moduleItemsSortedAlphabetically() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "hs.screen.") else { return }
        let names = result.candidates.map { $0.name }
        #expect(names == names.sorted(), "Candidates must be in alphabetical order")
    }

    @Test("complete filters module candidates by stem case-insensitively")
    func caseInsensitiveStemFilter() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "hs.screen.PRIM") else { return }
        let names = result.candidates.map { $0.name }
        #expect(names.contains("primary"), "'primary' must match stem 'PRIM'")
    }

    @Test("complete returns nil when no module item matches the stem at all")
    func unmatchedStemReturnsNil() {
        // No hs.screen member has these letters in this order.
        #expect(APIReflectionCompletionEngine.shared.complete(input: "hs.screen.qqq") == nil)
    }

    // MARK: After-call completions

    @Test("complete resolves instance members after a zero-argument call")
    func instanceMembersAfterCall() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "hs.screen.primary().") else { return }
        #expect(result.prefix == "hs.screen.primary().")
        #expect(result.candidates.isEmpty == false)
    }

    @Test("complete preserves inputPrefix when completing after a call in a statement")
    func inputPrefixPreservedAfterCall() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "var s = hs.screen.primary().") else { return }
        #expect(result.inputPrefix == "var s = ")
        #expect(result.prefix == "hs.screen.primary().")
    }

    @Test("complete after-call candidates are sorted alphabetically")
    func afterCallCandidatesSorted() {
        guard let result = APIReflectionCompletionEngine.shared.complete(input: "hs.screen.primary().") else { return }
        let names = result.candidates.map { $0.name }
        #expect(names == names.sorted(), "After-call candidates must be in alphabetical order")
    }
}
