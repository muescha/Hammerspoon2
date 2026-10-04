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
    }

    /// Wide enough for the docs' code examples (about 70 columns) not to wrap.
    private static let width: CGFloat = 520
    private static let maxHeight: CGFloat = 320
    private static let padding: CGFloat = 10
    private static let gap: CGFloat = 6

    private var panel: NSPanel?
    private let background = NSVisualEffectView()
    private let scrollView = NSScrollView()
    private let textView = NSTextView()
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
        let size = setContent(Self.docText(signature: signature, documentation: documentation))
        // Takes the scroll wheel; clicks would go to a window that must not become key.
        panel?.ignoresMouseEvents = false
        let screen = (suggestionWindow.screen ?? parent.screen)?.visibleFrame ?? .infinite

        var origin: NSPoint
        switch placement {
        case .besideList:
            let list = suggestionWindow.frame
            origin = NSPoint(x: list.maxX + Self.gap, y: list.maxY - size.height)
            if origin.x + size.width > screen.maxX {
                origin.x = list.minX - Self.gap - size.width
            }
        case .aboveInput:
            origin = NSPoint(x: editorFrame.minX, y: editorFrame.maxY + Self.gap)
            if suggestionWindow.frame.minY >= editorFrame.maxY - 1 {
                // The list opened above the input (no room below): put the docs below instead.
                origin.y = editorFrame.minY - Self.gap - size.height
            }
        case .belowList, .off:
            hide()
            return
        }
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

    /// Puts `text` into the text view, scrolled to the top, and returns the panel size it needs.
    private func setContent(_ text: NSAttributedString) -> NSSize {
        if panel == nil { makePanel() }
        if let shownText, shownText.isEqual(to: text) { return shownSize }
        textView.textStorage?.setAttributedString(text)
        var textHeight: CGFloat = 0
        if let layoutManager = textView.layoutManager, let container = textView.textContainer {
            layoutManager.ensureLayout(for: container)
            textHeight = layoutManager.usedRect(for: container).height
        }
        textView.scroll(.zero)
        shownText = text
        shownSize = NSSize(width: Self.width, height: min(ceil(textHeight) + 2 * Self.padding, Self.maxHeight))
        return shownSize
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
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: Self.padding, height: Self.padding)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.minSize = .zero
        textView.maxSize = NSSize(width: Self.width, height: .greatestFiniteMagnitude)
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.frame = NSRect(x: 0, y: 0, width: Self.width, height: Self.maxHeight)

        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.frame = NSRect(x: 0, y: 0, width: Self.width, height: Self.maxHeight)
        background.addSubview(scrollView)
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

    /// A header with an icon, "Error"/"Warning" and the TypeScript code, then the message.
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
        text.append(NSAttributedString(string: diagnostic.isWarning ? "Warning" : "Error", attributes: [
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
