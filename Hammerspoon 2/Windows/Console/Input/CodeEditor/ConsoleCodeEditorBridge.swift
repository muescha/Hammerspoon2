//
//  ConsoleCodeEditorBridge.swift
//  Hammerspoon 2
//

import AppKit
import CodeEditSourceEditor
import CodeEditTextView

/// Connects CodeEditSourceEditor to the Console: feeds its suggestion window from the injected
/// `ConsoleCompletionProviding`, and adds the Console's keys on top of the editor.
///
/// CodeEditSourceEditor creates its text view itself, so the keys can't be handled by subclassing.
/// Like the editor's own key bindings, they go through a local event monitor that only acts while
/// this editor is the first responder of the key window and its suggestion window is closed
/// (the suggestion window handles Return, Tab and the arrows itself).
@_documentation(visibility: private)
final class ConsoleCodeEditorBridge: CodeSuggestionDelegate, TextViewCoordinator {
    let completion: any ConsoleCompletionProviding
    var onSubmit: () -> Void = {}
    var onHistoryUp: () -> Bool = { false }
    var onHistoryDown: () -> Bool = { false }

    private weak var controller: TextViewController?
    private var eventMonitor: Any?
    /// Text length after the previous change, to tell deletions from insertions.
    private var lastTextLength = 0
    /// The text after the previous change, to find where a change starts (see `clearDiagnostics(from:)`).
    private var lastText = ""
    /// Set while the Console pushes text in (clearing, history), which must not open the list.
    private var isSyncingText = false
    /// The text when the list was last asked for or narrowed. CodeEditSourceEditor asks by itself
    /// only after the text changed, so a request for the same text was asked for (Esc, ⌃Space,
    /// Tab). Its key handler runs in its own event monitor, which may get the keys before ours
    /// and swallow them, so the keys themselves can't tell.
    private var textAtLastRequest: String?
    /// The result behind the open suggestion window. CodeEditSourceEditor asks synchronously while
    /// the user keeps typing, but the engines are async, so the list is narrowed from this.
    private var shownResult: ConsoleCompletionResult?
    /// The text before the cursor the shown list was last built or narrowed for.
    private var shownInput = ""
    /// Answers by fetch input (see `fetchInput(for:)`), so a repeated or prefetched list shows
    /// right away. Emptied when the Console session or the JS context (reload) changes, since
    /// that changes the variables the engines know.
    private var cache: [String: ConsoleCompletionResult] = [:]
    private var cacheSessionVersion = -1
    private var cacheContextID: UUID?
    /// Docs beside the list or above the input (Settings → Console → Code editor docs).
    private let docPanel = ConsoleCodeDocPanel()
    /// The pending `showDocs(for:)`; replaced on each selection, so fast typing shows only the last.
    private var docsTask: Task<Void, Never>?
    /// Hides `docPanel` when the suggestion window closes. CodeEditSourceEditor never calls
    /// `completionWindowDidClose()`, so this watches the window itself.
    private var suggestionWindowCloseObserver: (any NSObjectProtocol)?
    /// The pending check for errors (see `checkDiagnostics()`).
    private var diagnosticsTask: Task<Void, Never>?
    /// The underlined errors, in text view coordinates, with their messages.
    private var diagnostics: [ShownDiagnostic] = []
    /// Numbers the hover areas, so an area still names its diagnostic after others were removed.
    private var nextDiagnosticID = 0
    private let diagnosticHover = DiagnosticHoverTracker()
    /// Shows a hovered error's message above it. AppKit tooltips can only appear below the
    /// mouse, where they cover the next line.
    private let diagnosticPanel = ConsoleCodeDocPanel()
    private var diagnosticHoverTask: Task<Void, Never>?

    init(completion: any ConsoleCompletionProviding) {
        self.completion = completion
        docPanel.onInsert = { [weak self] code in self?.insertExample(code) }
        diagnosticHover.onEnter = { [weak self] index in self?.showDiagnosticMessage(at: index) }
        diagnosticHover.onExit = { [weak self] in self?.hideDiagnosticMessage() }
    }

    isolated deinit {
        removeEventMonitor()
        docPanel.hide()
        diagnosticPanel.hide()
        if let suggestionWindowCloseObserver {
            NotificationCenter.default.removeObserver(suggestionWindowCloseObserver)
        }
    }

    // MARK: - Completion

    private func text(before location: Int, in text: String) -> String {
        let fullText = text as NSString
        return fullText.substring(to: min(location, fullText.length))
    }

    /// What to ask the engine for so the answer narrows to `input` and to everything reachable
    /// by typing on or deleting back within the same expression: the input without its partial
    /// name — all members after a dot (`hs.app` → `hs.`), all globals for a bare name (`hs` → ``).
    /// All globals take about 20 ms and are fetched when the editor appears (see
    /// `prepareCoordinator`), so bare names then only narrow locally.
    private static func fetchInput(for input: String) -> String {
        String(input.dropLast(ConsoleCompletionResult.stem(of: input).count))
    }

    /// The cached answer for `input` narrowed to it, without asking the engine; `nil` if none.
    private func cachedResult(for input: String) -> (fetched: ConsoleCompletionResult, narrowed: ConsoleCompletionResult)? {
        resetCacheIfSessionChanged()
        guard let fetched = cache[Self.fetchInput(for: input)], let narrowed = fetched.narrowed(to: input) else { return nil }
        return (fetched, narrowed)
    }

    private func resetCacheIfSessionChanged() {
        guard cacheSessionVersion != ConsoleSession.shared.version || cacheContextID != JSEngine.shared.id else { return }
        cache = [:]
        cacheSessionVersion = ConsoleSession.shared.version
        cacheContextID = JSEngine.shared.id
    }

    /// Asks the engine about `fetchInput` (see `fetchInput(for:)`), from `cache` when possible;
    /// `nil` when there is nothing to complete.
    private func result(for fetchInput: String) async -> ConsoleCompletionResult? {
        resetCacheIfSessionChanged()
        if let cached = cache[fetchInput] { return cached }
        guard let result = await completion.complete(input: fetchInput), !result.candidates.isEmpty else { return nil }
        if cache.count > 100 { cache = [:] }
        cache[fetchInput] = result
        return result
    }

    /// While a member list is open (`hs.`), fetch the list for the expression without its dot
    /// (`hs`), so deleting the dot can switch to it without closing and reopening the window.
    private func prefetchBeforeDot(of input: String) {
        guard input.hasSuffix(".") else { return }
        let withoutDot = String(input.dropLast())
        guard Self.opensByItself(for: withoutDot) else { return }
        Task { @MainActor [weak self] in
            _ = await self?.result(for: Self.fetchInput(for: withoutDot))
        }
    }

    /// Whether the list may open by itself for `input` (see
    /// `ConsoleCompletionResult.completesByItself(_:)`). Esc, ⌃Space and Tab still open it
    /// anywhere but in a number's digits; after `1.` with the number's members (see
    /// `completionInput(for:)`).
    private static func opensByItself(for input: String) -> Bool {
        ConsoleCompletionResult.completesByItself(input)
    }

    /// What the engines are asked and lists are narrowed for, given the text before the cursor:
    /// after an integer's decimal point as if it were wrapped (`1.to` → `(1).to`), so the list
    /// has the number's members. The text itself is wrapped only when one of them is chosen
    /// (see `wrapIntegerBeforeDot(in:)`).
    private static func completionInput(for text: String) -> String {
        ConsoleCompletionResult.wrappingIntegerBeforeDot(text)
    }

    /// The text before the cursor, or `nil` without an editor.
    private func textBeforeCursor() -> String? {
        guard let controller, let location = controller.cursorPositions.first?.range.location else { return nil }
        return text(before: location, in: controller.text)
    }

    /// `completionInput(for:)` of the text before the cursor, or `nil` without an editor.
    private func completionInputBeforeCursor() -> String? {
        textBeforeCursor().map(Self.completionInput)
    }

    private func suggestions(for result: ConsoleCompletionResult) -> [ConsoleCodeSuggestion] {
        let settings = SettingsManager.shared
        let showsPreview = settings.consoleCodeEditorDocPlacement == .belowList
        let showsType = settings.consoleCodeEditorShowsType
        return result.candidates.map {
            ConsoleCodeSuggestion(
                completion: $0.completion,
                signature: $0.signature,
                docComment: $0.documentation,
                showsPreview: showsPreview,
                kind: $0.kind ?? ConsoleCompletionKind(guessingFrom: $0.completion),
                type: showsType ? $0.type : nil,
                isDeprecated: $0.isDeprecated
            )
        }
    }

    private var suggestionWindow: NSWindow? {
        NSApp.windows.first { $0.windowController is SuggestionController }
    }

    /// Shows the selected suggestion's docs beside the list or above the input. Deferred: on
    /// the first selection the list window isn't positioned yet.
    private func showDocs(for item: ConsoleCodeSuggestion) {
        let placement = SettingsManager.shared.consoleCodeEditorDocPlacement
        guard placement == .besideList || placement == .aboveInput,
              item.signature != nil || item.docComment != nil else {
            docsTask?.cancel()
            docPanel.hide()
            return
        }
        docsTask?.cancel()
        docsTask = Task { @MainActor [weak self] in
            guard !Task.isCancelled, let self, let controller, let parent = unsafe controller.view.window,
                  let suggestionWindow, suggestionWindow.isVisible else { return }
            let editorFrame = parent.convertToScreen(controller.view.convert(controller.view.bounds, to: nil))
            docPanel.show(
                signature: item.signature,
                documentation: item.docComment,
                placement: placement,
                suggestionWindow: suggestionWindow,
                editorFrame: editorFrame,
                parent: parent
            )
        }
    }

    private func observeSuggestionWindowClose() {
        guard suggestionWindowCloseObserver == nil, let suggestionWindow else { return }
        suggestionWindowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: suggestionWindow, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.docPanel.hide()
                // The name at the cursor waited while the list offered to complete it
                self?.checkDiagnostics()
            }
        }
    }

    /// The partial identifier right before `location` — what a completion replaces.
    private func stemRange(endingAt location: Int, in text: String) -> NSRange {
        let stemLength = (ConsoleCompletionResult.stem(of: self.text(before: location, in: text)) as NSString).length
        return NSRange(location: location - stemLength, length: stemLength)
    }

    /// Puts `completion` in place of the name at `location` (see `nameReplacement`).
    private func insertReplacingName(_ completion: String, at location: Int, in controller: TextViewController) {
        let (range, text) = Self.nameReplacement(for: completion, at: location, in: controller.text)
        insert(text, replacing: range, in: controller)
    }

    /// What a completion replaces at `location`, and with what: the stem before it and the rest
    /// of the name after it (`hs.appli|scation.x()` → `hs.application.x()`), so a typo inside a
    /// name gets fixed. When the text after the name already goes on with the `(` or `.` the
    /// completion contains (`front|most()`), only the part before it is put in, without doubling.
    static func nameReplacement(for completion: String, at location: Int, in text: String) -> (range: NSRange, text: String) {
        let nsText = text as NSString
        let stemLength = (ConsoleCompletionResult.stem(of: nsText.substring(to: location)) as NSString).length
        var end = location
        while end < nsText.length, let scalar = UnicodeScalar(nsText.character(at: end)),
              CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "$" {
            end += 1
        }
        var replacement = completion
        if end < nsText.length, let scalar = UnicodeScalar(nsText.character(at: end)),
           scalar == "(" || scalar == ".", let cut = completion.firstIndex(of: Character(scalar)) {
            replacement = String(completion[..<cut])
        }
        return (NSRange(location: location - stemLength, length: end - (location - stemLength)), replacement)
    }

    /// Replaces the stem with `completion`, then selects the first parameter. A module completion
    /// (ends in ".") opens the list for its members.
    private func insert(_ completion: String, replacing range: NSRange, in controller: TextViewController) {
        controller.textView.replaceCharacters(in: range, with: completion)
        let insertedUpTo = (controller.text as NSString).substring(to: range.location + (completion as NSString).length) as NSString
        let selection = ConsoleCompletionResult.firstParameterRange(in: insertedUpTo, from: range.location)
        controller.setCursorPositions([CursorPosition(range: selection)])
        if completion.hasSuffix(".") {
            // Deferred: the suggestion window that applied this item closes right after.
            Task { @MainActor [weak self] in self?.showSuggestions() }
        }
    }

    /// Opens the suggestion window. Its opener is internal to CodeEditSourceEditor, so this sends
    /// the editor's own shortcut (⌃Space) to it.
    private func showSuggestions() {
        guard let controller, let window = unsafe controller.view.window, !isSuggestionWindowVisible else { return }
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .control,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49
        ) else { return }
        NSApp.postEvent(event, atStart: true)
    }

    /// Works around a multi-monitor bug in CodeEditSourceEditor: it keeps the suggestion window
    /// inside `window.screen` — the screen the *suggestion window* is on, which starts out as the
    /// main screen — instead of the editor's screen. So a Console on another screen got its list
    /// squeezed into a corner of the main screen. Moving the (still hidden) window onto the
    /// editor's screen first makes that clamping use the right screen. Call before the window is
    /// positioned, i.e. while the suggestions are being requested.
    private func moveSuggestionWindowToEditorScreen() {
        guard let editorWindow = unsafe controller?.view.window,
              let editorScreen = editorWindow.screen,
              let suggestionWindow = NSApp.windows.first(where: { $0.windowController is SuggestionController }),
              suggestionWindow.screen != editorScreen else { return }
        suggestionWindow.setFrameOrigin(NSPoint(x: editorScreen.visibleFrame.midX, y: editorScreen.visibleFrame.midY))
    }

    private var isSuggestionWindowVisible: Bool {
        unsafe controller?.view.window?.childWindows?.contains {
            $0.isVisible && $0.windowController is SuggestionController
        } ?? false
    }

    // MARK: CodeSuggestionDelegate

    func completionTriggerCharacters() -> Set<String> { ["."] }

    func completionSuggestionsRequested(
        textView: TextViewController,
        cursorPosition: CursorPosition
    ) async -> (windowPosition: CursorPosition, items: [CodeSuggestionEntry])? {
        // The engine is async: by the time it answers, the user may have typed on (`h` was asked,
        // `hs.app` is there now). So after each answer, check the text again: narrow the answer
        // to it if possible, otherwise ask again for the current text (a few times at most).
        let isExplicit = textView.text == textAtLastRequest
        textAtLastRequest = textView.text
        let typed = text(before: cursorPosition.range.location, in: textView.text)
        // CodeEditSourceEditor asks after every letter or digit typed; a number has nothing to
        // complete. Only when asked for (Esc, ⌃Space) does `1.` get the number's members.
        guard !ConsoleCompletionResult.isInNumber(typed)
                || (isExplicit && ConsoleCompletionResult.integerBeforeDot(in: typed) != nil) else { return nil }
        var input = Self.completionInput(for: typed)
        var shown: (fetched: ConsoleCompletionResult, narrowed: ConsoleCompletionResult)?
        for _ in 0..<3 {
            // Fetch broadly (see `fetchInput(for:)`) and narrow locally, so the list can shrink
            // while typing and grow again while deleting (`hs.applicatio` back to `hs.app` brings
            // back `appinfo`) without closing and reopening the window.
            let fetched = await result(for: Self.fetchInput(for: input))
            guard let current = completionInputBeforeCursor() else { return nil }
            if let fetched, let narrowed = fetched.narrowed(to: current) {
                shown = (fetched, narrowed)
                input = current
                break
            }
            guard current != input else { return nil }
            input = current
        }
        guard let shown, let location = textView.cursorPositions.first?.range.location else { return nil }
        let result = shown.narrowed
        shownResult = shown.fetched
        shownInput = input
        prefetchBeforeDot(of: input)
        moveSuggestionWindowToEditorScreen()
        observeSuggestionWindowClose()
        let anchor = NSRange(location: stemRange(endingAt: location, in: textView.text).location, length: 0)
        return (CursorPosition(range: anchor), suggestions(for: result))
    }

    func completionOnCursorMove(textView: TextViewController, cursorPosition: CursorPosition) -> [CodeSuggestionEntry]? {
        // CodeEditSourceEditor keeps treating its window as open after it closed it without
        // resetting (after applying an item) or never showed it (a request that found nothing,
        // e.g. while typing the letters of `win`). Then the next "." only refreshes the hidden
        // list and nothing appears. Answering nil while the window is hidden makes it close
        // properly and, on a trigger character, request and show the list anew.
        guard isSuggestionWindowVisible else { return nil }
        // Typing while the window is open: narrow the shown result to the new stem.
        let input = Self.completionInput(for: text(before: cursorPosition.range.location, in: textView.text))
        // Into a number's digits (`1.` → `1.5`, or back to `1`): nothing to offer there.
        guard !ConsoleCompletionResult.isInNumber(input) else { return nil }
        if let narrowed = shownResult?.narrowed(to: input) {
            shownInput = input
            // Still the list that was asked for (`1.` → `1.t`), see `textAtLastRequest`.
            textAtLastRequest = textView.text
            return suggestions(for: narrowed)
        }
        // A different expression whose answer is already cached (deleting the dot of `hs.`, its
        // list was prefetched): switch to it in place, without closing the window.
        if let cached = cachedResult(for: input) {
            shownResult = cached.fetched
            shownInput = input
            prefetchBeforeDot(of: input)
            return suggestions(for: cached.narrowed)
        }
        // Can't narrow, so the window closes. While typing, CodeEditSourceEditor requests anew by
        // itself on letters and "."; asking here as well raced with it and could show an empty
        // "No Completions" window. So only after deleting (the dot, or a bare name getting shorter)
        // request the list for the current text; if that finds nothing, it stays closed.
        guard (input as NSString).length < (shownInput as NSString).length, Self.opensByItself(for: input) else {
            return nil
        }
        Task { @MainActor [weak self] in
            guard let self, let current = completionInputBeforeCursor(), current == input,
                  await result(for: Self.fetchInput(for: input))?.narrowed(to: input) != nil,
                  completionInputBeforeCursor() == input else { return }
            showSuggestions()
        }
        return nil
    }

    func completionWindowDidSelect(item: CodeSuggestionEntry) {
        guard let item = item as? ConsoleCodeSuggestion else { return }
        showDocs(for: item)
    }

    func completionWindowApplyCompletion(item: CodeSuggestionEntry, textView: TextViewController, cursorPosition: CursorPosition?) {
        guard let item = item as? ConsoleCodeSuggestion,
              cursorPosition != nil else { return }
        // Only a chosen member wraps `1.` as `(1).`; closing the list leaves the text as typed.
        wrapIntegerBeforeDot(in: textView)
        guard let location = textView.cursorPositions.first?.range.location else { return }
        insertReplacingName(item.completion, at: location, in: textView)
    }

    /// CodeEditSourceEditor reads its text binding only when it is created, so changes from the
    /// Console (clearing after Return, walking the history) have to be pushed into the editor.
    /// The cursor goes to the end, as in the other inputs.
    ///
    /// Replaced as a normal edit rather than with `setText`, which rebuilds the highlighter.
    /// A normal edit would let the suggestion window open (text ending in a letter), so the
    /// completion delegate is detached while replacing.
    func syncText(_ text: String) {
        guard let controller, controller.text != text else { return }
        isSyncingText = true
        let completionDelegate = controller.completionDelegate
        controller.completionDelegate = nil
        defer {
            controller.completionDelegate = completionDelegate
            isSyncingText = false
        }
        controller.textView.replaceCharacters(in: NSRange(location: 0, length: (controller.text as NSString).length), with: text)
        controller.setCursorPositions([CursorPosition(range: NSRange(location: (text as NSString).length, length: 0))])
        lastTextLength = (text as NSString).length
        lastText = text
        refreshHighlighting()
    }

    /// The highlighter only colors the range it last saw as visible, and recomputes that only when
    /// the text view's or scroll view's frame changes. A one-line Console often keeps its frame,
    /// so text put in at once (a history entry after Return, a paste) stayed uncolored until the
    /// next keystroke. Posting the frame notification once the new text is laid out fixes that.
    private func refreshHighlighting() {
        Task { @MainActor [weak textView = controller?.textView] in
            guard let textView else { return }
            NotificationCenter.default.post(name: NSView.frameDidChangeNotification, object: textView)
        }
    }

    /// Above an inserted example: why it has its own scope, and that what it starts can't be
    /// stopped through its variables afterwards.
    private static let exampleComment = """
        // own scope: its const/let stay inside,
        // so the example can run again
        // watchers, hotkeys and timers started here
        // keep running until you reload the config
        """

    /// The doc panel's insert button: puts a code example into the input, ready to run with
    /// Return. Wrapped in a block, so its `const`s and `let`s stay inside and it can run again
    /// (top-level ones can't be declared a second time). Closes the list and the docs.
    private func insertExample(_ code: String) {
        guard let controller else { return }
        let indented = code.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.isEmpty ? "" : "    " + $0 }
            .joined(separator: "\n")
        (suggestionWindow?.windowController as? SuggestionController)?.close()
        docPanel.hide()
        syncText(Self.exampleComment + "\n{\n" + indented + "\n}")
        _ = unsafe controller.view.window?.makeFirstResponder(controller.textView)
    }

    // MARK: TextViewCoordinator

    func prepareCoordinator(controller: TextViewController) {
        self.controller = controller
        lastTextLength = (controller.text as NSString).length
        lastText = controller.text
        installEventMonitor()
        // Fetch all globals ahead, so the first bare name doesn't wait for the engine.
        Task { @MainActor [weak self] in _ = await self?.result(for: "") }
    }

    /// CodeEditSourceEditor opens the list only when text is added. After deleting back into
    /// something completable (e.g. removing the spaces after `hs.application.front`), open it too.
    func textViewDidChangeText(controller: TextViewController) {
        let text = controller.text
        let length = (text as NSString).length
        defer {
            lastTextLength = length
            lastText = text
        }
        // Marks before the change keep their place (their text didn't move), so typing doesn't
        // make them blink; the others go until the next check draws them again.
        clearDiagnostics(from: Self.changeStart(from: lastText, to: text))
        checkDiagnostics()
        if length - lastTextLength > 1 {
            // Several characters at once: a paste.
            refreshHighlighting()
        }
        guard !isSyncingText, length < lastTextLength, length > 0, !isSuggestionWindowVisible else { return }
        // Deferred until the editor has moved the cursor for this edit.
        Task { @MainActor [weak self] in
            guard let self, let input = textBeforeCursor(), Self.opensByItself(for: input),
                  await result(for: Self.fetchInput(for: input))?.narrowed(to: input) != nil,
                  textBeforeCursor() == input else { return }
            showSuggestions()
        }
    }

    func destroy() {
        diagnosticsTask?.cancel()
        clearDiagnostics()
        removeEventMonitor()
        docPanel.hide()
    }

    // MARK: - Diagnostics

    /// Underlines errors in red, likely wrong argument types and uses of something deprecated in
    /// orange (those also struck through), and shows TypeScript's
    /// message above them on hover: names declared a second time (`const win` again, also
    /// against earlier Console lines — JavaScriptCore would reject the line on Return), mistyped
    /// members with a suggestion, wrong argument counts, calling a non-function. Runs shortly
    /// after the last change, not on every keystroke. CodeEditSourceEditor has no diagnostics
    /// display, so this draws its own marks (`DiagnosticMark`) and uses its own panel for the
    /// messages. Not the text view's emphasis manager: it lays a black copy of the text over
    /// every emphasis, an underline too, which showed as doubled black text.
    private func checkDiagnostics() {
        diagnosticsTask?.cancel()
        guard SettingsManager.shared.consoleShowsDiagnostics else { return }
        diagnosticsTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self, let controller else { return }
            let text = controller.text
            let issues = text.isEmpty ? [] : await TypeScriptCompletionEngine.shared.diagnostics(in: text)
            guard !Task.isCancelled, controller.text == text else { return }
            showDiagnostics(issues, in: controller)
        }
    }

    private func showDiagnostics(_ issues: [TypeScriptDiagnostic], in controller: TextViewController) {
        clearDiagnostics()
        let textView = controller.textView!
        let length = (controller.text as NSString).length
        // While the suggestion list offers to complete the name at the cursor, it is still being
        // typed: no error there yet (checked again when the list closes)
        let completingAt = suggestionWindow?.isVisible == true ? controller.cursorPositions.first?.range.location : nil
        for issue in issues {
            let range = NSRange(location: issue.location, length: issue.length)
            guard range.length > 0, NSMaxRange(range) <= length else { continue }
            if let completingAt, completingAt >= range.location, completingAt <= NSMaxRange(range) { continue }
            let rects = textView.layoutManager.rectsFor(range: range)
            guard let first = rects.first else { continue }
            let rect = rects.dropFirst().reduce(first) { $0.union($1) }
            let font = textView.textStorage?.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont ?? controller.font
            let lineHeight = textView.layoutManager.estimateLineHeight()
            // Where CodeEditTextView's own underline goes: the bottom of the line, less a quarter of the extra line spacing
            let bottomPadding = (lineHeight - lineHeight / textView.layoutManager.lineHeightMultiplier) / 4
            var marks: [NSView] = []
            for lineRect in rects {
                let mark = DiagnosticMark(frame: lineRect)
                mark.underlineColor = issue.isWarning ? .systemOrange : .systemRed
                mark.underlineY = lineRect.height - bottomPadding
                if issue.isDeprecated {
                    // Half the x-height above the baseline, which sits the descender above the underline
                    mark.strikethroughY = mark.underlineY + font.descender - font.xHeight / 2
                }
                textView.addSubview(mark)
                marks.append(mark)
            }
            nextDiagnosticID += 1
            let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeAlways], owner: diagnosticHover, userInfo: ["index": nextDiagnosticID])
            textView.addTrackingArea(area)
            diagnostics.append(ShownDiagnostic(
                id: nextDiagnosticID, range: range, rect: rect, marks: marks, area: area,
                content: .init(code: issue.code, message: issue.displayMessage, isWarning: issue.isWarning, isDeprecated: issue.isDeprecated)))
        }
    }

    /// Removes the diagnostics that reach `location` or beyond (all without one): their ranges
    /// belong to the previous text. Drawing past the end of the new text once made CodeEditTextView
    /// raise an exception.
    private func clearDiagnostics(from location: Int = 0) {
        hideDiagnosticMessage()
        guard let textView = controller?.textView else { return }
        for diagnostic in diagnostics where NSMaxRange(diagnostic.range) >= location {
            diagnostic.marks.forEach { $0.removeFromSuperview() }
            textView.removeTrackingArea(diagnostic.area)
        }
        diagnostics.removeAll { NSMaxRange($0.range) >= location }
    }

    /// Where `new` starts to differ from `old`, in UTF-16 units: the start of the change between them.
    static func changeStart(from old: String, to new: String) -> Int {
        var count = 0
        for (a, b) in zip(old.utf16, new.utf16) {
            guard a == b else { break }
            count += 1
        }
        return count
    }

    /// Shows the message of the error under the mouse after a short pause, like a tooltip.
    private func showDiagnosticMessage(at index: Int) {
        diagnosticHoverTask?.cancel()
        diagnosticHoverTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, let diagnostic = diagnostics.first(where: { $0.id == index }),
                  let textView = controller?.textView, let window = unsafe textView.window else { return }
            let anchor = window.convertToScreen(textView.convert(diagnostic.rect, to: nil))
            diagnosticPanel.show(diagnostic: diagnostic.content, above: anchor, parent: window)
        }
    }

    private func hideDiagnosticMessage() {
        diagnosticHoverTask?.cancel()
        diagnosticPanel.hide()
    }

    // MARK: - Keys

    private func installEventMonitor() {
        removeEventMonitor()
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Monitors fire on the main thread. Only Sendable values cross into the MainActor;
            // the non-Sendable NSEvent stays out here (same pattern as HSChooser).
            let keyCode = event.keyCode
            // Arrow keys carry .numericPad and .function; they don't count as modifiers here.
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.numericPad, .function])
            let handled = MainActor.assumeIsolated {
                self?.handleKeyDown(keyCode: keyCode, modifiers: modifiers) ?? false
            }
            return handled ? nil : event
        }
    }

    private func removeEventMonitor() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
        eventMonitor = nil
    }

    /// Returns `true` when the key was handled and must not reach the editor.
    private func handleKeyDown(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard let controller,
              let window = unsafe controller.view.window, window.isKeyWindow,
              window.firstResponder === controller.textView,
              !isSuggestionWindowVisible else { return false }

        switch keyCode {
        case 36 where modifiers.isEmpty:   // Return: evaluate (Shift-Return inserts a newline)
            onSubmit()
            return true
        case 48 where modifiers.isEmpty:   // Tab: complete
            completeOrShowSuggestions(in: controller)
            return true
        case 126 where modifiers.isEmpty && isCursorOnFirstLine(controller) && onHistoryUp():
            // The new text arrives through the binding, see syncText(_:).
            return true
        case 125 where modifiers.isEmpty && isCursorOnLastLine(controller) && onHistoryDown():
            return true
        case 123 where modifiers == .command || modifiers == [.command, .shift]:   // ⌘← / ⇧⌘←
            moveToLineBoundary(in: controller, forward: false, extending: modifiers.contains(.shift))
            return true
        case 124 where modifiers == .command || modifiers == [.command, .shift]:   // ⌘→ / ⇧⌘→
            moveToLineBoundary(in: controller, forward: true, extending: modifiers.contains(.shift))
            return true
        default:
            return false
        }
    }

    /// A member of a number chosen after the decimal point of an integer (`1.`, `1.to`): wraps
    /// the integer in parentheses (`(1).`) before it's inserted, since `1.toFixed()` is a syntax
    /// error but `(1).toFixed()` isn't.
    private func wrapIntegerBeforeDot(in controller: TextViewController) {
        guard let input = textBeforeCursor(), let integer = ConsoleCompletionResult.integerBeforeDot(in: input),
              let location = controller.cursorPositions.first?.range.location else { return }
        let stemLength = (ConsoleCompletionResult.stem(of: input) as NSString).length
        let integerLength = (integer as NSString).length
        let range = NSRange(location: location - stemLength - 1 - integerLength, length: integerLength)
        controller.textView.replaceCharacters(in: range, with: "(\(integer))")
        controller.setCursorPositions([CursorPosition(range: NSRange(location: location + 2, length: 0))])
    }

    /// Tab: a unique match is inserted directly, several open the suggestion window.
    private func completeOrShowSuggestions(in controller: TextViewController) {
        guard let input = completionInputBeforeCursor() else { return }
        // In a number's digits (`1.3`) there is nothing to complete.
        guard !ConsoleCompletionResult.isInNumber(input) else {
            NSSound.beep()
            return
        }
        Task { @MainActor [weak self, weak controller] in
            guard let self, let controller else { return }
            let result = await result(for: Self.fetchInput(for: input))?.narrowed(to: input)
            // The engine may take a moment; drop the result if the user kept typing.
            guard completionInputBeforeCursor() == input else { return }
            guard let result else {
                NSSound.beep()
                return
            }
            if result.isUnique {
                wrapIntegerBeforeDot(in: controller)
                guard let location = controller.cursorPositions.first?.range.location else { return }
                insertReplacingName(result.candidates[0].completion, at: location, in: controller)
            } else {
                // Asked for: the request that follows counts as such (see `textAtLastRequest`).
                textAtLastRequest = controller.text
                showSuggestions()
            }
        }
    }

    /// ⌘←/⌘→ done here, because CodeEditTextView gets them wrong at the end of a text without a
    /// trailing newline — where the Console cursor usually is: ⌘← doesn't move at all (no line
    /// fragment is found at the end offset), and ⌘→ stops one character short (it always
    /// subtracts a line ending). Lines are the text's own lines, split at "\n".
    private func moveToLineBoundary(in controller: TextViewController, forward: Bool, extending: Bool) {
        guard let selection = controller.cursorPositions.first?.range else { return }
        let s = controller.text as NSString
        let target: Int
        if forward {
            let from = min(NSMaxRange(selection), s.length)
            let newline = s.range(of: "\n", range: NSRange(location: from, length: s.length - from))
            target = newline.location == NSNotFound ? s.length : newline.location
        } else {
            let from = min(selection.location, s.length)
            let newline = s.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: from))
            target = newline.location == NSNotFound ? 0 : newline.location + 1
        }
        let range: NSRange
        if extending {
            range = forward
                ? NSRange(location: selection.location, length: target - selection.location)
                : NSRange(location: target, length: NSMaxRange(selection) - target)
        } else {
            range = NSRange(location: target, length: 0)
        }
        controller.setCursorPositions([CursorPosition(range: range)])
    }

    private func isCursorOnFirstLine(_ controller: TextViewController) -> Bool {
        let s = controller.text as NSString
        let cursor = min(controller.cursorPositions.first?.range.location ?? 0, s.length)
        return s.range(of: "\n", range: NSRange(location: 0, length: cursor)).location == NSNotFound
    }

    private func isCursorOnLastLine(_ controller: TextViewController) -> Bool {
        let s = controller.text as NSString
        let cursor = min(controller.cursorPositions.first.map { NSMaxRange($0.range) } ?? s.length, s.length)
        return s.range(of: "\n", range: NSRange(location: cursor, length: s.length - cursor)).location == NSNotFound
    }
}

/// Receives the mouse events of the tracking areas over underlined errors, whose `userInfo`
/// holds the error's index. Tracking areas don't retain their owner, so the bridge keeps it.
@_documentation(visibility: private)
private final class DiagnosticHoverTracker: NSResponder {
    var onEnter: (Int) -> Void = { _ in }
    var onExit: () -> Void = {}

    override func mouseEntered(with event: NSEvent) {
        if let index = event.trackingArea?.userInfo?["index"] as? Int {
            onEnter(index)
        }
    }

    override func mouseExited(with event: NSEvent) {
        onExit()
    }
}

/// A diagnostic as the editor shows it: its marks and hover area, and its message.
@_documentation(visibility: private)
private struct ShownDiagnostic {
    /// Names it in its hover area's `userInfo`.
    let id: Int
    let range: NSRange
    /// Over all its line fragments, for the message panel's position.
    let rect: NSRect
    let marks: [NSView]
    let area: NSTrackingArea
    let content: ConsoleCodeDocPanel.Diagnostic
}

/// The marks of a diagnostic over one line fragment: an underline in the diagnostic's color and,
/// for a deprecated use, a line through the text in the text color. Lets the mouse through to the
/// text and the hover area below it.
@_documentation(visibility: private)
private final class DiagnosticMark: NSView {
    var underlineColor: NSColor = .systemRed
    /// From the top of the line fragment.
    var underlineY: CGFloat = 0
    /// From the top of the line fragment; `nil` for no strikethrough.
    var strikethroughY: CGFloat?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        underlineColor.setFill()
        NSRect(x: 0, y: underlineY - 0.5, width: bounds.width, height: 1).fill()
        if let strikethroughY {
            NSColor.labelColor.setFill()
            NSRect(x: 0, y: strikethroughY - 0.5, width: bounds.width, height: 1).fill()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
