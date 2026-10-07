//
//  HammerspoonCodeSpan.swift
//  Hammerspoon 2
//

import Foundation

/// A syntax-colored range of a string, in UTF-16 offsets (as `NSRange`).
@_documentation(visibility: private)
nonisolated struct HammerspoonCodeSpan: Equatable, Hashable {
    let location: Int
    let length: Int
    let color: HammerspoonCodeColor

    /// `spans` as text for the IPC log push, `location,length,color;…`, so XPC needs no
    /// allowed-class setup for a collection.
    static func encode(_ spans: [HammerspoonCodeSpan]) -> String {
        spans.map { "\($0.location),\($0.length),\($0.color.rawValue)" }.joined(separator: ";")
    }

    /// The spans `encode(_:)` wrote; malformed parts are skipped.
    static func decode(_ text: String) -> [HammerspoonCodeSpan] {
        text.split(separator: ";").compactMap { part in
            let fields = part.split(separator: ",")
            guard fields.count == 3, let location = Int(fields[0]), let length = Int(fields[1]),
                  let color = HammerspoonCodeColor(rawValue: String(fields[2])) else { return nil }
            return HammerspoonCodeSpan(location: location, length: length, color: color)
        }
    }
}
