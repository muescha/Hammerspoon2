//
//  ConsoleCompletionViewController.swift
//  Hammerspoon 2
//

import AppKit
import STTextView

/// Completion popup for `ConsoleSTTextInput`.
///
/// STTextView's default row fills the selection with `NSColor.highlightColor` (white in light mode)
/// and marks the row as emphasized, so the label turns white too — white on white. This controller
/// swaps in a row view with a light gray, non-emphasized selection, so the label keeps `labelColor`.
@_documentation(visibility: private)
final class ConsoleCompletionViewController: STCompletionViewController {
    override func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ConsoleCompletionRowView()
    }
}

private final class ConsoleCompletionRowView: NSTableRowView {
    /// Light gray in light mode, a lifted gray in dark mode.
    private static let selectionColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.35, alpha: 1)
            : NSColor(white: 0.85, alpha: 1)
    }

    /// Non-emphasized rows keep their normal text color instead of switching to white.
    override var isEmphasized: Bool {
        get { false }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected else { return }
        Self.selectionColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
    }
}
