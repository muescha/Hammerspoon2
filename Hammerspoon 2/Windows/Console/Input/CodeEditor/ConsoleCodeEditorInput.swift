//
//  ConsoleCodeEditorInput.swift
//  Hammerspoon 2
//

import SwiftUI
import AppKit
import CodeEditSourceEditor
import CodeEditLanguages

/// Console input backed by CodeEditSourceEditor: JavaScript syntax highlighting (Tree-sitter) and
/// a suggestion window with icons. Depends on the CodeEditSourceEditor package.
///
/// Keys:
/// - Tab: a unique match is inserted directly, otherwise the suggestion window opens
/// - Typing a `.` or a letter opens the window; Esc or ⌃Space toggles it
/// - Return: evaluate, Shift-Return: newline
/// - Up/Down on the first/last line: walk the eval history
@_documentation(visibility: private)
struct ConsoleCodeEditorInput: View {
    @Binding var text: String
    let completion: any ConsoleCompletionProviding
    var onSubmit: () -> Void
    var onHistoryUp: () -> Bool
    var onHistoryDown: () -> Bool

    @State private var editorState = SourceEditorState()
    @Environment(\.colorScheme) private var colorScheme
    /// Kept in state: the editor holds its completion delegate weakly.
    @State private var bridge: ConsoleCodeEditorBridge

    init(
        text: Binding<String>,
        completion: any ConsoleCompletionProviding,
        onSubmit: @escaping () -> Void,
        onHistoryUp: @escaping () -> Bool,
        onHistoryDown: @escaping () -> Bool
    ) {
        self._text = text
        self.completion = completion
        self.onSubmit = onSubmit
        self.onHistoryUp = onHistoryUp
        self.onHistoryDown = onHistoryDown
        // Only the first bridge is kept. Its callbacks still see the current Console state, since
        // ConsoleView's closures read through @State; a different engine gets a new view (see the factory).
        let bridge = ConsoleCodeEditorBridge(completion: completion)
        bridge.onSubmit = onSubmit
        bridge.onHistoryUp = onHistoryUp
        bridge.onHistoryDown = onHistoryDown
        self._bridge = State(initialValue: bridge)
    }

    var body: some View {
        SourceEditor(
            $text,
            language: .javascript,
            configuration: Self.configuration(for: colorScheme),
            state: $editorState,
            coordinators: [bridge],
            completionDelegate: bridge
        )
        .onChange(of: text) { _, newText in
            bridge.syncText(newText)
        }
    }

    private static func configuration(for colorScheme: ColorScheme) -> SourceEditorConfiguration {
        SourceEditorConfiguration(
            appearance: .init(
                theme: .console(for: colorScheme),
                useThemeBackground: false,
                // Settings → Console; read in `body`, so a change re-configures the editor.
                font: .monospacedSystemFont(ofSize: SettingsManager.shared.consoleFontSize, weight: .regular),
                wrapLines: true
            ),
            peripherals: .init(
                showGutter: false,
                showMinimap: false,
                showFoldingRibbon: false,
                codeSuggestionTriggerCharacters: ["."]
            )
        )
    }
}

private extension EditorTheme {
    /// System colors, so the editor follows light and dark mode like the rest of the Console.
    static func console(for colorScheme: ColorScheme) -> EditorTheme {
        EditorTheme(
            text: .init(color: .labelColor),
            insertionPoint: .labelColor,
            invisibles: .init(color: .tertiaryLabelColor),
            background: suggestionBackground(for: colorScheme),
            lineHighlight: .clear,
            selection: .selectedTextBackgroundColor,
            keywords: .init(color: .systemPink),
            commands: .init(color: .systemPurple),
            types: .init(color: .consoleType),
            attributes: .init(color: .systemBrown),
            variables: .init(color: .systemBlue),
            values: .init(color: .systemPurple),
            numbers: .init(color: .systemIndigo),
            strings: .init(color: .systemRed),
            characters: .init(color: .systemRed),
            comments: .init(color: .secondaryLabelColor)
        )
    }

    /// Not drawn behind the text (`useThemeBackground: false`), but CodeEditSourceEditor derives
    /// its suggestion window from it: the selected row is filled with exactly this color, and the
    /// window behind it is this color darkened by 5% (light) or this color again (dark).
    /// So it has to be visible in both modes, and it must be an RGB color — the library reads its
    /// components (brightnessComponent, redComponent), which throws for gray or dynamic colors.
    private static func suggestionBackground(for colorScheme: ColorScheme) -> NSColor {
        switch colorScheme {
        case .dark:
            // Window and selection both draw this, so the selected row ends up lighter.
            return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.12)
        default:
            // Light gray window, white selection.
            return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        }
    }
}
