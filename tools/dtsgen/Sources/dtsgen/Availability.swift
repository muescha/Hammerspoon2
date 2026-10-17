import SwiftSyntax

/// What the `@available` attributes of a declaration mean for the JavaScript API.
///
/// A deprecation is written the Swift way, `@available(*, deprecated, message: "…")`, and
/// becomes TypeScript's `@deprecated`. Every form of the attribute is read, so none is silently
/// ignored:
///
/// - `deprecated`, with any platform (`*`, `macOS`) and optionally `deprecated: 15.0`,
///   `message: "…"` and `renamed: "…"`: deprecated, with a reason built from those.
/// - `unavailable` and `obsoleted:` are refused: JSExport exports the protocol, not the class, so
///   JavaScript would still see the member and crash with an unrecognized selector when calling
///   it. Such a member has to be removed from the protocol instead.
/// - `introduced:`, `@available(macOS 14, *)` and `noasync` don't concern JavaScript.
/// - Anything else is refused, so a form dtsgen doesn't know can't be lost.
///
/// `- Deprecated:` or `@deprecated` in the `///` comment are refused too, pointing to the
/// attribute: the compiler checks the attribute, nobody checks a comment.
struct Availability {
    /// `nil` when not deprecated; an empty string when deprecated without a reason.
    var deprecation: String?
    /// Forms that can't be used on a bridged declaration, as messages.
    var problems: [String] = []

    /// Platform names `@available` accepts besides `*`.
    private static let platforms: Set<String> = [
        "macOS", "iOS", "tvOS", "watchOS", "visionOS", "macCatalyst", "swift",
        "macOSApplicationExtension", "iOSApplicationExtension", "tvOSApplicationExtension",
        "watchOSApplicationExtension", "visionOSApplicationExtension", "macCatalystApplicationExtension",
    ]

    init(attributes: AttributeListSyntax, doc: DocComment) {
        for element in attributes {
            guard let attribute = element.as(AttributeSyntax.self),
                  attribute.attributeName.trimmedDescription == "available" else { continue }
            guard case .availability(let arguments) = attribute.arguments, !attribute.hasError else {
                problems.append("unsupported @available form: \(attribute.trimmedDescription)")
                continue
            }
            read(arguments, attribute: attribute)
        }
        for line in doc.lines {
            let t = line.trimmed
            if t.hasPrefix("@deprecated") || t.matches(#"^-?\s*Deprecated\s*:"#) {
                problems.append("deprecation in the doc comment (\"\(t)\"): use @available(*, deprecated, message: \"…\") instead")
            }
        }
    }

    private mutating func read(_ arguments: AvailabilityArgumentListSyntax, attribute: AttributeSyntax) {
        var platform: String?
        var isDeprecated = false
        var version: String?
        var message: String?
        var renamed: String?
        for argument in arguments {
            switch argument.argument {
            case .token(let token):
                switch token.text {
                case "*":
                    break
                case "deprecated":
                    isDeprecated = true
                case "unavailable":
                    problems.append(Self.removalMessage(attribute))
                case "noasync":
                    break
                case let name where Self.platforms.contains(name):
                    platform = name
                default:
                    problems.append("unsupported @available argument \"\(token.text)\" in \(attribute.trimmedDescription)")
                }
            case .availabilityVersionRestriction(let restriction):
                // `@available(macOS 14, *)`: when it was introduced. A bare word the parser
                // takes for a platform (`@available(*, futureFlag)`) is no platform we know.
                let name = restriction.platform.text
                if Self.platforms.contains(name) {
                    platform = name
                } else {
                    problems.append("unsupported @available argument \"\(restriction.trimmedDescription)\" in \(attribute.trimmedDescription)")
                }
            case .availabilityLabeledArgument(let labeled):
                switch (labeled.label.text, labeled.value) {
                case ("deprecated", .version(let tuple)):
                    isDeprecated = true
                    version = tuple.trimmedDescription
                case ("message", .string(let literal)):
                    message = Self.text(of: literal)
                case ("renamed", .string(let literal)):
                    renamed = Self.text(of: literal)
                case ("obsoleted", _):
                    problems.append(Self.removalMessage(attribute))
                case ("introduced", _):
                    break
                default:
                    problems.append("unsupported @available argument \"\(labeled.trimmedDescription)\" in \(attribute.trimmedDescription)")
                }
            }
        }
        guard isDeprecated else { return }
        var reason: [String] = []
        if let message, !message.isEmpty { reason.append(message) }
        if let renamed, !renamed.isEmpty { reason.append("Use `\(renamed)` instead.") }
        if let version {
            reason.append(platform.map { "Deprecated since \($0) \(version)." } ?? "Deprecated since \(version).")
        }
        let text = reason.joined(separator: " ")
        // Two deprecating attributes (one per platform): keep both reasons.
        deprecation = [deprecation, text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func removalMessage(_ attribute: AttributeSyntax) -> String {
        "\(attribute.trimmedDescription) on a bridged declaration: remove it from the protocol instead; "
            + "JavaScript would still see it and crash when calling it"
    }

    /// The text of a string literal, with the common escapes resolved.
    private static func text(of literal: SimpleStringLiteralExprSyntax) -> String {
        let raw = literal.segments.map { $0.content.text }.joined()
        var result = ""
        var escaped = false
        for character in raw {
            if escaped {
                switch character {
                case "n": result.append("\n")
                case "t": result.append("\t")
                default: result.append(character)
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.append(character)
            }
        }
        return result
    }
}
