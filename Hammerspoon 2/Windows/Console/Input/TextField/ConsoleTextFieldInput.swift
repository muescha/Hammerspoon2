//
//  ConsoleTextFieldInput.swift
//  Hammerspoon 2
//

import SwiftUI
import AppKit

/// Console input backed by a plain SwiftUI `TextField`. No dependencies.
///
/// Keys:
/// - Tab: a unique match is inserted; several fill to their longest common prefix and are
///   printed to the log, further Tab presses cycle through them
/// - Return: evaluate
/// - Up/Down: walk the eval history
@_documentation(visibility: private)
struct ConsoleTextFieldInput: View {
    @Binding var text: String
    let completion: any ConsoleCompletionProviding
    var onSubmit: () -> Void
    var onHistoryUp: () -> Bool
    var onHistoryDown: () -> Bool

    /// Non-nil while a completion session is active (user keeps pressing Tab).
    @State private var activeCompletion: ConsoleCompletionResult? = nil
    @State private var completionCycleIndex: Int = 0
    @State private var textSelection: TextSelection? = nil

    var body: some View {
        TextField(">", text: $text, selection: $textSelection, prompt: Text("Javascript: >"), axis: .vertical)
            .font(.system(size: SettingsManager.shared.consoleFontSize))
            .padding()
            .onKeyPress(keys: [.upArrow], phases: .up, action: { _ in
                activeCompletion = nil
                return walkHistory(onHistoryUp)
            })
            .onKeyPress(keys: [.downArrow], phases: .up, action: { _ in
                activeCompletion = nil
                return walkHistory(onHistoryDown)
            })
            .onKeyPress(keys: [.tab], phases: .down, action: { _ in
                return handleTab()
            })
            .onChange(of: text) { _, newValue in
                // Any edit that isn't a completion or the LCP fill cancels the cycling session.
                if let active = activeCompletion {
                    let isCandidate = active.candidates.contains(where: {
                        active.replacement(for: $0) == newValue
                    })
                    let isLCP = newValue == active.base + active.longestCommonPrefix
                    if !isCandidate && !isLCP {
                        activeCompletion = nil
                    }
                }
            }
            .onSubmit {
                activeCompletion = nil
                onSubmit()
            }
    }

    /// Runs a history step and, if it changed the text, puts the cursor at the end.
    /// The system's default up-arrow action (move cursor to start) fires before this
    /// handler runs, so the cursor has to be placed explicitly.
    private func walkHistory(_ step: () -> Bool) -> KeyPress.Result {
        guard step() else { return .ignored }
        textSelection = text.isEmpty ? nil : TextSelection(range: text.endIndex..<text.endIndex)
        return .handled
    }

    /// Selects the first parameter of a call inserted at `completionOffset` (UTF-16), or moves
    /// the cursor to the end when there is none.
    private func selectFirstParam(completionOffset: Int) {
        let range = ConsoleCompletionResult.firstParameterRange(in: text as NSString, from: completionOffset)
        guard range.length > 0, let selection = Range(range, in: text) else {
            textSelection = nil
            return
        }
        textSelection = TextSelection(range: selection)
    }

    private func handleTab() -> KeyPress.Result {
        if let active = activeCompletion {
            // Subsequent Tab presses cycle through the candidate list.
            completionCycleIndex = (completionCycleIndex + 1) % active.candidates.count
            text = active.replacement(for: active.candidates[completionCycleIndex])
            selectFirstParam(completionOffset: (active.base as NSString).length)
            return .handled
        }

        let input = text
        Task { await complete(input) }
        return .handled
    }

    /// Asks the engine, which may take a moment, and applies the result only if the text is
    /// still what was completed.
    private func complete(_ input: String) async {
        let result = await completion.complete(input: input)
        guard text == input else { return }
        guard let result else {
            NSSound.beep()
            return
        }

        if result.isUnique {
            text = result.replacement(for: result.candidates[0])
            selectFirstParam(completionOffset: (result.base as NSString).length)
            // No cycling state needed for a unique match.
            return
        }

        // Multiple candidates: fill to the longest common prefix and print all options.
        text = result.base + result.longestCommonPrefix
        textSelection = nil   // move cursor to end

        AKAutocomplete(result.displayString)

        // Enter cycling state so the next Tab cycles through candidates.
        activeCompletion = result
        completionCycleIndex = -1
    }
}
