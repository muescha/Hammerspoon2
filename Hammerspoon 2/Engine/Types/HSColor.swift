//
//  HSColor.swift
//  Hammerspoon 2
//
//  Created by Claude Code on 12/02/2026.
//

import Foundation
import JavaScriptCore
import SwiftUI
import Observation

// ---------------------------------------------------------------
// MARK: - Bridge Class (JavaScript Interface)
// ---------------------------------------------------------------

/// Bridge type for working with colors in JavaScript
@objc protocol HSColorAPI: HSTypeAPI, JSExport {
    /// Create a color from RGB values
    /// - Parameters:
    ///   - r: Red component (0.0-1.0)
    ///   - g: Green component (0.0-1.0)
    ///   - b: Blue component (0.0-1.0)
    ///   - a: Alpha component (0.0-1.0)
    /// - Returns: An HSColor object
    @objc static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> HSColor

    /// Create a color from a hex string
    /// - Parameter hex: Hex string (e.g. "#FF0000" or "FF0000")
    /// - Returns: An HSColor object
    @objc static func hex(_ hex: String) -> HSColor

    /// Create a color from its name, e.g. one read from a configuration file. Each name has a
    /// method of its own as well: `HSColor.named("red")` is `HSColor.red()`. Upper and lower case
    /// don't matter.
    /// - Parameter name: {"black" | "white" | "gray" | "red" | "orange" | "yellow" | "green" | "mint" | "teal" | "cyan" | "blue" | "indigo" | "purple" | "pink" | "brown" | "clear" | "primary" | "secondary" | "accentColor" | "grey"} The color's name. An unknown name logs an error and gives black.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.named("orange")
    /// ```
    @objc static func named(_ name: String) -> HSColor

    /// Black, as SwiftUI's `Color.black`.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.black()
    /// ```
    @objc static func black() -> HSColor

    /// White, as SwiftUI's `Color.white`.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.white()
    /// ```
    @objc static func white() -> HSColor

    /// Gray, as SwiftUI's `Color.gray`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.gray()
    /// ```
    @objc static func gray() -> HSColor

    /// Red, as SwiftUI's `Color.red`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.red()
    /// ```
    @objc static func red() -> HSColor

    /// Orange, as SwiftUI's `Color.orange`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.orange()
    /// ```
    @objc static func orange() -> HSColor

    /// Yellow, as SwiftUI's `Color.yellow`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.yellow()
    /// ```
    @objc static func yellow() -> HSColor

    /// Green, as SwiftUI's `Color.green`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.green()
    /// ```
    @objc static func green() -> HSColor

    /// Mint, as SwiftUI's `Color.mint`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.mint()
    /// ```
    @objc static func mint() -> HSColor

    /// Teal, as SwiftUI's `Color.teal`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.teal()
    /// ```
    @objc static func teal() -> HSColor

    /// Cyan, as SwiftUI's `Color.cyan`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.cyan()
    /// ```
    @objc static func cyan() -> HSColor

    /// Blue, as SwiftUI's `Color.blue`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.blue()
    /// ```
    @objc static func blue() -> HSColor

    /// Indigo, as SwiftUI's `Color.indigo`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.indigo()
    /// ```
    @objc static func indigo() -> HSColor

    /// Purple, as SwiftUI's `Color.purple`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.purple()
    /// ```
    @objc static func purple() -> HSColor

    /// Pink, as SwiftUI's `Color.pink`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.pink()
    /// ```
    @objc static func pink() -> HSColor

    /// Brown, as SwiftUI's `Color.brown`. It adapts to light and dark mode.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.brown()
    /// ```
    @objc static func brown() -> HSColor

    /// A fully transparent color, as SwiftUI's `Color.clear`.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.clear()
    /// ```
    @objc static func clear() -> HSColor

    /// The color for primary content such as text: dark in light mode, light in dark mode, as SwiftUI's `Color.primary`.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.primary()
    /// ```
    @objc static func primary() -> HSColor

    /// The color for secondary content: a dimmer variant of `primary()`, as SwiftUI's `Color.secondary`.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.secondary()
    /// ```
    @objc static func secondary() -> HSColor

    /// The accent color the user chose in System Settings, as SwiftUI's `Color.accentColor`.
    /// - Returns: An HSColor object
    /// - Example:
    /// ```js
    /// const color = HSColor.accentColor()
    /// ```
    @objc static func accentColor() -> HSColor

    /// Update this color's value.
    ///
    /// If this color is bound to a UI element, the canvas re-renders automatically.
    /// - Parameter value: {string | HSColor} A hex color string (e.g. "#FF0000") or another HSColor object
    /// - Example:
    /// ```js
    /// const reactive = HSColor.hex("#4A90E2")
    /// reactive.set("#E24A4A")
    /// reactive.set(HSColor.named("red"))
    /// ```
    @objc func set(_ value: JSValue)
}

@Observable
@objc class HSColor: NSObject, HSColorAPI {
    @objc var typeName = "HSColor"

    @objc func toString() -> String {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
        let r = Int(ns.redComponent * 255)
        let g = Int(ns.greenComponent * 255)
        let b = Int(ns.blueComponent * 255)
        return unsafe "<\(typeName): #\(String(format: "%02X%02X%02X", r, g, b))>"
    }

    @objc func toJSON() -> JSValue? {
        // r, g, b, a in 0…1 like HSColor.rgb(r, g, b, a); hex as in toString()
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
        let hex = unsafe String(format: "#%02X%02X%02X", Int(ns.redComponent * 255), Int(ns.greenComponent * 255),
                                Int(ns.blueComponent * 255))
        return hammerspoonJSON(["hex": hex, "r": Double(ns.redComponent), "g": Double(ns.greenComponent),
                                "b": Double(ns.blueComponent), "a": Double(ns.alphaComponent)])
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    var color: Color

    init(color: Color) {
        self.color = color
        super.init()
    }

    // MARK: - Factory Methods

    @objc static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1.0) -> HSColor {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a).toBridge()
    }

    @objc static func hex(_ hex: String) -> HSColor {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacing("#", with: "")

        var rgb: UInt64 = 0

        guard unsafe Scanner(string: hexSanitized).scanHexInt64(&rgb) else {
            AKError("hs.ui: Invalid hex color: \(hex), using black")
            return Color.black.toBridge()
        }

        let length = hexSanitized.count
        let r, g, b, a: Double

        if length == 6 {
            r = Double((rgb & 0xFF0000) >> 16) / 255.0
            g = Double((rgb & 0x00FF00) >> 8) / 255.0
            b = Double(rgb & 0x0000FF) / 255.0
            a = 1.0
        } else if length == 8 {
            r = Double((rgb & 0xFF000000) >> 24) / 255.0
            g = Double((rgb & 0x00FF0000) >> 16) / 255.0
            b = Double((rgb & 0x0000FF00) >> 8) / 255.0
            a = Double(rgb & 0x000000FF) / 255.0
        } else {
            AKError("hs.ui: Invalid hex color length: \(hex), using black")
            return Color.black.toBridge()
        }

        return Color(.sRGB, red: r, green: g, blue: b, opacity: a).toBridge()
    }

    /// The named colors: SwiftUI's own, by lowercased name. Each also has a method (`HSColor.red()`).
    private static let namedColors: [String: Color] = [
        "black": .black,
        "white": .white,
        "gray": .gray,
        "red": .red,
        "orange": .orange,
        "yellow": .yellow,
        "green": .green,
        "mint": .mint,
        "teal": .teal,
        "cyan": .cyan,
        "blue": .blue,
        "indigo": .indigo,
        "purple": .purple,
        "pink": .pink,
        "brown": .brown,
        "clear": .clear,
        "primary": .primary,
        "secondary": .secondary,
        "accentcolor": .accentColor,
        "grey": .gray,
    ]

    @objc static func named(_ name: String) -> HSColor {
        guard let color = namedColors[name.lowercased()] else {
            AKError("hs.ui: Unknown color name: \(name), using black")
            return Color.black.toBridge()
        }
        return color.toBridge()
    }

    @objc static func black() -> HSColor { Color.black.toBridge() }
    @objc static func white() -> HSColor { Color.white.toBridge() }
    @objc static func gray() -> HSColor { Color.gray.toBridge() }
    @objc static func red() -> HSColor { Color.red.toBridge() }
    @objc static func orange() -> HSColor { Color.orange.toBridge() }
    @objc static func yellow() -> HSColor { Color.yellow.toBridge() }
    @objc static func green() -> HSColor { Color.green.toBridge() }
    @objc static func mint() -> HSColor { Color.mint.toBridge() }
    @objc static func teal() -> HSColor { Color.teal.toBridge() }
    @objc static func cyan() -> HSColor { Color.cyan.toBridge() }
    @objc static func blue() -> HSColor { Color.blue.toBridge() }
    @objc static func indigo() -> HSColor { Color.indigo.toBridge() }
    @objc static func purple() -> HSColor { Color.purple.toBridge() }
    @objc static func pink() -> HSColor { Color.pink.toBridge() }
    @objc static func brown() -> HSColor { Color.brown.toBridge() }
    @objc static func clear() -> HSColor { Color.clear.toBridge() }
    @objc static func primary() -> HSColor { Color.primary.toBridge() }
    @objc static func secondary() -> HSColor { Color.secondary.toBridge() }
    @objc static func accentColor() -> HSColor { Color.accentColor.toBridge() }

    // MARK: - Reactive Mutation

    @objc func set(_ value: JSValue) {
        if let newColor = HSColor.fromJSValue(value) {
            color = newColor.color
        }
    }

    // MARK: - Helper Methods

    /// Create an HSColor from a JSValue (supports hex strings or HSColor objects)
    static func fromJSValue(_ value: JSValue) -> HSColor? {
        if value.isString, let hexString = value.toString() {
            return HSColor.hex(hexString)
        } else if let color = value.toObjectOf(HSColor.self) as? HSColor {
            return color
        }
        return nil
    }
}

// ---------------------------------------------------------------
// MARK: - JSConvertible Extension (Bridge Layer)
// ---------------------------------------------------------------

extension Color: JSConvertible {
    typealias BridgeType = HSColor

    init(from bridge: HSColor) {
        self = bridge.color
    }

    func toBridge() -> HSColor {
        HSColor(color: self)
    }
}

// ---------------------------------------------------------------
// MARK: - JSValue Convenience Extension
// ---------------------------------------------------------------

extension JSValue {
    /// Convert a JSValue to a SwiftUI Color
    /// Supports:
    /// - HSColor objects
    /// - Hex strings (e.g. "#FF0000" or "FF0000")
    func toColor() -> Color? {
        if let bridge = HSColor.fromJSValue(self) {
            return Color(from: bridge)
        }
        return nil
    }
}
