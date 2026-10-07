//
//  SettingsConsoleView.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 29/09/2026.
//

import SwiftUI
import AppKit

@_documentation(visibility: private)
struct SettingsConsoleView: View {
    @State private var settingsManager = SettingsManager.shared
    @AppStorage("minimumLogLevel") var minimumLogLevel: HammerspoonLogType = .debug

    var body: some View {
        HStack {
            Spacer()
            VStack {
                Grid {
                    GridRow(alignment: .firstTextBaseline) {
                        Text("Log entries kept:")
                            .gridColumnAlignment(.trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            TextField("Log entries kept", value: $settingsManager.consoleHistoryLength, formatter: NumberFormatter())
                                .labelsHidden()
                                .frame(width: 120)
                                .fixedSize(horizontal: true, vertical: true)
                            Text("In memory, all levels together. Scroll the log to the top to show older ones.")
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
                            Text("Everything, also across launches. Holds typed code and its results.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .gridColumnAlignment(.leading)
                    }
                    GridRow {
                        Text("File log level:")
                            .gridColumnAlignment(.trailing)
                        Picker("File log level", selection: $settingsManager.logFileMinimumLevel) {
                            ForEach(HammerspoonLogType.allCases) { item in
                                Text(item.displayName)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .disabled(!settingsManager.logFileEnabled)
                        .gridColumnAlignment(.leading)
                    }
                    GridRow {
                        Text("Minimum log level:")
                            .gridColumnAlignment(.trailing)
                        Picker("", selection: $minimumLogLevel) {
                            ForEach(HammerspoonLogType.allCases.filter { $0 != .autocomplete }){ item in
                                Text(item.displayName)
                            }
                        }
                        .labelsHidden()
                        .gridColumnAlignment(.leading)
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

                    GridRow {
                        Divider()
                            .gridCellColumns(2)
                    }

                    GridRow() {
                        Text("Keep console window on top:")
                            .gridColumnAlignment(.trailing)
                        Toggle("", isOn: $settingsManager.consoleAlwaysOnTop)
                            .labelsHidden()
                            .gridColumnAlignment(.leading)
                    }
                    GridRow() {
                        Text("Console window opacity:")
                            .gridColumnAlignment(.trailing)
                        HStack {
                            Slider(value: $settingsManager.consoleAlpha, in: 0.2...1.0) { Text("") }
                                .labelsHidden()
                                .frame(width: 160)
                            Text(settingsManager.consoleAlpha, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit()
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                    GridRow(alignment: .firstTextBaseline) {
                        Text("Font size:")
                            .gridColumnAlignment(.trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            Stepper(value: $settingsManager.consoleFontSize, in: SettingsManager.consoleFontSizeRange, step: 1) {
                                Text("\(Int(settingsManager.consoleFontSize)) pt")
                                    .monospacedDigit()
                            }
                            Text("Log, input field, suggestion docs and error messages.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .gridColumnAlignment(.leading)
                    }

                    GridRow {
                        Divider()
                            .gridCellColumns(2)
                    }

                    GridRow(alignment: .firstTextBaseline) {
                        Text("Input field:")
                            .gridColumnAlignment(.trailing)
                        Picker("Input field", selection: $settingsManager.consoleInputKind) {
                            ForEach(ConsoleInputKind.allCases) { kind in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(kind.displayName)
                                    Text(kind.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.bottom, 4)
                                .selectionDisabled(!kind.isAvailable)
                            }
                        }
                        .pickerStyle(.radioGroup)
                        .labelsHidden()
                        .gridColumnAlignment(.leading)
                    }

                    if settingsManager.consoleInputKind == .codeEditor {
                        GridRow(alignment: .firstTextBaseline) {
                            Text("Code editor docs:")
                                .gridColumnAlignment(.trailing)
                            Picker("Code editor docs", selection: $settingsManager.consoleCodeEditorDocPlacement) {
                                ForEach(ConsoleCodeEditorDocPlacement.allCases) { placement in
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(placement.displayName)
                                        Text(placement.detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.bottom, 4)
                                }
                            }
                            .pickerStyle(.radioGroup)
                            .labelsHidden()
                            .gridColumnAlignment(.leading)
                        }
                        GridRow(alignment: .firstTextBaseline) {
                            Text("Code editor types:")
                                .gridColumnAlignment(.trailing)
                            Toggle(isOn: $settingsManager.consoleCodeEditorShowsType) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Show the type in each row")
                                    Text("e.g. `void` or `HSWindow[]` after the name.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .gridColumnAlignment(.leading)
                        }
                    }

                    GridRow {
                        Divider()
                            .gridCellColumns(2)
                    }

                    GridRow(alignment: .firstTextBaseline) {
                        Text("Completion engine:")
                            .gridColumnAlignment(.trailing)
                        Picker("Completion engine", selection: $settingsManager.consoleCompletionSource) {
                            ForEach(ConsoleCompletionSource.allCases) { source in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(source.displayName)
                                    Text(source.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.bottom, 4)
                                .selectionDisabled(!source.isAvailable)
                            }
                        }
                        .pickerStyle(.radioGroup)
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
    SettingsConsoleView()
}
