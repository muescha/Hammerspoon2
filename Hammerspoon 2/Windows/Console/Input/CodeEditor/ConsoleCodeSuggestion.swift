//
//  ConsoleCodeSuggestion.swift
//  Hammerspoon 2
//

import SwiftUI
import CodeEditSourceEditor

/// One completion candidate as shown in CodeEditSourceEditor's suggestion window.
@_documentation(visibility: private)
struct ConsoleCodeSuggestion: CodeSuggestionEntry {
    /// What gets inserted in place of the typed stem.
    let completion: String
    /// Shown, syntax-highlighted, in the preview below the list.
    let signature: String?
    /// Shown below the signature in the preview.
    let documentation: String?

    var label: String { completion }
    var detail: String? { nil }
    var pathComponents: [String]? { nil }
    var targetPosition: CursorPosition? { nil }
    var sourcePreview: String? { signature }
    var deprecated: Bool { false }

    var image: Image {
        if completion.hasSuffix(".") {
            return Image(systemName: "shippingbox")   // module
        } else if completion.contains("(") {
            return Image(systemName: "function")      // method
        } else {
            return Image(systemName: "circle.fill")   // property
        }
    }

    var imageColor: Color { .secondary }
}
