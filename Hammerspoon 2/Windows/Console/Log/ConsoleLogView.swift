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
///
/// At the top it reports so (`onAtTopChange`), and pulling down past the top with the trackpad's
/// rubber band asks for older entries (`onPullToLoad`); they are inserted above without moving
/// what is on screen.
struct ConsoleLogView: NSViewRepresentable {
    /// The entries to show, oldest first.
    var entries: [HammerspoonLogEntry]
    var format: ConsoleLogFormat
    /// Called when the view starts or stops showing the start of the log.
    var onAtTopChange: (Bool) -> Void
    /// Called when the view is pulled down past its top, to show older entries.
    var onPullToLoad: () -> Void
    /// Changing it scrolls to the newest entries.
    var scrollToEndRequest: Int
    /// Called when the view starts or stops showing the end of the log.
    var onAtEndChange: (Bool) -> Void

    /// Space around the text, the padding the earlier SwiftUI `Text` had.
    private static let textInset = NSSize(width: 8, height: 8)
    /// How far above the end still counts as scrolled to the bottom: the last line's height
    /// rounds, so the visible rect can end a point or two short of the text.
    fileprivate static let bottomTolerance: CGFloat = 2
    /// How far past the top the rubber band has to be pulled to load older entries.
    fileprivate static let pullDistance: CGFloat = 40

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1: its layout manager reports the exact height of inserted text, which keeps
        // the scroll position when older entries are inserted above.
        let textView = NSTextView(usingTextLayoutManager: false)
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.drawsBackground = false
        textView.textContainerInset = Self.textInset
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        // AppKit declares the container `unowned(unsafe)`; the text view keeps it alive
        unsafe textView.textContainer?.widthTracksTextView = true

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = textView

        context.coordinator.textView = textView
        context.coordinator.observeScrolling(of: scrollView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.onAtTopChange = onAtTopChange
        context.coordinator.onPullToLoad = onPullToLoad
        context.coordinator.onAtEndChange = onAtEndChange
        context.coordinator.show(entries, format: format, in: scrollView)
        context.coordinator.scrollToEnd(request: scrollToEndRequest)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        weak var textView: NSTextView?
        var onAtTopChange: (Bool) -> Void = { _ in }
        var onPullToLoad: () -> Void = {}
        /// What `onAtTopChange` was last told.
        private var isAtTop = false
        /// Set while the rubber band is pulled past `pullDistance`, so one pull loads once.
        private var isPulled = false
        var onAtEndChange: (Bool) -> Void = { _ in }
        /// What `onAtEndChange` was last told.
        private var isAtEnd = true
        /// The last `scrollToEndRequest` handled.
        private var scrollToEndRequest = 0
        /// The sequence numbers of the entries shown, oldest first.
        private var shownSequences: [UInt64] = []
        /// The UTF-16 length of each shown line, without the newline between lines.
        private var lineLengths: [Int] = []
        private var shownFormat: ConsoleLogFormat?
        private var scrollObserver: NSObjectProtocol?

        isolated deinit {
            if let scrollObserver {
                NotificationCenter.default.removeObserver(scrollObserver)
            }
        }

        func observeScrolling(of scrollView: NSScrollView) {
            scrollView.contentView.postsBoundsChangedNotifications = true
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main
            ) { [weak self, weak scrollView] _ in
                MainActor.assumeIsolated {
                    guard let self, let scrollView else { return }
                    self.scrolled(scrollView)
                }
            }
        }

        private func scrolled(_ scrollView: NSScrollView) {
            reportAtEnd(scrollView)
            let top = scrollView.contentView.bounds.minY
            report(atTop: !shownSequences.isEmpty && top <= 0)
            // The rubber band moves the bounds above the document's start
            if top < -ConsoleLogView.pullDistance, !isPulled {
                isPulled = true
                // Not while SwiftUI might be updating the view
                DispatchQueue.main.async { [onPullToLoad] in onPullToLoad() }
            } else if top >= 0 {
                isPulled = false
            }
        }

        private func report(atTop: Bool) {
            guard atTop != isAtTop else { return }
            isAtTop = atTop
            DispatchQueue.main.async { [onAtTopChange] in onAtTopChange(atTop) }
        }

        func show(_ entries: [HammerspoonLogEntry], format: ConsoleLogFormat, in scrollView: NSScrollView) {
            guard let textView, let storage = unsafe textView.textStorage else { return }
            let sequences = entries.map(\.sequence)
            guard sequences != shownSequences || format != shownFormat else { return }

            let isFirstShow = shownFormat == nil
            let wasAtBottom = isShowingEnd(scrollView)
            var insertedAbove: CGFloat = 0
            storage.beginEditing()
            if format == shownFormat, let kept = keptCount(for: sequences) {
                // Entries were only added at the end and dropped at the start: update just those
                removeFirstLines(shownSequences.count - kept, from: storage)
                append(entries[kept...], format: format, to: storage)
            } else if format == shownFormat, let older = olderCount(for: sequences) {
                // Older entries were asked for: insert them above, then any new ones below
                storage.endEditing()
                insertedAbove = prepend(entries[..<older], format: format, to: storage, of: textView)
                storage.beginEditing()
                append(entries[shownSequences.count...], format: format, to: storage)
            } else {
                // A different filter, search or font: show everything again
                storage.setAttributedString(NSAttributedString())
                shownSequences = []
                lineLengths = []
                append(entries[...], format: format, to: storage)
            }
            storage.endEditing()
            shownFormat = format

            if isFirstShow {
                // The Console opens at the newest entries. Its window and the text's layout only
                // settle after this first update, so scrolling now wouldn't reach the end.
                DispatchQueue.main.async { [weak textView] in textView?.scrollToEndOfDocument(nil) }
            } else if insertedAbove > 0 {
                // Keep what was on screen where it was
                let origin = scrollView.contentView.bounds.origin
                scrollView.contentView.scroll(to: NSPoint(x: origin.x, y: origin.y + insertedAbove))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            } else if wasAtBottom {
                textView.scrollToEndOfDocument(nil)
            }
            // New lines below move the end out of view if the view wasn't there
            reportAtEnd(scrollView)
        }

        /// Scrolls to the newest entries if `request` is new.
        func scrollToEnd(request: Int) {
            guard request != scrollToEndRequest else { return }
            scrollToEndRequest = request
            textView?.scrollToEndOfDocument(nil)
        }

        private func isShowingEnd(_ scrollView: NSScrollView) -> Bool {
            guard let textView else { return true }
            return scrollView.documentVisibleRect.maxY >= textView.bounds.maxY - ConsoleLogView.bottomTolerance
        }

        private func reportAtEnd(_ scrollView: NSScrollView) {
            let atEnd = isShowingEnd(scrollView)
            guard atEnd != isAtEnd else { return }
            isAtEnd = atEnd
            // Not while SwiftUI might be updating the view
            DispatchQueue.main.async { [onAtEndChange] in onAtEndChange(atEnd) }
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

        /// How many entries of `sequences` come before the shown lines; `nil` unless `sequences`
        /// is older entries, then all the shown lines, then possibly new ones.
        private func olderCount(for sequences: [UInt64]) -> Int? {
            guard let first = shownSequences.first, let start = sequences.firstIndex(of: first),
                  start > 0, sequences.count >= start + shownSequences.count,
                  sequences[start..<(start + shownSequences.count)].elementsEqual(shownSequences) else {
                return nil
            }
            return start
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

        /// Inserts `entries` above the shown lines; returns the height they take.
        private func prepend(_ entries: ArraySlice<HammerspoonLogEntry>, format: ConsoleLogFormat,
                             to storage: NSTextStorage, of textView: NSTextView) -> CGFloat {
            guard let layoutManager = unsafe textView.layoutManager, let container = unsafe textView.textContainer else { return 0 }
            layoutManager.ensureLayout(for: container)
            let heightBefore = layoutManager.usedRect(for: container).height

            let block = NSMutableAttributedString()
            var lengths: [Int] = []
            for entry in entries {
                let line = format.attributedLine(entry)
                block.append(line)
                block.append(newline(format))
                lengths.append(line.length)
            }
            storage.insert(block, at: 0)
            shownSequences.insert(contentsOf: entries.map(\.sequence), at: 0)
            lineLengths.insert(contentsOf: lengths, at: 0)

            layoutManager.ensureLayout(for: container)
            return layoutManager.usedRect(for: container).height - heightBefore
        }

        private func newline(_ format: ConsoleLogFormat) -> NSAttributedString {
            NSAttributedString(string: "\n", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: format.fontSize, weight: .regular),
            ])
        }
    }
}
