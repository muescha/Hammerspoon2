//
//  ConsoleCodeDocPanel.swift
//  Hammerspoon 2
//

import AppKit

/// A small floating window with the signature and docs of the selected suggestion, placed beside
/// the suggestion list or above the input — CodeEditSourceEditor's own preview can only sit
/// below the list. Also shows the message of an underlined error above it. Attached to the
/// Console window as a child, so it moves with it.
///
/// Plain AppKit (a text view with attributed text) rather than SwiftUI: the selection changes on
/// every keystroke while the list is open, and an `NSHostingView` measuring and rendering its
/// text each time made typing stall noticeably. Long docs (module descriptions with examples)
/// are limited to `maxHeight` and scroll under the mouse.
@_documentation(visibility: private)
final class ConsoleCodeDocPanel {
    /// An underlined error (see `ConsoleCodeEditorBridge.showDiagnostics`).
    struct Diagnostic {
        let code: Int
        let message: String
        let isWarning: Bool
        /// A use of something deprecated: "Deprecated" instead of "Warning".
        var isDeprecated = false
    }

    /// Wide enough for the docs' code examples (about 70 columns) not to wrap by default; the
    /// user can drag either side edge, and the width is remembered.
    private static let defaultWidth: CGFloat = 520
    private static let widthRange: ClosedRange<CGFloat> = 320...1200
    private static let widthKey = "consoleDocPanelWidth"
    private var width: CGFloat = {
        let stored = CGFloat(UserDefaults.standard.double(forKey: ConsoleCodeDocPanel.widthKey))
        let range = ConsoleCodeDocPanel.widthRange
        return stored > 0 ? min(max(stored, range.lowerBound), range.upperBound) : ConsoleCodeDocPanel.defaultWidth
    }()
    private static let maxHeight: CGFloat = 320
    private static let padding: CGFloat = 10
    private static let gap: CGFloat = 6

    /// The insert button of a code example: called with its source.
    var onInsert: (String) -> Void = { _ in }

    private var panel: NSPanel?
    private let background = NSVisualEffectView()
    private let scrollView = NSScrollView()
    private let textView = DocTextView()
    private var resizeHandles: [ResizeHandle] = []
    /// What the label shows and the panel size it needs, so an unchanged selection costs nothing.
    private var shownText: NSAttributedString?
    private var shownSize = NSSize.zero

    /// Shows the docs next to `suggestionWindow` (`besideList`) or next to `editorFrame`
    /// (`aboveInput`; below it instead when the list opened above the input). Frames are in
    /// screen coordinates.
    func show(
        signature: String?,
        documentation: String?,
        placement: ConsoleCodeEditorDocPlacement,
        suggestionWindow: NSWindow,
        editorFrame: NSRect,
        parent: NSWindow
    ) {
        let text = Self.docText(signature: signature, documentation: documentation)
        let screen = (suggestionWindow.screen ?? parent.screen)?.visibleFrame ?? .infinite

        var origin: NSPoint
        let size: NSSize
        switch placement {
        case .besideList:
            // Always right of the list: with too little room there the panel gets narrower
            // rather than moving left (where, clamped to the screen, it ended up over the list).
            // Only when even the narrowest panel doesn't fit does it go left of the list.
            let list = suggestionWindow.frame
            let roomRight = screen.maxX - (list.maxX + Self.gap)
            if roomRight >= Self.widthRange.lowerBound || roomRight >= list.minX - Self.gap - screen.minX {
                size = setContent(text, maxWidth: roomRight)
                origin = NSPoint(x: list.maxX + Self.gap, y: list.maxY - size.height)
            } else {
                size = setContent(text, maxWidth: list.minX - Self.gap - screen.minX)
                origin = NSPoint(x: list.minX - Self.gap - size.width, y: list.maxY - size.height)
            }
        case .aboveInput:
            size = setContent(text)
            origin = NSPoint(x: editorFrame.minX, y: editorFrame.maxY + Self.gap)
            if suggestionWindow.frame.minY >= editorFrame.maxY - 1 {
                // The list opened above the input (no room below): put the docs below instead.
                origin.y = editorFrame.minY - Self.gap - size.height
            }
        case .belowList, .off:
            hide()
            return
        }
        // Takes the scroll wheel; clicks would go to a window that must not become key.
        panel?.ignoresMouseEvents = false
        present(at: origin, size: size, screen: screen, level: suggestionWindow.level, parent: parent)
    }

    /// Shows an error's message like a tooltip, right above `anchor` (below it when there is no
    /// room), so it doesn't cover the line being typed. `anchor` is in screen coordinates.
    func show(diagnostic: Diagnostic, above anchor: NSRect, parent: NSWindow) {
        let size = setContent(Self.diagnosticText(diagnostic))
        // The message goes away as the mouse leaves the underline, so it never takes the mouse.
        panel?.ignoresMouseEvents = true
        let screen = parent.screen?.visibleFrame ?? .infinite
        var origin = NSPoint(x: anchor.minX, y: anchor.maxY + Self.gap)
        if origin.y + size.height > screen.maxY {
            origin.y = anchor.minY - Self.gap - size.height
        }
        present(at: origin, size: size, screen: screen, level: parent.level, parent: parent)
    }

    func hide() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    /// Puts `text` into the text view, scrolled to the top, and returns the panel size it needs:
    /// the chosen width, but no wider than `maxWidth` (and never below the narrowest width).
    private func setContent(_ text: NSAttributedString, maxWidth: CGFloat = .greatestFiniteMagnitude) -> NSSize {
        if panel == nil { makePanel() }
        let panelWidth = max(min(width, maxWidth), Self.widthRange.lowerBound)
        if let shownText, shownText.isEqual(to: text) {
            if shownSize.width != panelWidth { shownSize = measuredSize(width: panelWidth) }
            return shownSize
        }
        textView.textStorage?.setAttributedString(text)
        textView.resetCopied()
        textView.scroll(.zero)
        shownText = text
        shownSize = measuredSize(width: panelWidth)
        return shownSize
    }

    /// The panel size the text needs at `width`, at most `maxHeight` high.
    private func measuredSize(width: CGFloat) -> NSSize {
        textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
        var textHeight: CGFloat = 0
        if let layoutManager = textView.layoutManager, let container = textView.textContainer {
            layoutManager.ensureLayout(for: container)
            textHeight = layoutManager.usedRect(for: container).height
        }
        return NSSize(width: width, height: min(ceil(textHeight) + 2 * Self.padding, Self.maxHeight))
    }

    /// Dragging a side edge (`ResizeHandle`): the other edge and the top stay where they are.
    private func resize(by delta: CGFloat, leftEdge: Bool) {
        guard let panel else { return }
        let frame = panel.frame
        let newWidth = min(max(frame.width + (leftEdge ? -delta : delta), Self.widthRange.lowerBound), Self.widthRange.upperBound)
        guard newWidth != width else { return }
        width = newWidth
        shownSize = measuredSize(width: newWidth)
        let x = leftEdge ? frame.maxX - newWidth : frame.minX
        panel.setFrame(NSRect(x: x, y: frame.maxY - shownSize.height, width: newWidth, height: shownSize.height), display: true)
        scrollView.frame = background.bounds
        layoutResizeHandles()
    }

    private func layoutResizeHandles() {
        let bounds = background.bounds
        for handle in resizeHandles {
            let handleWidth = ResizeHandle.width
            handle.frame = NSRect(x: handle.leftEdge ? 0 : bounds.maxX - handleWidth, y: 0, width: handleWidth, height: bounds.height)
        }
    }

    private func finishResize() {
        UserDefaults.standard.set(Double(width), forKey: Self.widthKey)
    }

    private func present(at origin: NSPoint, size: NSSize, screen: NSRect, level: NSWindow.Level, parent: NSWindow) {
        guard let panel else { return }
        var origin = origin
        origin.x = min(max(origin.x, screen.minX), screen.maxX - size.width)
        origin.y = min(max(origin.y, screen.minY), screen.maxY - size.height)

        panel.setFrame(NSRect(origin: origin, size: size), display: false)
        // Set rather than autoresized: the scroll view was added while the panel had no size, so
        // autoresizing grew it by the whole first size and only its empty lower part showed.
        scrollView.frame = background.bounds
        layoutResizeHandles()
        textView.scroll(.zero)
        // A CGColor doesn't follow light and dark mode by itself.
        parent.effectiveAppearance.performAsCurrentDrawingAppearance {
            background.layer?.borderColor = NSColor.separatorColor.cgColor
        }
        panel.level = level
        if panel.parent == nil {
            parent.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    private func makePanel() {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = true
        panel.ignoresMouseEvents = true

        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 8
        background.layer?.masksToBounds = true
        background.layer?.borderWidth = 1
        background.autoresizingMask = [.width, .height]
        panel.contentView = background

        textView.isEditable = false
        textView.isSelectable = false
        textView.onInsert = { [weak self] code in self?.onInsert(code) }
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: Self.padding, height: Self.padding)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.minSize = .zero
        textView.maxSize = NSSize(width: Self.widthRange.upperBound, height: .greatestFiniteMagnitude)
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.frame = NSRect(x: 0, y: 0, width: width, height: Self.maxHeight)

        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.frame = NSRect(x: 0, y: 0, width: width, height: Self.maxHeight)
        background.addSubview(scrollView)
        for leftEdge in [true, false] {
            let handle = ResizeHandle(leftEdge: leftEdge)
            handle.onDrag = { [weak self] delta in self?.resize(by: delta, leftEdge: leftEdge) }
            handle.onEnd = { [weak self] in self?.finishResize() }
            background.addSubview(handle)
            resizeHandles.append(handle)
        }
        self.panel = panel
    }

    // MARK: - Text

    /// The Console's font size (Settings → Console).
    private static var fontSize: CGFloat { SettingsManager.shared.consoleFontSize }

    private static func paragraphBreak() -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = 6
        return NSAttributedString(string: "\n", attributes: [.paragraphStyle: style, .font: NSFont.systemFont(ofSize: fontSize)])
    }

    private static func docText(signature: String?, documentation: String?) -> NSAttributedString {
        let text = NSMutableAttributedString()
        if let signature {
            text.append(ConsoleSignatureHighlighter.highlighted(signature, fontSize: fontSize))
        }
        if let documentation {
            if text.length > 0 { text.append(paragraphBreak()) }
            text.append(ConsoleDocMarkdown.rendered(documentation, fontSize: fontSize))
        }
        return text
    }

    /// A header with an icon, "Error"/"Warning"/"Deprecated" and the TypeScript code, then the message.
    private static func diagnosticText(_ diagnostic: Diagnostic) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let color: NSColor = diagnostic.isWarning ? .systemOrange : .systemRed
        let symbol = diagnostic.isWarning ? "exclamationmark.triangle.fill" : "xmark.octagon.fill"
        let configuration = NSImage.SymbolConfiguration(pointSize: fontSize, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = NSRect(x: 0, y: -2, width: image.size.width, height: image.size.height)
            text.append(NSAttributedString(attachment: attachment))
            text.append(NSAttributedString(string: " "))
        }
        text.append(NSAttributedString(string: diagnostic.isDeprecated ? "Deprecated" : diagnostic.isWarning ? "Warning" : "Error", attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor.labelColor,
        ]))
        text.append(NSAttributedString(string: "  TS\(diagnostic.code)", attributes: [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        text.append(paragraphBreak())
        text.append(styledMessage(diagnostic.message))
        return text
    }

    /// TypeScript quotes types and names in its messages (`Argument of type 'number' is not
    /// assignable to parameter of type 'string[]'`); those parts are shown as code, in the
    /// signature's type color, without the quotes.
    static func styledMessage(_ message: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, part) in message.split(separator: "'", omittingEmptySubsequences: false).enumerated() {
            let isCode = index % 2 == 1
            result.append(NSAttributedString(string: String(part), attributes: [
                .font: isCode ? NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium) : NSFont.systemFont(ofSize: fontSize),
                .foregroundColor: isCode ? NSColor.consoleType : NSColor.labelColor,
            ]))
        }
        return result
    }
}

/// The doc panel's text view. Draws a box around each code block (`ConsoleDocMarkdown.codeBlockKey`)
/// with line numbers and, stacked at its top right, a copy button (reads "Copied ✓" for a few
/// seconds after a click) and a button that inserts the example into the Console.
/// Takes the click itself, on the first click: the panel never becomes the key window (the
/// Console must keep the keyboard).
@_documentation(visibility: private)
private final class DocTextView: NSTextView {
    var onInsert: (String) -> Void = { _ in }
    /// How long a button reads "Copied ✓".
    private static let copiedDuration: Duration = .seconds(5)
    /// Code blocks (by their start in the text) whose button reads "Copied ✓".
    private var copied: Set<Int> = []
    private var revertTasks: [Int: Task<Void, Never>] = [:]

    /// The button under the mouse, whose label shows next to it.
    private var hovered: (start: Int, button: Button)?
    private var trackingArea: NSTrackingArea?

    /// For new content: every button reads "Copy" again.
    func resetCopied() {
        revertTasks.values.forEach { $0.cancel() }
        revertTasks = [:]
        copied = []
        hovered = nil
    }

    // MARK: - Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    /// Not selectable, so no I-beam; near a side edge the resize handle's cursor, which the text
    /// view (covering the whole panel) would otherwise replace.
    override func resetCursorRects() {}

    override func cursorUpdate(with event: NSEvent) {
        updateCursor(for: event)
    }

    private func updateCursor(for event: NSEvent) {
        let x = event.locationInWindow.x
        let width = unsafe window?.frame.width ?? 0
        let nearEdge = x <= ResizeHandle.width + 1 || x >= width - ResizeHandle.width - 1
        (nearEdge ? NSCursor.resizeLeftRight : NSCursor.arrow).set()
    }

    override func mouseMoved(with event: NSEvent) {
        updateCursor(for: event)
        let point = convert(event.locationInWindow, from: nil)
        let hit = button(at: point)
        guard hit?.start != hovered?.start || hit?.button != hovered?.button else { return }
        hovered = hit
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        guard hovered != nil else { return }
        hovered = nil
        needsDisplay = true
    }

    private func button(at point: NSPoint) -> (start: Int, button: Button)? {
        for block in codeBlocks() {
            for button in [Button.copy, .insert] where buttonRect(button, for: block).insetBy(dx: -4, dy: -4).contains(point) {
                return (block.start, button)
            }
        }
        return nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let blocks = codeBlocks()
        for block in blocks {
            let box = NSBezierPath(roundedRect: block.box, xRadius: 6, yRadius: 6)
            Self.boxFill.setFill()
            box.fill()
            NSColor.separatorColor.setStroke()
            box.lineWidth = 1
            box.stroke()
        }
        super.draw(dirtyRect)
        for block in blocks {
            drawLineNumbers(for: block)
            drawButton(for: block)
        }
    }

    /// Lighter than the panel: nearly white in light mode, a light veil in dark mode.
    private static let boxFill = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.07)
            : NSColor.white.withAlphaComponent(0.75)
    }

    /// A number right-aligned in the gutter, at the first line fragment of each line.
    private func drawLineNumbers(for block: CodeBlock) {
        guard let layoutManager, let textStorage else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: block.info.numberFont, .foregroundColor: NSColor.tertiaryLabelColor]
        let text = textStorage.string as NSString
        let right = block.box.minX + ConsoleDocMarkdown.codeBlockPadding.width + block.info.gutterWidth - 8
        var number = 0
        text.enumerateSubstrings(in: block.range, options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            number += 1
            let glyph = layoutManager.glyphIndexForCharacter(at: range.location)
            let line = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            let label = String(number) as NSString
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: right - size.width, y: self.textContainerOrigin.y + line.midY - size.height / 2), withAttributes: attributes)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let hit = button(at: point), let block = codeBlocks().first(where: { $0.start == hit.start }) else { return }
        switch hit.button {
        case .insert: onInsert(block.info.code)
        case .copy: copy(block)
        }
    }

    private func copy(_ block: CodeBlock) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(block.info.code, forType: .string)
        copied.insert(block.start)
        revertTasks[block.start]?.cancel()
        revertTasks[block.start] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.copiedDuration)
            guard !Task.isCancelled, let self else { return }
            copied.remove(block.start)
            revertTasks[block.start] = nil
            needsDisplay = true
        }
        needsDisplay = true
    }

    // MARK: - Layout

    private struct CodeBlock {
        let start: Int
        let range: NSRange
        let info: ConsoleDocMarkdown.CodeBlock
        /// The box in view coordinates (flipped: minY is the top).
        let box: NSRect
    }

    private func codeBlocks() -> [CodeBlock] {
        guard let layoutManager, let textContainer, let textStorage, textStorage.length > 0 else { return [] }
        var blocks: [CodeBlock] = []
        let padding = ConsoleDocMarkdown.codeBlockPadding
        textStorage.enumerateAttribute(ConsoleDocMarkdown.codeBlockKey, in: NSRange(location: 0, length: textStorage.length)) { value, range, _ in
            guard let info = value as? ConsoleDocMarkdown.CodeBlock else { return }
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var lines = NSRect.null
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, usedRect, _, _, _ in
                lines = lines.union(usedRect)
            }
            guard !lines.isNull else { return }
            // Used rects leave out the paragraph spacing around the block, so they cover just the
            // code; the box adds the padding around them, within the spacing.
            let origin = textContainerOrigin
            let box = NSRect(
                x: origin.x + 0.5,
                y: origin.y + lines.minY - padding.height,
                width: textContainer.size.width - 1,
                height: max(lines.height + 2 * padding.height, buttonColumnHeight)
            )
            blocks.append(CodeBlock(start: range.location, range: range, info: info, box: box))
        }
        return blocks
    }

    // MARK: - Buttons

    /// Stacked at the box's top right: copy, then insert into the Console below it.
    private enum Button {
        case copy, insert

        var symbol: String { self == .copy ? "doc.on.doc" : "apple.terminal" }
        var label: String { self == .copy ? "Copy" : "Insert into the Console" }
    }

    private static let buttonInset: CGFloat = 6
    private static let buttonSpacing: CGFloat = 8

    private var buttonFont: NSFont {
        .systemFont(ofSize: max(SettingsManager.shared.consoleFontSize - 2, 9), weight: .medium)
    }

    private func buttonImage(_ name: String, color: NSColor) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: buttonFont.pointSize, weight: .medium)
            .applying(.init(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    private func symbolSize(_ button: Button) -> NSSize {
        buttonImage(button.symbol, color: .secondaryLabelColor)?.size ?? NSSize(width: 14, height: 14)
    }

    /// The width of the column both symbols are centred in.
    private var buttonColumnWidth: CGFloat { max(symbolSize(.copy).width, symbolSize(.insert).width) }

    /// How tall a box must be to hold both buttons.
    private var buttonColumnHeight: CGFloat {
        2 * Self.buttonInset + symbolSize(.copy).height + Self.buttonSpacing + symbolSize(.insert).height
    }

    /// "Copied" followed by a checkmark, after a click.
    private func copiedLabel() -> NSAttributedString {
        let label = NSMutableAttributedString(string: "Copied ", attributes: [.font: buttonFont, .foregroundColor: NSColor.systemGreen])
        if let image = buttonImage("checkmark", color: .systemGreen) {
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = NSRect(x: 0, y: -1, width: image.size.width, height: image.size.height)
            label.append(NSAttributedString(attachment: attachment))
        }
        return label
    }

    private func buttonRect(_ button: Button, for block: CodeBlock) -> NSRect {
        let columnCenter = block.box.maxX - Self.buttonInset - buttonColumnWidth / 2
        let copyTop = block.box.minY + Self.buttonInset
        switch button {
        case .copy:
            if copied.contains(block.start) {
                // Wider than the symbol: right-aligned to the column's right edge.
                let size = copiedLabel().size()
                return NSRect(x: block.box.maxX - Self.buttonInset - size.width, y: copyTop, width: size.width, height: size.height)
            }
            let size = symbolSize(.copy)
            return NSRect(x: columnCenter - size.width / 2, y: copyTop, width: size.width, height: size.height)
        case .insert:
            let size = symbolSize(.insert)
            let top = copyTop + symbolSize(.copy).height + Self.buttonSpacing
            return NSRect(x: columnCenter - size.width / 2, y: top, width: size.width, height: size.height)
        }
    }

    private func drawButton(for block: CodeBlock) {
        let copyRect = buttonRect(.copy, for: block)
        if copied.contains(block.start) {
            // Over the first line of code, so on the box's fill.
            Self.boxFill.setFill()
            NSBezierPath(roundedRect: copyRect.insetBy(dx: -4, dy: -2), xRadius: 4, yRadius: 4).fill()
            copiedLabel().draw(in: copyRect)
        } else {
            buttonImage(Button.copy.symbol, color: symbolColor(.copy, in: block))?.draw(in: copyRect)
        }
        buttonImage(Button.insert.symbol, color: symbolColor(.insert, in: block))?.draw(in: buttonRect(.insert, for: block))
        if let hovered, hovered.start == block.start, !(hovered.button == .copy && copied.contains(block.start)) {
            drawLabel(hovered.button.label, beside: buttonRect(hovered.button, for: block))
        }
    }

    private func symbolColor(_ button: Button, in block: CodeBlock) -> NSColor {
        hovered?.start == block.start && hovered?.button == button ? .labelColor : .secondaryLabelColor
    }

    /// What a button does, left of it, in the Console's font size (AppKit tool tips always use
    /// the system's small size).
    private func drawLabel(_ text: String, beside button: NSRect) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: SettingsManager.shared.consoleFontSize),
            .foregroundColor: NSColor.labelColor,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let padding = NSSize(width: 6, height: 2)
        let background = NSRect(
            x: button.minX - 8 - size.width - 2 * padding.width,
            y: button.midY - size.height / 2 - padding.height,
            width: size.width + 2 * padding.width,
            height: size.height + 2 * padding.height
        )
        let path = NSBezierPath(roundedRect: background, xRadius: 4, yRadius: 4)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.lineWidth = 1
        path.stroke()
        (text as NSString).draw(at: NSPoint(x: background.minX + padding.width, y: background.minY + padding.height), withAttributes: attributes)
    }
}

/// A thin strip on a side edge of the doc panel for changing its width by dragging. The panel
/// is borderless and never becomes the key window, so it has no resizable frame of its own.
@_documentation(visibility: private)
private final class ResizeHandle: NSView {
    static let width: CGFloat = 5

    let leftEdge: Bool
    /// The horizontal mouse movement since the last call, in points.
    var onDrag: (CGFloat) -> Void = { _ in }
    var onEnd: () -> Void = {}
    private var lastX: CGFloat = 0

    init(leftEdge: Bool) {
        self.leftEdge = leftEdge
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    // The Console below is the key window: its cursor rects (the editor's I-beam) took over as
    // soon as the mouse stopped, so the resize cursor seemed to vanish. They're off while the
    // mouse is on the handle.
    override func cursorUpdate(with event: NSEvent) { NSCursor.resizeLeftRight.set() }

    override func mouseEntered(with event: NSEvent) {
        unsafe window?.parent?.disableCursorRects()
        NSCursor.resizeLeftRight.set()
    }

    override func mouseExited(with event: NSEvent) {
        guard !isDragging else { return }
        restoreCursorRects()
    }

    private var isDragging = false

    private func restoreCursorRects() {
        unsafe window?.parent?.enableCursorRects()
        unsafe window?.parent?.resetCursorRects()
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        // Screen coordinates: the panel moves while the left edge is dragged.
        lastX = NSEvent.mouseLocation.x
        isDragging = true
    }

    override func mouseDragged(with event: NSEvent) {
        NSCursor.resizeLeftRight.set()
        let x = NSEvent.mouseLocation.x
        onDrag(x - lastX)
        lastX = x
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        onEnd()
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if !inside { restoreCursorRects() }
    }
}
