//
//  PipedInput.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Piped input (and --no-prompt) is read line by line. A function, an object literal or any other
//  code spread over several lines would fail with "Unexpected end of script" if each line were sent
//  on its own, so lines are collected until they form complete JavaScript, like Node's REPL does.
//  Each complete statement is still sent by itself and prints its own result.
//
//  The check runs locally in a JavaScriptCore context of hs2's own: no IPC round-trip, and nothing
//  shows up in the app's log.
//

import Foundation
import JavaScriptCore

final class PipedInputBuffer {
    private var lines: [String] = []
    /// Only used to parse; no code ever runs in it
    private let context = JSContext()

    /// Adds a line of input.
    /// - Returns: The collected code once it is complete JavaScript, otherwise nil
    func append(_ line: String) -> String? {
        // Blank lines between statements are skipped; inside a statement they are kept
        if lines.isEmpty, line.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        lines.append(line)
        let code = lines.joined(separator: "\n")
        guard !isIncomplete(code) else { return nil }
        lines.removeAll()
        return code
    }

    /// The code left over when the input ends, even if incomplete, so the app reports the error.
    func flush() -> String? {
        defer { lines.removeAll() }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Whether `code` is a valid start that more lines could finish. Real syntax errors count as
    /// complete: they are sent as they are, and the app reports them.
    private func isIncomplete(_ code: String) -> Bool {
        guard let message = syntaxError(in: code) else { return false }
        if message.contains("Unexpected end of script") || message.contains("Multiline comment was not closed") {
            return true
        }
        // JavaScriptCore reports an unclosed '…' string the same way as an unclosed `…` template,
        // but only a template may continue on the next line
        return message.contains("Unexpected EOF") && code.contains("`")
    }

    private func syntaxError(in code: String) -> String? {
        guard let context = unsafe context?.jsGlobalContextRef else { return nil }
        let script = unsafe JSStringCreateWithCFString(code as CFString)
        defer { unsafe JSStringRelease(script) }
        var exception: JSValueRef?
        guard unsafe !JSCheckScriptSyntax(context, script, nil, 1, &exception),
              let exception = unsafe exception,
              let text = unsafe JSValueToStringCopy(context, exception, nil) else { return nil }
        defer { unsafe JSStringRelease(text) }
        return unsafe JSStringCopyCFString(nil, text) as String
    }
}
