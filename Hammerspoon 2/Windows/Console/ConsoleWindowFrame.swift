//
//  ConsoleWindowFrame.swift
//  Hammerspoon 2
//

import AppKit

/// Remembers where the Console window was and puts it back there when it opens again.
///
/// The saved frame is used unchanged as long as its top-left corner — where the title bar
/// starts — is on one of the current screens; a window parked half off an edge stays there.
/// Only when that corner is no longer reachable (monitor unplugged, resolution changed, …)
/// is the window moved back onto a screen, keeping its size where it fits.
enum ConsoleWindowFrame {
    static let defaultsKey = "consoleWindowFrame"

    /// The title bar is grabbable when the point just inside the top-left corner lies on a screen.
    private static let cornerInset: CGFloat = 1

    static func save(_ window: NSWindow, defaults: UserDefaults = .standard) {
        defaults.set(NSStringFromRect(window.frame), forKey: defaultsKey)
    }

    /// Drops the saved frame, so the Console opens at its default place again.
    static func forget(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }

    static func restore(_ window: NSWindow, defaults: UserDefaults = .standard) {
        guard let string = defaults.string(forKey: defaultsKey) else { return }
        let saved = NSRectFromString(string)
        guard saved.width > 0, saved.height > 0 else { return }

        let screens = NSScreen.screens.map(\.visibleFrame)
        let fallback = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
        guard let frame = placement(for: saved, screens: screens, fallback: fallback) else { return }
        window.setFrame(frame, display: true)
    }

    /// Where a window saved at `saved` should open, given the screens' visible frames.
    /// `nil` when there is no screen to put it on.
    static func placement(for saved: NSRect, screens: [NSRect], fallback: NSRect?) -> NSRect? {
        if isTopLeftVisible(saved, screens: screens) {
            return saved
        }
        guard let fallback else { return nil }
        let size = NSSize(width: min(saved.width, fallback.width), height: min(saved.height, fallback.height))
        return NSRect(
            x: fallback.midX - size.width / 2,
            y: fallback.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    /// Whether the top-left corner of `frame` (AppKit coordinates: `minX`, `maxY`) lies on a screen.
    static func isTopLeftVisible(_ frame: NSRect, screens: [NSRect]) -> Bool {
        let corner = NSPoint(x: frame.minX + cornerInset, y: frame.maxY - cornerInset)
        return screens.contains { $0.contains(corner) }
    }
}
