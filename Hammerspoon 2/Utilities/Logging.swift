//
//  HammerLog.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 24/09/2025.
//

import Foundation
import JavaScriptCore
import Synchronization
import os



@_documentation(visibility: private)
struct HammerspoonLogEntry: Identifiable, Equatable, Hashable {
    let id = UUID()
    let date = Date()
    /// Monotonically increasing, assigned by `HammerspoonLog.log(_:_:)`. Used to
    /// merge per-level buffers back into a single chronological stream, since
    /// `Date()` resolution can tie under bursty logging and ties would make
    /// cross-level interleave order ambiguous.
    let sequence: UInt64
    let logType: HammerspoonLogType
    let msg: String
    /// The `hs2` connection whose input or result this is, so `hs.ipc` doesn't send the
    /// connection its own lines back. `nil` for everything else.
    var origin: ObjectIdentifier? = nil
    /// The result of code evaluated in the Console or in `hs2` (a JavaScript value), as opposed
    /// to `console.log()` output on the same level; results are syntax-highlighted.
    var isResult = false
    /// Who typed an Input line: the name of an `hs2` session, `nil` for the Console.
    var source: String? = nil
    /// Syntax colors in `msg`, for Input lines and results; found once, when logged.
    var highlights: [HammerspoonCodeSpan] = []
    /// Whether an interactive `hs2` session gets this line back although it's its own; `false`
    /// for its background evaluations (completion), which would interrupt the typing.
    var echoesToOrigin = true

    var levelString: String {
        get {
            return self.logType.displayName
        }
    }
}

@_documentation(visibility: private)
extension Logger {
    /// Using your bundle identifier is a great way to ensure a unique identifier.
    private static let subsystem = Bundle.main.bundleIdentifier!

    /// Logs for Hammerspoon
    static let Hammerspoon = Logger(subsystem: subsystem, category: "Hammerspoon")
}

@_documentation(visibility: private)
@Observable
@MainActor
final class HammerspoonLog: Sendable {
    static let shared = HammerspoonLog()

    /// `.garbage` entries (module lifecycle/GC diagnostics) are extremely high volume
    /// compared to normal user-facing logging, so they get their own small, fixed
    /// capacity rather than sharing `consoleHistoryLength` with everything else.
    private static let garbageBufferCapacity = 200

    /// Per-level ring buffers, so a burst of low-severity entries (e.g. Debug)
    /// can't evict high-severity entries (e.g. Error) before a user filtering
    /// the Console to a higher minimum level ever sees them.
    private var buffers: [HammerspoonLogType: [HammerspoonLogEntry]] = [:]

    @ObservationIgnored
    private var sequenceCounter: UInt64 = 0

    /// Cheap, `@Observable`-tracked change signal for consumers (e.g. hs.ipc's
    /// log-forwarding) that only need to know "did anything change", so they
    /// don't have to pay for a full merge/filter/sort of `entries(minimumLevel:)`
    /// on every single log call.
    private(set) var latestSequence: UInt64 = 0

    private func capacity(for level: HammerspoonLogType) -> Int {
        level == .garbage ? Self.garbageBufferCapacity : SettingsManager.shared.consoleHistoryLength
    }

    func log(_ level: HammerspoonLogType, _ msg: String, origin: ObjectIdentifier? = nil, source: String? = nil,
             isResult: Bool = false, echoesToOrigin: Bool = true) {
        sequenceCounter += 1
        latestSequence = sequenceCounter

        var levelBuffer = buffers[level] ?? []
        levelBuffer.append(HammerspoonLogEntry(
            sequence: sequenceCounter, logType: level, msg: msg, origin: origin, isResult: isResult, source: source,
            highlights: level == .input || isResult ? ConsoleSignatureHighlighter.codeSpans(msg) : [],
            echoesToOrigin: echoesToOrigin
        ))

        let cap = capacity(for: level)
        if levelBuffer.count > cap {
            levelBuffer.removeFirst(levelBuffer.count - cap)
        }
        buffers[level] = levelBuffer
    }

    /// The merged, chronological view across every per-level buffer at or above
    /// `minimumLevel`, optionally filtered by `searchString`. This is the single
    /// source of truth for anything that wants to display or forward log history.
    func entries(minimumLevel: HammerspoonLogType, searchString: String = "") -> [HammerspoonLogEntry] {
        HammerspoonLogType.allCases
            .filter { $0.rawValue >= minimumLevel.rawValue }
            .flatMap { buffers[$0] ?? [] }
            .filter { searchString.isEmpty || $0.msg.localizedStandardContains(searchString) }
            .sorted { $0.sequence < $1.sequence }
    }

    /// Like `entries(minimumLevel:searchString:)`, but only the newest `limit` entries. Takes at
    /// most `limit` from the end of each buffer before merging, so the cost depends on `limit`,
    /// not on how much history the buffers retain — this runs on every Console redraw.
    func entries(minimumLevel: HammerspoonLogType, searchString: String = "", limit: Int) -> [HammerspoonLogEntry] {
        let newest = HammerspoonLogType.allCases
            .filter { $0.rawValue >= minimumLevel.rawValue }
            .flatMap { level -> [HammerspoonLogEntry] in
                let buffer = buffers[level] ?? []
                guard !searchString.isEmpty else { return Array(buffer.suffix(limit)) }
                var matches: [HammerspoonLogEntry] = []
                for entry in buffer.reversed() where entry.msg.localizedStandardContains(searchString) {
                    matches.append(entry)
                    if matches.count == limit { break }
                }
                return matches
            }
            .sorted { $0.sequence < $1.sequence }
        return Array(newest.suffix(limit))
    }

    /// The entries logged after `sequence`, oldest first: what is new since a consumer last
    /// looked (e.g. hs.ipc's log forwarding). Each buffer is in logging order, so only its new
    /// tail is visited.
    func entries(after sequence: UInt64) -> [HammerspoonLogEntry] {
        buffers.values
            .flatMap { buffer in buffer.reversed().prefix { $0.sequence > sequence } }
            .sorted { $0.sequence < $1.sequence }
    }

    func clearLog() {
        buffers.removeAll()
    }
}

@_documentation(visibility: private)
func AKLog(_ level: HammerspoonLogType, _ msg: String, isResult: Bool = false) {
    Task { @MainActor in
        HammerspoonLog.shared.log(level, msg, isResult: isResult)
    }
}

@_documentation(visibility: private)
func AKInfo(_ msg: String) {
    Logger.Hammerspoon.info("\(msg)")
    AKLog(.info, msg)
}

@_documentation(visibility: private)
func AKWarning(_ msg: String) {
    Logger.Hammerspoon.warning("\(msg)")
    AKLog(.warning, msg)
}

@_documentation(visibility: private)
func AKError(_ msg: String) {
    Logger.Hammerspoon.error("\(msg)")
    AKLog(.error, msg)
}

@_documentation(visibility: private)
func AKDebug(_ msg: String) {
    Logger.Hammerspoon.debug("\(msg)")
    AKLog(.debug, msg)
}

@_documentation(visibility: private)
func AKInput(_ msg: String) {
    Logger.Hammerspoon.info("Input: \(msg)")
    AKLog(.input, msg)
}

@_documentation(visibility: private)
func AKJavaScript(_ msg: String, isResult: Bool = false) {
    Logger.Hammerspoon.info("JavaScript: \(msg)")
    AKLog(.javaScript, msg, isResult: isResult)
}

@_documentation(visibility: private)
func AKAutocomplete(_ msg: String) {
    // NOTE: This does not pass into Logger, there's really no need
    AKLog(.autocomplete, msg)
}

/// Lock-free, thread-agnostic gate for `AKGarbage`. `AKGarbage` is called from
/// arbitrary threads/actors (including deinits of non-MainActor types) on some
/// hot paths, so checking whether garbage logging is enabled must not require
/// hopping to `SettingsManager`'s `@MainActor` isolation or touching UserDefaults.
private let garbageLoggingGate = Atomic<Bool>(false)

/// Enables/disables `AKGarbage`'s runtime gate. Callable from any thread/actor.
/// `SettingsManager` calls this whenever `garbageLoggingEnabled` changes.
func akSetGarbageLoggingEnabled(_ enabled: Bool) {
    garbageLoggingGate.store(enabled, ordering: .relaxed)
}

@_documentation(visibility: private)
func AKGarbage(_ msg: @autoclosure () -> String) {
    guard garbageLoggingGate.load(ordering: .relaxed) else { return }
    let message = msg()
    Logger.Hammerspoon.debug("\(message)")
    AKLog(.garbage, message)
}
