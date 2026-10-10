//
//  HSColorNamedTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// SwiftUI's named colors are available as `HSColor.red()` and as `HSColor.named("red")`.
@Suite("HSColor named colors")
struct HSColorNamedTests {
    nonisolated static let names = ["black", "white", "gray", "red", "orange", "yellow", "green", "mint", "teal", "cyan", "blue",
                        "indigo", "purple", "pink", "brown", "clear", "primary", "secondary", "accentColor"]

    @Test("Each color has a method that gives the same color as named()", arguments: names)
    func testMethodMatchesNamed(name: String) {
        let harness = JSTestHarness()
        #expect(harness.evalTypeOf("HSColor.\(name)") == "function")
        let fromMethod = harness.evalString("JSON.stringify(HSColor.\(name)())")
        #expect(fromMethod != nil)
        #expect(fromMethod == harness.evalString("JSON.stringify(HSColor.named('\(name)'))"))
        #expect(!harness.hasException)
    }

    @Test("The colors differ from each other")
    func testColorsDiffer() {
        let harness = JSTestHarness()
        #expect(harness.evalBool("HSColor.red().toJSON().hex !== HSColor.blue().toJSON().hex") == true)
        #expect(harness.evalString("HSColor.black().toJSON().hex") == "#000000")
        #expect(harness.evalString("HSColor.white().toJSON().hex") == "#FFFFFF")
        #expect(harness.evalDouble("HSColor.clear().toJSON().a") == 0)
    }

    @Test("named() ignores case and knows grey")
    func testNamedCaseAndAlias() {
        let harness = JSTestHarness()
        #expect(harness.evalBool("JSON.stringify(HSColor.named('GREY')) === JSON.stringify(HSColor.gray())") == true)
        #expect(harness.evalBool("JSON.stringify(HSColor.named('AccentColor')) === JSON.stringify(HSColor.accentColor())") == true)
    }

    @Test("An unknown name gives black")
    func testUnknownName() {
        let harness = JSTestHarness()
        #expect(harness.evalString("HSColor.named('systemBlue').toJSON().hex") == "#000000")
    }

    @Test("Each call gives a color of its own, so setting one doesn't change the next")
    func testFreshInstances() {
        let harness = JSTestHarness()
        #expect(harness.evalString("""
            (() => {
                const first = HSColor.red()
                first.set('#00FF00')
                return HSColor.red().toJSON().hex === first.toJSON().hex ? 'shared' : 'separate'
            })()
            """) == "separate")
    }
}
