//
//  main.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Connects to Hammerspoon 2 via XPC (service name: net.tenshu.Hammerspoon-2.ipc),
//  evaluates JavaScript, and optionally streams log messages with colour-coded levels.
//
//  Security: in release builds the XPC connection is rejected by Hammerspoon 2 unless
//  both sides are signed with the same Team ID.
//

import Foundation
import Synchronization
import CommandLineKit

// MARK: - Log output

extension HammerspoonLogColor {
    /// The terminal color for a log level; the Console uses `nsColor` for the same meaning.
    nonisolated var textColor: TextColor {
        switch self {
        case .muted:        return .grey
        case .info:         return .blue
        case .warning:      return .yellow
        case .error:        return .red
        case .javaScript:   return .green
        case .input:        return .fuchsia
        case .autocomplete: return .teal
        case .help:         return .purple
        }
    }
}

extension HammerspoonCodeColor {
    /// The terminal color for a kind of code; the Console uses `nsColor` for the same meaning.
    nonisolated var textColor: TextColor {
        switch self {
        case .keyword:       return .fuchsia
        case .comment:       return .grey
        case .identifier:    return .blue
        case .number:        return .purple
        case .string:        return .red
        case .type:          return .aqua
        case .typeAlternate: return .olive
        case .heading:       return .default
        }
    }
}

extension HammerspoonLogLine {
    /// The line with terminal colors.
    nonisolated var ansiText: String {
        segments.map { segment in
            let text = segment.highlights.isEmpty ? segment.text : Self.highlighted(segment.text, segment.highlights)
            guard let color = segment.color else { return text }
            let properties = segment.isBold ? TextProperties(color.textColor, nil, .bold) : TextProperties(color.textColor, nil)
            return properties.apply(to: text)
        }.joined()
    }

    /// `text` with its syntax colors; the spans are UTF-16 ranges and don't overlap.
    private nonisolated static func highlighted(_ text: String, _ spans: [HammerspoonCodeSpan]) -> String {
        let utf16 = Array(text.utf16)
        var result = ""
        var position = 0
        for span in spans.sorted(by: { $0.location < $1.location })
        where span.location >= position && span.location + span.length <= utf16.count {
            result += String(decoding: utf16[position..<span.location], as: UTF16.self)
            let code = String(decoding: utf16[span.location..<(span.location + span.length)], as: UTF16.self)
            let properties = span.color == .heading ? TextProperties(nil, nil, .bold) : TextProperties(span.color.textColor, nil)
            result += properties.apply(to: code)
            position = span.location + span.length
        }
        return result + String(decoding: utf16[position...], as: UTF16.self)
    }
}

// MARK: - Helpers

private nonisolated func writeStderr(_ s: String) {
    if let data = s.data(using: .utf8) {
        FileHandle.standardError.write(data)
    }
}

/// The width of the terminal `descriptor` writes to; `nil` when it isn't one.
private nonisolated func terminalColumns(_ descriptor: Int32) -> Int? {
    var size = winsize()
    guard isatty(descriptor) == 1, unsafe ioctl(descriptor, TIOCGWINSZ, &size) == 0, size.ws_col > 0 else { return nil }
    return Int(size.ws_col)
}

// MARK: - Log delegate (receives pushed log entries from Hammerspoon 2)

// Where log entries are printed. While the REPL reads a line, LineReader prints them above
// the prompt and redraws the prompt and the input below them.
// @unchecked Sendable is safe: `lineReader` is set once, before the first line is read, and
// `LineReader.printAbove` may be called from any thread.
// Without a prompt (piped input, --no-prompt, --json) stdout carries only the results, so log
// lines go to stderr, colored only if stderr is a terminal.
// @unchecked Sendable is safe: `lineReader` and `isPiped` are set once, before the session connects
// or before the first line is read, and `LineReader.printAbove` may be called from any thread.
private nonisolated final class LogOutput: @unchecked Sendable {
    static let shared = LogOutput()
    nonisolated(unsafe) var lineReader: LineReader?
    nonisolated(unsafe) var isPiped = false
    let stderrIsTerminal = isatty(STDERR_FILENO) == 1

    /// The width of the terminal the log lines go to, read for each line so a resized window
    /// counts; `nil` when they don't go to a terminal.
    var columns: Int? {
        let toStderr = unsafe lineReader == nil && isPiped
        return terminalColumns(toStderr ? STDERR_FILENO : STDOUT_FILENO)
    }

    func print(_ line: HammerspoonLogLine) {
        if let lineReader = unsafe lineReader {
            lineReader.printAbove(line.ansiText)
        } else if unsafe isPiped {
            writeStderr((stderrIsTerminal ? line.ansiText : line.plainText) + "\n")
        } else {
            Swift.print(line.ansiText)
        }
    }
}

// nonisolated so NSXPCConnection can call logEntry from its internal queue.
private nonisolated final class HSIPCLogDelegate: NSObject, HSIPCClientProtocol {
    nonisolated func logEntry(level: String, message: String, date: Date, source: String, isResult: Bool, highlights: String) {
        guard let logLevel = HammerspoonLogType(name: level) else { return }
        var message = message
        var spans = HammerspoonCodeSpan.decode(highlights)
        // Documentation comes with a paragraph per line; the terminal would break it mid-word.
        // It starts on a line of its own, so it has the whole width.
        if logLevel == .help, let columns = LogOutput.shared.columns {
            (message, spans) = HammerspoonLogLine.wrapped(message, highlights: spans, width: columns)
        }
        let line = HammerspoonLogLine(level: logLevel, message: message, date: date,
                                      source: source.isEmpty ? nil : source, isResult: isResult,
                                      highlights: spans)
        LogOutput.shared.print(line)
    }
}

// Returns a code-signing requirement string that matches any binary signed with
// the same Team ID as this process. Used with setConnectionCodeSigningRequirement.
private nonisolated func peerSigningRequirement() -> String? {
    var selfCode: SecCode?
    guard unsafe SecCodeCopySelf([], &selfCode) == errSecSuccess, let selfCode else { return nil }

    var selfStatic: SecStaticCode?
    guard unsafe SecCodeCopyStaticCode(selfCode, [], &selfStatic) == errSecSuccess,
          let selfStatic else { return nil }

    var info: CFDictionary?
    guard unsafe SecCodeCopySigningInformation(selfStatic, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let teamID = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
          !teamID.isEmpty else { return nil }

    return "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\""
}

// MARK: - IPC client actor
//
// Wraps NSXPCConnection in an actor so the connection is always accessed from the
// actor's isolated context. Actors are Sendable, so the client can be captured in
// @Sendable closures (e.g. the tab-completion syncEval callback).

private actor HSIPCClient {
    private let connection: NSXPCConnection
    /// Set by `disconnect()`, so closing the connection isn't reported as lost.
    private let isDisconnecting: Flag

    private nonisolated final class Flag: Sendable {
        let value = Atomic<Bool>(false)
    }

    init() {
        let isDisconnecting = Flag()
        let c = NSXPCConnection(machServiceName: "net.tenshu.Hammerspoon-2.ipc")
        c.remoteObjectInterface = NSXPCInterface(with: HSIPCServerProtocol.self)
        c.exportedInterface = NSXPCInterface(with: HSIPCClientProtocol.self)
        c.exportedObject = HSIPCLogDelegate()
#if !DEBUG
        guard let requirement = peerSigningRequirement() else {
            writeStderr("Error: Unable to establish peer requirement\n")
            exit(1)
        }
        c.setCodeSigningRequirement(requirement)
#endif
        c.invalidationHandler = {
            guard !isDisconnecting.value.load(ordering: .sequentiallyConsistent) else { return }
            writeStderr("Error: Connection to Hammerspoon 2 was lost.\n")
            exit(1)
        }
        c.resume()
        connection = c
        self.isDisconnecting = isDisconnecting
    }

    // Send hello and wait for the reply: the active sessions (see `HelloSession`).
    func connect(minLogLevel: Int, name: String, receivesOwnLines: Bool, recentLineCount: Int) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                continuation.resume(throwing: error)
            } as? HSIPCServerProtocol
            guard let proxy else {
                continuation.resume(throwing: NSError(domain: "HSIPCClient", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Failed to obtain XPC proxy"]))
                return
            }
            proxy.hello(minLogLevel: minLogLevel, name: name, receivesOwnLines: receivesOwnLines,
                        recentLineCount: recentLineCount) { continuation.resume(returning: $0) }
        }
    }

    // Evaluate JS and return (text, isError); the text is nil when there is no result. `id` is
    // `HSIPCRequestID.background` for evaluations the user didn't type; `format` is a
    // `HSIPCResultFormat` value.
    func eval(code: String, id: String = UUID().uuidString,
              format: String = HSIPCResultFormat.display) async -> (String?, Bool) {
        await withCheckedContinuation { (continuation: CheckedContinuation<(String?, Bool), Never>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                continuation.resume(returning: ("XPC error: \(error.localizedDescription)", true))
            } as? HSIPCServerProtocol
            guard let proxy else {
                continuation.resume(returning: ("XPC proxy unavailable", true))
                return
            }
            proxy.evaluate(id: id, code: code, format: format) { result, isError in
                continuation.resume(returning: (result, isError))
            }
        }
    }

    // Ask the Console's completion engine about the text before the cursor; no candidates on an
    // XPC error. `isExplicit`: the user pressed Tab, rather than the menu opening by itself.
    func complete(input: String, isExplicit: Bool) async -> HSIPCCompletionReply {
        await withCheckedContinuation { (continuation: CheckedContinuation<HSIPCCompletionReply, Never>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
                continuation.resume(returning: .empty)
            } as? HSIPCServerProtocol
            guard let proxy else {
                continuation.resume(returning: .empty)
                return
            }
            proxy.complete(input: input, isExplicit: isExplicit) { json in
                continuation.resume(returning: HSIPCCompletionReply(json: json) ?? .empty)
            }
        }
    }

    // Ask TypeScript about errors in the whole input line, as the Console's code editor
    // underlines them; none on an XPC error.
    func diagnostics(input: String) async -> HSIPCDiagnosticsReply {
        await withCheckedContinuation { (continuation: CheckedContinuation<HSIPCDiagnosticsReply, Never>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
                continuation.resume(returning: .empty)
            } as? HSIPCServerProtocol
            guard let proxy else {
                continuation.resume(returning: .empty)
                return
            }
            proxy.diagnostics(input: input) { json in
                continuation.resume(returning: HSIPCDiagnosticsReply(json: json) ?? .empty)
            }
        }
    }

    // Send goodbye, so Hammerspoon 2 sends the log entries still due, then close the connection.
    // Waits at most a second for the reply, e.g. while the app is busy running JavaScript.
    func disconnect() async {
        isDisconnecting.value.store(true, ordering: .sequentiallyConsistent)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resume = ResumeOnce(continuation)
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
                resume()
            } as? HSIPCServerProtocol
            guard let proxy else {
                resume()
                return
            }
            proxy.goodbye { resume() }
            Task {
                try? await Task.sleep(for: .seconds(1))
                resume()
            }
        }
        connection.invalidate()
    }
}

/// A session in the hello reply.
private nonisolated struct HelloSession: Decodable {
    let name: String
    let pid: Int
    let isSelf: Bool

    /// The greeting for the reply, e.g. `Connected to Hammerspoon 2 as "micha" (2 sessions: hs2, micha)`;
    /// just `Connected to Hammerspoon 2` from an app that doesn't list the sessions.
    static func greeting(for reply: String) -> String {
        let greeting = "Connected to Hammerspoon 2"
        guard let sessions = try? JSONDecoder().decode([HelloSession].self, from: Data(reply.utf8)),
              let me = sessions.first(where: \.isSelf) else { return greeting }
        let label: (HelloSession) -> String = { session in
            // The pid only tells sessions with the same name apart
            sessions.count { $0.name == session.name } > 1 ? "\(session.name)[\(session.pid)]" : session.name
        }
        guard sessions.count > 1 else { return "\(greeting) as \"\(label(me))\"" }
        return "\(greeting) as \"\(label(me))\" (\(sessions.count) sessions: \(sessions.map(label).joined(separator: ", ")))"
    }
}

/// Resumes a continuation once, whichever of several callers comes first.
private nonisolated final class ResumeOnce: Sendable {
    private let continuation: Mutex<CheckedContinuation<Void, Never>?>

    init(_ continuation: CheckedContinuation<Void, Never>) {
        self.continuation = Mutex(continuation)
    }

    func callAsFunction() {
        continuation.withLock { $0.take() }?.resume()
    }
}

// MARK: - Argument parsing

private var flags = Flags()
private let logLevelFlag = flags.string("l", "log-level", description: "Show log messages at or above this level, like the Console's filter.\nLevels: \(HammerspoonLogType.allCases.map(\.name).joined(separator: "  ")), none\nDefault: error (errors, JavaScript output, input and suggestions)")
private let nameFlag     = flags.string("n", "name",       description: "Name of this session, shown in its prompt and in the log (default: hs2)")
private let tailFlag     = flags.int("t", "tail", paramIdent: "N", description: "Show the last N log messages at or above the log level when connecting\n(default: 10 in a terminal, 0 when input is piped)")
private let noPromptFlag = flags.option(nil, "no-prompt",   description: "Suppress the prompt and print only results (useful when piping input)")
private let jsonFlag     = flags.option(nil, "json",        description: "Print results as JSON (JSON.stringify), e.g. for jq; implies --no-prompt.\nHammerspoon objects carry __type and __description")
private let jsonDataFlag = flags.option(nil, "json-data",   description: "Like --json, without the __type and __description meta keys (like hs.jsonData)")
private let noDiagnosticsFlag = flags.option(nil, "no-diagnostics", description: "Don't mark errors while typing (also off when Settings → Experimental → Errors is)")
private let helpFlag     = flags.option("h", "help",        description: "Show this help")
private let greetingLogo = GreetingLogo(flags: flags)

if let failure = flags.parsingFailure() {
    writeStderr("error: \(failure)\n")
    exit(1)
}

if helpFlag.wasSet {
    print(flags.usageDescription(usageName: "USAGE", synopsis: "hs2 [options]", optionsName: "OPTIONS"))
    print("""

    SETUP
      Add to your Hammerspoon 2 config (init.js):
        hs.ipc.start()

    INSTALL THE BINARY
      From the Hammerspoon 2 JavaScript console:
        hs.ipc.installBinary()              // installs to /usr/local/bin/hs2
        hs.ipc.installBinary("/opt/homebrew/bin")

    SCRIPTS
      With piped input (or --no-prompt, --json, --json-data), each complete statement is
      evaluated in turn; code spanning several lines is sent as one piece.
        stdout       only the results: a string as it is, anything else as the Console shows it
        stderr       errors and log lines (console.log too), colored only on a terminal
        exit status  1 if any statement threw an error, otherwise 0
      Examples:
        echo 'hs.application.frontmost().title' | hs2
        echo 'hs.window.allWindows()' | hs2 --json | jq -r '.[].__description'
        echo 'hs.application.runningApplications().map(a => ({ title: a.title, pid: a.pid }))' | hs2 --json-data
    """)
    exit(0)
}

private let showPrompt = !noPromptFlag.wasSet && !jsonFlag.wasSet && !jsonDataFlag.wasSet

/// Interactive: LineReader reads from a terminal, and typed code and results come back from the
/// log, like in the Console. Otherwise results are printed directly, for scripts.
private let isInteractive = showPrompt && isatty(STDIN_FILENO) == 1

/// Shown in the prompt and in the log's Input lines, so sessions can be told apart.
private let sessionName: String = {
    let name = nameFlag.value?.trimmingCharacters(in: .whitespaces) ?? ""
    return name.isEmpty ? "hs2" : name
}()

private let minLogLevel: Int = {
    guard let str = logLevelFlag.value else { return HammerspoonLogType.error.rawValue }
    if str.lowercased() == "none" { return Int.max }
    guard let level = HammerspoonLogType(name: str) else {
        writeStderr("error: unknown log level '\(str)'\n")
        exit(1)
    }
    return level.rawValue
}()

/// The log's last lines, so a new session sees what just happened.
private let recentLineCount: Int = {
    guard let count = tailFlag.value else { return isInteractive ? 10 : 0 }
    guard count >= 0 else {
        writeStderr("error: --tail needs a count of 0 or more\n")
        exit(1)
    }
    return count
}()

// MARK: - Completion helpers

// Remembers the app's answers for the line being edited: the hint and the menu ask about the same
// text, and the menu asks again on every key typed into it. Cleared for each new line, as the
// objects and the session may have changed by then.
private nonisolated final class CompletionCache: Sendable {
    private let entries = Mutex<[String: HSIPCCompletionReply]>([:])

    func reply(for input: String, isExplicit: Bool,
               complete: (String, Bool) -> HSIPCCompletionReply?) -> HSIPCCompletionReply? {
        let key = (isExplicit ? "tab:" : "auto:") + input
        if let cached = entries.withLock({ $0[key] }) { return cached }
        let reply = complete(input, isExplicit)
        if let reply { entries.withLock { $0[key] = reply } }
        return reply
    }

    func removeAll() { entries.withLock { $0.removeAll() } }
}

extension HSIPCCompletionReply {
    /// The menu's entries; each one's text is the whole line after choosing it.
    nonisolated var lineCompletions: [LineCompletion] {
        candidates.map {
            LineCompletion(text: base + $0.insertion, label: $0.name, detail: $0.detail,
                           labelProperties: $0.deprecated == true ? .strikethrough : .empty)
        }
    }
}

extension HSIPCCompletionReply.Candidate {
    /// What gets inserted: methods stop after `(` so the arguments can be typed right away,
    /// instead of the parameter names the engine puts there (`find(hint)` → `find(`).
    nonisolated var insertion: String {
        guard let open = completion.firstIndex(of: "(") else { return completion }
        return String(completion[...open])
    }

    /// Shown dimmed next to the name: a method's parameters and return type from its signature
    /// (`(allWindows?: boolean): void`, `<S extends HSScreen>(predicate: …): this is S[]`),
    /// otherwise the type; a keyword's group ("JS keyword · loop"); after "deprecated" when it is.
    nonisolated var detail: String? {
        let signatureDetail: String?
        if keyword == true {
            signatureDetail = type
        } else if let signature, let call = signature.firstMatch(of: try! Regex("\\b\(NSRegularExpression.escapedPattern(for: name))(?=[(<])")) {
            signatureDetail = String(signature[call.range.upperBound...])
        } else {
            signatureDetail = type
        }
        guard deprecated == true else { return signatureDetail }
        return ["deprecated", signatureDetail].compactMap { $0 }.joined(separator: " ")
    }
}

// MARK: - Errors while typing

/// Marks TypeScript's errors in the input like the Console's code editor: red for errors, orange
/// for warnings, the message in a row below while the cursor is on one. Asks the app 150 ms after
/// the last change, in the background, so typing never waits for it.
private nonisolated final class DiagnosticsMarker: Sendable {
    /// How long typing has to pause, as in the Console.
    static let delay = Duration.milliseconds(150)

    private let client: HSIPCClient
    // Written once before the first line is read; LineReader.setHighlights may be called from
    // any thread.
    private nonisolated(unsafe) let lineReader: LineReader
    private let styles: Styles
    private let task = Mutex<Task<Void, Never>?>(nil)

    init(client: HSIPCClient, lineReader: LineReader, environment: [String: String], isDarkBackground: Bool?) {
        self.client = client
        unsafe self.lineReader = lineReader
        self.styles = Styles(environment: environment, isDarkBackground: isDarkBackground)
    }

    /// Called on every change of the input: drops the pending check and starts a new one.
    func inputChanged(_ input: String) {
        let next: Task<Void, Never>? = input.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Task.detached { [self] in
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled else { return }
            let reply = await client.diagnostics(input: input)
            guard !Task.isCancelled else { return }
            // LineReader applies them only while the input is still `input`
            unsafe lineReader.setHighlights(highlights(for: reply, in: input), for: input)
        }
        task.withLock {
            $0?.cancel()
            $0 = next
        }
    }

    private func highlights(for reply: HSIPCDiagnosticsReply, in input: String) -> [LineHighlight] {
        reply.diagnostics.flatMap { diagnostic -> [LineHighlight] in
            guard let range = diagnostic.characterRange(in: input) else { return [] }
            let isDeprecated = diagnostic.isDeprecated == true
            let highlight = LineHighlight(range: range,
                                          style: diagnostic.isWarning ? styles.warning : styles.error,
                                          message: diagnostic.message,
                                          messagePrefix: isDeprecated ? "deprecated: " : diagnostic.isWarning ? "warning: " : "error: ",
                                          messagePrefixProperties: TextProperties(diagnostic.isWarning ? .extended(styles.orange) : .red, nil))
            guard isDeprecated else { return [highlight] }
            if let style = styles.deprecatedWithoutUnderline {
                return [LineHighlight(range: range, style: style, message: highlight.message,
                                      messagePrefix: highlight.messagePrefix,
                                      messagePrefixProperties: highlight.messagePrefixProperties)]
            }
            // Struck through as a highlight of its own, sent in its own escape sequence
            return [LineHighlight(range: range, style: "9"), highlight]
        }
    }


    /// SGR parameters for the underlines. Curly and coloured underlines only where they were
    /// checked to work: Terminal.app reads `4:3` as a yellow background and `4:0` as a black one
    /// that sticks, Warp draws both straight and white. Elsewhere the text takes the color, which
    /// the straight underline then has too (checked 2026-10-17 in Warp, Terminal.app, iTerm2;
    /// Ghostty and Wave draw curly coloured ones, 2026-10-21).
    /// The orange is a 256-color one, as ANSI's 16 colors have none: 214 on a dark background,
    /// 166 (#d75f00) on a light one or when the terminal doesn't say (OSC 11 with the logo),
    /// since 214 is hard to read on white.
    struct Styles: Sendable {
        let error: String
        let warning: String
        /// A use of something deprecated in a terminal that can't strike through and underline
        /// the same text: Warp draws only the underline then, so it gets struck through and
        /// orange, without an underline. `nil` elsewhere: struck through (SGR 9, which
        /// Terminal.app ignores) and underlined like a warning.
        let deprecatedWithoutUnderline: String?
        /// The orange's 256-color number, also for "warning:" and "deprecated:" before the message
        let orange: UInt8

        init(environment: [String: String], isDarkBackground: Bool?) {
            orange = isDarkBackground == true ? 214 : 166
            let program = environment["TERM_PROGRAM"] ?? ""
            let term = environment["TERM"] ?? ""
            let isMultiplexed = environment["TMUX"] != nil || term.hasPrefix("screen") || term.hasPrefix("tmux")
            let isExtended = !isMultiplexed &&
                (["iTerm.app", "ghostty", "WezTerm", "waveterm", "claude-desktop", "vscode"].contains(program) ||
                 ["xterm-kitty", "xterm-ghostty"].contains(term))
            error = isExtended ? "31;4:3;58:5:196" : "31;4"
            warning = isExtended ? "4:3;58:5:\(orange)" : "38;5;\(orange);4"
            deprecatedWithoutUnderline = program == "WarpTerminal" ? "9;38;5;\(orange)" : nil
        }
    }
}

// Passes a result from a Task.detached back to a DispatchSemaphore caller.
// @unchecked Sendable is safe: the semaphore provides happens-before ordering between
// the Task write and the outer-scope read — there is no concurrent access.
private final class ResultBox<T: Sendable>: @unchecked Sendable {
    nonisolated(unsafe) var value: T?
}

// MARK: - Entry point
//
// Top-level `await` makes the program entry point async (@MainActor by default isolation).
// HSIPCClient is an actor so it runs on the Swift cooperative pool independently of the
// main thread, preventing NWConnection-style blocking conflicts.

// Restore the terminal on every exit: `exit(1)` from the connection's invalidation handler
// (e.g. when Hammerspoon 2 restarts) would otherwise leave it in LineReader's raw mode, and
// the shell's next output would run down the screen as a staircase.
//
// A program that was killed in raw mode (no `atexit`) can leave the terminal without output
// processing: hs2's first lines then ran down the screen as a staircase, and hs2 kept that state
// as the one to restore. So the settings hs2 relies on are reset first (like part of `stty sane`).
private nonisolated(unsafe) var originalTerminalAttributes = termios()
if isatty(STDIN_FILENO) == 1, unsafe tcgetattr(STDIN_FILENO, &originalTerminalAttributes) == 0 {
    unsafe originalTerminalAttributes.c_oflag |= tcflag_t(OPOST | ONLCR)
    unsafe originalTerminalAttributes.c_iflag |= tcflag_t(ICRNL)
    unsafe originalTerminalAttributes.c_lflag |= tcflag_t(ICANON | ECHO | ISIG | IEXTEN)
    _ = unsafe tcsetattr(STDIN_FILENO, TCSANOW, &originalTerminalAttributes)
    atexit {
        _ = unsafe tcsetattr(STDIN_FILENO, TCSANOW, &originalTerminalAttributes)
    }
}

// A short greeting in a terminal, beside a logo (Logos.swift); scripts piping into hs2 get only
// their results.
private let greeting = [
    TextProperties(.blue, nil, .bold).apply(to: "Hammerspoon 2") + " · JavaScript for your Mac",
    "Run " + TextProperties(.teal, nil).apply(to: "hs2 --help") + " for options.",
    TextProperties(.grey, nil).apply(to: "Tab completes · ↑↓ history · exit, quit or Ctrl-C leaves"),
]
if greetingLogo.listRequested {
    greetingLogo.showList(beside: greeting)
    exit(0)
}
// Whether the terminal's background is dark, asked with the logo: the diagnostics' orange
private var isDarkBackground: Bool? = nil
if isInteractive {
    isDarkBackground = greetingLogo.show(beside: greeting)
    print()
}

private let client = HSIPCClient()

// Without a prompt, recent and live log lines go to stderr from the start
unsafe LogOutput.shared.isPiped = !isInteractive

private let helloReply: String
do {
    helloReply = try await client.connect(minLogLevel: minLogLevel, name: sessionName, receivesOwnLines: isInteractive,
                                       recentLineCount: recentLineCount)
} catch {
    writeStderr("Error: Cannot connect to Hammerspoon 2.\n")
    writeStderr("Make sure Hammerspoon 2 is running and IPC is enabled:\n")
    writeStderr("  hs.ipc.start()\n")
    exit(1)
}

// Scripts get only their results, e.g. for `$(echo "1+1" | hs2)`
if isInteractive { print(TextProperties(.blue, nil).apply(to: HelloSession.greeting(for: helloReply))) }

// REPL loop — LineReader provides readline-style editing and history when stdin is a
// terminal. For piped input or --no-prompt mode, fall back to plain readLine().
private let lineReader = isInteractive ? LineReader() : nil
unsafe LogOutput.shared.lineReader = lineReader

private let completionCache = CompletionCache()

/// Piped input and --no-prompt: collects lines until they form complete JavaScript.
private let pipedInput = lineReader == nil ? PipedInputBuffer() : nil

/// Without a prompt: results go to stdout, errors to stderr (red if it's a terminal), and an
/// error makes hs2 exit with status 1, so scripts can tell.
private var hadError = false
private let resultFormat = jsonDataFlag.wasSet ? HSIPCResultFormat.jsonData
    : jsonFlag.wasSet ? HSIPCResultFormat.json : HSIPCResultFormat.display

private func evaluateAndPrint(_ code: String) async {
    let (result, isError) = await client.eval(code: code, format: resultFormat)
    if isError {
        hadError = true
        let message = result ?? "Error"
        writeStderr((LogOutput.shared.stderrIsTerminal ? TextProperties(.red, nil).apply(to: message) : message) + "\n")
    } else if let result {
        // `?name` answers with documentation, a paragraph per line, which a terminal would break mid-word
        if code.first == "?", let columns = terminalColumns(STDOUT_FILENO) {
            print(HammerspoonLogLine.wrapped(result, highlights: [], width: columns).text)
        } else {
            print(result)
        }
    }
}

if let lr = lineReader {
    // Completion comes from the app's engine (Settings → Experimental → Completion engine), the
    // same as the Console's, through a synchronous IPC round-trip: LineReader's callbacks
    // aren't async.
    //
    // Task.detached dispatches the request on the cooperative pool while DispatchSemaphore
    // holds the main OS thread. HSIPCClient is a plain actor (not @MainActor), so its
    // continuations resolve on the cooperative pool — the blocked main thread doesn't
    // create a deadlock. Timeout: 1 s — TypeScript's first answer takes ~650 ms (the app
    // prepares it when the session connects), and a module's first use loads it in the app.
    // `nil` on timeout, so that isn't cached as "nothing to complete".
    let syncComplete: @Sendable (String, Bool) -> HSIPCCompletionReply? = { [client] input, isExplicit in
        let sem = DispatchSemaphore(value: 0)
        let box = ResultBox<HSIPCCompletionReply>()
        Task.detached {
            unsafe box.value = await client.complete(input: input, isExplicit: isExplicit)
            sem.signal()
        }
        guard sem.wait(timeout: .now() + 1) == .success else { return nil }
        return unsafe box.value
    }
    let completions: @Sendable (String, Bool) -> [LineCompletion] = { [completionCache] input, isExplicit in
        completionCache.reply(for: input, isExplicit: isExplicit, complete: syncComplete)?.lineCompletions ?? []
    }

    // Like the Console: typing `.`, or choosing a module, opens the menu for the members by itself
    lr.completionMenuTriggers = ["."]
    lr.setCompletionMenuCallback { buffer, trigger in
        completions(buffer, trigger == .tab)
    }
    // Hints fire on every keypress. The app offers nothing by itself behind `)`, a space or in a
    // number, so there is no hint where every name would match.
    lr.setHintsCallback { buffer in
        guard let first = completions(buffer, false).first(where: { $0.text.count > buffer.count && $0.text.hasPrefix(buffer) }) else {
            return nil
        }
        return (String(first.text.dropFirst(buffer.count)), TextProperties(.grey, nil))
    }

    if !noDiagnosticsFlag.wasSet {
        let marker = DiagnosticsMarker(client: client, lineReader: lr, environment: ProcessInfo.processInfo.environment,
                                       isDarkBackground: isDarkBackground)
        lr.setInputChangedCallback { marker.inputChanged($0) }
    }
}

while true {
    let rawLine: String?

    if let lr = lineReader {
        do {
            rawLine = try lr.readLine(
                prompt: HammerspoonLogLine.prompt(for: sessionName),
                promptProperties: TextProperties(.blue, nil, .bold)
            )
        } catch LineReaderError.CTRLC {
            rawLine = nil
        } catch {
            rawLine = nil
        }
    } else {
        rawLine = readLine(strippingNewline: true)
    }

    completionCache.removeAll()

    guard let line = rawLine else {
        // Piped code that never became complete is still sent, so the app reports its error
        if let rest = pipedInput?.flush() { await evaluateAndPrint(rest) }
        await client.disconnect()
        break
    }

    var code = line.trimmingCharacters(in: .whitespacesAndNewlines)
    if let pipedInput {
        guard let complete = pipedInput.append(line) else { continue }
        code = complete.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard !code.isEmpty else { continue }

    // Typed at the prompt, these end the session instead of being looked up as JavaScript
    if isInteractive, ["exit", "quit"].contains(code) {
        await client.disconnect()
        break
    }

    lineReader?.addHistory(code)

    if let lr = lineReader {
        // The typed line comes back from the log as an Input line, like in the Console, so the
        // prompt line is replaced by it; the result follows the same way.
        lr.eraseLastLine(promptWidth: HammerspoonLogLine.prompt(for: sessionName).count + line.count)
        _ = await client.eval(code: code)
        continue
    }

    await evaluateAndPrint(code)
}

if hadError { exit(1) }
