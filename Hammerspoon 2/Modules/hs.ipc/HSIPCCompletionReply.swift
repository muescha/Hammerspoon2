//
//  HSIPCCompletionReply.swift
//  Hammerspoon 2
//
//  The reply of `HSIPCServerProtocol.complete(input:isExplicit:withReply:)`.
//  Shared with the `hs2` target, so it only uses Foundation.
//

import Foundation

/// What the Console's completion engine offers for an `hs2` input, sent as JSON.
///
/// The candidates come as the engine returns them; `hs2` decides how to show and insert them
/// (e.g. a method only up to its `(`).
@_documentation(visibility: private)
nonisolated struct HSIPCCompletionReply: Codable, Sendable, Equatable {
    struct Candidate: Codable, Sendable, Equatable {
        /// The bare name, as the menu shows it.
        let name: String
        /// What gets inserted after `base`: `frontmost()`, `find(hint)`, `window.`.
        let completion: String
        /// The declaration, e.g. `(method) HSApplication.activate(allWindows?: boolean): void`;
        /// `nil` when the engine doesn't know it.
        var signature: String? = nil
        /// The value's type, or a function's return type.
        var type: String? = nil
        /// `true` when marked `@deprecated`; left out of the JSON otherwise.
        var deprecated: Bool? = nil
        /// `true` for a language keyword (`while`), whose `type` is its group ("JS keyword · loop")
        /// and whose `signature` is a form of use, not a declaration; left out of the JSON otherwise.
        var keyword: Bool? = nil
    }

    /// The text before the completed name, which every candidate's `completion` follows. It
    /// differs from the input when an integer before its decimal point gets wrapped:
    /// `1.to` → `(1).`.
    let base: String
    let candidates: [Candidate]

    static let empty = HSIPCCompletionReply(base: "", candidates: [])

    /// The reply as sent over XPC.
    var json: String {
        guard let data = try? JSONEncoder().encode(self) else { return "{\"base\":\"\",\"candidates\":[]}" }
        return String(decoding: data, as: UTF8.self)
    }

    init(base: String, candidates: [Candidate]) {
        self.base = base
        self.candidates = candidates
    }

    /// Decodes a reply from `json`; `nil` if it isn't one.
    init?(json: String) {
        guard let reply = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)) else { return nil }
        self = reply
    }
}
