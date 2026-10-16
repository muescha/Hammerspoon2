//
//  SettingsExperimentalView.swift
//  Hammerspoon 2
//

import SwiftUI

/// Feature flags: alternatives to try while new functionality is evaluated, grouped by the part
/// of Hammerspoon they change.
@_documentation(visibility: private)
struct SettingsExperimentalView: View {
    @State private var settingsManager = SettingsManager.shared

    var body: some View {
        HStack {
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Feature flags")
                        .font(.headline)
                    Text("These switch between implementations of new functionality while it is evaluated. They can change or go away; the defaults are the recommended choice.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("Console view")
                    .font(.headline)
                Grid {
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

                    GridRow(alignment: .firstTextBaseline) {
                        Text("Errors:")
                            .gridColumnAlignment(.trailing)
                        Toggle(isOn: $settingsManager.consoleShowsDiagnostics) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Mark errors while typing")
                                Text("TypeScript's errors, e.g. a `const` declared again. In the Console's code editor and in `hs2` (off there with `--no-diagnostics`).")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .gridColumnAlignment(.leading)
                    }

                    GridRow {
                        Divider()
                            .gridCellColumns(2)
                    }

                    GridRow(alignment: .firstTextBaseline) {
                        Text("Completion engine:")
                            .gridColumnAlignment(.trailing)
                        VStack(alignment: .leading, spacing: 4) {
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
                            Text("Applies to the Console and to `hs2` in the terminal. The input field above is for the Console only.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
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
    SettingsExperimentalView()
}
