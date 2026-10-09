//
//  RedeclarableDeclarationsTests.swift
//  Hammerspoon 2Tests
//

import Testing
@testable import Hammerspoon_2

@Suite("RedeclarableDeclarations tests")
struct RedeclarableDeclarationsTests {
    @Test("Top-level let, const and class become var", arguments: [
        ("let a = 1", "var a = 1"),
        ("const a = 1", "var   a = 1"),
        ("class A {}", "var A = class A {}"),
        ("let a = 1; const b = 2", "var a = 1; var   b = 2"),
        ("let a = 1\nconst b = 2", "var a = 1\nvar   b = 2"),
        ("const { a, b } = obj", "var   { a, b } = obj"),
        ("let [x] = list", "var [x] = list"),
        ("if (x) { y() }\nlet a = 1", "if (x) { y() }\nvar a = 1"),
        ("function f() {} let a = 1", "function f() {} var a = 1"),
        ("  let a = 1", "  var a = 1"),
        ("/* c */ let a = 1", "/* c */ var a = 1"),
        ("let ä = 'ö'; const b = `${ä}`", "var ä = 'ö'; var   b = `${ä}`"),
        ("@dec class A {}", "@dec var A = class A {}"),
    ])
    func testTopLevel(code: String, expected: String) {
        #expect(RedeclarableDeclarations.rewrite(code) == expected)
    }

    @Test("Declarations below the top level and look-alikes stay as they are", arguments: [
        "{ let a = 1 }",
        "function f() { let a = 1; const b = 2 }",
        "for (let i = 0; i < 3; i++) {}",
        "for (const x of list) {}",
        "x => { const y = x }",
        "'let a = 1'",
        "\"const a = 1\"",
        "`let a = ${1}`",
        "`${ (() => { let a = 1; return a })() }`",
        "// let a = 1",
        "/* const a = 1 */",
        "/let a/.test(s)",
        "a = b / let_c / d",
        "let = 5",
        "let(1)",
        "letter = 1",
        "constant = 1",
        "class extends Base {}",
        "x = class A {}",
        "obj.let = 1",
    ])
    func testUnchanged(code: String) {
        #expect(RedeclarableDeclarations.rewrite(code) == code)
    }

    @Test("Code with a syntax error stays as it is, so JavaScriptCore reports the error")
    func testSyntaxErrorUnchanged() {
        #expect(RedeclarableDeclarations.rewrite("let a = ; let b = 1") == "let a = ; let b = 1")
    }

    @Test("A division isn't mistaken for a regular expression")
    func testDivision() {
        #expect(RedeclarableDeclarations.rewrite("a = x / 2; let b = 1 / 3") == "a = x / 2; var b = 1 / 3")
    }
}
