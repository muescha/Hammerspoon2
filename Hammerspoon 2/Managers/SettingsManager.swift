//
//  SettingsManager.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 08/10/2025.
//

import Foundation
import SwiftUI

enum DockMenubarType: String, CaseIterable, Identifiable {
    var id: Self { self }

    case dock
    case menuBar
    case both

    var displayName: String {
        switch self {
        case .dock:
            return "Dock only"
        case .menuBar:
            return "Menu bar only"
        case .both:
            return "Dock and Menu bar"
        }
    }

    var activationPolicy: NSApplication.ActivationPolicy {
        switch self {
        case .menuBar:
            return .accessory
        default:
            return .regular
        }
    }

    var showMenuItem: Bool {
        get {
            switch self {
            case .menuBar, .both:
                return true
            default:
                return false
            }
        }
        set {
            if newValue == true {
                // We should never actually take this branch, because there should be no way
                // for SwiftUI/macOS to initiate us being in the menubar. This branch is
                // included here only for completeness sake.
                switch self {
                case .dock:
                    self = .both
                default:
                    // We're already intending to be in the menubar, so no action required
                    return
                }
            } else {
                // This is the branch that actually matters, because the user manually removed
                // our menubar item from the menubar.
                switch self {
                case .both, .menuBar:
                    self = .dock
                default:
                    // We should never hit this because how could the menubar item have been
                    // removed if it wasn't configured to be there.
                    return
                }
            }
        }
    }
}

protocol SettingsManagerDelegate: AnyObject {
    func settingsDidChange()
}

@_documentation(visibility: private)
@Observable
@MainActor
final class SettingsManager {
    static let shared = SettingsManager()

    private struct WeakDelegate {
        weak var object: AnyObject?
        let notify: () -> Void

        init<T: SettingsManagerDelegate>(_ delegate: T) {
            object = delegate
            notify = { [weak delegate] in delegate?.settingsDidChange() }
        }

        var isAlive: Bool { object != nil }
    }

    @ObservationIgnored
    private var delegates: [ObjectIdentifier: WeakDelegate] = [:]

    func addDelegate<T: SettingsManagerDelegate>(_ delegate: T) {
        delegates[ObjectIdentifier(delegate)] = WeakDelegate(delegate)
    }

    func removeDelegate<T: SettingsManagerDelegate>(_ delegate: T) {
        delegates.removeValue(forKey: ObjectIdentifier(delegate))
    }

    func removeAllDelegates() {
        delegates.removeAll()
    }

    private func notifyDelegates() {
        delegates = delegates.filter { $0.value.isAlive }
        delegates.values.forEach { $0.notify() }
    }

    enum Keys: String, CaseIterable {
        case configLocation
        case logMemoryEntriesMaximum
        case consoleLogVisibleEntries
        case relaunchOnReload
        case dockMenuBehaviour
        case hasCompletedOnboarding
        case garbageLoggingEnabled
        case logFileEnabled
        case logFileLevelMinimum
        case logFileRotationSize
        case consoleAlwaysOnTop
        case consoleAlpha
        case consoleInputKind
        case consoleCompletionSource
        case consoleCodeEditorDocPlacement
        case consoleCodeEditorShowsType
        case consoleShowsDiagnostics
        case consoleFontSize

        var id: String { "\(self)" }

        var defaultValue: Any {
            switch(self) {
            case .configLocation:
                return URL(filePath: NSString("~/.config/Hammerspoon2/init.js").expandingTildeInPath)
            case .logMemoryEntriesMaximum:
                return SettingsManager.defaultLogMemoryEntriesMaximum
            case .consoleLogVisibleEntries:
                return SettingsManager.defaultConsoleLogVisibleEntries
            case .relaunchOnReload:
                return false
            case .dockMenuBehaviour:
                return DockMenubarType.both.rawValue
            case .hasCompletedOnboarding:
                return false
            case .garbageLoggingEnabled:
                return false
            case .logFileEnabled:
                return false
            case .logFileLevelMinimum:
                return HammerspoonLogType.debug.rawValue
            case .logFileRotationSize:
                return SettingsManager.defaultLogFileRotationSize
            case .consoleAlwaysOnTop:
                return false
            case .consoleAlpha:
                return 1.0
            case .consoleInputKind:
                return ConsoleInputKind.codeEditor.rawValue
            case .consoleCompletionSource:
                return ConsoleCompletionSource.typeScriptReflection.rawValue
            case .consoleCodeEditorDocPlacement:
                return ConsoleCodeEditorDocPlacement.besideList.rawValue
            case .consoleCodeEditorShowsType:
                return false
            case .consoleShowsDiagnostics:
                return true
            case .consoleFontSize:
                return Double(NSFont.systemFontSize)
            }
        }
    }

    var configLocation: URL {
        didSet {
            UserDefaults.standard.set(configLocation, forKey: Keys.configLocation.rawValue)
            notifyDelegates()
        }
    }
    /// How many log entries are kept in memory, all levels together.
    var logMemoryEntriesMaximum: Int {
        didSet {
            UserDefaults.standard.set(logMemoryEntriesMaximum, forKey: Keys.logMemoryEntriesMaximum.rawValue)
            notifyDelegates()
        }
    }
    /// How many log entries the Console shows at first, and how many more each time its log is
    /// scrolled to the top.
    var consoleLogVisibleEntries: Int {
        didSet {
            UserDefaults.standard.set(consoleLogVisibleEntries, forKey: Keys.consoleLogVisibleEntries.rawValue)
            notifyDelegates()
        }
    }
    var relaunchOnReload: Bool {
        didSet {
            UserDefaults.standard.set(relaunchOnReload, forKey: Keys.relaunchOnReload.rawValue)
            notifyDelegates()
        }
    }
    var dockMenuBehaviour: DockMenubarType {
        didSet {
            UserDefaults.standard.set(dockMenuBehaviour.rawValue, forKey: Keys.dockMenuBehaviour.rawValue)
            notifyDelegates()
        }
    }
    var hasCompletedOnboarding: Bool {
        didSet {
            UserDefaults.standard.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding.rawValue)
            notifyDelegates()
        }
    }
    var garbageLoggingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(garbageLoggingEnabled, forKey: Keys.garbageLoggingEnabled.rawValue)
            akSetGarbageLoggingEnabled(garbageLoggingEnabled)
            notifyDelegates()
        }
    }
    /// Whether log entries are also written to `HammerspoonLogFile.url`.
    var logFileEnabled: Bool {
        didSet {
            UserDefaults.standard.set(logFileEnabled, forKey: Keys.logFileEnabled.rawValue)
            notifyDelegates()
        }
    }
    /// The lowest level written to the log file.
    var logFileLevelMinimum: HammerspoonLogType {
        didSet {
            UserDefaults.standard.set(logFileLevelMinimum.rawValue, forKey: Keys.logFileLevelMinimum.rawValue)
            notifyDelegates()
        }
    }
    /// The size in MB at which the log file is rotated.
    var logFileRotationSize: Int {
        didSet {
            UserDefaults.standard.set(logFileRotationSize, forKey: Keys.logFileRotationSize.rawValue)
            notifyDelegates()
        }
    }
    static let defaultLogMemoryEntriesMaximum = 10_000
    static let defaultConsoleLogVisibleEntries = 500
    static let defaultLogFileRotationSize = 100
    var consoleAlwaysOnTop: Bool {
        didSet {
            UserDefaults.standard.set(consoleAlwaysOnTop, forKey: Keys.consoleAlwaysOnTop.rawValue)
            notifyDelegates()
        }
    }
    var consoleAlpha: Double {
        didSet {
            UserDefaults.standard.set(consoleAlpha, forKey: Keys.consoleAlpha.rawValue)
            notifyDelegates()
        }
    }
    /// The editor component used for the Console's input field.
    var consoleInputKind: ConsoleInputKind {
        didSet {
            UserDefaults.standard.set(consoleInputKind.rawValue, forKey: Keys.consoleInputKind.rawValue)
            notifyDelegates()
        }
    }
    /// Where the Console's completion candidates come from.
    var consoleCompletionSource: ConsoleCompletionSource {
        didSet {
            UserDefaults.standard.set(consoleCompletionSource.rawValue, forKey: Keys.consoleCompletionSource.rawValue)
            notifyDelegates()
        }
    }
    /// Where the Console's code editor shows the docs of the selected suggestion.
    var consoleCodeEditorDocPlacement: ConsoleCodeEditorDocPlacement {
        didSet {
            UserDefaults.standard.set(consoleCodeEditorDocPlacement.rawValue, forKey: Keys.consoleCodeEditorDocPlacement.rawValue)
            notifyDelegates()
        }
    }
    /// Whether the Console's code editor shows each suggestion's type in its row.
    var consoleCodeEditorShowsType: Bool {
        didSet {
            UserDefaults.standard.set(consoleCodeEditorShowsType, forKey: Keys.consoleCodeEditorShowsType.rawValue)
            notifyDelegates()
        }
    }

    /// Whether the Console's code editor and `hs2` mark errors while typing (TypeScript diagnostics).
    var consoleShowsDiagnostics: Bool {
        didSet {
            UserDefaults.standard.set(consoleShowsDiagnostics, forKey: Keys.consoleShowsDiagnostics.rawValue)
            notifyDelegates()
        }
    }

    /// Font size of the Console's log, input field, suggestion docs and error messages.
    var consoleFontSize: Double {
        didSet {
            UserDefaults.standard.set(consoleFontSize, forKey: Keys.consoleFontSize.rawValue)
            notifyDelegates()
        }
    }
    static let consoleFontSizeRange: ClosedRange<Double> = 9...24

    @ObservationIgnored
    private var defaultsObserver: (any NSObjectProtocol)?

    init() {
        UserDefaults.standard.register(defaults: [
            Keys.configLocation.rawValue: Keys.configLocation.defaultValue,
            Keys.logMemoryEntriesMaximum.rawValue: Keys.logMemoryEntriesMaximum.defaultValue,
            Keys.consoleLogVisibleEntries.rawValue: Keys.consoleLogVisibleEntries.defaultValue,
            Keys.relaunchOnReload.rawValue: Keys.relaunchOnReload.defaultValue,
            Keys.dockMenuBehaviour.rawValue: Keys.dockMenuBehaviour.defaultValue,
            Keys.hasCompletedOnboarding.rawValue: Keys.hasCompletedOnboarding.defaultValue,
            Keys.garbageLoggingEnabled.rawValue: Keys.garbageLoggingEnabled.defaultValue,
            Keys.logFileEnabled.rawValue: Keys.logFileEnabled.defaultValue,
            Keys.logFileLevelMinimum.rawValue: Keys.logFileLevelMinimum.defaultValue,
            Keys.logFileRotationSize.rawValue: Keys.logFileRotationSize.defaultValue,
            Keys.consoleAlwaysOnTop.rawValue: Keys.consoleAlwaysOnTop.defaultValue,
            Keys.consoleAlpha.rawValue: Keys.consoleAlpha.defaultValue,
            Keys.consoleInputKind.rawValue: Keys.consoleInputKind.defaultValue,
            Keys.consoleCompletionSource.rawValue: Keys.consoleCompletionSource.defaultValue,
            Keys.consoleCodeEditorDocPlacement.rawValue: Keys.consoleCodeEditorDocPlacement.defaultValue,
            Keys.consoleCodeEditorShowsType.rawValue: Keys.consoleCodeEditorShowsType.defaultValue,
            Keys.consoleShowsDiagnostics.rawValue: Keys.consoleShowsDiagnostics.defaultValue,
            Keys.consoleFontSize.rawValue: Keys.consoleFontSize.defaultValue
        ])
        configLocation = UserDefaults.standard.url(forKey: Keys.configLocation.rawValue)
            ?? (Keys.configLocation.defaultValue as! URL)
        logMemoryEntriesMaximum = UserDefaults.standard.integer(forKey: Keys.logMemoryEntriesMaximum.rawValue)
        consoleLogVisibleEntries = UserDefaults.standard.integer(forKey: Keys.consoleLogVisibleEntries.rawValue)
        relaunchOnReload = UserDefaults.standard.bool(forKey: Keys.relaunchOnReload.rawValue)
        hasCompletedOnboarding = UserDefaults.standard.bool(forKey: Keys.hasCompletedOnboarding.rawValue)
        garbageLoggingEnabled = UserDefaults.standard.bool(forKey: Keys.garbageLoggingEnabled.rawValue)
        logFileEnabled = UserDefaults.standard.bool(forKey: Keys.logFileEnabled.rawValue)
        logFileLevelMinimum = Self.storedLogFileLevelMinimum()
        logFileRotationSize = UserDefaults.standard.integer(forKey: Keys.logFileRotationSize.rawValue)
        consoleAlwaysOnTop = UserDefaults.standard.bool(forKey: Keys.consoleAlwaysOnTop.rawValue)
        consoleAlpha = min(max(UserDefaults.standard.double(forKey: Keys.consoleAlpha.rawValue), 0.2), 1.0)
        consoleInputKind = Self.storedConsoleInputKind()
        consoleCompletionSource = Self.storedConsoleCompletionSource()
        consoleCodeEditorDocPlacement = Self.storedConsoleCodeEditorDocPlacement()
        consoleCodeEditorShowsType = UserDefaults.standard.bool(forKey: Keys.consoleCodeEditorShowsType.rawValue)
        consoleShowsDiagnostics = UserDefaults.standard.bool(forKey: Keys.consoleShowsDiagnostics.rawValue)
        consoleFontSize = Self.storedConsoleFontSize()

        let dockMenuBehaviourString = UserDefaults.standard.string(forKey: Keys.dockMenuBehaviour.rawValue) ?? Keys.dockMenuBehaviour.defaultValue as! String
        dockMenuBehaviour = DockMenubarType(rawValue: dockMenuBehaviourString) ?? .both

        // didSet does not fire for assignments made inside this initializer, so the
        // AKGarbage gate needs to be seeded explicitly to match the persisted value.
        // This must come after every stored property is initialized.
        akSetGarbageLoggingEnabled(garbageLoggingEnabled)

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: UserDefaults.standard,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncFromUserDefaults() }
        }
    }

    isolated deinit {
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
    }

    private func syncFromUserDefaults() {
        let newConfigLocation = UserDefaults.standard.url(forKey: Keys.configLocation.rawValue)
            ?? (Keys.configLocation.defaultValue as! URL)
        if newConfigLocation != configLocation { configLocation = newConfigLocation }

        let newLogMemoryEntriesMaximum = UserDefaults.standard.integer(forKey: Keys.logMemoryEntriesMaximum.rawValue)
        if newLogMemoryEntriesMaximum != logMemoryEntriesMaximum { logMemoryEntriesMaximum = newLogMemoryEntriesMaximum }

        let newConsoleLogVisibleEntries = UserDefaults.standard.integer(forKey: Keys.consoleLogVisibleEntries.rawValue)
        if newConsoleLogVisibleEntries != consoleLogVisibleEntries { consoleLogVisibleEntries = newConsoleLogVisibleEntries }

        let newRelaunchOnReload = UserDefaults.standard.bool(forKey: Keys.relaunchOnReload.rawValue)
        if newRelaunchOnReload != relaunchOnReload { relaunchOnReload = newRelaunchOnReload }

        let newDockMenuBehaviour = UserDefaults.standard.string(forKey: Keys.dockMenuBehaviour.rawValue)
        if let newDockMenuBehaviour, newDockMenuBehaviour != dockMenuBehaviour.rawValue {
            if let behaviour = DockMenubarType(rawValue: newDockMenuBehaviour) {
                dockMenuBehaviour = behaviour
            }
        }

        let newHasCompletedOnboarding = UserDefaults.standard.bool(forKey: Keys.hasCompletedOnboarding.rawValue)
        if newHasCompletedOnboarding != hasCompletedOnboarding { hasCompletedOnboarding = newHasCompletedOnboarding }

        let newGarbageLoggingEnabled = UserDefaults.standard.bool(forKey: Keys.garbageLoggingEnabled.rawValue)
        if newGarbageLoggingEnabled != garbageLoggingEnabled { garbageLoggingEnabled = newGarbageLoggingEnabled }

        let newLogFileEnabled = UserDefaults.standard.bool(forKey: Keys.logFileEnabled.rawValue)
        if newLogFileEnabled != logFileEnabled { logFileEnabled = newLogFileEnabled }

        let newLogFileLevelMinimum = Self.storedLogFileLevelMinimum()
        if newLogFileLevelMinimum != logFileLevelMinimum { logFileLevelMinimum = newLogFileLevelMinimum }

        let newLogFileRotationSize = UserDefaults.standard.integer(forKey: Keys.logFileRotationSize.rawValue)
        if newLogFileRotationSize != logFileRotationSize { logFileRotationSize = newLogFileRotationSize }

        let newConsoleAlwaysOnTop = UserDefaults.standard.bool(forKey: Keys.consoleAlwaysOnTop.rawValue)
        if newConsoleAlwaysOnTop != consoleAlwaysOnTop { consoleAlwaysOnTop = newConsoleAlwaysOnTop }

        // Clamped in case another preferences client (e.g. iCloud sync) stores a value
        // outside the range the console UI allows, so displayed and applied opacity agree.
        let newConsoleAlpha = min(max(UserDefaults.standard.double(forKey: Keys.consoleAlpha.rawValue), 0.2), 1.0)
        if newConsoleAlpha != consoleAlpha { consoleAlpha = newConsoleAlpha }

        let newConsoleInputKind = Self.storedConsoleInputKind()
        if newConsoleInputKind != consoleInputKind { consoleInputKind = newConsoleInputKind }

        let newConsoleCompletionSource = Self.storedConsoleCompletionSource()
        if newConsoleCompletionSource != consoleCompletionSource { consoleCompletionSource = newConsoleCompletionSource }

        let newDocPlacement = Self.storedConsoleCodeEditorDocPlacement()
        if newDocPlacement != consoleCodeEditorDocPlacement { consoleCodeEditorDocPlacement = newDocPlacement }

        let newShowsType = UserDefaults.standard.bool(forKey: Keys.consoleCodeEditorShowsType.rawValue)
        if newShowsType != consoleCodeEditorShowsType { consoleCodeEditorShowsType = newShowsType }

        let newShowsDiagnostics = UserDefaults.standard.bool(forKey: Keys.consoleShowsDiagnostics.rawValue)
        if newShowsDiagnostics != consoleShowsDiagnostics { consoleShowsDiagnostics = newShowsDiagnostics }

        let newFontSize = Self.storedConsoleFontSize()
        if newFontSize != consoleFontSize { consoleFontSize = newFontSize }
    }

    /// The stored Console font size, clamped to the range the settings allow.
    private static func storedConsoleFontSize() -> Double {
        min(max(UserDefaults.standard.double(forKey: Keys.consoleFontSize.rawValue), consoleFontSizeRange.lowerBound), consoleFontSizeRange.upperBound)
    }

    /// The stored input kind, falling back to the default if the value is unknown or not available yet.
    private static func storedLogFileLevelMinimum() -> HammerspoonLogType {
        HammerspoonLogType(rawValue: UserDefaults.standard.integer(forKey: Keys.logFileLevelMinimum.rawValue)) ?? .debug
    }

    private static func storedConsoleInputKind() -> ConsoleInputKind {
        let fallback = ConsoleInputKind(rawValue: Keys.consoleInputKind.defaultValue as! String)!
        guard let raw = UserDefaults.standard.string(forKey: Keys.consoleInputKind.rawValue),
              let kind = ConsoleInputKind(rawValue: raw), kind.isAvailable else { return fallback }
        return kind
    }

    /// The stored doc placement, falling back to the default if the value is unknown.
    private static func storedConsoleCodeEditorDocPlacement() -> ConsoleCodeEditorDocPlacement {
        let raw = UserDefaults.standard.string(forKey: Keys.consoleCodeEditorDocPlacement.rawValue)
        return raw.flatMap(ConsoleCodeEditorDocPlacement.init(rawValue:))
            ?? ConsoleCodeEditorDocPlacement(rawValue: Keys.consoleCodeEditorDocPlacement.defaultValue as! String)!
    }

    /// The stored completion source, falling back to the default if the value is unknown or not available yet.
    private static func storedConsoleCompletionSource() -> ConsoleCompletionSource {
        let fallback = ConsoleCompletionSource(rawValue: Keys.consoleCompletionSource.defaultValue as! String)!
        guard let raw = UserDefaults.standard.string(forKey: Keys.consoleCompletionSource.rawValue) else { return fallback }
        // "combined" is the old name of typeScriptReflection.
        guard let source = raw == "combined" ? .typeScriptReflection : ConsoleCompletionSource(rawValue: raw),
              source.isAvailable else { return fallback }
        return source
    }
}

// MARK: - SettingsManagerProtocol Conformance
extension SettingsManager: SettingsManagerProtocol {
    func resetToDefaults() {
        configLocation = Keys.configLocation.defaultValue as! URL
        logMemoryEntriesMaximum = Keys.logMemoryEntriesMaximum.defaultValue as! Int
        relaunchOnReload = Keys.relaunchOnReload.defaultValue as! Bool
        garbageLoggingEnabled = Keys.garbageLoggingEnabled.defaultValue as! Bool
        consoleAlwaysOnTop = Keys.consoleAlwaysOnTop.defaultValue as! Bool
        consoleAlpha = Keys.consoleAlpha.defaultValue as! Double
        consoleInputKind = ConsoleInputKind(rawValue: Keys.consoleInputKind.defaultValue as! String)!
        consoleCompletionSource = ConsoleCompletionSource(rawValue: Keys.consoleCompletionSource.defaultValue as! String)!
        consoleCodeEditorDocPlacement = ConsoleCodeEditorDocPlacement(rawValue: Keys.consoleCodeEditorDocPlacement.defaultValue as! String)!
        consoleCodeEditorShowsType = Keys.consoleCodeEditorShowsType.defaultValue as! Bool
        consoleShowsDiagnostics = Keys.consoleShowsDiagnostics.defaultValue as! Bool
        consoleFontSize = Keys.consoleFontSize.defaultValue as! Double

        let dockMenuType = DockMenubarType(rawValue: Keys.dockMenuBehaviour.defaultValue as! String)!
        dockMenuBehaviour = dockMenuType

        ConsoleWindowFrame.forget()
    }
}
