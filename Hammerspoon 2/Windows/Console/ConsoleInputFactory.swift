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

/// Size and border for AppKit-backed inputs, which don't bring the TextField's own chrome.
private struct ConsoleEditorFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(minHeight: 22, maxHeight: 120)
            .padding(4)
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.separator)
            }
            .padding()
    }
}
