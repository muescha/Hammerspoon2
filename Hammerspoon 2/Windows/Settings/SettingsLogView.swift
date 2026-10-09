//
//  SettingsLogView.swift
//  Hammerspoon 2
//

import SwiftUI
import AppKit

/// What the log keeps and where: entries in memory, the log file, garbage collection logging.
/// How the Console shows the log is in the Console tab.
@_documentation(visibility: private)
struct SettingsLogView: View {
    @State private var settingsManager = SettingsManager.shared

    var body: some View {
        HStack {
            Spacer()
            VStack {
                Grid {
                    GridRow(alignment: .firstTextBaseline) {
                        Text("Log entries in memory:")
                            .gridColumnAlignment(.trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            TextField("Log entries in memory", value: $settingsManager.logMemoryEntriesMaximum, formatter: NumberFormatter())
                                .labelsHidden()
                                .frame(width: 120)
                                .fixedSize(horizontal: true, vertical: true)
                            Text("All levels together; the Console shows them (Visible log entries in the Console tab), hs2 receives new ones.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .gridColumnAlignment(.leading)
                    }
                    GridRow(alignment: .firstTextBaseline) {
                        Text("Write log to file:")
                            .gridColumnAlignment(.trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            Toggle("Write log to file", isOn: $settingsManager.logFileEnabled)
                                .labelsHidden()
                            HStack(spacing: 6) {
                                Text(HammerspoonLogFile.url.path(percentEncoded: false))
                                    .textSelection(.enabled)
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([HammerspoonLogFile.url])
                                }
                                .controlSize(.small)
                                .disabled(!FileManager.default.fileExists(atPath: HammerspoonLogFile.url.path(percentEncoded: false)))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            Text("Everything, also across launches, as JSON Lines (one object per line, e.g. for jq). Holds typed code and its results.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .gridColumnAlignment(.leading)
                    }
                    GridRow {
                        Text("File log level:")
                            .gridColumnAlignment(.trailing)
                        Picker("File log level", selection: $settingsManager.logFileLevelMinimum) {
                            ForEach(HammerspoonLogType.allCases) { item in
                                Text(item.displayName)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .disabled(!settingsManager.logFileEnabled)
                        .gridColumnAlignment(.leading)
                    }
                    GridRow(alignment: .firstTextBaseline) {
                        Text("Rotate file at:")
                            .gridColumnAlignment(.trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                TextField("Rotate file at", value: $settingsManager.logFileRotationSize, formatter: NumberFormatter())
                                    .labelsHidden()
                                    .frame(width: 80)
                                Text("MB")
                            }
                            .fixedSize()
                            Text("Then it is renamed to console.1.jsonl; \(HammerspoonLogFile.keptOldFiles) older files are kept.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .disabled(!settingsManager.logFileEnabled)
                        .gridColumnAlignment(.leading)
                    }

                    GridRow {
                        Divider()
                            .gridCellColumns(2)
                    }

                    GridRow() {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Enable garbage collection logging:")
                            Text("Requires Console log level “Garbage”.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .gridColumnAlignment(.trailing)
                        Toggle("Enable garbage collection logging", isOn: $settingsManager.garbageLoggingEnabled)
                            .labelsHidden()
                            .gridColumnAlignment(.leading)
                    }
                }
                Spacer()
            }
            .frame(width: 700)
            .padding(.vertical)
            Spacer()
        }
    }
}

#Preview {
    SettingsLogView()
}
