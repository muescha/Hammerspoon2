//
//  HammerspoonLogFile.swift
//  Hammerspoon 2
//

import Foundation

/// Writes log entries to `~/Library/Logs/Hammerspoon 2/console.log` when "Write log to file" is
/// on in the Console settings — off by default, since the log holds typed code and its results.
///
/// The in-memory log keeps only the newest entries; the file keeps everything, also across
/// launches. Lines look like in the Console (`HammerspoonLogLine.plainText`). When the file
/// reaches `maximumFileSize` it is renamed to `console.1.log` (older ones shift up to
/// `console.<keptOldFiles>.log`) and a new one is started.
@_documentation(visibility: private)
@MainActor
final class HammerspoonLogFile {
    static let shared = HammerspoonLogFile()

    /// `~/Library/Logs/Hammerspoon 2`, where macOS's Console app also finds it.
    nonisolated static let directory = URL.libraryDirectory.appending(path: "Logs/Hammerspoon 2", directoryHint: .isDirectory)
    nonisolated static let url = directory.appending(path: "console.log")

    /// When the file is rotated: 10 MB.
    private nonisolated static let maximumFileSize = 10 * 1024 * 1024
    /// How many rotated files are kept besides `console.log`.
    private nonisolated static let keptOldFiles = 3

    private let writer = Writer()

    private init() {}

    /// Appends `entry` to the file if writing is enabled and its level is at or above the
    /// file's minimum level. Formats here, writes on a background queue.
    func write(_ entry: HammerspoonLogEntry) {
        let settings = SettingsManager.shared
        guard settings.logFileEnabled, entry.logType.rawValue >= settings.logFileMinimumLevel.rawValue else { return }
        let line = HammerspoonLogLine(level: entry.logType, message: entry.msg, date: entry.date,
                                      source: entry.source, isResult: entry.isResult).plainText
        writer.append(line + "\n")
    }

    /// Owns the file handle; only touched on its serial queue.
    private nonisolated final class Writer: @unchecked Sendable {
        private let queue = DispatchQueue(label: "net.tenshu.Hammerspoon-2.log-file")
        private var handle: FileHandle?

        func append(_ text: String) {
            queue.async { [self] in
                guard let data = text.data(using: .utf8), let handle = openHandle() else { return }
                do {
                    try handle.write(contentsOf: data)
                    if try handle.offset() >= UInt64(HammerspoonLogFile.maximumFileSize) {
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

        /// `console.log` → `console.1.log` → … → `console.<keptOldFiles>.log`, the oldest dropped.
        private func rotate() {
            try? handle?.close()
            handle = nil
            let fileManager = FileManager.default
            let directory = HammerspoonLogFile.directory
            func oldFile(_ number: Int) -> URL { directory.appending(path: "console.\(number).log") }
            try? fileManager.removeItem(at: oldFile(HammerspoonLogFile.keptOldFiles))
            for number in stride(from: HammerspoonLogFile.keptOldFiles - 1, through: 1, by: -1) {
                try? fileManager.moveItem(at: oldFile(number), to: oldFile(number + 1))
            }
            try? fileManager.moveItem(at: HammerspoonLogFile.url, to: oldFile(1))
        }
    }
}
