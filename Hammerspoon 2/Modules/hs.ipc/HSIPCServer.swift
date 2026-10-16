//
//  HSIPCServer.swift
//  Hammerspoon 2
//

import Foundation
import Observation
import os
import Security

// MARK: - Server

@safe @MainActor
final class HSIPCServer: NSObject {
    static let serviceName = "net.tenshu.Hammerspoon-2.ipc"

    private(set) var isListening = false

    private var listener: NSXPCListener?

    // Per-connection state, keyed by ObjectIdentifier for O(1) add/remove.
    private var connections: [ObjectIdentifier: ConnectionEntry] = [:]

    private struct ConnectionEntry {
        let connection: NSXPCConnection
        /// Tells sessions with the same name apart in the log.
        let pid: pid_t
        /// Keeps the sessions in the order they connected, for the list of active ones.
        let serial: Int
        var minLogLevel: Int = Int.max
        /// Shown in the prompt of the session's Input lines.
        var name = "hs2"
        /// Whether the session gets its own Input lines and results back (interactive `hs2`).
        var receivesOwnLines = false
        /// Whether the session said goodbye, so closing the connection is its regular end.
        var saidGoodbye = false

        /// The session in the log, e.g. `micha[4711]`.
        var label: String { "\(name)[\(pid)]" }
    }

    // Numbers the connections in the order they arrive.
    private var connectionCount = 0

    // Sequence number of the last log entry forwarded; seeded at start to skip history.
    private var lastBroadcastSequence: UInt64 = 0
    private var observationTask: Task<Void, Never>?

    // MARK: - Lifecycle

    func start() {
        guard !isListening else {
            AKWarning("hs.ipc: Already listening")
            return
        }
        let lnr = NSXPCListener(machServiceName: Self.serviceName)
        lnr.delegate = self
        #if !DEBUG
        guard let req = peerSigningRequirement() else {
            AKError("hs.ipc: Cannot determine signing Team ID — refusing to start without peer authentication")
            return
        }
        lnr.setConnectionCodeSigningRequirement(req)
        #else
        AKWarning("hs.ipc: DEBUG build — peer code-signing check disabled")
        #endif
        lnr.resume()
        listener = lnr
        isListening = true
        startObservingLog()
        AKInfo("hs.ipc: Listening on \(Self.serviceName)")
    }

    // Returns a code-signing requirement string that matches any binary signed with
    // the same Team ID as this process. Used with setConnectionCodeSigningRequirement.
    private func peerSigningRequirement() -> String? {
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

    func stop() {
        observationTask?.cancel()
        observationTask = nil
        for entry in connections.values { entry.connection.invalidate() }
        connections.removeAll()
        listener?.invalidate()
        listener = nil
        isListening = false
        AKDebug("hs.ipc: Server stopped")
    }

    // MARK: - Connection management (called via Task { @MainActor } from nonisolated delegate)

    fileprivate func addConnection(_ box: XPCConnectionBox) {
        let conn = unsafe box.connection
        connectionCount += 1
        connections[ObjectIdentifier(conn)] = ConnectionEntry(connection: conn, pid: conn.processIdentifier,
                                                              serial: connectionCount)
        // The session's name comes with its hello
        AKDebug("hs.ipc: Incoming connection from pid \(conn.processIdentifier)")
    }

    fileprivate func removeConnection(id: ObjectIdentifier) {
        guard let entry = connections.removeValue(forKey: id) else { return }
        let end = entry.saidGoodbye ? "disconnected" : "lost its connection"
        logSessionEvent("hs.ipc: Session \(entry.label) \(end) — \(activeSessionsDescription)")
    }

    /// The session on `connectionID` said goodbye: it still gets the log entries due to it,
    /// before the reply.
    fileprivate func goodbye(connectionID: ObjectIdentifier) {
        broadcastNewEntries()
        connections[connectionID]?.saidGoodbye = true
    }

    fileprivate func configure(connectionID: ObjectIdentifier, minLogLevel: Int, name: String, receivesOwnLines: Bool,
                               recentLineCount: Int) {
        // What is logged until now goes out first, so the session's recent lines end where its
        // live ones begin, without a gap or a line twice
        broadcastNewEntries()
        connections[connectionID]?.minLogLevel = minLogLevel
        connections[connectionID]?.name = name
        connections[connectionID]?.receivesOwnLines = receivesOwnLines
        // An interactive session completes as it types; TypeScript needs ~650 ms for its first answer
        if receivesOwnLines { SettingsManager.shared.consoleCompletionSource.prewarm() }
        guard let entry = connections[connectionID] else { return }
        sendRecentEntries(recentLineCount, to: entry)
        // The session greets itself from the hello reply, so this line goes only to the others
        logSessionEvent("hs.ipc: Session \(entry.label) connected — \(activeSessionsDescription)",
                        origin: connectionID)
    }

    /// The connected sessions, in the order they connected.
    private var activeSessions: [ConnectionEntry] {
        connections.values.sorted { $0.serial < $1.serial }
    }

    /// The hello reply: the active sessions as JSON, in the order they connected, e.g.
    /// `[{"name":"hs2","pid":4702,"isSelf":false},{"name":"micha","pid":4711,"isSelf":true}]`.
    fileprivate func helloReply(for connectionID: ObjectIdentifier) -> String {
        let sessions = activeSessions.map {
            ["name": $0.name, "pid": Int($0.pid), "isSelf": ObjectIdentifier($0.connection) == connectionID] as [String: Any]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: sessions) else { return "connected" }
        return String(decoding: data, as: UTF8.self)
    }

    /// E.g. `active (2): micha[4711], hs2[4712]`.
    private var activeSessionsDescription: String {
        let sessions = activeSessions
        guard !sessions.isEmpty else { return "no active sessions" }
        return "active (\(sessions.count)): " + sessions.map(\.label).joined(separator: ", ")
    }

    /// A session connecting or disconnecting, at info level: other sessions show it too.
    /// `origin` is the session it's about, which doesn't get the line itself.
    private func logSessionEvent(_ message: String, origin: ObjectIdentifier? = nil) {
        Logger.Hammerspoon.info("\(message)")
        HammerspoonLog.shared.log(.info, message, origin: origin, echoesToOrigin: false)
    }

    /// Whether the session on `connectionID` gets its own Input lines and results through the log.
    fileprivate func receivesOwnLines(_ connectionID: ObjectIdentifier) -> Bool {
        connections[connectionID]?.receivesOwnLines ?? false
    }

    /// The name of the session on `connectionID`, for its Input log lines.
    fileprivate func name(of connectionID: ObjectIdentifier) -> String {
        connections[connectionID]?.name ?? "hs2"
    }

    // MARK: - Log broadcasting

    private func startObservingLog() {
        lastBroadcastSequence = HammerspoonLog.shared.latestSequence
        observationTask = Task { [weak self] in
            // Watch the cheap sequence counter rather than the full merged/filtered
            // `entries(minimumLevel:)`, so this doesn't pay for a flatten+filter+sort
            // of every per-level buffer on every single log call.
            let changes = Observations {
                HammerspoonLog.shared.latestSequence
            }
            for await _ in changes {
                self?.broadcastNewEntries()
            }
        }
    }

    /// The newest `count` log entries at or above the session's level, which it didn't get live.
    private func sendRecentEntries(_ count: Int, to connEntry: ConnectionEntry) {
        guard count > 0, let level = HammerspoonLogType(rawValue: connEntry.minLogLevel) else { return }
        for entry in HammerspoonLog.shared.entries(minimumLevel: level, limit: count) {
            send(entry, to: connEntry)
        }
    }

    private func send(_ entry: HammerspoonLogEntry, to connEntry: ConnectionEntry) {
        let proxy = connEntry.connection.remoteObjectProxy as? HSIPCClientProtocol
        proxy?.logEntry(level: entry.logType.name, message: entry.msg, date: entry.date,
                        source: entry.source ?? "", isResult: entry.isResult,
                        highlights: HammerspoonCodeSpan.encode(entry.highlights))
    }

    private func broadcastNewEntries() {
        let toSend = HammerspoonLog.shared.entries(after: lastBroadcastSequence)
        lastBroadcastSequence = HammerspoonLog.shared.latestSequence
        guard !connections.isEmpty else { return }

        for entry in toSend {
            for (connectionID, connEntry) in connections {
                // A session's own lines: always to an interactive one, never to a piped one,
                // which prints its results itself
                let isOwn = entry.origin == connectionID
                guard isOwn ? connEntry.receivesOwnLines && entry.echoesToOrigin
                            : entry.logType.rawValue >= connEntry.minLogLevel else { continue }
                send(entry, to: connEntry)
            }
        }
    }
}

// MARK: - Sendable wrapper for NSXPCConnection
//
// NSXPCConnection is internally thread-safe but not annotated as Sendable in the
// Swift overlay. This thin wrapper carries the @unchecked Sendable annotation so
// that we can pass the connection from the NSXPCListenerDelegate queue to @MainActor.

// A thin Sendable box around NSXPCConnection.
// NSXPCConnection is internally thread-safe but not annotated Sendable in the SDK.
// We use nonisolated(unsafe) so that the stored property is not @MainActor-isolated;
// @unchecked Sendable signals that we take manual responsibility for thread safety.
private final class XPCConnectionBox: NSObject, @unchecked Sendable {
    nonisolated(unsafe) let connection: NSXPCConnection
    nonisolated override init() { fatalError("use init(_:)") }
    nonisolated init(_ conn: NSXPCConnection) {
        unsafe connection = conn
        super.init()
    }
}

// MARK: - NSXPCListenerDelegate

extension HSIPCServer: NSXPCListenerDelegate {
    // Called on NSXPCListener's internal queue — must be nonisolated.
    // Peer authentication is handled by setConnectionCodeSigningRequirement in start().
    nonisolated func listener(_ listener: NSXPCListener,
                               shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: HSIPCServerProtocol.self)
        connection.remoteObjectInterface = NSXPCInterface(with: HSIPCClientProtocol.self)
        connection.exportedObject = HSIPCConnectionHandler(server: self, connection: connection)

        // Use ObjectIdentifier (value type, Sendable) to identify the connection in handlers
        // that fire after the connection may have been released.
        let connectionID = ObjectIdentifier(connection)

        connection.invalidationHandler = { [weak self] in
            Task { @MainActor [weak self] in self?.removeConnection(id: connectionID) }
        }
        connection.interruptionHandler = { [weak self] in
            Task { @MainActor [weak self] in self?.removeConnection(id: connectionID) }
        }

        // Wrap connection in XPCConnectionBox to cross the isolation boundary safely.
        let box = XPCConnectionBox(connection)
        Task { @MainActor [weak self] in self?.addConnection(box) }

        connection.resume()
        return true
    }

}

// MARK: - Per-connection handler

// XPC reply blocks are designed to be called from any thread; wrapping one as
// @unchecked Sendable lets us send it to @MainActor, where the reply is computed.
private nonisolated final class ReplyBox<Reply>: @unchecked Sendable {
    let call: Reply
    init(_ reply: Reply) { call = reply }
}

// nonisolated so NSXPCConnection can dispatch protocol calls from its internal
// queue without crossing into the main actor for every message.
private nonisolated final class HSIPCConnectionHandler: NSObject, HSIPCServerProtocol {
    // Written once at init, read-only thereafter; nonisolated(unsafe) is safe here.
    nonisolated(unsafe) private weak var server: HSIPCServer?
    // ObjectIdentifier is a value type and Sendable; store it directly instead of the
    // non-Sendable NSXPCConnection so we can send it to @MainActor without a wrapper.
    private let connectionID: ObjectIdentifier

    nonisolated init(server: HSIPCServer, connection: NSXPCConnection) {
        unsafe self.server = server
        self.connectionID = ObjectIdentifier(connection)
    }

    func hello(minLogLevel: Int, name: String, receivesOwnLines: Bool, recentLineCount: Int,
               withReply reply: @escaping (String) -> Void) {
        let box = ReplyBox(reply)
        let id = connectionID
        unsafe Task { @MainActor [weak server] in
            server?.configure(connectionID: id, minLogLevel: minLogLevel, name: name, receivesOwnLines: receivesOwnLines,
                              recentLineCount: recentLineCount)
            box.call(server?.helloReply(for: id) ?? "connected")
        }
    }

    func evaluate(id: String, code: String, format: String, withReply reply: @escaping (String?, Bool) -> Void) {
        let box = ReplyBox(reply)
        let origin = connectionID
        // The session's background evaluations (completion) aren't echoed back to it
        let echoes = id != HSIPCRequestID.background
        unsafe Task { @MainActor [weak server] in
            // Shown in the Console and in other hs2 sessions, like the Console's own input
            let name = server?.name(of: origin) ?? "hs2"
            // The result goes back as text only when the session doesn't get it through the log
            // (piped hs2, completion); an interactive session already shows the log line. A piped
            // session gets a promise's value once it settles, as it never sees the log line for it.
            let seesLog = echoes && (server?.receivesOwnLines(origin) ?? false)
            let output: RunCodeOutput = switch format {
            case HSIPCResultFormat.json: .json
            case HSIPCResultFormat.jsonData: .jsonData
            default: seesLog ? .none : .plain
            }
            let (text, isError) = await JSEngine.shared.runCodeAndWait(code, origin: origin, source: name,
                                                                       echoesToOrigin: echoes, output: output)
            // Like the Console's input: code that ran without an exception defines variables the
            // completion should know. One session for the Console and every hs2, since their
            // objects live in the same JS context.
            if echoes && !isError { ConsoleSession.shared.record(code) }
            box.call(text, isError)
        }
    }

    func complete(input: String, isExplicit: Bool, withReply reply: @escaping (String) -> Void) {
        let box = ReplyBox(reply)
        unsafe Task { @MainActor in
            let engine = SettingsManager.shared.consoleCompletionSource.engine
            box.call(await HSIPCCompletionReply.make(for: input, isExplicit: isExplicit, engine: engine).json)
        }
    }

    func diagnostics(input: String, withReply reply: @escaping (String) -> Void) {
        let box = ReplyBox(reply)
        unsafe Task { @MainActor in
            let reply = await HSIPCDiagnosticsReply.make(for: input, isEnabled: SettingsManager.shared.consoleShowsDiagnostics) {
                await TypeScriptCompletionEngine.shared.diagnostics(in: $0)
            }
            box.call(reply.json)
        }
    }

    func goodbye(withReply reply: @escaping () -> Void) {
        let box = ReplyBox(reply)
        let id = connectionID
        unsafe Task { @MainActor [weak server] in
            server?.goodbye(connectionID: id)
            box.call()
        }
    }
}
