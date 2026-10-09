//
//  RedeclarableDeclarations.swift
//  Hammerspoon 2
//

import Foundation
import SwiftTreeSitter
import CodeEditLanguages

/// Lets code typed in the Console or sent from hs2 declare the same name again, like the consoles
/// of Safari and Chrome do.
///
/// `runCode` evaluates in the global scope, so `let`, `const` and `class` at the top level create
/// global bindings that live as long as the context; declaring one again (running a snippet a
/// second time) would fail with "Can't create duplicate variable". These declarations are turned
/// into `var` before evaluating, which may be declared any number of times:
///
/// - `let a = 1` → `var a = 1`
/// - `const a = 1` → `var   a = 1` (padded, so columns in error messages stay right)
/// - `class A {}` → `var A = class A {}`
///
/// Only the top level changes; inside blocks, functions and `for (let …)` the code stays as it is.
/// The price is that a top-level `const` can be reassigned later.
///
/// The declarations are found with tree-sitter's JavaScript parser (the one that colors the
/// Console), so strings, template literals, comments and regular expressions are told apart by a
/// real parser. Code with a syntax error stays as it is; JavaScriptCore then reports the error.
enum RedeclarableDeclarations {
    static func rewrite(_ code: String) -> String {
        guard let language = CodeLanguage.javascript.language else { return code }
        let parser = Parser()
        guard (try? parser.setLanguage(language)) != nil,
              let program = parser.parse(code)?.rootNode,
              !program.hasError else { return code }

        let source = code as NSString
        var edits: [(range: NSRange, replacement: String)] = []
        for index in 0..<program.childCount {
            guard let statement = program.child(at: index) else { continue }
            switch statement.nodeType {
            case "lexical_declaration":
                guard let keyword = firstChild(of: statement, ofType: ["let", "const"]) else { continue }
                edits.append((keyword.range, keyword.nodeType == "const" ? "var  " : "var"))
            case "class_declaration":
                guard let keyword = firstChild(of: statement, ofType: ["class"]),
                      let name = statement.child(byFieldName: "name") else { continue }
                edits.append((keyword.range, "var \(source.substring(with: name.range)) = class"))
            default:
                continue
            }
        }

        let rewritten = NSMutableString(string: source)
        // From the end, so earlier ranges stay valid
        for edit in edits.reversed() {
            rewritten.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        return rewritten as String
    }

    /// The keyword token of a declaration; a class may have decorators before it.
    private static func firstChild(of node: Node, ofType types: Set<String>) -> Node? {
        for index in 0..<node.childCount {
            if let child = node.child(at: index), let type = child.nodeType, types.contains(type) { return child }
        }
        return nil
    }
}
