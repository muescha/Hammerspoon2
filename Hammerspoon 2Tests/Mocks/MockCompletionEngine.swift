//
//  MockCompletionEngine.swift
//  Hammerspoon 2Tests
//

import Foundation
@testable import Hammerspoon_2

/// A completion engine that offers fixed candidates and records what it was asked.
final class MockCompletionEngine: ConsoleCompletionProviding {
    var candidates: [ConsoleCompletionResult.Candidate] = [
        .init(name: "find", completion: "find(hint)", signature: "(method) find(hint: string): HSApplication", type: "HSApplication"),
        .init(name: "frontmost", completion: "frontmost()"),
    ]
    private(set) var inputs: [String] = []

    func complete(input: String) async -> ConsoleCompletionResult? {
        inputs.append(input)
        let stem = ConsoleCompletionResult.stem(of: input)
        return ConsoleCompletionResult(
            inputPrefix: String(input.dropLast(stem.count)),
            prefix: "",
            stem: stem,
            candidates: ConsoleCompletionResult.ranked(candidates, for: stem)
        )
    }
}
