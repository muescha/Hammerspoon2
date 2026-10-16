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
    nonisolated func evaluate(id: String, code: String, format: String,
                              withReply reply: @escaping (String?, Bool) -> Void)
    nonisolated func complete(input: String, isExplicit: Bool, withReply reply: @escaping (String) -> Void)
    nonisolated func diagnostics(input: String, withReply reply: @escaping (String) -> Void)
    nonisolated func goodbye(withReply reply: @escaping () -> Void)
}

/// Implemented by the `hs2` CLI tool; called by Hammerspoon 2 to push log entries.
@objc protocol HSIPCClientProtocol: NSObjectProtocol {
    nonisolated func logEntry(level: String, message: String, date: Date, source: String, isResult: Bool, highlights: String)
}

/// Values for the `format` of `HSIPCServerProtocol.evaluate(id:code:format:withReply:)`.
enum HSIPCResultFormat {
    /// As the log shows it (`inspect`), a string result as it is
    nonisolated static let display = "display"
    /// `JSON.stringify` of the result (`hs2 --json`)
    nonisolated static let json = "json"
    /// Like `json`, without the `__type`/`__description` meta keys (`hs2 --json-data`)
    nonisolated static let jsonData = "jsonData"
}

/// Request ids for `HSIPCServerProtocol.evaluate(id:code:format:withReply:)` with a meaning.
enum HSIPCRequestID {
    /// An evaluation the user didn't type: logged, but not sent back to the session as its own
    /// lines, and not recorded for the completion's session.
    nonisolated static let background = "background"
}
