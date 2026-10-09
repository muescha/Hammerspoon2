//
//  HammerspoonLogTests.swift
//  Hammerspoon 2Tests
//

import Testing
@testable import Hammerspoon_2

/// `HammerspoonLog`/`SettingsManager` are real process-wide `@MainActor` singletons
/// with no per-test injection, so this suite is serialized and each test clears/restores
/// the shared state it touches rather than relying on isolation between tests.
///
/// Serializing this suite only prevents its own tests from racing each other — other
/// test suites elsewhere in the target run in parallel and can log through the same
/// `HammerspoonLog.shared` singleton (e.g. via AKDebug/AKWarning calls in unrelated
/// production code under test). Every test below tags its own messages with a unique
/// prefix and filters to that prefix before asserting on counts/order, so ambient
/// logging noise from concurrent suites can't make these flaky.
@Suite("HammerspoonLog tests", .serialized)
@MainActor
struct HammerspoonLogTests {

    init() {
        HammerspoonLog.shared.clearLog()
    }

    /// A short, unique-per-call prefix so a test's own messages can be picked out of
    /// the shared log even if other suites are concurrently logging into it too.
    private func uniqueTag() -> String {
        "[\(UUID().uuidString.prefix(8))]"
    }

    // These tests log and read synchronously on the main actor, so no other suite's logging
    // (which arrives through Tasks) can land in between, even with a tiny limit.

    @Test("The log keeps only the newest logMemoryEntriesMaximum entries, all levels together")
    func testLimitAcrossLevels() {
        let tag = uniqueTag()
        let originalLimit = SettingsManager.shared.logMemoryEntriesMaximum
        defer { SettingsManager.shared.logMemoryEntriesMaximum = originalLimit }
        SettingsManager.shared.logMemoryEntriesMaximum = 3

        for i in 0..<10 {
            HammerspoonLog.shared.log(.debug, "\(tag) debug \(i)")
        }
        HammerspoonLog.shared.log(.warning, "\(tag) warning A")
        HammerspoonLog.shared.log(.warning, "\(tag) warning B")

        let entries = HammerspoonLog.shared.entries(minimumLevel: .garbage)
        #expect(entries.map(\.msg) == ["\(tag) debug 9", "\(tag) warning A", "\(tag) warning B"])
    }

    @Test("entries(limit:) returns the newest matching entries, oldest first")
    func testNewestEntriesWithLimit() {
        let tag = uniqueTag()
        for i in 0..<5 {
            HammerspoonLog.shared.log(.debug, "\(tag) debug \(i)")
            HammerspoonLog.shared.log(.error, "\(tag) error \(i)")
        }

        let entries = HammerspoonLog.shared.entries(minimumLevel: .error, searchString: tag, limit: 2)
        #expect(entries.map(\.msg) == ["\(tag) error 3", "\(tag) error 4"])
    }

    @Test("entries(after:) returns only what was logged after a sequence number")
    func testEntriesAfterSequence() {
        let tag = uniqueTag()
        HammerspoonLog.shared.log(.info, "\(tag) old")
        let seen = HammerspoonLog.shared.latestSequence
        HammerspoonLog.shared.log(.info, "\(tag) new 1")
        HammerspoonLog.shared.log(.error, "\(tag) new 2")

        let entries = HammerspoonLog.shared.entries(after: seen)
        #expect(entries.map(\.msg) == ["\(tag) new 1", "\(tag) new 2"])
    }

    @Test("Entries are ordered chronologically across levels")
    func testChronologicalMerge() {
        let tag = uniqueTag()
        HammerspoonLog.shared.log(.warning, "\(tag) 1")
        HammerspoonLog.shared.log(.debug, "\(tag) 2")
        HammerspoonLog.shared.log(.error, "\(tag) 3")
        HammerspoonLog.shared.log(.debug, "\(tag) 4")

        let entries = HammerspoonLog.shared.entries(minimumLevel: .garbage)
            .filter { $0.msg.hasPrefix(tag) }
        #expect(entries.map { $0.msg } == ["\(tag) 1", "\(tag) 2", "\(tag) 3", "\(tag) 4"])
    }

    @Test("minimumLevel excludes lower severities")
    func testMinimumLevelFiltering() {
        let tag = uniqueTag()
        HammerspoonLog.shared.log(.debug, "\(tag) debug")
        HammerspoonLog.shared.log(.info, "\(tag) info")
        HammerspoonLog.shared.log(.warning, "\(tag) warning")
        HammerspoonLog.shared.log(.error, "\(tag) error")

        let entries = HammerspoonLog.shared.entries(minimumLevel: .warning)
            .filter { $0.msg.hasPrefix(tag) }
        #expect(entries.map { $0.logType } == [.warning, .error])
    }

    @Test("searchString filters by substring")
    func testSearchStringFiltering() {
        let tag = uniqueTag()
        HammerspoonLog.shared.log(.info, "\(tag) hello world")
        HammerspoonLog.shared.log(.info, "\(tag) goodbye world")

        let entries = HammerspoonLog.shared.entries(minimumLevel: .garbage, searchString: "\(tag) hello")
        #expect(entries.count == 1)
        #expect(entries.first?.msg == "\(tag) hello world")
    }

    @Test("AKGarbage gate blocks storage when disabled")
    func testAKGarbageGateDisabled() {
        let tag = uniqueTag()
        akSetGarbageLoggingEnabled(false)
        defer { akSetGarbageLoggingEnabled(false) }

        // The gate short-circuits before AKLog ever spawns a Task, so this is
        // deterministic without needing to wait for anything.
        AKGarbage("\(tag) should not be stored")

        let entries = HammerspoonLog.shared.entries(minimumLevel: .garbage)
            .filter { $0.msg.hasPrefix(tag) }
        #expect(entries.filter { $0.logType == .garbage }.isEmpty)
    }

    /// `AKLog` dispatches into the shared log via a fire-and-forget
    /// `Task { @MainActor in ... }`, so there's nothing to `await` directly.
    /// We're already on MainActor's serial executor, so repeatedly yielding
    /// gives that already-enqueued, fully-synchronous job a chance to run;
    /// polling (rather than a fixed yield count) avoids flakiness under load
    /// without resorting to a real time-based sleep.
    private func waitUntil(_ condition: () -> Bool, attempts: Int = 20) async {
        for _ in 0..<attempts {
            if condition() { return }
            await Task.yield()
        }
    }

    @Test("AKGarbage gate allows storage when enabled")
    func testAKGarbageGateEnabled() async {
        let tag = uniqueTag()
        akSetGarbageLoggingEnabled(true)
        defer { akSetGarbageLoggingEnabled(false) }

        AKGarbage("\(tag) should be stored")
        await waitUntil {
            HammerspoonLog.shared.entries(minimumLevel: .garbage)
                .contains { $0.logType == .garbage && $0.msg == "\(tag) should be stored" }
        }

        let entries = HammerspoonLog.shared.entries(minimumLevel: .garbage)
        #expect(entries.contains { $0.logType == .garbage && $0.msg == "\(tag) should be stored" })
    }

    @Test("garbageLoggingEnabled setting drives the AKGarbage gate")
    func testSettingsWiresGate() async {
        let tag = uniqueTag()
        let original = SettingsManager.shared.garbageLoggingEnabled
        defer {
            SettingsManager.shared.garbageLoggingEnabled = original
            akSetGarbageLoggingEnabled(original)
        }

        SettingsManager.shared.garbageLoggingEnabled = true
        AKGarbage("\(tag) via settings")
        await waitUntil {
            HammerspoonLog.shared.entries(minimumLevel: .garbage)
                .contains { $0.logType == .garbage && $0.msg == "\(tag) via settings" }
        }

        let entries = HammerspoonLog.shared.entries(minimumLevel: .garbage)
        #expect(entries.contains { $0.logType == .garbage && $0.msg == "\(tag) via settings" })
    }
}
