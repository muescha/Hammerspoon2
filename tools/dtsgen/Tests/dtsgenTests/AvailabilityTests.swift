import Foundation
import SwiftParser
import SwiftSyntax
import Testing
@testable import dtsgen

/// `@available` on bridged declarations: deprecations become `@deprecated`, forms that would
/// break JavaScript or that dtsgen doesn't know are refused (see `Availability`).
struct AvailabilityTests {
    /// The availability of the first member of a protocol whose member carries `attributes`
    /// and the doc comment `doc`.
    private func availability(_ attributes: String, doc: String = "/// Does something.") -> Availability {
        let source = """
        @objc protocol HSFooModuleAPI: JSExport {
            \(doc)
            \(attributes)
            @objc func getJSON(_ url: String) -> String
        }
        """
        let tree = Parser.parse(source: source)
        let proto = tree.statements.first!.item.as(ProtocolDeclSyntax.self)!
        let function = proto.memberBlock.members.first!.decl.as(FunctionDeclSyntax.self)!
        return Availability(attributes: function.attributes, doc: DocComment(lines: doc.split(separator: "\n").map {
            DocComment.stripMarker(String($0))
        }))
    }

    @Test("deprecations, with the reason TypeScript's @deprecated gets", arguments: [
        ("@available(*, deprecated)", ""),
        (#"@available(*, deprecated, message: "Use hs.http.get(url).json() instead.")"#, "Use hs.http.get(url).json() instead."),
        (#"@available(*, deprecated, renamed: "fetchJSON")"#, "Use `fetchJSON` instead."),
        (#"@available(*, deprecated, renamed: "fetchJSON", message: "It returns a Promise.")"#, "It returns a Promise. Use `fetchJSON` instead."),
        (#"@available(macOS, deprecated: 15.0, message: "Old.")"#, "Old. Deprecated since macOS 15.0."),
        ("@available(*, deprecated: 2.0)", "Deprecated since 2.0."),
        (#"@available(*, deprecated, message: "Say \"no\".")"#, #"Say "no"."#),
    ])
    func deprecation(attribute: String, reason: String) {
        let result = availability(attribute)
        #expect(result.deprecation == reason)
        #expect(result.problems.isEmpty)
    }

    @Test("forms that don't concern JavaScript", arguments: [
        "",
        "@available(macOS 14, *)",
        "@available(macOS, introduced: 14.0)",
        "@available(*, noasync)",
        "@discardableResult",
    ])
    func notDeprecated(attribute: String) {
        let result = availability(attribute)
        #expect(result.deprecation == nil)
        #expect(result.problems.isEmpty)
    }

    @Test("unavailable and obsoleted are refused: JavaScript would still see the member and crash", arguments: [
        "@available(*, unavailable)",
        #"@available(*, unavailable, message: "Gone.")"#,
        "@available(macOS, obsoleted: 15.0)",
    ])
    func removal(attribute: String) throws {
        let problem = try #require(availability(attribute).problems.first)
        #expect(problem.contains("remove it from the protocol"))
    }

    @Test("an unknown form is refused, not ignored", arguments: [
        #"@available(*, deprecated, futureLabel: "x")"#,
        "@available(*, futureFlag)",
        "@available(*, deprecated, bogus: 1)",
    ])
    func unknownArgument(attribute: String) throws {
        let problem = try #require(availability(attribute).problems.first)
        #expect(problem.contains("unsupported @available"))
    }

    @Test("a deprecation written in the doc comment is refused, pointing to @available", arguments: [
        "/// Fetches JSON.\n/// - Deprecated: Use fetchJSON.",
        "/// Fetches JSON.\n/// @deprecated Use fetchJSON.",
    ])
    func deprecationInComment(doc: String) throws {
        let problem = try #require(availability("", doc: doc).problems.first)
        #expect(problem.contains("use @available(*, deprecated"))
    }
}

/// The deprecation reaches `hammerspoon.d.ts` as `@deprecated`.
struct DeprecationEmitterTests {
    private let file = "Hammerspoon 2/Modules/hs.foo/HSFooModule.swift"

    private func declarations(_ source: String) -> (dts: String, problems: [String]) {
        let parsed = Extractor.parse(.init(text: source, relativePath: file), index: ImplementationIndex())
        var namespace = Namespace(name: "hs.foo")
        for proto in parsed.protocols {
            namespace.deprecation = proto.deprecation
            namespace.methods += proto.members.filter { $0.kind == .method }
            namespace.properties += proto.members.filter { $0.kind == .property }
        }
        let emitter = Emitter(sourceBaseURL: "https://example.com", enhancementExports: [:])
        let dts = emitter.publicDeclarations(types: [], namespaces: [namespace], stringEnums: [])
        // Without the indentation, which depends on how deep the declaration is nested
        let lines = dts.split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        return (lines.joined(separator: "\n"), parsed.problems)
    }

    @Test("methods and properties")
    func members() {
        let (dts, problems) = declarations("""
        @objc protocol HSFooModuleAPI: JSExport {
            /// Fetches JSON.
            /// - Parameter url: The URL
            @available(*, deprecated, message: "Use fetchJSON.")
            @objc func getJSON(_ url: String) -> String
            /// The old name.
            @available(*, deprecated, renamed: "name")
            @objc var title: String { get }
            /// Still fine.
            @objc func fetchJSON(_ url: String) -> String
        }
        """)
        #expect(problems.isEmpty)
        #expect(dts.contains("* Fetches JSON.\n* @deprecated Use fetchJSON.\n* @param url The URL"))
        #expect(dts.contains("* The old name.\n* @deprecated Use `name` instead."))
        #expect(dts.components(separatedBy: "@deprecated").count == 3)
    }

    @Test("a deprecated module protocol deprecates the namespace")
    func module() {
        let (dts, _) = declarations("""
        /// Old module.
        @available(*, deprecated, message: "Use hs.bar.")
        @objc protocol HSFooModuleAPI: JSExport {
            /// Does it.
            @objc func run()
        }
        """)
        #expect(dts.contains("* @deprecated Use hs.bar.\n*/\nnamespace foo {"))
    }

    @Test("problems carry the file and line, in the format Xcode shows")
    func problemLocation() throws {
        let (_, problems) = declarations("""
        @objc protocol HSFooModuleAPI: JSExport {
            /// Gone.
            @available(*, unavailable)
            @objc func getJSON(_ url: String) -> String
        }
        """)
        let problem = try #require(problems.first)
        #expect(problem.hasPrefix("\(file):4: error: "))
    }
}
