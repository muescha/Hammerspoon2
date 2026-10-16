//
//  HSIPCProtocols.swift
//  Hammerspoon 2
//
//  Shared XPC protocol definitions. The same declarations live in hs/HSIPCProtocols.swift
//  for the CLI target — both sides must agree on the ObjC selector names.
//

import Foundation

/// Implemented by the Hammerspoon 2 app; called by the `hs` CLI tool.
@objc protocol HSIPCServerProtocol: NSObjectProtocol {
    /// Configure log forwarding and confirm the connection.
    ///
    /// - Parameter minLogLevel: Minimum log severity raw value to receive.
    ///   Pass `Int.max` to suppress all log messages.
    /// - Parameter name: The session's name, shown in the prompt of its Input log lines.
    /// - Parameter receivesOwnLines: Also send the session its own Input lines and results,
    ///   whatever `minLogLevel` is: an interactive `hs2` shows everything from the log.
    /// - Parameter recentLineCount: How many of the newest log entries at or above `minLogLevel`
    ///   to send first, before the live ones; they arrive before the reply.
    /// - Parameter reply: Called on success with the active sessions as JSON, in the order they
    ///   connected: `[{"name": String, "pid": Int, "isSelf": Bool}]`, `isSelf` for this session.
    nonisolated func hello(minLogLevel: Int, name: String, receivesOwnLines: Bool, recentLineCount: Int,
                           withReply reply: @escaping (String) -> Void)

    /// Evaluate JavaScript in the live Hammerspoon 2 engine.
    ///
    /// - Parameter id: Opaque request identifier echoed back in the reply.
    /// - Parameter code: JavaScript source to evaluate.
    /// - Parameter format: How the result comes back as text (`HSIPCResultFormat`).
    /// - Parameter reply: Called with `(text, isError)`. The text is nil when there is no result
    ///   (`undefined`), or when the session sees the result through the log anyway (interactive).
    nonisolated func evaluate(id: String, code: String, format: String,
                              withReply reply: @escaping (String?, Bool) -> Void)

    /// Complete the expression at the end of `input` with the Console's completion engine
    /// (Settings → Experimental → Completion engine).
    ///
    /// - Parameter input: The text before the cursor.
    /// - Parameter isExplicit: The user asked (Tab). `false` when the menu opens by itself or for
    ///   a hint: then nothing is offered behind `)`, a space or in a number, like in the Console.
    /// - Parameter reply: Called with an `HSIPCCompletionReply` as JSON; no candidates when there
    ///   is nothing to complete.
    nonisolated func complete(input: String, isExplicit: Bool, withReply reply: @escaping (String) -> Void)

    /// The errors TypeScript finds in `input`, as the Console's code editor underlines them, also
    /// against earlier Console and `hs2` lines (a `const` declared again).
    ///
    /// - Parameter input: The whole input line.
    /// - Parameter reply: Called with an `HSIPCDiagnosticsReply` as JSON; no diagnostics when there
    ///   are none, the input is empty, or Settings → Experimental → Errors is off.
    nonisolated func diagnostics(input: String, withReply reply: @escaping (String) -> Void)

    /// End the session before closing the connection, so the app doesn't take it as lost.
    ///
    /// - Parameter reply: Called once the log entries due to the session are sent; they
    ///   arrive before the reply.
    nonisolated func goodbye(withReply reply: @escaping () -> Void)
}

/// Implemented by the `hs` CLI tool; called by Hammerspoon 2 to push log entries.
@objc protocol HSIPCClientProtocol: NSObjectProtocol {
    /// Deliver a single log entry to the CLI.
    ///
    /// - Parameter date: When it was logged.
    /// - Parameter source: Who typed an Input line: an `hs2` session's name, empty for the Console.
    /// - Parameter isResult: The message is the result of evaluated code.
    /// - Parameter highlights: Syntax colors in the message (`HammerspoonCodeSpan.encode`).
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
