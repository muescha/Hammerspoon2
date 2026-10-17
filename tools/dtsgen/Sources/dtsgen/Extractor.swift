import Foundation
import SwiftParser
import SwiftSyntax

/// Reads JSExport protocols and their implementations from Swift sources.
struct ParsedFile {
    var protocols: [ProtocolInfo]
    /// `///` lines above the file's first `@objc protocol` (module documentation).
    var moduleDoc: DocComment?
    /// Declarations dtsgen refuses, as `path:line: error: message` (see `Availability`).
    var problems: [String] = []
}

/// Default-argument information from implementation classes, used to derive
/// optional parameters from code instead of from a `?` in the doc comment.
final class ImplementationIndex {
    /// class name -> protocols it conforms to (class declaration and extensions)
    private var conformances: [String: Set<String>] = [:]
    /// class name -> method name -> per-overload "has default" flags
    private var methods: [String: [String: [[Bool]]]] = [:]
    /// class name -> the string its `typeName` is set to (`@objc var typeName = "HSHotkey"`)
    private var typeNames: [String: String] = [:]

    func record(_ tree: SourceFileSyntax) {
        final class Visitor: SyntaxVisitor {
            let index: ImplementationIndex
            init(_ index: ImplementationIndex) {
                self.index = index
                super.init(viewMode: .sourceAccurate)
            }

            override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind {
                index.add(type: node.name.text, inheritance: node.inheritanceClause, members: node.memberBlock)
                return .visitChildren
            }

            override func visit(_ node: ExtensionDeclSyntax) -> SyntaxVisitorContinueKind {
                index.add(type: node.extendedType.trimmedDescription, inheritance: node.inheritanceClause, members: node.memberBlock)
                return .visitChildren
            }
        }
        Visitor(self).walk(tree)
    }

    fileprivate func add(type: String, inheritance: InheritanceClauseSyntax?, members: MemberBlockSyntax) {
        for inherited in inheritance?.inheritedTypes ?? [] {
            conformances[type, default: []].insert(inherited.type.trimmedDescription)
        }
        for member in members.members {
            if let variable = member.decl.as(VariableDeclSyntax.self) {
                for binding in variable.bindings where binding.pattern.trimmedDescription == "typeName" {
                    if let literal = binding.initializer?.value.as(StringLiteralExprSyntax.self) {
                        typeNames[type] = literal.segments.trimmedDescription
                    }
                }
            }
            guard let fn = member.decl.as(FunctionDeclSyntax.self) else { continue }
            let defaults = fn.signature.parameterClause.parameters.map { $0.defaultValue != nil }
            methods[type, default: [:]][fn.name.text, default: []].append(defaults)
        }
    }

    /// Classes whose `typeName` doesn't name them, or names no class in the declarations.
    /// The Console's completion types runtime objects by `typeName` (a copy-paste slip like
    /// `typeName = "HSTimer"` in another class would give them the wrong members), so these
    /// must match.
    func typeNameProblems(declaredClasses: Set<String>) -> [String] {
        typeNames.sorted { $0.key < $1.key }.compactMap { type, typeName in
            if typeName != type {
                return "\(type).typeName is \"\(typeName)\", expected \"\(type)\""
            }
            if !declaredClasses.contains(typeName) {
                return "\(type).typeName \"\(typeName)\" has no declared class (no HSTypeAPI protocol \(type)API?)"
            }
            return nil
        }
    }

    /// The classes conforming to `protocolName` (in their declaration or an extension).
    func types(conformingTo protocolName: String) -> [String] {
        conformances.filter { $0.value.contains(protocolName) }.map(\.key).sorted()
    }

    /// For `protocolName.method` with `paramCount` parameters: which parameters
    /// have a default value in a conforming class's implementation.
    func defaults(protocolName: String, method: String, paramCount: Int) -> [Bool]? {
        for (type, protocols) in conformances where protocols.contains(protocolName) {
            if let match = methods[type]?[method]?.first(where: { $0.count == paramCount }) {
                return match
            }
        }
        return nil
    }
}

enum Extractor {
    /// A parsed source file; parse everything first so the implementation
    /// index is complete before any protocol member is resolved.
    struct Source {
        var relativePath: String
        var bytes: [UInt8]
        var tree: SourceFileSyntax

        init(url: URL, relativePath: String) throws {
            let data = try Data(contentsOf: url)
            self.relativePath = relativePath
            self.bytes = [UInt8](data)
            self.tree = Parser.parse(source: String(decoding: data, as: UTF8.self))
        }

        /// A source from text, for the tests.
        init(text: String, relativePath: String) {
            self.relativePath = relativePath
            self.bytes = Array(text.utf8)
            self.tree = Parser.parse(source: text)
        }
    }

    static func parse(_ file: Source, index: ImplementationIndex) -> ParsedFile {
        let source = file.bytes
        let tree = file.tree
        let relativePath = file.relativePath
        let converter = SourceLocationConverter(fileName: relativePath, tree: tree)

        final class ProtocolFinder: SyntaxVisitor {
            var found: [ProtocolDeclSyntax] = []
            override func visit(_ node: ProtocolDeclSyntax) -> SyntaxVisitorContinueKind {
                found.append(node)
                return .skipChildren
            }
        }
        let finder = ProtocolFinder(viewMode: .sourceAccurate)
        finder.walk(tree)

        var protocols: [ProtocolInfo] = []
        var moduleDoc: DocComment?
        var problems: [String] = []
        for decl in finder.found {
            guard let objc = objcAttribute(of: decl) else { continue }
            let objcOffset = objc.positionAfterSkippingLeadingTrivia.utf8Offset
            if moduleDoc == nil, decl.modifiers.isEmpty {
                // The first `@objc protocol` in the file, JSExport or not
                // (`@objc private protocol …` helpers don't count).
                moduleDoc = DocComment.collect(above: objcOffset, in: source, skipAttributes: false)
            }
            let inheritance = decl.inheritanceClause?.trimmedDescription ?? ""
            guard inheritance.contains("JSExport") || inheritance.contains("HSTypeAPI") else { continue }
            let doc = DocComment.collect(above: objcOffset, in: source, skipAttributes: true)
            guard !doc.skipDocs else { continue }
            let availability = Availability(attributes: decl.attributes, doc: doc)
            let protocolLine = decl.protocolKeyword.startLocation(converter: converter).line
            problems += availability.problems.map { "\(relativePath):\(protocolLine): error: \($0)" }

            let members = decl.memberBlock.members.compactMap {
                member(from: $0.decl, protocolName: decl.name.text, file: relativePath, converter: converter, index: index, problems: &problems)
            }
            protocols.append(ProtocolInfo(
                name: decl.name.text,
                isType: inheritance.contains("HSTypeAPI"),
                doc: doc,
                deprecation: availability.deprecation,
                members: members,
                file: relativePath
            ))
        }
        return ParsedFile(protocols: protocols, moduleDoc: moduleDoc.flatMap { $0.isEmpty ? nil : $0 }, problems: problems)
    }

    /// The `enum X: String` declarations at the top level of a file, with their raw values.
    /// Enums nested in a type (coding keys, settings keys) are never part of the JS API.
    static func stringEnums(in file: Source) -> [StringEnum] {
        let converter = SourceLocationConverter(fileName: file.relativePath, tree: file.tree)
        let topLevelEnums = file.tree.statements.compactMap { $0.item.as(EnumDeclSyntax.self) }

        return topLevelEnums.compactMap { decl in
            let inherited = decl.inheritanceClause?.inheritedTypes.map(\.type.trimmedDescription) ?? []
            guard inherited.contains("String") else { return nil }
            var cases: [String] = []
            for member in decl.memberBlock.members {
                guard let caseDecl = member.decl.as(EnumCaseDeclSyntax.self) else { continue }
                for element in caseDecl.elements {
                    // `case grey = "gray"` has an explicit raw value; `case red` is "red"
                    let literal = element.rawValue?.value.as(StringLiteralExprSyntax.self)
                    cases.append(literal?.representedLiteralValue ?? element.name.text)
                }
            }
            guard !cases.isEmpty else { return nil }
            return StringEnum(
                name: decl.name.text,
                cases: cases,
                doc: docComment(of: decl, until: decl.enumKeyword),
                file: file.relativePath,
                line: converter.location(for: decl.enumKeyword.positionAfterSkippingLeadingTrivia).line
            )
        }
    }

    private static func objcAttribute(of decl: ProtocolDeclSyntax) -> AttributeSyntax? {
        for element in decl.attributes {
            if let attr = element.as(AttributeSyntax.self), attr.attributeName.trimmedDescription == "objc" {
                return attr
            }
        }
        return nil
    }

    /// `///` lines in the trivia before the member's keyword (covers doc
    /// comments above the declaration and between its attributes).
    private static func docComment(of decl: some SyntaxProtocol, until keyword: TokenSyntax) -> DocComment {
        var lines: [String] = []
        for token in decl.tokens(viewMode: .sourceAccurate) {
            for piece in token.leadingTrivia {
                if case .docLineComment(let text) = piece {
                    lines.append(DocComment.stripMarker(text))
                }
            }
            if token.id == keyword.id { break }
        }
        return DocComment(lines: lines)
    }

    private static func isStatic(_ modifiers: DeclModifierListSyntax) -> Bool {
        modifiers.contains { $0.name.tokenKind == .keyword(.static) || $0.name.tokenKind == .keyword(.class) }
    }

    private static func params(_ clause: FunctionParameterClauseSyntax, doc: DocComment) -> [Param] {
        let docs = doc.parameters
        return clause.parameters.map { p in
            let name = (p.secondName ?? p.firstName).text
            return Param(name: name, swiftType: p.type.trimmedDescription, doc: docs[name])
        }
    }

    private static func member(from decl: DeclSyntax, protocolName: String, file: String,
                               converter: SourceLocationConverter, index: ImplementationIndex,
                               problems: inout [String]) -> Member? {
        guard var member = memberIgnoringAvailability(from: decl, protocolName: protocolName, file: file, converter: converter, index: index),
              let attributes = decl.asProtocol(WithAttributesSyntax.self)?.attributes else { return nil }
        let availability = Availability(attributes: attributes, doc: member.doc)
        problems += availability.problems.map { "\(file):\(member.line): error: \($0)" }
        member.deprecation = availability.deprecation
        return member
    }

    private static func memberIgnoringAvailability(from decl: DeclSyntax, protocolName: String, file: String,
                                                   converter: SourceLocationConverter, index: ImplementationIndex) -> Member? {
        if let fn = decl.as(FunctionDeclSyntax.self) {
            let doc = docComment(of: fn, until: fn.funcKeyword)
            var params = params(fn.signature.parameterClause, doc: doc)
            if let defaults = index.defaults(protocolName: protocolName, method: fn.name.text, paramCount: params.count) {
                for i in params.indices { params[i].hasImplDefault = defaults[i] }
            }
            if let variadic = doc.variadic {
                let description = params.first?.doc?.description ?? ""
                params = [Param(
                    name: variadic.name, swiftType: variadic.type,
                    doc: .init(description: description.isEmpty ? "Any number of values." : description, optional: false, tsType: nil),
                    isRest: true, tsTypeOverride: variadic.type
                )]
            }
            return Member(
                kind: .method,
                name: fn.name.text,
                isStatic: isStatic(fn.modifiers),
                params: params,
                swiftReturnType: fn.signature.returnClause?.type.trimmedDescription,
                doc: doc.withoutVariadicMarker,
                file: file,
                line: fn.funcKeyword.startLocation(converter: converter).line
            )
        }
        if let initDecl = decl.as(InitializerDeclSyntax.self) {
            let doc = docComment(of: initDecl, until: initDecl.initKeyword)
            return Member(
                kind: .initializer,
                name: "init",
                params: params(initDecl.signature.parameterClause, doc: doc),
                doc: doc,
                file: file,
                line: initDecl.initKeyword.startLocation(converter: converter).line
            )
        }
        if let variable = decl.as(VariableDeclSyntax.self), let binding = variable.bindings.first {
            let fullDoc = docComment(of: variable, until: variable.bindingSpecifier)
            let (doc, tsType) = fullDoc.splittingLeadingTypeAnnotation()
            let isWritable: Bool
            if case .accessors(let accessors) = binding.accessorBlock?.accessors {
                isWritable = accessors.contains { $0.accessorSpecifier.tokenKind == .keyword(.set) }
            } else {
                isWritable = false
            }
            return Member(
                kind: .property,
                name: binding.pattern.trimmedDescription,
                isStatic: isStatic(variable.modifiers),
                swiftReturnType: binding.typeAnnotation?.type.trimmedDescription,
                isWritable: isWritable,
                propertyTSType: tsType,
                doc: fullDoc.skipDocs ? fullDoc : doc,
                file: file,
                line: variable.bindingSpecifier.startLocation(converter: converter).line
            )
        }
        return nil
    }
}
