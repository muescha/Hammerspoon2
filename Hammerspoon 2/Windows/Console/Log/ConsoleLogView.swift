//
//  ConsoleLogView.swift
//  Hammerspoon 2
//

import SwiftUI
import AppKit

/// The Console's log: a read-only, selectable `NSTextView` that appends new entries instead of
/// laying out the whole log again.
///
/// A single SwiftUI `Text` (the earlier implementation) keeps selection across lines, but every
/// new entry made SwiftUI measure all of it again, also for the window's minimum size. With
/// 500 lines that blocked the main thread for up to a second per entry, which delayed log
/// messages and `hs2` evaluations, since both wait for the main actor. `NSTextView` keeps the
/// selection across lines and lays out only the text that changed.
struct ConsoleLogView: NSViewRepresentable {
    /// The entries to show, oldest first.
    var entries: [HammerspoonLogEntry]
    var format: ConsoleLogFormat

    /// Space around the text, the padding the earlier SwiftUI `Text` had.
    private static let textInset = NSSize(width: 8, height: 8)
    /// How far above the end still counts as scrolled to the bottom: the last line's height
    /// rounds, so the visible rect can end a point or two short of the text.
    fileprivate static let bottomTolerance: CGFloat = 2

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.isRichText = true
            textView.drawsBackground = false
            textView.textContainerInset = Self.textInset
            context.coordinator.textView = textView
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.show(entries, format: format, in: scrollView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        weak var textView: NSTextView?
        /// The sequence numbers of the entries shown, oldest first.
        private var shownSequences: [UInt64] = []
        /// The UTF-16 length of each shown line, without the newline between lines.
        private var lineLengths: [Int] = []
        private var shownFormat: ConsoleLogFormat?

        func show(_ entries: [HammerspoonLogEntry], format: ConsoleLogFormat, in scrollView: NSScrollView) {
            guard let textView, let storage = textView.textStorage else { return }
            let sequences = entries.map(\.sequence)
            guard sequences != shownSequences || format != shownFormat else { return }

            let wasAtBottom = scrollView.documentVisibleRect.maxY >= textView.bounds.maxY - ConsoleLogView.bottomTolerance
            storage.beginEditing()
            if format == shownFormat, let kept = keptCount(for: sequences) {
                // Entries were only added at the end and dropped at the start: update just those
                removeFirstLines(shownSequences.count - kept, from: storage)
                append(entries[kept...], format: format, to: storage)
            } else {
                // A different filter, search or font: show everything again
                storage.setAttributedString(NSAttributedString())
                shownSequences = []
                lineLengths = []
                append(entries[...], format: format, to: storage)
            }
            storage.endEditing()
            shownFormat = format

            if wasAtBottom {
                textView.scrollToEndOfDocument(nil)
            }
        }

        /// How many of `sequences` are already shown, at the end of the shown lines; `nil` if
        /// `sequences` isn't the shown lines with some dropped at the start and some added.
        private func keptCount(for sequences: [UInt64]) -> Int? {
            guard let last = shownSequences.last else { return 0 }
            let kept = sequences.firstIndex { $0 > last } ?? sequences.count
            let dropped = shownSequences.count - kept
            guard dropped >= 0, shownSequences[dropped...].elementsEqual(sequences[..<kept]) else {
                return nil
            }
            return kept
        }

        private func removeFirstLines(_ count: Int, from storage: NSTextStorage) {
            guard count > 0 else { return }
            if count == lineLengths.count {
                storage.setAttributedString(NSAttributedString())
            } else {
                // The lines plus the newline after each of them
                let length = lineLengths[..<count].reduce(0, +) + count
                storage.deleteCharacters(in: NSRange(location: 0, length: length))
            }
            shownSequences.removeFirst(count)
            lineLengths.removeFirst(count)
        }

        private func append(_ entries: ArraySlice<HammerspoonLogEntry>, format: ConsoleLogFormat, to storage: NSTextStorage) {
            for entry in entries {
                if storage.length > 0 {
                    storage.append(newline(format))
                }
                let line = format.attributedLine(entry)
                storage.append(line)
                shownSequences.append(entry.sequence)
                lineLengths.append(line.length)
            }
        }

        private func newline(_ format: ConsoleLogFormat) -> NSAttributedString {
            NSAttributedString(string: "\n", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: format.fontSize, weight: .regular),
            ])
        }
    }
}
