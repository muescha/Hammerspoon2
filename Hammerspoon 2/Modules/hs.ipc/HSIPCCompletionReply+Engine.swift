//
//  HSIPCCompletionReply+Engine.swift
//  Hammerspoon 2
//

import Foundation

extension HSIPCCompletionReply {
    /// Completes `text` (the text before `hs2`'s cursor) with `engine`, by the Console's rules:
    /// asked for by itself (`isExplicit == false`), only while a name is typed or right after a
    /// dot, never in a number (`ConsoleCompletionResult.completesByItself(_:)`); asked for
    /// explicitly, anywhere but in a number's digits. After an integer's decimal point the
    /// number's members come with a wrapped `base` (`1.` → `(1).`), so choosing one gives
    /// `(1).toFixed()`.
    @MainActor
    static func make(for text: String, isExplicit: Bool, engine: any ConsoleCompletionProviding) async -> HSIPCCompletionReply {
        if !isExplicit {
            guard ConsoleCompletionResult.completesByItself(text) else { return .empty }
        }
        let input = ConsoleCompletionResult.wrappingIntegerBeforeDot(text)
        guard !ConsoleCompletionResult.isInNumber(input),
              let result = await engine.complete(input: input) else { return .empty }
        return HSIPCCompletionReply(
            base: result.base,
            candidates: result.candidates.map {
                Candidate(name: $0.name, completion: $0.completion, signature: $0.signature, type: $0.type,
                          deprecated: $0.isDeprecated ? true : nil, keyword: $0.kind == .keyword ? true : nil)
            }
        )
    }
}
