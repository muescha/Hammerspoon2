//
//  HSIPCDiagnosticsReply+Engine.swift
//  Hammerspoon 2
//

import Foundation

extension HSIPCDiagnosticsReply {
    /// The errors in `text` (an `hs2` input) as the Console's code editor shows them, from
    /// `diagnose` (`TypeScriptCompletionEngine.diagnostics(in:)`): checked against the shared
    /// session, so a `const` from an earlier Console or `hs2` line counts. Empty when `isEnabled`
    /// is off (Settings → Experimental → Errors), for an empty input, and without `typescript.js`.
    @MainActor
    static func make(for text: String, isEnabled: Bool,
                     diagnose: (String) async -> [TypeScriptDiagnostic]) async -> HSIPCDiagnosticsReply {
        guard isEnabled, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .empty }
        return HSIPCDiagnosticsReply(diagnostics: await diagnose(text).map {
            Diagnostic(location: $0.location, length: $0.length, message: $0.displayMessage, isWarning: $0.isWarning,
                       isDeprecated: $0.isDeprecated ? true : nil)
        })
    }
}
