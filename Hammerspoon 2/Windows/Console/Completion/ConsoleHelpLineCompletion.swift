//
//  ConsoleHelpLineCompletion.swift
//  Hammerspoon 2
//

import Foundation

/// Completes the name in a `?name` line, which asks for documentation (`?hs.camera.all`), like
/// code: the `?` at the very start of the input is left out for `base` and put back in front of
/// the result. Any other input goes to `base` unchanged.
final class ConsoleHelpLineCompletion: ConsoleCompletionProviding {
    private let base: any ConsoleCompletionProviding

    init(base: any ConsoleCompletionProviding) {
        self.base = base
    }

    func complete(input: String) async -> ConsoleCompletionResult? {
        guard let name = JSEngine.helpIdentifier(in: input) else { return await base.complete(input: input) }
        guard let result = await base.complete(input: name) else { return nil }
        return ConsoleCompletionResult(
            inputPrefix: "?" + result.inputPrefix,
            prefix: result.prefix,
            stem: result.stem,
            candidates: result.candidates
        )
    }
}
