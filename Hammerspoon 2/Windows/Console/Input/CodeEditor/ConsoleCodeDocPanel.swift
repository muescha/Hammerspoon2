//
//  ConsoleCodeDocPanel.swift
//  Hammerspoon 2
//

import SwiftUI
import AppKit

/// A small floating window with the signature and docs of the selected suggestion, placed beside
/// the suggestion list or above the input — CodeEditSourceEditor's own preview can only sit
/// below the list. Attached to the Console window as a child, so it moves with it.
@_documentation(visibility: private)
final class ConsoleCodeDocPanel {
    private static let width = ConsoleCodeDocView.width
    private static let gap: CGFloat = 6

    private var panel: NSPanel?
    private var hostingView: NSHostingView<ConsoleCodeDocView>?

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
        let content = ConsoleCodeDocView(signature: signature, documentation: documentation)
        let panel = self.panel ?? makePanel()
        if let hostingView {
            hostingView.rootView = content
        } else {
            let hostingView = NSHostingView(rootView: content)
            panel.contentView = hostingView
            self.hostingView = hostingView
        }
        guard let hostingView else { return }
        let size = NSSize(width: Self.width, height: hostingView.fittingSize.height)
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
        origin.x = min(max(origin.x, screen.minX), screen.maxX - size.width)
        origin.y = min(max(origin.y, screen.minY), screen.maxY - size.height)

        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.level = suggestionWindow.level
        if panel.parent == nil {
            parent.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    func hide() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = true
        panel.ignoresMouseEvents = true
        self.panel = panel
        return panel
    }
}

/// The contents of `ConsoleCodeDocPanel`.
@_documentation(visibility: private)
struct ConsoleCodeDocView: View {
    /// Fixed, so `fittingSize` measures the wrapped text's height.
    static let width: CGFloat = 380

    let signature: String?
    let documentation: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let signature {
                Text(signature)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(Color(nsColor: .systemPurple))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let documentation {
                Text(documentation)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(width: Self.width, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
    }
}
