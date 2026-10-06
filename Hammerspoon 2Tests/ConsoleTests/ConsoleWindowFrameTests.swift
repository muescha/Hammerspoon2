//
//  ConsoleWindowFrameTests.swift
//  Hammerspoon 2Tests
//

import AppKit
import Testing
@testable import Hammerspoon_2

struct ConsoleWindowFrameTests {
    // Main screen at the origin, a second one to its left (AppKit coordinates).
    let main = NSRect(x: 0, y: 0, width: 1728, height: 1084)
    let left = NSRect(x: -1440, y: 0, width: 1440, height: 900)

    @Test func keepsFrameOnScreen() {
        let saved = NSRect(x: 100, y: 100, width: 800, height: 600)
        #expect(ConsoleWindowFrame.placement(for: saved, screens: [main], fallback: main) == saved)
    }

    @Test func keepsFrameHangingOffTheRightAndBottomEdges() {
        let saved = NSRect(x: 1500, y: -300, width: 800, height: 600)
        #expect(ConsoleWindowFrame.placement(for: saved, screens: [main], fallback: main) == saved)
    }

    @Test func keepsFrameOnASecondScreen() {
        let saved = NSRect(x: -1000, y: 100, width: 800, height: 600)
        #expect(ConsoleWindowFrame.placement(for: saved, screens: [main, left], fallback: main) == saved)
    }

    @Test func movesFrameWhoseScreenIsGone() {
        let saved = NSRect(x: -1000, y: 100, width: 800, height: 600)
        let placed = ConsoleWindowFrame.placement(for: saved, screens: [main], fallback: main)
        #expect(placed == NSRect(x: 464, y: 242, width: 800, height: 600))
    }

    @Test func movesFrameWhoseTitleBarIsAboveTheScreen() {
        let saved = NSRect(x: 100, y: 600, width: 800, height: 600)
        let placed = ConsoleWindowFrame.placement(for: saved, screens: [main], fallback: main)
        #expect(placed?.size == saved.size)
        #expect(placed.map { main.contains($0) } == true)
    }

    @Test func shrinksFrameLargerThanTheFallbackScreen() {
        let saved = NSRect(x: 3000, y: 0, width: 2560, height: 1400)
        #expect(ConsoleWindowFrame.placement(for: saved, screens: [main], fallback: main) == main)
    }

    @Test func leavesWindowAloneWithoutScreens() {
        let saved = NSRect(x: 100, y: 100, width: 800, height: 600)
        #expect(ConsoleWindowFrame.placement(for: saved, screens: [], fallback: nil) == nil)
    }
}
