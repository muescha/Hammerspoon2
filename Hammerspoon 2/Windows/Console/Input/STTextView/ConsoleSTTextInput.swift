//
//  ConsoleSTTextInput.swift
//  Hammerspoon 2
//

import SwiftUI
import AppKit
import STTextView

/// Experimental Console input field backed by STTextView (TextKit 2), enabled via
/// Settings → Console → "Use experimental STTextView".
///
/// Completion data still comes from `ConsoleCompletionEngine`; STTextView only provides the
/// editor and the completion popup. Keys:
/// - Tab: unique match is inserted directly, otherwise the popup opens
/// - Esc / ⌃Space: open (or close) the popup
/// - Return: evaluate, Shift-Return: newline
/// - Up/Down on the first/last line: walk the eval history
@_documentation(visibility: private)
struct ConsoleSTTextInput: NSViewRepresentable {
    @Binding var text: String
    var onSubmit: () -> Void
    var onHistoryUp: () -> Bool
    var onHistoryDown: () -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = ConsoleSTTextView()
        textView.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        textView.textColor = .labelColor
        textView.isHorizontallyResizable = false
        textView.highlightSelectedLine = false
        textView.textDelegate = context.coordinator
        textView.text = text
        textView.onTab = { [weak coordinator = context.coordinator] in coordinator?.handleTab() }
        textView.onSubmit = { [weak coordinator = context.coordinator] in coordinator?.parent.onSubmit() }
        textView.onHistoryUp = { [weak coordinator = context.coordinator] in coordinator?.parent.onHistoryUp() ?? false }
        textView.onHistoryDown = { [weak coordinator = context.coordinator] in coordinator?.parent.onHistoryDown() ?? false }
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

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        // External changes (history navigation, clearing after submit) — put the cursor at the end.
        if textView.text != text {
            textView.text = text
            textView.textSelection = NSRange(location: (text as NSString).length, length: 0)
        }
    }

    // MARK: - Completion item

    struct CompletionItem: STCompletionItem {
        let id: String
        let label: String
        /// Full text that replaces everything before the cursor.
        let replacement: String
        /// UTF-16 offset in `replacement` where the completed name starts.
        let completionOffset: Int
        /// Number of leading characters of `label` that match what was typed (shown bold).
        let matchLength: Int

        var view: NSView {
            NSHostingView(rootView: Text(highlightedLabel)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(Color(nsColor: .labelColor))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4))
        }

        private var highlightedLabel: AttributedString {
            var text = AttributedString(label)
            let end = text.index(text.startIndex, offsetByCharacters: min(matchLength, label.count))
            text[text.startIndex..<end].font = .system(.body, design: .monospaced).bold()
            return text
        }
    }

    // MARK: - Coordinator

    final class Coordinator: STTextViewDelegate {
        var parent: ConsoleSTTextInput
        weak var textView: ConsoleSTTextView?

        init(parent: ConsoleSTTextInput) {
            self.parent = parent
        }

        /// Tab: a unique match is inserted directly (like the TextField console), several open the popup.
        func handleTab() {
            guard let textView else { return }
            let items = completionItems(for: textView)
            switch items.count {
            case 0:
                NSSound.beep()
            case 1:
                apply(items[0], to: textView)
            default:
                textView.complete(nil)
            }
        }

        private func completionItems(for textView: STTextView) -> [CompletionItem] {
            let fullText = (textView.text ?? "") as NSString
            let cursor = min(textView.textSelection.location, fullText.length)
            let beforeCursor = fullText.substring(to: cursor)
            guard let result = ConsoleCompletionEngine.shared.complete(input: beforeCursor) else { return [] }
            let base = result.inputPrefix + result.prefix
            return result.candidates.map { candidate in
                CompletionItem(
                    id: candidate.completion,
                    label: candidate.completion,
                    replacement: base + candidate.completion,
                    completionOffset: (base as NSString).length,
                    matchLength: result.stem.count
                )
            }
        }

        private func apply(_ item: CompletionItem, to textView: STTextView) {
            let fullText = (textView.text ?? "") as NSString
            let cursor = min(textView.textSelection.location, fullText.length)
            let afterCursor = fullText.substring(from: cursor)
            textView.text = item.replacement + afterCursor
            parent.text = textView.text ?? ""
            textView.textSelection = firstParamSelection(in: item.replacement as NSString, from: item.completionOffset)
            // A module completion ends in "." (e.g. `hs.application.`) — offer its members right away.
            // Deferred, because the popup that inserted this item is still closing.
            if item.replacement.hasSuffix(".") {
                Task { @MainActor [weak textView] in
                    guard let textView, !textView.isCompletionActive else { return }
                    textView.complete(nil)
                }
            }
        }

        /// Selects the first parameter of a call inserted at `offset`, mirroring
        /// `ConsoleView.selectFirstParam`; otherwise places the cursor at the end of the insertion.
        private func firstParamSelection(in s: NSString, from offset: Int) -> NSRange {
            let end = NSRange(location: s.length, length: 0)
            let open = s.range(of: "(", range: NSRange(location: offset, length: s.length - offset))
            guard open.location != NSNotFound else { return end }
            let paramStart = open.location + 1
            guard paramStart < s.length, s.character(at: paramStart) != UInt16(UInt8(ascii: ")")) else { return end }
            let separators = CharacterSet(charactersIn: ",)")
            let close = s.rangeOfCharacter(from: separators, range: NSRange(location: paramStart, length: s.length - paramStart))
            let paramEnd = close.location == NSNotFound ? s.length : close.location
            return NSRange(location: paramStart, length: paramEnd - paramStart)
        }

        // MARK: STTextViewDelegate

        func textViewDidChangeText(_ notification: Notification) {
            guard let textView else { return }
            parent.text = textView.text ?? ""
            // Re-filter the open popup as the user keeps typing.
            if textView.isCompletionActive {
                textView.complete(nil)
            }
        }

        /// Typing a `.` opens the popup right away. Only fires for user edits, not for
        /// programmatic `text` assignments (history, completion insertion).
        func textView(_ textView: STTextView, didChangeTextIn affectedCharRange: NSTextRange, replacementString: String) {
            guard replacementString == "." else { return }
            // Defer until STTextView has laid out the new character, so the popup anchors after it.
            Task { @MainActor [weak textView] in
                guard let textView, !textView.isCompletionActive else { return }
                textView.complete(nil)
            }
        }

        func textView(_ textView: STTextView, completionItemsAtLocation location: any NSTextLocation) -> [any STCompletionItem]? {
            completionItems(for: textView)
        }

        /// STTextView falls back to this from a `Task` whenever the sync variant returns no items.
        /// Without an explicit async witness, the sync method above satisfies this requirement and
        /// runs off the main thread (STTextView's proxy is nonisolated), tripping the MainActor check
        /// in `ConsoleCompletionEngine`. Being isolated and async, this method hops to the MainActor.
        func textView(_ textView: STTextView, completionItemsAtLocation location: any NSTextLocation) async -> [any STCompletionItem]? {
            completionItems(for: textView)
        }

        func textViewCompletionViewController(_ textView: STTextView) -> any STCompletionViewControllerProtocol {
            ConsoleCompletionViewController()
        }

        func textView(_ textView: STTextView, insertCompletionItem item: any STCompletionItem) {
            guard let item = item as? CompletionItem else { return }
            apply(item, to: textView)
        }
    }
}

/// STTextView with Console key bindings (Tab completes, Return evaluates, Up/Down walk history).
@_documentation(visibility: private)
final class ConsoleSTTextView: STTextView {
    var onTab: () -> Void = {}
    var onSubmit: () -> Void = {}
    var onHistoryUp: () -> Bool = { false }
    var onHistoryDown: () -> Bool = { false }

    override func insertTab(_ sender: Any?) {
        onTab()
    }

    override func insertNewline(_ sender: Any?) {
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
            super.insertNewline(sender)
        } else {
            onSubmit()
        }
    }

    override func moveUp(_ sender: Any?) {
        if isCursorOnFirstLine, onHistoryUp() { return }
        super.moveUp(sender)
    }

    override func moveDown(_ sender: Any?) {
        if isCursorOnLastLine, onHistoryDown() { return }
        super.moveDown(sender)
    }

    private var isCursorOnFirstLine: Bool {
        let s = (text ?? "") as NSString
        let cursor = min(textSelection.location, s.length)
        return s.range(of: "\n", range: NSRange(location: 0, length: cursor)).location == NSNotFound
    }

    private var isCursorOnLastLine: Bool {
        let s = (text ?? "") as NSString
        let cursor = min(NSMaxRange(textSelection), s.length)
        return s.range(of: "\n", range: NSRange(location: cursor, length: s.length - cursor)).location == NSNotFound
    }
}
