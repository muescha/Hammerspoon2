//
//  ConsoleNSTextViewInput.swift
//  Hammerspoon 2
//

import SwiftUI
import AppKit

/// Console input backed by AppKit's `NSTextView` and its built-in completion list. No dependencies.
///
/// The list shows plain strings only (no icons, types or docs). Keys:
/// - Tab: a unique match is inserted directly, otherwise the list opens
/// - Esc: open the list (AppKit default); typing a `.` opens it too
/// - Typing while the list is open filters it; Return, Tab or a click accept, Esc cancels
/// - Return: evaluate, Shift-Return: newline
/// - Up/Down on the first/last line: walk the eval history
@_documentation(visibility: private)
struct ConsoleNSTextViewInput: NSViewRepresentable {
    @Binding var text: String
    let completion: any ConsoleCompletionProviding
    var onSubmit: () -> Void
    var onHistoryUp: () -> Bool
    var onHistoryDown: () -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = ConsoleNSTextView(frame: .zero)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = Self.font
        textView.textColor = .labelColor
        textView.drawsBackground = false
        // JavaScript source: no smart quotes, dashes, replacements or spelling fixes.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        unsafe textView.textContainer?.widthTracksTextView = true
        textView.string = text
        textView.delegate = context.coordinator
        textView.completionRange = { [weak coordinator = context.coordinator] in coordinator?.completionRange() }
        textView.onCompletionAccepted = { [weak coordinator = context.coordinator] range in
            coordinator?.completionAccepted(at: range)
        }
        textView.onTypedDuringCompletion = { [weak coordinator = context.coordinator] in
            coordinator?.typedDuringCompletion()
        }
        context.coordinator.textView = textView

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        // Next main-actor turn: the view has no window until SwiftUI has inserted it.
        Task { @MainActor [weak textView] in
            guard let textView else { return }
            _ = unsafe textView.window?.makeFirstResponder(textView)
        }
        return scrollView
    }

    /// Monospaced, in the size from Settings → Console (read here, so SwiftUI updates on a change).
    private static var font: NSFont {
        .monospacedSystemFont(ofSize: SettingsManager.shared.consoleFontSize, weight: .regular)
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        if textView.font != Self.font {
            textView.font = Self.font
        }
        // External changes (history navigation, clearing after submit) — put the cursor at the end.
        if textView.string != text {
            textView.string = text
            textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ConsoleNSTextViewInput
        weak var textView: ConsoleNSTextView?
        /// Set when a key press closed the list; the next text change reopens it with the new prefix.
        private var reopenAfterTyping = false
        /// Guards against scheduling the list twice (e.g. typing a `.` while it was open).
        private var isListOpenScheduled = false
        /// The last engine result and the text before the cursor it belongs to. AppKit asks for the
        /// completion range and the list synchronously, but the engines are async, so a result is
        /// fetched first and the list opened afterwards; the sync callbacks only read this.
        private var cached: (input: String, result: ConsoleCompletionResult)?

        init(parent: ConsoleNSTextViewInput) {
            self.parent = parent
        }

        private func textBeforeCursor() -> (text: String, cursor: Int)? {
            guard let textView else { return nil }
            let fullText = textView.string as NSString
            let cursor = min(textView.selectedRange().location, fullText.length)
            return (fullText.substring(to: cursor), cursor)
        }

        /// The cached result, if it still belongs to the text before the cursor.
        private func currentResult() -> (result: ConsoleCompletionResult, cursor: Int)? {
            guard let (text, cursor) = textBeforeCursor(), let cached, cached.input == text,
                  !cached.result.candidates.isEmpty else { return nil }
            return (cached.result, cursor)
        }

        /// Asks the engine about the text before the cursor and caches the answer. `nil` when there
        /// is nothing to complete or the user kept typing while the engine worked.
        private func fetchResult() async -> (result: ConsoleCompletionResult, cursor: Int)? {
            guard let (input, _) = textBeforeCursor() else { return nil }
            let result = await parent.completion.complete(input: input)
            guard textBeforeCursor()?.text == input else { return nil }
            cached = result.map { (input, $0) }
            return currentResult()
        }

        /// The typed stem right before the cursor — what a completion replaces.
        func completionRange() -> NSRange? {
            guard let (result, cursor) = currentResult() else { return nil }
            let stemLength = (result.stem as NSString).length
            return NSRange(location: cursor - stemLength, length: stemLength)
        }

        /// Tab: a unique match is inserted directly, several open the built-in list.
        private func handleTab() {
            Task { @MainActor [weak self] in
                guard let self, let textView else { return }
                guard let (result, cursor) = await fetchResult() else {
                    NSSound.beep()
                    return
                }
                guard result.isUnique else {
                    textView.complete(nil)
                    return
                }
                insertUnique(result, at: cursor, in: textView)
            }
        }

        private func insertUnique(_ result: ConsoleCompletionResult, at cursor: Int, in textView: ConsoleNSTextView) {
            let completion = result.candidates[0].completion
            let stemLength = (result.stem as NSString).length
            let range = NSRange(location: cursor - stemLength, length: stemLength)
            guard textView.shouldChangeText(in: range, replacementString: completion) else { return }
            textView.replaceCharacters(in: range, with: completion)
            textView.didChangeText()
            completionAccepted(at: NSRange(location: range.location, length: (completion as NSString).length))
        }

        /// After a completion is in place: select its first parameter, and if it was a module
        /// (ends in "."), offer that module's members right away.
        func completionAccepted(at range: NSRange) {
            guard let textView else { return }
            let fullText = textView.string as NSString
            let insertedUpTo = fullText.substring(to: min(NSMaxRange(range), fullText.length)) as NSString
            textView.setSelectedRange(ConsoleCompletionResult.firstParameterRange(in: insertedUpTo, from: range.location))
            if insertedUpTo.hasSuffix(".") {
                openListOnNextTurn()
            }
        }

        func typedDuringCompletion() {
            reopenAfterTyping = true
        }

        /// Deferred so AppKit has finished the current edit (or closed the list) first.
        private func openListOnNextTurn() {
            guard !isListOpenScheduled else { return }
            isListOpenScheduled = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                isListOpenScheduled = false
                // Only open while there is something to offer (e.g. not after typing `(`).
                guard await fetchResult() != nil else { return }
                textView?.complete(nil)
            }
        }

        // MARK: NSTextViewDelegate

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            parent.text = textView.string
            if reopenAfterTyping {
                reopenAfterTyping = false
                openListOnNextTurn()
            }
        }

        /// Typing a `.` opens the list right away.
        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            if replacementString == "." {
                openListOnNextTurn()
            }
            return true
        }

        func textView(_ textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
            currentResult()?.result.candidates.map(\.completion) ?? []
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard let textView = textView as? ConsoleNSTextView else { return false }
            switch commandSelector {
            case #selector(NSResponder.insertTab(_:)):
                handleTab()
                return true
            case #selector(NSResponder.insertNewline(_:)):
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
                parent.onSubmit()
                return true
            case #selector(NSResponder.cancelOperation(_:)), #selector(NSTextView.complete(_:)):
                // Esc (AppKit's complete:) with nothing fetched for this text yet: fetch, then open.
                guard currentResult() == nil else { return false }
                openListOnNextTurn()
                return true
            case #selector(NSResponder.moveUp(_:)):
                return textView.isCursorOnFirstLine && parent.onHistoryUp()
            case #selector(NSResponder.moveDown(_:)):
                return textView.isCursorOnLastLine && parent.onHistoryDown()
            default:
                return false
            }
        }
    }
}
