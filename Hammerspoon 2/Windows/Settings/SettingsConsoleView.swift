//
//  SettingsConsoleView.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 29/09/2026.
//

import SwiftUI

@_documentation(visibility: private)
struct SettingsConsoleView: View {
    @State private var settingsManager = SettingsManager.shared
    @AppStorage("consoleLogLevelMinimum") var consoleLogLevelMinimum: HammerspoonLogType = .debug

    var body: some View {
        HStack {
            Spacer()
            VStack {
                Grid {
                    GridRow(alignment: .firstTextBaseline) {
                        Text("Visible log entries:")
                            .gridColumnAlignment(.trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            TextField("Visible log entries", value: $settingsManager.consoleLogVisibleEntries, formatter: NumberFormatter())
                                .labelsHidden()
                                .frame(width: 120)
                                .fixedSize(horizontal: true, vertical: true)
                            Text("Shown at first — an entry can span several lines; scrolling the log to the top shows that many more, up to the entries kept in memory (Log tab).")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .gridColumnAlignment(.leading)
                    }
                    GridRow {
                        Text("Minimum log level:")
                            .gridColumnAlignment(.trailing)
                        Picker("", selection: $consoleLogLevelMinimum) {
                            ForEach(HammerspoonLogType.allCases.filter { $0 != .autocomplete && $0 != .help }){ item in
                                Text(item.displayName)
                            }
                        }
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
