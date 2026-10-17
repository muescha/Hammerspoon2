//
//  ConsoleCodeSuggestion.swift
//  Hammerspoon 2
//

import SwiftUI
import AppKit
import CodeEditSourceEditor

/// One completion candidate as shown in CodeEditSourceEditor's suggestion window.
@_documentation(visibility: private)
struct ConsoleCodeSuggestion: CodeSuggestionEntry {
    /// What gets inserted in place of the typed stem.
    let completion: String
    /// The declaration and doc comment, shown in CodeEditSourceEditor's preview below the list
    /// only when `showsPreview` is set; otherwise `ConsoleCodeDocPanel` shows them.
    let signature: String?
    let docComment: String?
    let showsPreview: Bool
    let kind: ConsoleCompletionKind
    /// Shown after the name when set.
    let type: String?
    /// Drawn greyed with a warning sign by CodeEditSourceEditor.
    let isDeprecated: Bool

    var label: String { completion }
    var detail: String? { type }
    var documentation: String? { showsPreview ? docComment : nil }
    var pathComponents: [String]? { nil }
    var targetPosition: CursorPosition? { nil }
    var sourcePreview: String? { showsPreview ? signature : nil }
    var deprecated: Bool { isDeprecated }
    /// Deprecated names struck through, in the list's (dimmed) label color.
    var attributedLabel: AttributedString? {
        guard isDeprecated else { return nil }
        var label = AttributedString(completion)
        label.strikethroughStyle = .single
        return label
    }

    /// The letters and colors of the TypeDoc docs' kind icons (docs/typedoc-theme), so the
    /// Console and the docs look alike: just the colored letter (ƒ(x) for functions), no circle.
    ///
    /// Drawn as non-template images: CodeEditSourceEditor draws icons with
    /// `.foregroundStyle(.white, imageColor)`, which turns every symbol layer it can recolor white
    /// — a plain letter or ƒ(x) symbol would come out white and invisible. A non-template image
    /// keeps its own color.
    /// Grey for something deprecated: CodeEditSourceEditor's own grey for it can't recolor them.
    var image: Image {
        (isDeprecated ? Self.deprecatedIcons : Self.icons)[kind] ?? Image(systemName: "questionmark")
    }

    private static let kinds: [ConsoleCompletionKind] = [.function, .property, .variable, .module, .classType, .interface, .enumType, .keyword]
    private static let icons = makeIcons { color(of: $0) }
    private static let deprecatedIcons = makeIcons { _ in .secondaryLabelColor }

    private static func makeIcons(color: (ConsoleCompletionKind) -> NSColor) -> [ConsoleCompletionKind: Image] {
        var icons: [ConsoleCompletionKind: Image] = [:]
        for kind in kinds {
            icons[kind] = kind == .function ? functionIcon(color: color(kind)) : letterIcon(letter(of: kind), color: color(kind))
        }
        return icons
    }

    private static func letter(of kind: ConsoleCompletionKind) -> String {
        switch kind {
        case .function: return "ƒ"
        case .property: return "P"
        case .variable: return "V"
        case .module: return "N"
        case .classType: return "C"
        case .interface: return "I"
        case .enumType: return "E"
        case .keyword: return "JS"
        }
    }

    /// The TypeDoc theme's light-mode colors (--light-color-ts-*).
    private static func color(of kind: ConsoleCompletionKind) -> NSColor {
        func rgb(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        switch kind {
        case .function: return rgb(0x572BE7)
        case .property: return rgb(0x9F5F30)
        case .variable: return rgb(0x4760EC)
        case .module: return rgb(0xB111C9)
        case .classType: return rgb(0x1F70C2)
        case .interface: return rgb(0x108024)
        case .enumType: return rgb(0x7E6F15)
        case .keyword: return rgb(0x056BD6)
        }
    }

    /// Box shared by all icons, so names line up whatever the icon.
    private static let iconSize = NSSize(width: 22, height: 16)

    private static func letterIcon(_ letter: String, color: NSColor) -> Image {
        let text = NSAttributedString(string: letter, attributes: [
            // Two letters (JS for keywords) a little smaller, so they fit the same box.
            .font: NSFont.systemFont(ofSize: letter.count > 1 ? 10 : 13, weight: .bold),
            .foregroundColor: color,
        ])
        let image = NSImage(size: iconSize, flipped: false) { rect in
            let size = text.size()
            text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            return true
        }
        image.isTemplate = false
        return Image(nsImage: image)
    }

    private static func functionIcon(color: NSColor) -> Image {
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            .applying(.init(paletteColors: [color]))
        guard let symbol = NSImage(systemSymbolName: "function", accessibilityDescription: "function")?
            .withSymbolConfiguration(configuration) else { return letterIcon("ƒ", color: color) }
        let image = NSImage(size: iconSize, flipped: false) { rect in
            let size = symbol.size
            symbol.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
            return true
        }
        image.isTemplate = false
        return Image(nsImage: image)
    }

    /// Required by `CodeSuggestionEntry`; the icons carry their own color (see `image`).
    var imageColor: Color { Color(nsColor: Self.color(of: kind)) }
}
