//
//  SettingsView.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 09/10/2025.
//

import SwiftUI

@_documentation(visibility: private)
struct SettingsView: View {
    @State private var settingsManager = SettingsManager.shared
    @Environment(\.dismiss) var dismiss

    var body: some View {
        TabView {
            Tab("Configuration", systemImage: "gearshape") {
                SettingsConfigView()
            }
            Tab("Permissions", systemImage: "lock.shield") {
                SettingsPermissionsView()
            }
            Tab("Console", systemImage: "line.3.horizontal") {
                SettingsConsoleView()
            }
            Tab("Log", systemImage: "doc.text") {
                SettingsLogView()
            }
            Tab("Advanced", systemImage: "hammer") {
                SettingsAdvancedView()
            }
            Tab("Experimental", systemImage: "flask") {
                SettingsExperimentalView()
            }
        }
        // Width only: the Settings window then sizes itself to each tab's content (and to rows
        // that appear or disappear), instead of a fixed height that has to be adjusted by hand.
        .frame(width: 750)
        .onKeyPress { action in
            if action.key == "w" && action.modifiers == [.command] {
                dismiss()
                return .handled
            }
            return .ignored
        }
    }
}

#Preview {
    SettingsView()
}
