//
//  TypeScriptLanguageService.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

/// One completion from the TypeScript language service.
nonisolated struct TypeScriptCompletionEntry: Sendable {
    let name: String
    /// TypeScript's `ScriptElementKind`, e.g. `method`, `property`, `module`, `const`.
    let kind: String
    /// Parameter names for functions and methods, `nil` for everything else.
    let parameters: [String]?
    /// The declaration, e.g. `HSApplication.activate(allWindows?: boolean): void`.
    let signature: String?
    /// The value's type, or a function's return type.
    let type: String?
    /// The doc comment from `hammerspoon.d.ts` or the ES library, if any.
    let documentation: String?
    /// Marked `@deprecated` (TypeScript's `kindModifiers`); the reason is in `documentation`.
    var isDeprecated = false
}

/// A problem TypeScript found in the completed text, as a UTF-16 range.
nonisolated struct TypeScriptDiagnostic: Sendable {
    /// TypeScript's error code, e.g. 2451.
    let code: Int
    let location: Int
    let length: Int
    let message: String
    /// For 2339 (unknown property): the property is certainly missing, because the object is `hs`
    /// or one of its modules, whose members are all declared, or the object at runtime lacks it.
    var isCertain = false
    /// For 2339: the property chain before the dot (`win`, `config.keys`), when it can be checked
    /// at runtime without running code: no calls, and not declared in the checked text itself.
    var receiver: String? = nil
    /// A use of something marked `@deprecated` (TypeScript's suggestion diagnostics 6385/6387):
    /// struck through and underlined as a warning, not an error.
    var isDeprecated = false

    var isWarning: Bool {
        if isDeprecated { return true }
        if code == 2339 { return !isCertain }
        return TypeScriptLanguageService.warningDiagnosticCodes.contains(code)
    }

    /// The message as the Console and `hs2` show it: a name declared again may come from a line
    /// typed earlier, in the Console or in any `hs2` session, which TypeScript can't know.
    var displayMessage: String {
        guard code == 2451 || code == 2300 else { return message }
        return message + " It is already defined in an earlier Console or hs2 line or above."
    }
}

/// A global that exists at runtime, for `TypeScriptLanguageService.setRuntimeGlobals(_:)`.
nonisolated struct TypeScriptRuntimeGlobal: Sendable, Equatable {
    let name: String
    /// The value's class: `typeName` of Hammerspoon objects (`HSHotkey`), otherwise its
    /// constructor's name; empty if unknown.
    let typeName: String
    /// `typeof` the value, the fallback when `typeName` isn't a declared class.
    let typeOf: String
}

/// The TypeScript language service (`typescript.js`, TS 6.0) running in its own `JSContext`,
/// with the bundled `hammerspoon.d.ts` and the ES standard library declarations.
///
/// An actor, so the service never runs on the main thread: loading `typescript.js` takes about
/// 130 ms and the first completion about 650 ms while TypeScript builds its program; after that a
/// completion takes 3–15 ms, plus 3–12 ms for the types, signatures and docs of all entries.
/// Those come from the type checker in one pass (`__hsSymbolInfos`): asking
/// `getCompletionEntryDetails` per entry recomputed the whole completion each time and cost
/// about 1 ms per entry (160 ms for all globals). The context is separate from the user's JS runtime and never
/// evaluates user code; it only analyses the text it is given.
///
/// The compiler and libraries are copied into the bundle's `TypeScript/` folder by
/// `scripts/docs/generate-docs-if-needed.sh`. Without them the service offers no completions.
actor TypeScriptLanguageService {
    static let shared = TypeScriptLanguageService()

    private var context: JSContext?
    private var completeFunction: JSValue?
    private var didTryLoading = false

    /// Loads the compiler and builds the program once, so the first real request is fast.
    func prewarm() {
        _ = completions(for: "", stem: "")
    }

    /// Replaces the code from earlier Console lines (`session.js`), whose declarations the
    /// completed text can use: the files are scripts, so they share the global scope.
    func setSession(_ source: String) {
        setFile("session.js", source)
    }

    /// Declares globals that exist only at runtime (`runtime.d.ts`): by their class where
    /// `hammerspoon.d.ts` declares it (`declare var cahKey: HSHotkey;`), else by `typeof`. Names
    /// TypeScript already knows are left out.
    func setRuntimeGlobals(_ globals: [TypeScriptRuntimeGlobal]) {
        guard loadIfNeeded() != nil,
              let declarations = context?.objectForKeyedSubscript("__hsRuntimeDeclarations")
                .call(withArguments: [globals.map { [$0.name, $0.typeName, $0.typeOf] }])?.toString() else { return }
        setFile("runtime.d.ts", declarations)
    }

    private func setFile(_ name: String, _ source: String) {
        guard loadIfNeeded() != nil else { return }
        context?.objectForKeyedSubscript("__hsSetFile").call(withArguments: [name, source])
    }

    /// The errors in `text` the Console shows while typing (also against earlier Console lines,
    /// `session.js`). Only codes without false alarms on plain JavaScript:
    /// - 2451 "Cannot redeclare block-scoped variable", 2300 "Duplicate identifier"
    /// - 2551 "Property … does not exist on type …. Did you mean …?"
    /// - 2554 / 2555 "Expected n arguments, but got m" / "Expected at least n arguments"
    /// - 2349 "This expression is not callable"
    /// - 2345 "Argument of type … is not assignable to parameter of type …" — only a warning
    ///   (see `warningDiagnosticCodes`)
    /// - 2339 "Property … does not exist on type …" (no suggestion): an error on `hs` and its
    ///   modules (`hs.afe`, `hs.application.fooBar`), whose members are all declared; on other
    ///   objects a warning, since methods attached at runtime are unknown to TypeScript, unless
    ///   `TypeScriptCompletionEngine.diagnostics(in:)` can check the object at runtime
    static let shownDiagnosticCodes: Set<Int> = [2451, 2300, 2551, 2554, 2555, 2349, 2345, 2339]
    /// 2304 "Cannot find name …" and 2552 (the same with a suggestion): only once the runtime
    /// globals are declared (`setRuntimeGlobals(_:)`), since otherwise every global from the
    /// config would be flagged.
    static let unknownNameDiagnosticCodes: Set<Int> = [2304, 2552]
    /// Shown as warnings: the types in hammerspoon.d.ts aren't exact everywhere, and the bridge
    /// converts some values at runtime, so a mismatch is likely but not certain to fail; a name
    /// TypeScript can't find may still exist at runtime.
    static let warningDiagnosticCodes: Set<Int> = [2345, 2304, 2552]

    func diagnostics(in text: String, includingUnknownNames: Bool = false) -> [TypeScriptDiagnostic] {
        let codes = includingUnknownNames ? Self.shownDiagnosticCodes.union(Self.unknownNameDiagnosticCodes) : Self.shownDiagnosticCodes
        guard loadIfNeeded() != nil,
              let result = context?.objectForKeyedSubscript("__hsDiagnostics")
                .call(withArguments: [text, Array(codes)]),
              let items = result.toArray() as? [[Any]] else { return [] }
        return items.compactMap { item in
            guard item.count == 7, let code = item[0] as? Int, let location = item[1] as? Int,
                  let length = item[2] as? Int, let message = item[3] as? String else { return nil }
            let receiver = item[5] as? String ?? ""
            return TypeScriptDiagnostic(code: code, location: location, length: length, message: message,
                                        isCertain: item[4] as? Bool ?? false,
                                        receiver: receiver.isEmpty ? nil : receiver,
                                        isDeprecated: item[6] as? Bool ?? false)
        }
    }

    /// Completions at the end of `text` whose names start with `stem` (case-insensitive),
    /// in TypeScript's order. `nil` when the service isn't available.
    func completions(for text: String, stem: String) -> [TypeScriptCompletionEntry]? {
        guard let completeFunction = loadIfNeeded(),
              let result = completeFunction.call(withArguments: [text, stem]),
              !result.isUndefined, !result.isNull,
              let entries = result.toArray() as? [[String: Any]] else { return nil }
        return entries.compactMap { entry in
            guard let name = entry["name"] as? String, let kind = entry["kind"] as? String else { return nil }
            return TypeScriptCompletionEntry(
                name: name,
                kind: kind,
                parameters: entry["parameters"] as? [String],
                signature: (entry["signature"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                type: (entry["type"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                documentation: (entry["documentation"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                isDeprecated: entry["deprecated"] as? Bool ?? false
            )
        }
    }

    // MARK: - Loading

    private func loadIfNeeded() -> JSValue? {
        if let completeFunction { return completeFunction }
        guard !didTryLoading else { return nil }
        didTryLoading = true

        guard let compilerURL = Bundle.main.url(forResource: "typescript", withExtension: "js", subdirectory: "TypeScript"),
              let declarationsURL = Bundle.main.url(forResource: "hammerspoon", withExtension: "d.ts") else {
            log(warning: "Console: TypeScript language service not bundled; no TypeScript completions")
            return nil
        }
        do {
            let context = JSContext()!
            context.name = "Console TypeScript language service"
            context.exceptionHandler = { _, exception in
                let message = exception?.toString() ?? "unknown error"
                Task { @MainActor in AKError("Console: TypeScript language service: \(message)") }
            }
            // typescript.js is a CommonJS module.
            context.evaluateScript("var module = { exports: {} }; var exports = module.exports;")
            context.evaluateScript(try String(contentsOf: compilerURL, encoding: .utf8), withSourceURL: compilerURL)
            context.evaluateScript("var ts = module.exports;")
            context.evaluateScript(Self.hostScript)

            let setFile = context.objectForKeyedSubscript("__hsSetFile")!
            let libraryFolder = compilerURL.deletingLastPathComponent()
            for name in try FileManager.default.contentsOfDirectory(atPath: libraryFolder.path) where name.hasPrefix("lib.") {
                setFile.call(withArguments: [name, try String(contentsOf: libraryFolder.appendingPathComponent(name), encoding: .utf8)])
            }
            setFile.call(withArguments: ["hammerspoon.d.ts", try String(contentsOf: declarationsURL, encoding: .utf8)])
            // The keywords of the input's language with their descriptions (jskeywords.d.ts for
            // console.js, tskeywords.d.ts for console.ts). Without it keywords come undocumented.
            let inputExtension = (context.objectForKeyedSubscript("__hsInputFile").toString() as NSString).pathExtension
            let keywordsName = "\(inputExtension)keywords.d.ts"
            if let keywords = try? String(contentsOf: libraryFolder.appendingPathComponent(keywordsName), encoding: .utf8) {
                setFile.call(withArguments: [keywordsName, keywords])
            } else {
                log(warning: "Console: \(keywordsName) not bundled; keywords come without descriptions")
            }
            // Descriptions of the built-in globals TypeScript leaves undocumented (Intl, Reflect, …).
            if let globals = try? String(contentsOf: libraryFolder.appendingPathComponent("jsglobals.d.ts"), encoding: .utf8) {
                setFile.call(withArguments: ["jsglobals.d.ts", globals])
            } else {
                log(warning: "Console: jsglobals.d.ts not bundled; some built-in globals come without descriptions")
            }

            self.context = context
            completeFunction = context.objectForKeyedSubscript("__hsComplete")
            return completeFunction
        } catch {
            log(error: "Console: could not load the TypeScript language service: \(error)")
            return nil
        }
    }

    /// The AK log functions are MainActor-isolated.
    private nonisolated func log(warning message: String) {
        Task { @MainActor in AKWarning(message) }
    }

    private nonisolated func log(error message: String) {
        Task { @MainActor in AKError(message) }
    }

    /// An in-memory `LanguageServiceHost` over the library files, `hammerspoon.d.ts`,
    /// `runtime.d.ts` (globals that exist only at runtime), `session.js` (earlier Console lines)
    /// and `console.js` holding the text being completed.
    private static let hostScript = #"""
    // The Console's input as TypeScript sees it. Its extension picks the language: TypeScript
    // offers only JavaScript keywords for .js, and loadIfNeeded() loads `<ext>keywords.d.ts`.
    var __hsInputFile = "console.js";
    var __hsFiles = {};
    var __hsVersions = {};
    function __hsSetFile(name, text) {
        __hsFiles[name] = text;
        __hsVersions[name] = (__hsVersions[name] || 0) + 1;
    }
    var __hsHost = {
        getScriptFileNames: function () {
            return Object.keys(__hsFiles).filter(function (name) { return name.indexOf("lib.") !== 0; });
        },
        getScriptVersion: function (name) { return String(__hsVersions[name] || 0); },
        getScriptSnapshot: function (name) {
            var text = __hsFiles[name];
            return text === undefined ? undefined : ts.ScriptSnapshot.fromString(text);
        },
        getCurrentDirectory: function () { return "/"; },
        getCompilationSettings: function () {
            // ES2025: what JavaScriptCore implements (e.g. Math.f16round); not ESNext, whose
            // Temporal and other proposals JavaScriptCore doesn't have.
            // checkJs: without it TypeScript drops most semantic errors for JavaScript files,
            // including "Cannot redeclare block-scoped variable"; diagnostics() only reports the
            // codes in shownDiagnosticCodes. Completions are unaffected.
            return { target: ts.ScriptTarget.ES2022, lib: ["lib.es2025.d.ts"], allowJs: true, checkJs: true, noEmit: true, types: [] };
        },
        getDefaultLibFileName: function () { return "lib.es2025.d.ts"; },
        fileExists: function (name) { return __hsFiles[name] !== undefined; },
        readFile: function (name) { return __hsFiles[name]; }
    };
    var __hsService = null;
    var __hsFunctionKinds = { "method": true, "function": true, "local function": true, "constructor": true };

    // `declare namespace hs.appinfo { … }` is short for `hs { appinfo { … } }`, so the doc comment
    // in front of each module also belongs to `hs`, and getDocumentationComment returned all
    // 53 module descriptions for it. Only declarations with a body of their own count.
    function namespaceDocumentation(symbol) {
        var comments = [];
        (symbol.declarations || []).forEach(function (declaration) {
            if (declaration.body && declaration.body.kind === ts.SyntaxKind.ModuleDeclaration) return;
            ts.getJSDocCommentsAndTags(declaration).forEach(function (node) {
                var text = ts.isJSDoc(node) ? ts.getTextOfJSDocComment(node.comment) : undefined;
                if (text && comments.indexOf(text) < 0) comments.push(text);
            });
        });
        return comments.join("\n\n");
    }

    // The JSDoc tags the docs panel shows, as Markdown: parameters, return value, remarks and
    // examples (fenced, so the panel shows them as code with copy and insert buttons). The
    // source link (@see) is left out.
    function tagsMarkdown(tags) {
        var parameters = [], blocks = [];
        tags.forEach(function (tag) {
            var parts = tag.text || [];
            if (tag.name === "param") {
                var name = "", rest = [];
                parts.forEach(function (part) { if (part.kind === "parameterName") { name = part.text; } else { rest.push(part); } });
                parameters.push("- `" + name + "` " + ts.displayPartsToString(rest).trim());
            } else if (tag.name === "returns" || tag.name === "return") {
                blocks.push("**Returns:** " + ts.displayPartsToString(parts).trim());
            } else if (tag.name === "remarks") {
                blocks.push(ts.displayPartsToString(parts).trim());
            } else if (tag.name === "example") {
                var code = ts.displayPartsToString(parts).trim();
                blocks.push(code.indexOf("```") === 0 ? code : "```js\n" + code + "\n```");
            }
        });
        if (parameters.length) { blocks.unshift("**Parameters:**\n" + parameters.join("\n")); }
        return blocks.join("\n\n");
    }

    // `@deprecated` with its reason, shown before the description so it can't be missed.
    function deprecatedMarkdown(tags) {
        var tag = tags.filter(function (t) { return t.name === "deprecated"; })[0];
        if (!tag) { return ""; }
        var reason = ts.displayPartsToString(tag.text || []).trim();
        return "**Deprecated**" + (reason ? ": " + reason : "");
    }

    // The keywords' descriptions from `<ext>keywords.d.ts`: the properties of `interface
    // __HSKeywords`, keyed by keyword, with `syntax` (the @syntax forms), `category` (the list's
    // detail, "JS keyword · loop") and `documentation` (the description and the @console note).
    // Read once; null when the file isn't loaded.
    var __hsKeywords;
    function __hsKeywordDocs() {
        if (__hsKeywords !== undefined) { return __hsKeywords; }
        var checker = __hsService.getProgram().getTypeChecker();
        var symbol = checker.resolveName("__HSKeywords", undefined, ts.SymbolFlags.Type, false);
        if (!symbol) { return (__hsKeywords = null); }
        __hsKeywords = {};
        checker.getPropertiesOfType(checker.getDeclaredTypeOfSymbol(symbol)).forEach(function (property) {
            var tags = property.getJsDocTags(checker);
            var text = function (name) {
                return tags.filter(function (tag) { return tag.name === name; })
                    .map(function (tag) { return ts.displayPartsToString(tag.text || []).trim(); });
            };
            var note = text("console")[0];
            var category = text("category")[0];
            __hsKeywords[property.getName()] = {
                syntax: text("syntax"),
                category: (/\.ts$/.test(__hsInputFile) ? "TS keyword" : "JS keyword") + (category ? " · " + category : ""),
                documentation: [ts.displayPartsToString(property.getDocumentationComment(checker)), note ? "**Console:** " + note : ""]
                    .filter(function (part) { return part; }).join("\n\n")
            };
        });
        return __hsKeywords;
    }

    // The built-in globals' descriptions from `jsglobals.d.ts`: the properties of `interface
    // __HSGlobals`, keyed by name, as Markdown (the description and the @console note). Read
    // once; null when the file isn't loaded.
    var __hsGlobals;
    function __hsGlobalDocs() {
        if (__hsGlobals !== undefined) { return __hsGlobals; }
        var checker = __hsService.getProgram().getTypeChecker();
        var symbol = checker.resolveName("__HSGlobals", undefined, ts.SymbolFlags.Type, false);
        if (!symbol) { return (__hsGlobals = null); }
        __hsGlobals = {};
        checker.getPropertiesOfType(checker.getDeclaredTypeOfSymbol(symbol)).forEach(function (property) {
            var note = property.getJsDocTags(checker).filter(function (tag) { return tag.name === "console"; })
                .map(function (tag) { return ts.displayPartsToString(tag.text || []).trim(); })[0];
            __hsGlobals[property.getName()] = [ts.displayPartsToString(property.getDocumentationComment(checker)), note ? "**Console:** " + note : ""]
                .filter(function (part) { return part; }).join("\n\n");
        });
        return __hsGlobals;
    }

    // Whether a symbol comes from TypeScript's library only (`globalThis` has no declaration at
    // all), so a variable of the same name from the Console's input keeps its own documentation.
    function __hsIsLibrarySymbol(symbol) {
        return (symbol.declarations || []).every(function (declaration) {
            return /(^|\/)lib\.[^\/]*\.d\.ts$/.test(declaration.getSourceFile().fileName);
        });
    }

    // Whether TypeScript marks a completion entry `@deprecated`.
    function __hsIsDeprecated(entry) {
        return (entry.kindModifiers || "").split(",").indexOf("deprecated") !== -1;
    }

    // Type, signature, parameters and docs for every symbol the completion can offer, from the
    // type checker in one pass: after a dot the members of the receiver's type, otherwise the
    // symbols in scope. Keyed by name.
    function __hsSymbolInfos(text) {
        var program = __hsService.getProgram();
        var checker = program.getTypeChecker();
        var file = program.getSourceFile(__hsInputFile);
        var pos = text.length;
        // The member access whose (possibly still missing) name ends at the cursor: `hs.window.`
        var access = null;
        var deepest = file;
        (function visit(node) {
            if (ts.isPropertyAccessExpression(node) && node.end === pos) { access = node; }
            if (node.pos <= pos && pos <= node.end) { deepest = node; }
            ts.forEachChild(node, visit);
        })(file);

        var container = null, symbols;
        if (access) {
            var receiver = checker.getNonNullableType(checker.getTypeAtLocation(access.expression));
            var receiverSymbol = checker.getSymbolAtLocation(access.expression);
            var isNamespace = receiverSymbol && (receiverSymbol.flags & ts.SymbolFlags.Module);
            var hasCall = /[()]/.test(access.expression.getText());
            // `hs.window.allWindows()` for namespaces and plain names, `HSApplication.activate()`
            // after a call, `String.at()` for a string literal.
            container = isNamespace || !hasCall && ts.isIdentifier(access.expression)
                ? access.expression.getText()
                : checker.typeToString(checker.getBaseTypeOfLiteralType(receiver));
            symbols = checker.getPropertiesOfType(checker.getApparentType(receiver));
        } else {
            symbols = checker.getSymbolsInScope(deepest, ts.SymbolFlags.Value | ts.SymbolFlags.Namespace | ts.SymbolFlags.Alias);
        }
        var location = access || deepest;
        var prefix = container ? container + "." : "";
        var infos = {};
        symbols.forEach(function (symbol) {
            var name = symbol.getName();
            var info = { documentation: (symbol.flags & ts.SymbolFlags.Module)
                ? [deprecatedMarkdown(symbol.getJsDocTags(checker)), namespaceDocumentation(symbol)]
                    .filter(function (part) { return part; }).join("\n\n")
                : [deprecatedMarkdown(symbol.getJsDocTags(checker)), ts.displayPartsToString(symbol.getDocumentationComment(checker)), tagsMarkdown(symbol.getJsDocTags(checker))]
                    .filter(function (part) { return part; }).join("\n\n") };
            // A built-in global the library leaves undocumented: the description from jsglobals.d.ts.
            if (!info.documentation && !container && __hsIsLibrarySymbol(symbol)) {
                info.documentation = (__hsGlobalDocs() || {})[name] || "";
            }
            if (symbol.flags & ts.SymbolFlags.Module) {
                info.signature = "namespace " + prefix + name;
            } else {
                var type = checker.getTypeOfSymbolAtLocation(symbol, location);
                var signatures = type.getCallSignatures();
                if (signatures.length) {
                    var overloads = signatures.length > 1 ? " (+" + (signatures.length - 1) + " overload" + (signatures.length > 2 ? "s" : "") + ")" : "";
                    info.parameters = signatures[0].parameters.map(function (p) { return p.getName(); });
                    info.signature = prefix + name + checker.signatureToString(signatures[0]) + overloads;
                    info.type = checker.typeToString(signatures[0].getReturnType());
                } else {
                    info.type = checker.typeToString(type);
                    info.signature = prefix + name + ": " + info.type;
                }
            }
            infos[name] = info;
        });
        return infos;
    }

    // Classes and global names hammerspoon.d.ts declares, read once.
    var __hsDeclared = null;
    function __hsRuntimeDeclarations(globals) {
        if (!__hsDeclared) {
            __hsDeclared = { classes: {}, names: {} };
            var pattern = /^declare (class|var|let|const|function|namespace|enum) ([A-Za-z_$][\w$]*)/gm, match;
            while ((match = pattern.exec(__hsFiles["hammerspoon.d.ts"] || ""))) {
                if (match[1] === "class") { __hsDeclared.classes[match[2]] = true; }
                __hsDeclared.names[match[2]] = true;
            }
        }
        var byTypeOf = { "number": "number", "string": "string", "boolean": "boolean", "bigint": "bigint", "function": "(...args: any[]) => any" };
        return globals.map(function (global) {
            var name = global[0], typeName = global[1], typeOf = global[2];
            if (__hsDeclared.names[name]) { return ""; }
            var type = __hsDeclared.classes[typeName] ? typeName : typeName === "Array" ? "any[]" : byTypeOf[typeOf];
            return type ? "declare var " + name + ": " + type + ";\n" : "";
        }).join("");
    }

    function __hsDiagnostics(text, codes) {
        __hsSetFile(__hsInputFile, text);
        if (!__hsService) {
            __hsService = ts.createLanguageService(__hsHost, ts.createDocumentRegistry());
        }
        var diagnostics = __hsService.getSemanticDiagnostics(__hsInputFile)
            .filter(function (d) { return codes.indexOf(d.code) >= 0 && d.start !== undefined; });
        // Uses of something marked @deprecated, which TypeScript reports only as suggestions.
        var deprecations = __hsService.getSuggestionDiagnostics(__hsInputFile)
            .filter(function (d) { return d.reportsDeprecated && d.start !== undefined; });
        var program = __hsService.getProgram();
        var checker = program.getTypeChecker();
        var file = program.getSourceFile(__hsInputFile);
        return diagnostics.map(function (d) {
            var access = d.code === 2339 ? __hsPropertyAccess(file, d.start) : undefined;
            return [d.code, d.start, d.length, ts.flattenDiagnosticMessageText(d.messageText, "\n"),
                    !!access && __hsIsOnHammerspoonNamespace(checker, access),
                    access ? __hsCheckableReceiver(checker, file, access.expression) : "", false];
        }).concat(deprecations.map(function (d) {
            return [d.code, d.start, d.length, __hsDeprecationMessage(checker, file, d), false, "", true];
        }));
    }

    // "'md5' is deprecated: <reason from the @deprecated tag>". TypeScript's own message names
    // the whole signature ("The signature '(data: string): string' of 'hs.hashing.md5' is …").
    function __hsDeprecationMessage(checker, file, diagnostic) {
        var node = file ? ts.getTokenAtPosition(file, diagnostic.start) : undefined;
        var symbol = node && checker.getSymbolAtLocation(node);
        if (!symbol) { return ts.flattenDiagnosticMessageText(diagnostic.messageText, "\n"); }
        var tag = symbol.getJsDocTags(checker).filter(function (t) { return t.name === "deprecated"; })[0];
        var reason = tag ? ts.displayPartsToString(tag.text || []).trim() : "";
        return "'" + symbol.getName() + "' is deprecated" + (reason ? ": " + reason : ".");
    }

    // The property access whose name starts at `start` (a 2339 diagnostic), if any.
    function __hsPropertyAccess(file, start) {
        var node = file ? ts.getTokenAtPosition(file, start) : undefined;
        var access = node && node.parent;
        return access && ts.isPropertyAccessExpression(access) && access.name === node ? access : undefined;
    }

    // Whether `access` is on `hs` or a namespace inside it (`hs.application`): their members are
    // all declared in hammerspoon.d.ts.
    function __hsIsOnHammerspoonNamespace(checker, access) {
        var symbol = checker.getSymbolAtLocation(access.expression);
        if (!symbol || !(symbol.flags & ts.SymbolFlags.Module)) { return false; }
        var name = checker.getFullyQualifiedName(symbol);
        return name === "hs" || name.indexOf("hs.") === 0;
    }

    // The text of `expression` if the app can evaluate it to look for the property without
    // running code: a chain of names (`win`, `config.keys`), no calls or indexing, whose first
    // name isn't declared in the checked text (it wouldn't exist yet, or still hold an old
    // value). Otherwise "".
    function __hsCheckableReceiver(checker, file, expression) {
        var root = expression;
        while (ts.isPropertyAccessExpression(root) && !root.questionDotToken) { root = root.expression; }
        if (!ts.isIdentifier(root)) { return ""; }
        var symbol = checker.getSymbolAtLocation(root);
        var declarations = (symbol && symbol.declarations) || [];
        for (var i = 0; i < declarations.length; i++) {
            if (declarations[i].getSourceFile() === file) { return ""; }
        }
        return expression.getText(file);
    }

    function __hsComplete(text, stem) {
        __hsSetFile(__hsInputFile, text);
        if (!__hsService) {
            __hsService = ts.createLanguageService(__hsHost, ts.createDocumentRegistry());
        }
        var completions = __hsService.getCompletionsAtPosition(__hsInputFile, text.length, {});
        if (!completions) { return []; }
        var lowerStem = stem.toLowerCase();
        var entries = completions.entries
            // "warning" entries are just names seen in the file, offered when the type is unknown.
            .filter(function (e) { return e.kind !== "warning" && e.name.toLowerCase().indexOf(lowerStem) === 0; })
            // Keywords the input's language has: TypeScript also offers some that only TypeScript
            // knows (`as`, `satisfies`) or that have no use (`package`) in a .js file; those have
            // no description in <ext>keywords.d.ts.
            .filter(function (e) { var keywords = __hsKeywordDocs(); return e.kind !== "keyword" || !keywords || keywords[e.name]; })
            .sort(function (a, b) { return a.sortText < b.sortText ? -1 : a.sortText > b.sortText ? 1 : (a.name < b.name ? -1 : 1); })
            .slice(0, 1000);
        var infos = __hsSymbolInfos(text);
        return entries
            .map(function (e) {
                var info = infos[e.name];
                if (info) {
                    return {
                        name: e.name,
                        kind: e.kind,
                        parameters: __hsFunctionKinds[e.kind] ? (info.parameters || []) : null,
                        signature: info.signature,
                        documentation: info.documentation,
                        type: info.type,
                        deprecated: __hsIsDeprecated(e)
                    };
                }
                // Keywords: their forms as the signature, and the description, from <ext>keywords.d.ts.
                if (e.kind === "keyword") {
                    var keyword = (__hsKeywordDocs() || {})[e.name];
                    return {
                        name: e.name, kind: e.kind, parameters: null, type: keyword ? keyword.category : null,
                        signature: keyword && keyword.syntax.length ? keyword.syntax.join("\n") : null,
                        documentation: keyword ? keyword.documentation : null
                    };
                }
                // Not found by the checker pass (rare): the slower per-entry details.
                var details = __hsService.getCompletionEntryDetails(__hsInputFile, text.length, e.name, {}, e.source, {}, e.data);
                var displayParts = details && details.displayParts || [];
                var parameters = null;
                if (__hsFunctionKinds[e.kind]) {
                    parameters = displayParts
                        .filter(function (part) { return part.kind === "parameterName"; })
                        .map(function (part) { return part.text; });
                }
                return {
                    name: e.name,
                    kind: e.kind,
                    parameters: parameters,
                    signature: ts.displayPartsToString(displayParts),
                    documentation: ts.displayPartsToString(details && details.documentation || []),
                    deprecated: __hsIsDeprecated(e)
                };
            });
    }
    """#
}
