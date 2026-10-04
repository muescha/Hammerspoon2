//
//  ConsoleInputFactory.swift
//  Hammerspoon 2
//

import SwiftUI

/// Builds the Console's input field from the settings: picks the completion engine for
/// `ConsoleCompletionSource` and the input view for `ConsoleInputKind`, and wires them together.
///
/// `ConsoleView` only calls `makeInput`; inputs live in `Input/<Kind>/`, engines in `Completion/<Engine>/`.
@_documentation(visibility: private)
enum ConsoleInputFactory {
    static func makeCompletionProvider(for source: ConsoleCompletionSource) -> any ConsoleCompletionProviding {
        switch source {
        case .api:
            return APICompletionEngine.shared
        case .apiReflection:
            return APIReflectionCompletionEngine.shared
        case .typeScript:
            return TypeScriptCompletionEngine.shared
        case .typeScriptReflection:
            return TypeScriptReflectionCompletionEngine.shared
        }
    }

    @ViewBuilder
    static func makeInput(
        kind: ConsoleInputKind,
        source: ConsoleCompletionSource,
        text: Binding<String>,
        onSubmit: @escaping () -> Void,
        onHistoryUp: @escaping () -> Bool,
        onHistoryDown: @escaping () -> Bool
    ) -> some View {
        let completion = makeCompletionProvider(for: source)
        switch kind {
        case .textField:
            ConsoleTextFieldInput(
                text: text,
                completion: completion,
                onSubmit: onSubmit,
                onHistoryUp: onHistoryUp,
                onHistoryDown: onHistoryDown
            )
        case .nsTextView:
            ConsoleNSTextViewInput(
                text: text,
                completion: completion,
                onSubmit: onSubmit,
                onHistoryUp: onHistoryUp,
                onHistoryDown: onHistoryDown
            )
            .modifier(ConsoleEditorFrame())
        case .codeEditor:
            ConsoleCodeEditorInput(
                text: text,
                completion: completion,
                onSubmit: onSubmit,
                onHistoryUp: onHistoryUp,
                onHistoryDown: onHistoryDown
            )
            // The editor keeps its engine from the first build, so a different engine needs a new view.
            .id(source)
            .modifier(ConsoleEditorFrame())
        case .stTextView:
            ConsoleSTTextInput(
                text: text,
                completion: completion,
                onSubmit: onSubmit,
                onHistoryUp: onHistoryUp,
                onHistoryDown: onHistoryDown
            )
            .modifier(ConsoleEditorFrame())
        }
    }
}

/// Size and border for AppKit-backed inputs, which don't bring the TextField's own chrome. The
/// height is set by dragging the divider above the input (`ConsoleInputDivider`).
private struct ConsoleEditorFrame: ViewModifier {
    @AppStorage(ConsoleInputDivider.heightKey) private var height = ConsoleInputDivider.defaultHeight

    func body(content: Content) -> some View {
        content
            .frame(height: max(height, ConsoleInputDivider.minimumHeight))
            .consoleFrame()
            .padding([.horizontal, .bottom])
    }
}

extension View {
    /// The fine rounded border of the Console's log and input.
    func consoleFrame() -> some View {
        padding(4)
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.separator)
            }
    }
}

/// The handle between the Console's log and its input: dragging it changes the input's height,
/// which is remembered.
@_documentation(visibility: private)
struct ConsoleInputDivider: View {
    static let heightKey = "consoleInputHeight"
    static let defaultHeight = 60.0
    static let maximumHeight = 600.0

    /// One line of the Console font, roughly as the editors lay it out.
    static var lineHeight: Double { ceil(SettingsManager.shared.consoleFontSize * 1.25) }
    /// One and a half lines, so a second line shows as cut off rather than hidden.
    static var minimumHeight: Double { lineHeight * 1.5 }
    /// Three lines of the log stay visible.
    static var minimumLogHeight: Double { lineHeight * 3 + 16 }

    @AppStorage(heightKey) private var height = defaultHeight
    @State private var heightAtDragStart: Double?

    var body: some View {
        Color.clear
            .frame(height: 10)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            // Not NSCursor.push() on hover: the window resets the cursor as soon as the mouse
            // stops, so the handle seemed to vanish.
            .pointerStyle(.rowResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        // The pointer leaves the thin handle while dragging; keep the cursor.
                        if heightAtDragStart == nil { NSCursor.resizeUpDown.push() }
                        NSCursor.resizeUpDown.set()
                        let start = heightAtDragStart ?? height
                        heightAtDragStart = start
                        // Dragging up makes the input taller.
                        height = min(max(start - drag.translation.height, Self.minimumHeight), Self.maximumHeight)
                    }
                    .onEnded { _ in
                        heightAtDragStart = nil
                        NSCursor.pop()
                    }
            )
    }
}
