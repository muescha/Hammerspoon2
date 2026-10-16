//
//  ConsoleNameReplacementTests.swift
//  Hammerspoon 2Tests
//

import Testing
import Foundation
@testable import Hammerspoon_2

/// What choosing a suggestion replaces in the Console's code editor when the cursor is inside a
/// name: the whole name, keeping the rest of the line.
@Suite("Console completion with the cursor inside a name")
@MainActor
struct ConsoleNameReplacementTests {

    private func apply(_ completion: String, at marked: String) -> String {
        let location = (marked as NSString).range(of: "|").location
        let text = marked.replacingOccurrences(of: "|", with: "")
        let (range, replacement) = ConsoleCodeEditorBridge.nameReplacement(for: completion, at: location, in: text)
        return (text as NSString).replacingCharacters(in: range, with: replacement)
    }

    @Test("replaces the stem and the rest of the name, keeps the rest of the line", arguments: [
        ("application.", "hs.appli|scation.fromPID()", "hs.application.fromPID()"),
        ("application.", "hs.app|", "hs.application."),
        ("frontmost()", "x = hs.application.fr| + 1", "x = hs.application.frontmost() + 1"),
    ])
    func testReplacesName(completion: String, marked: String, expected: String) {
        #expect(apply(completion, at: marked) == expected)
    }

    @Test("doesn't double a `(` or `.` already after the name", arguments: [
        ("frontmost()", "hs.application.front|most()", "hs.application.frontmost()"),
        ("application.", "hs.app|.fromPID()", "hs.application.fromPID()"),
    ])
    func testNoDoubling(completion: String, marked: String, expected: String) {
        #expect(apply(completion, at: marked) == expected)
    }
}
