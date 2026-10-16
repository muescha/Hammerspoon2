//
//  HSDocsIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// Integration tests for hs.docs.get(), which reads the bundled api.json.
///
/// api.json names modules with their full name ("hs.camera", "hs", "console").
@Suite("hs.docs tests")
@MainActor
struct HSDocsIntegrationTests {

    @Test("get() finds a module by its full name", arguments: ["hs.camera", "hs", "console"])
    func getModule(name: String) throws {
        let harness = JSTestHarness()
        harness.loadModule(HSDocsModule.self, as: "docs")

        let text = try #require(harness.eval("hs.docs.get('\(name)')") as? String)
        #expect(text.hasPrefix("# \(name)\n"))
    }

    @Test("get() finds a member of a module", arguments: ["hs.camera.all", "hs.reload"])
    func getMember(identifier: String) throws {
        let harness = JSTestHarness()
        harness.loadModule(HSDocsModule.self, as: "docs")

        let text = try #require(harness.eval("hs.docs.get('\(identifier)')") as? String)
        #expect(text.hasPrefix("## \(identifier)\n"))
    }

    // JavaScriptCore bridges a nil String? as undefined, so this checks for null or undefined.
    @Test("get() returns nothing for unknown names", arguments: ["hs.nope", "hs.camera.nope", "hs.hs.camera.all", ""])
    func getUnknown(identifier: String) {
        let harness = JSTestHarness()
        harness.loadModule(HSDocsModule.self, as: "docs")

        #expect(harness.eval("hs.docs.get('\(identifier)') == null") as? Bool == true)
    }
}
