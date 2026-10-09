//
//  ConsoleView.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 07/10/2025.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

class ConsoleViewModel: WindowAccessorDelegate {
    /// Applies `alpha` as soon as the window attaches, in case it becomes available
    /// after `alpha` has already been set (or vice versa).
    var window: NSWindow? = nil {
        didSet {
            applyAlpha()
            trackFrame()
        }
    }
    var alpha: CGFloat = 1.0 {
        didSet { applyAlpha() }
    }
    /// Called when the window closes. SwiftUI keeps the Console's view and its state while the
    /// window is closed, so whatever should start fresh on the next open is reset here.
    var onClose: () -> Void = {}

    private var windowObservers: [NSObjectProtocol] = []

    private func applyAlpha() {
        window?.alphaValue = alpha
    }

    /// Restores the saved frame once the window attaches, then saves every move and resize.
    private func trackFrame() {
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
        guard let window else { return }

        ConsoleWindowFrame.restore(window)

        let names: [Notification.Name] = [NSWindow.didMoveNotification, NSWindow.didResizeNotification]
        windowObservers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                MainActor.assumeIsolated {
                    guard let window else { return }
                    ConsoleWindowFrame.save(window)
                }
            }
        }
        windowObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onClose()
            }
        })
    }
}

@_documentation(visibility: private)
struct ConsoleView: View {
    @State var logs = HammerspoonLog.shared
    @State private var settingsManager = SettingsManager.shared

    @State var evalString: String = ""
    @State var evalHistory: [String] = []
    @State var evalIndex: Int = -1

    @State var searchString: String = ""
    @State var searchPresented: Bool = false

    @State var saveError: String?
    @State var showSaveError: Bool = false

    @Environment(\.dismissWindow) var dismissWindow
    @Environment(\.locale) var locale
    @Environment(\.timeZone) var timeZone
    @Environment(\.calendar) var calendar

    @AppStorage("consoleLogLevelMinimum") var consoleLogLevelMinimum: HammerspoonLogType = .debug

    // @State keeps this instance stable across body re-evaluations, which can otherwise
    // reconstruct ConsoleView (and a plain stored property along with it) while the
    // window accessor below keeps pointing at the original instance via its own @State.
    @State private var viewModel = ConsoleViewModel()

    /// How many entries are shown at first, and how many more each time older ones are loaded
    /// at the top: the "Visible log entries" setting. Everything the log keeps in memory is
    /// reachable, but only what is looked at gets laid out.
    private var renderedEntriesStep: Int {
        settingsManager.consoleLogVisibleEntries
    }
    @State private var renderedEntries = SettingsManager.shared.consoleLogVisibleEntries

    /// The entries shown, plus whether older ones match too: one more is asked for to know.
    private var displayed: (entries: [HammerspoonLogEntry], hasOlder: Bool) {
        let newest = logs.entries(minimumLevel: consoleLogLevelMinimum, searchString: searchString, limit: renderedEntries + 1)
        return (Array(newest.suffix(renderedEntries)), newest.count > renderedEntries)
    }

    private var displayedEntries: [HammerspoonLogEntry] {
        displayed.entries
    }

    /// Whether the log shows its oldest shown entry; then older ones can be loaded there.
    @State private var isLogAtTop = false
    /// Set from asking for older entries until they are shown.
    @State private var isLoadingOlderEntries = false
    /// How long the loading indicator is up before the older entries are inserted: inserting
    /// keeps the main thread busy, so without a pause the indicator would never be drawn.
    private static let loadingIndicatorDelay: Duration = .milliseconds(50)
    /// Space around the load-older bar at the log's top.
    private static let loadOlderBarPadding: CGFloat = 8

    /// Whether the log shows its newest entries; otherwise a button scrolls there.
    @State private var isLogAtEnd = true
    /// Bumped by that button.
    @State private var scrollToEndRequest = 0
    /// Space between the scroll-to-end button and the log's corner.
    private static let scrollToEndButtonPadding: CGFloat = 8
    /// The log's vertical scroller lies inside its trailing edge, so the button keeps clear of it.
    private static var scrollToEndButtonTrailingPadding: CGFloat {
        scrollToEndButtonPadding
            + NSScroller.scrollerWidth(for: .regular, scrollerStyle: NSScroller.preferredScrollerStyle)
    }

    /// Shows older entries, if there are any, with a loading indicator meanwhile.
    private func showOlderEntries() {
        guard displayed.hasOlder, !isLoadingOlderEntries else { return }
        isLoadingOlderEntries = true
        Task {
            try? await Task.sleep(for: Self.loadingIndicatorDelay)
            renderedEntries += renderedEntriesStep
            isLoadingOlderEntries = false
        }
    }

    private var logFormat: ConsoleLogFormat {
        ConsoleLogFormat(fontSize: settingsManager.consoleFontSize, locale: locale, timeZone: timeZone, calendar: calendar)
    }

    /// Steps back through the eval history. Returns `false` when there is nothing to step to.
    /// Where the cursor ends up is the input's job.
    fileprivate func handleUpArrow() -> Bool {
        guard !evalHistory.isEmpty else { return false }
        switch (evalIndex) {
        case -1:
            // Start walking up the history
            evalIndex = evalHistory.count - 1
        case 0:
            // We can go no further, evalIndex has taken us to the start of history
            return false
        default:
            evalIndex = evalIndex - 1
        }
        evalString = evalHistory[evalIndex]
        return true
    }

    /// Steps forward through the eval history, back to an empty input after the newest entry.
    /// Returns `false` when not in the history.
    fileprivate func handleDownArrow() -> Bool {
        switch (evalIndex) {
        case -1:
            // We're not in history yet, pressing down here has no effect
            return false
        case evalHistory.count - 1:
            // We've reached the end of history, return to emptiness
            evalString = ""
            evalIndex = -1
            return true
        default:
            evalIndex = evalIndex + 1
        }
        evalString = evalHistory[evalIndex]
        return true
    }

    fileprivate func handleSubmit() {
        // Echo the command
        AKInput(evalString)

        evalHistory.append(evalString)
        evalIndex = -1
        let exceptionsBefore = JSEngine.shared.exceptionCount
        let result = JSEngine.shared.eval(evalString)
        // Only code that ran without an exception defines variables the completion should know.
        if JSEngine.shared.exceptionCount == exceptionsBefore {
            ConsoleSession.shared.record(evalString)
        }
        if let result {
            // FIXME: This is a disgusting hack, there must be a better way to detect if result is a Bool type of NSNumber?
            let typeString = "\(type(of: result))"
            if typeString == "__NSCFBoolean" {
                let boolResult = result as! NSNumber
                AKJavaScript("\(boolResult.boolValue)", isResult: true)
            } else {
                AKJavaScript(String(describing: result), isResult: true)
            }
        }
        evalString = ""
        // Show the command and its result, even if the log was scrolled up
        scrollToEndRequest += 1
    }

    /// At the top of the log: loads older entries on click (pulling down does the same), and
    /// shows that it is loading.
    @ViewBuilder private var loadOlderBar: some View {
        if isLoadingOlderEntries {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading older entries…")
            }
            .font(.caption)
            .padding(.horizontal, Self.loadOlderBarPadding)
            .padding(.vertical, Self.loadOlderBarPadding / 2)
            .background(.regularMaterial, in: Capsule())
        } else {
            Button {
                showOlderEntries()
            } label: {
                Label("Load older entries — or pull down", systemImage: "arrow.up.circle")
            }
            .font(.caption)
            .buttonStyle(.borderless)
            .padding(.horizontal, Self.loadOlderBarPadding)
            .padding(.vertical, Self.loadOlderBarPadding / 2)
            .background(.regularMaterial, in: Capsule())
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // This is just a neat place to hide a view that populates viewModel.window
            NSWindowAccessor(delegate: viewModel)
                .frame(width: 0, height: 0)

            ConsoleLogView(entries: displayedEntries, format: logFormat,
                           onAtTopChange: { isLogAtTop = $0 }, onPullToLoad: showOlderEntries,
                           scrollToEndRequest: scrollToEndRequest, onAtEndChange: { isLogAtEnd = $0 })
                .overlay(alignment: .top) {
                    if isLogAtTop && (displayed.hasOlder || isLoadingOlderEntries) {
                        loadOlderBar
                            .padding(Self.loadOlderBarPadding)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !isLogAtEnd {
                        Button("Scroll to End", systemImage: "arrow.down.to.line") {
                            scrollToEndRequest += 1
                        }
                        .labelStyle(.iconOnly)
                        .help("Scroll to the newest log entries")
                        .padding(.bottom, Self.scrollToEndButtonPadding)
                        .padding(.trailing, Self.scrollToEndButtonTrailingPadding)
                    }
                }
                // A different filter, search or step starts again with the newest entries
                .onChange(of: consoleLogLevelMinimum) { renderedEntries = renderedEntriesStep }
                .onChange(of: searchString) { renderedEntries = renderedEntriesStep }
                .onChange(of: settingsManager.consoleLogVisibleEntries) { renderedEntries = renderedEntriesStep }
                .frame(minHeight: ConsoleInputDivider.minimumLogHeight)
                // The same fine border as the input.
                .consoleFrame()
                .padding([.horizontal, .top])

            if settingsManager.consoleInputKind == .textField {
                // The TextField grows with its text; no height to drag.
                Spacer().frame(height: 4)
            } else {
                ConsoleInputDivider()
            }

            ConsoleInputFactory.makeInput(
                kind: settingsManager.consoleInputKind,
                source: settingsManager.consoleCompletionSource,
                text: $evalString,
                onSubmit: { handleSubmit() },
                onHistoryUp: { handleUpArrow() },
                onHistoryDown: { handleDownArrow() }
            )
        }
        .onAppear {
            // Reopened after closing: start again with the newest entries, like the first open
            viewModel.onClose = {
                renderedEntries = renderedEntriesStep
                scrollToEndRequest += 1
            }
        }
        .onChange(of: settingsManager.consoleAlpha, initial: true) {
            // viewModel.alpha applies itself once the window attaches, so this is safe
            // even if the window accessor hasn't populated viewModel.window yet.
            viewModel.alpha = min(max(settingsManager.consoleAlpha, 0.2), 1.0)
        }
        .toolbar(id: "console-toolbar") {
            ToolbarItem(id: "consoleLogLevelMinimum") {
                Picker("Minimum log level", selection: $consoleLogLevelMinimum) {
                    ForEach(HammerspoonLogType.allCases.filter { $0 != .autocomplete }){ item in
                        Text(item.displayName)
                    }
                }
            }
            ToolbarItem(id: "saveLogs") {
                Button("Save to File") {
                    let savePanel = NSSavePanel()
                    savePanel.allowedContentTypes = [.plainText]
                    savePanel.nameFieldStringValue = "hammerspoon-console-\(Date().timeIntervalSince1970).txt"
                    savePanel.begin { response in
                        if response == .OK, let url = savePanel.url {
                            let logText = logs.entries(minimumLevel: consoleLogLevelMinimum)
                                .filter { $0.logType != .autocomplete }
                                .map { logFormat.plainLine($0) }
                                .joined(separator: "\n")
                            do {
                                // TODO: Check if `url` already exists and prompt the user to overwrite/cancel
                                try logText.write(to: url, atomically: true, encoding: .utf8)
                            } catch {
                                saveError = error.localizedDescription
                                showSaveError = true
                            }
                        }
                    }
                }
            }
            ToolbarItem(id: "copyVisibleLogs") {
                Button("Copy Logs") {
                    // Everything the filter and the search match, not just the rendered entries
                    let logText = logs.entries(minimumLevel: consoleLogLevelMinimum, searchString: searchString)
                        .map { logFormat.plainLine($0) }
                        .joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logText, forType: .string)
                }
            }
            ToolbarItem(id: "clearLogs") {
                Button("Clear Logs") {
                    HammerspoonLog.shared.clearLog()
                }
            }
            ToolbarItem(id: "reload") {
                Button("Reload Config") {
                    try? ManagerManager.shared.reload()
                }
            }
        }
        .alert("Save Failed", isPresented: $showSaveError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(saveError ?? "Unknown error")
        }
        .searchable(text: $searchString, isPresented: $searchPresented)
        .handlesExternalEvents(preferring: ["closeConsole"], allowing: [])
        .onOpenURL { url in
            if let command = url.host(percentEncoded: false) {
                switch command {
                case "openConsole":
                    // This is handled by SwiftUI for us
                    break
                case "closeConsole":
                    Task { @MainActor in
                        dismissWindow(id: "console")
                    }
                default:
                    AKError("Unknown command: \(command)")
                }
            } else {
                AKError("Unknown console event: \(url)")
            }
        }
    }
}

#Preview {
    ConsoleView()
}
