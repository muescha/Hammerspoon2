//
//  HSIPCProtocols.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Mirror of Hammerspoon 2/Modules/hs.ipc/HSIPCProtocols.swift.
//  Both sides must declare identical @objc protocol names and selector signatures
//  so NSXPCInterface can match them at runtime.
//

import Foundation

/// Implemented by the Hammerspoon 2 app; called by the `hs2` CLI tool.
@objc protocol HSIPCServerProtocol: NSObjectProtocol {
    nonisolated func hello(minLogLevel: Int, name: String, receivesOwnLines: Bool, recentLineCount: Int,
                           withReply reply: @escaping (String) -> Void)
    nonisolated func evaluate(id: String, code: String, withReply reply: @escaping (String, Bool) -> Void)
    nonisolated func goodbye(withReply reply: @escaping () -> Void)
}

/// Implemented by the `hs2` CLI tool; called by Hammerspoon 2 to push log entries.
@objc protocol HSIPCClientProtocol: NSObjectProtocol {
    nonisolated func logEntry(level: String, message: String, date: Date, source: String, isResult: Bool, highlights: String)
}

/// Request ids for `HSIPCServerProtocol.evaluate(id:code:withReply:)` with a meaning.
enum HSIPCRequestID {
    /// An evaluation the user didn't type (e.g. `hs2`'s completion): logged, but not sent back
    /// to the session as its own lines.
    nonisolated static let background = "background"
}
