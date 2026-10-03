//
//  ConsoleCompletionProviding.swift
//  Hammerspoon 2
//

import Foundation

/// The interface between the Console's input fields and its completion engines.
///
/// Every engine (in its own folder under `Completion/`) conforms to this, and every input
/// (under `Input/`) only talks to it — so any input works with any engine. Where this layer
/// should live long-term is still open; see the "Generic interface" section of the
/// console-autocomplete proposal.
protocol ConsoleCompletionProviding: AnyObject {
    /// Completes the expression at the end of `input` (the text before the cursor).
    /// Returns `nil` when there is nothing to complete.
    func complete(input: String) -> ConsoleCompletionResult?
}
