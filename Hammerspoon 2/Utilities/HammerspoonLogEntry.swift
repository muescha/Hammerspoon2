//
//  HammerspoonLogEntry.swift
//  Hammerspoon 2
//

import Foundation

@_documentation(visibility: private)
struct HammerspoonLogEntry: Identifiable, Equatable, Hashable {
    let id = UUID()
    let date = Date()
    /// Monotonically increasing, assigned by `HammerspoonLog.log(_:_:)`: identifies an entry
    /// and its position in the log (`Date()` resolution can tie under bursty logging).
    let sequence: UInt64
    let logType: HammerspoonLogType
    let msg: String
    /// The `hs2` connection whose input or result this is, so `hs.ipc` doesn't send the
    /// connection its own lines back. `nil` for everything else.
    var origin: ObjectIdentifier? = nil
    /// The result of code evaluated in the Console or in `hs2` (a JavaScript value), as opposed
    /// to `console.log()` output on the same level; results are syntax-highlighted.
    var isResult = false
    /// Who typed an Input line: the name of an `hs2` session, `nil` for the Console.
    var source: String? = nil
    /// Syntax colors in `msg`, for Input lines and results; found once, when logged.
    var highlights: [HammerspoonCodeSpan] = []
    /// Whether an interactive `hs2` session gets this line back although it's its own; `false`
    /// for its background evaluations (completion), which would interrupt the typing.
    var echoesToOrigin = true

    var levelString: String {
        get {
            return self.logType.displayName
        }
    }
}
