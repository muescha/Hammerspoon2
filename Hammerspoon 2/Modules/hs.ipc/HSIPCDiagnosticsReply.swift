//
//  HSIPCDiagnosticsReply.swift
//  Hammerspoon 2
//
//  The reply of `HSIPCServerProtocol.diagnostics(input:withReply:)`.
//  Shared with the `hs2` target, so it only uses Foundation.
//

import Foundation

/// The errors TypeScript finds in an `hs2` input, as the Console's code editor underlines them,
/// sent as JSON.
@_documentation(visibility: private)
nonisolated struct HSIPCDiagnosticsReply: Codable, Sendable, Equatable {
    struct Diagnostic: Codable, Sendable, Equatable {
        /// Start of the range in UTF-16 code units, as TypeScript counts.
        let location: Int
        /// Length of the range in UTF-16 code units.
        let length: Int
        /// The message as the Console shows it.
        let message: String
        /// A likely, not a certain error: shown in yellow instead of red.
        let isWarning: Bool
        /// A use of something marked `@deprecated`: struck through. Left out of the JSON
        /// otherwise, so an `hs2` without it still reads the reply.
        var isDeprecated: Bool? = nil

        /// The range in `text`'s `Character`s; `nil` when it doesn't fit `text` or is empty.
        /// Characters outside the BMP (emoji) count twice in UTF-16 but once here.
        func characterRange(in text: String) -> Range<Int>? {
            let nsText = text as NSString
            guard length > 0, location >= 0, location + length <= nsText.length else { return nil }
            // A range that starts or ends inside a character (surrogate pair, combining mark) grows to it
            let composed = nsText.rangeOfComposedCharacterSequences(for: NSRange(location: location, length: length))
            guard let range = Range(composed, in: text) else { return nil }
            let lower = text.distance(from: text.startIndex, to: range.lowerBound)
            return lower..<(lower + text.distance(from: range.lowerBound, to: range.upperBound))
        }
    }

    let diagnostics: [Diagnostic]

    static let empty = HSIPCDiagnosticsReply(diagnostics: [])

    /// The reply as sent over XPC.
    var json: String {
        guard let data = try? JSONEncoder().encode(self) else { return "{\"diagnostics\":[]}" }
        return String(decoding: data, as: UTF8.self)
    }

    init(diagnostics: [Diagnostic]) {
        self.diagnostics = diagnostics
    }

    /// Decodes a reply from `json`; `nil` if it isn't one.
    init?(json: String) {
        guard let reply = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)) else { return nil }
        self = reply
    }
}
