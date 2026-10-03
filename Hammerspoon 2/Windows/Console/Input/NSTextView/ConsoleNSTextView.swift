//
//  ConsoleNSTextView.swift
//  Hammerspoon 2
//

import AppKit

/// NSTextView that lets the Console decide which range a completion replaces, and changes how the
/// built-in completion list reacts to typing.
///
/// AppKit's default: browsing the list previews the highlighted entry in the text, and any key
/// press accepts it. Here, the text keeps what the user typed while browsing, a key press goes
/// into the text instead of accepting (so the owner can reopen the list filtered by the new
/// prefix), and only Return, Tab or a click accept an entry.
@_documentation(visibility: private)
final class ConsoleNSTextView: NSTextView {
    /// The range the built-in completion replaces; `nil` falls back to AppKit's word range.
    var completionRange: () -> NSRange? = { nil }
    /// Called once a completion is accepted, with the range it now occupies.
    var onCompletionAccepted: (NSRange) -> Void = { _ in }
    /// Called when the user typed while the list was open; the keystroke is applied right after.
    var onTypedDuringCompletion: () -> Void = {}

    override var rangeForUserCompletion: NSRange {
        completionRange() ?? super.rangeForUserCompletion
    }

    override func insertCompletion(_ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool) {
        // Browsing the list: no preview, so the typed prefix stays intact for filtering.
        guard flag else { return }
        switch movement {
        case NSTextMovement.cancel.rawValue:
            // Nothing was previewed, so there is nothing to restore.
            return
        case NSTextMovement.other.rawValue where !isMouseEvent(NSApp.currentEvent):
            // A key press closed the list: keep the keystroke instead of the highlighted entry.
            onTypedDuringCompletion()
            return
        default:
            // Return, Tab or a click.
            super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: true)
            onCompletionAccepted(NSRange(location: charRange.location, length: (word as NSString).length))
        }
    }

    private func isMouseEvent(_ event: NSEvent?) -> Bool {
        switch event?.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp:
            return true
        default:
            return false
        }
    }

    var isCursorOnFirstLine: Bool {
        let s = string as NSString
        let cursor = min(selectedRange().location, s.length)
        return s.range(of: "\n", range: NSRange(location: 0, length: cursor)).location == NSNotFound
    }

    var isCursorOnLastLine: Bool {
        let s = string as NSString
        let cursor = min(NSMaxRange(selectedRange()), s.length)
        return s.range(of: "\n", range: NSRange(location: cursor, length: s.length - cursor)).location == NSNotFound
    }
}
