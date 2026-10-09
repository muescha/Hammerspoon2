//
//  HammerspoonLogFile.swift
//  Hammerspoon 2
//

import Foundation

/// Writes log entries to `~/Library/Logs/Hammerspoon 2/console.jsonl` when "Write log to file"
/// is on in the Log settings — off by default, since the log holds typed code and its results.
///
/// The in-memory log keeps only the newest entries; the file keeps everything, also across
/// launches. It is JSON Lines, one object per entry, so tools like `jq` (and Hammerspoon itself)
/// can read it back:
///
///     {"date":"2026-10-08T13:06:07.412+02:00","level":"error","message":"…"}
///
/// `source` (who typed an Input line) and `isResult` are added when they apply. When the file
/// reaches the "Rotate file at" setting it is renamed to `console.1.jsonl` (older ones shift up
/// to `console.<keptOldFiles>.jsonl`) and a new one is started.
@_documentation(visibility: private)
@MainActor
final class HammerspoonLogFile {
    static let shared = HammerspoonLogFile()

    /// `~/Library/Logs/Hammerspoon 2`, where macOS's Console app also finds it.
    nonisolated static let directory = URL.libraryDirectory.appending(path: "Logs/Hammerspoon 2", directoryHint: .isDirectory)
    nonisolated static let url = directory.appending(path: "console.jsonl")

    /// How many rotated files are kept besides `console.jsonl`.
    nonisolated static let keptOldFiles = 3
    private nonisolated static let bytesPerMegabyte = 1024 * 1024

    private let writer = Writer()
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()
    private static let dateFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .current)

    /// One line of the file.
    private struct Record: Encodable {
        let date: String
        let level: String
        let message: String
        /// Who typed an Input line: an `hs2` session's name; absent for the Console.
        let source: String?
        /// Present (`true`) for the result of evaluated code.
        let isResult: Bool?
    }

    private init() {}

    /// Appends `entry` to the file if writing is enabled and its level is at or above the
    /// file's minimum level. Formats here, writes on a background queue.
    func write(_ entry: HammerspoonLogEntry) {
        let settings = SettingsManager.shared
        guard settings.logFileEnabled, entry.logType.rawValue >= settings.logFileLevelMinimum.rawValue else { return }
        let record = Record(date: Self.dateFormat.format(entry.date), level: entry.logType.name, message: entry.msg,
                            source: entry.source, isResult: entry.isResult ? true : nil)
        guard let json = try? encoder.encode(record), let line = String(data: json, encoding: .utf8) else { return }
        writer.append(line + "\n", rotationSize: max(settings.logFileRotationSize, 1) * Self.bytesPerMegabyte)
    }

    /// Owns the file handle; only touched on its serial queue.
    private nonisolated final class Writer: @unchecked Sendable {
        private let queue = DispatchQueue(label: "net.tenshu.Hammerspoon-2.log-file")
        private var handle: FileHandle?

        /// Appends `text`; rotates the file once it is `rotationSize` bytes or larger.
        func append(_ text: String, rotationSize: Int) {
            queue.async { [self] in
                guard let data = text.data(using: .utf8), let handle = openHandle() else { return }
                do {
                    try handle.write(contentsOf: data)
                    if try handle.offset() >= UInt64(rotationSize) {
                        rotate()
                    }
                } catch {
                    // Not AKError: that would log, and so write, again
                    try? handle.close()
                    self.handle = nil
                }
            }
        }

        private func openHandle() -> FileHandle? {
            if let handle { return handle }
            let fileManager = FileManager.default
            let url = HammerspoonLogFile.url
            try? fileManager.createDirectory(at: HammerspoonLogFile.directory, withIntermediateDirectories: true, attributes: nil)
            if !fileManager.fileExists(atPath: url.path) {
                fileManager.createFile(atPath: url.path, contents: nil)
            }
            handle = try? FileHandle(forWritingTo: url)
            _ = try? handle?.seekToEnd()
            return handle
        }

        /// `console.jsonl` → `console.1.jsonl` → … → `console.<keptOldFiles>.jsonl`, the oldest dropped.
        private func rotate() {
            try? handle?.close()
            handle = nil
            let fileManager = FileManager.default
            let directory = HammerspoonLogFile.directory
            func oldFile(_ number: Int) -> URL { directory.appending(path: "console.\(number).jsonl") }
            try? fileManager.removeItem(at: oldFile(HammerspoonLogFile.keptOldFiles))
            for number in stride(from: HammerspoonLogFile.keptOldFiles - 1, through: 1, by: -1) {
                try? fileManager.moveItem(at: oldFile(number), to: oldFile(number + 1))
            }
            try? fileManager.moveItem(at: HammerspoonLogFile.url, to: oldFile(1))
        }
    }
}
