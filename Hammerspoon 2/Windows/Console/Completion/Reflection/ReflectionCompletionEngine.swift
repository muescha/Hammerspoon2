//
//  ReflectionCompletionEngine.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

/// Completion from the running JavaScript context: what exists right now, without types or
/// docs. Global names (with the names earlier Console lines declared, which top-level
/// `const`/`let` keep off `globalThis`), and the members of a property chain (`win.`), found
/// by evaluating it and walking its prototype chain without calling getters.
///
/// Never evaluates calls (`hs.screen.primary().` gets nothing here). Also tells the TypeScript
/// engine the runtime type of the user's globals (`runtimeGlobals()`).
@MainActor final class ReflectionCompletionEngine: ConsoleCompletionProviding {
    static let shared = ReflectionCompletionEngine()
    private init() {}

    typealias Result = ConsoleCompletionResult

    func complete(input: String) -> Result? {
        guard let parsed = ConsoleCompletionInput(input) else { return nil }
        switch parsed.target {
        case .global:
            return globalResult(inputPrefix: parsed.inputPrefix, stem: parsed.stem)
        case .member(let object, let callee):
            guard callee == nil else { return nil }
            return memberResult(of: object, stem: parsed.stem, inputPrefix: parsed.inputPrefix)
        }
    }

    // MARK: - Results (also used by APIReflectionCompletionEngine)

    /// The user's globals and the names earlier Console lines declared, plus `hs`.
    func globalResult(inputPrefix: String, stem: String) -> Result? {
        // Always include "hs" — it may not be enumerable on globalThis.
        var names = (globalNames() ?? []).filter { !$0.hasPrefix("_jsCoreExtras") }
        // Top-level const/let/class from earlier Console lines aren't on globalThis.
        for name in ConsoleSession.shared.declaredNames where !names.contains(name) {
            names.append(name)
        }
        if !names.contains("hs") { names.insert("hs", at: 0) }
        let candidates = Result.ranked(names.map { Result.Candidate(name: $0, completion: $0) }, for: stem)
        guard !candidates.isEmpty else { return nil }
        return Result(inputPrefix: inputPrefix, prefix: "", stem: stem, candidates: candidates)
    }

    /// The members of the property chain `object` at runtime. `isModule` names the members that
    /// are themselves modules (the api.json engine knows them); they complete with a dot.
    func memberResult(of object: String, stem: String, inputPrefix: String, isModule: (String) -> Bool = { _ in false }) -> Result? {
        guard let names = members(of: object) else { return nil }
        let all = names.map { member -> Result.Candidate in
            let name = member.name
            // A module completes with "." so the next Tab lands in its members.
            let module = isModule(object + "." + name)
            // The runtime kind, for an icon: no docs exist for these, but `typeof` tells a
            // function from a value (`Math.f16round` exists in JSC but not in TS's ES2022 lib).
            let kind: ConsoleCompletionKind = module ? .module : member.kind == "function" ? .function : .property
            let type = ["function", "accessor", "object"].contains(member.kind) ? nil : member.kind
            // Functions get their parentheses like the api.json and TypeScript entries; reflection
            // doesn't know the parameter names, so they stay empty.
            let completion = module ? name + "." : kind == .function ? name + "()" : name
            return Result.Candidate(name: name, completion: completion, kind: kind, type: type)
        }
        let candidates = Result.ranked(all, for: stem)
        guard !candidates.isEmpty else { return nil }
        return Result(inputPrefix: inputPrefix, prefix: object + ".", stem: stem, candidates: candidates)
    }

    /// `expression` as a JavaScript string literal, for `eval` inside a `try`: a syntax error in
    /// the expression then becomes a catchable exception instead of failing the whole script
    /// (which JSC reports as a "JavaScript Exception" log line).
    private static func evalSource(_ expression: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: expression, options: .fragmentsAllowed)
        return "eval(" + (data.flatMap { String(data: $0, encoding: .utf8) } ?? "undefined") + ")"
    }

    /// Returns the `typeName` property of the evaluated expression, or `nil` if unavailable.
    /// Returns the name wrapped in a single-element array so JSEngine.eval handles it correctly
    /// (scalar JS return values are not reliably bridged to Swift — arrays always are).
    func typeName(of expression: String) -> String? {
        let js = """
        (function() {
            try {
                var obj = \(Self.evalSource(expression));
                if (obj === null || obj === undefined) return [];
                var t = obj.typeName;
                return (typeof t === 'string' && t.length > 0) ? [t] : [];
            } catch (e) {
                return [];
            }
        })()
        """
        guard let raw = JSEngine.shared.evalSilently(js),
              let array = raw as? [Any],
              let first = array.first else { return nil }
        return first as? String
    }

    /// Returns user-defined global variable names from the JS context.
    private func globalNames() -> [String]? {
        let js = """
        (function() {
            try {
                var builtins = new Set(['undefined','NaN','Infinity','eval','isFinite','isNaN',
                    'parseFloat','parseInt','decodeURI','decodeURIComponent','encodeURI',
                    'encodeURIComponent','Object','Function','Array','String','Number',
                    'Boolean','Symbol','BigInt','Date','RegExp','Error','EvalError',
                    'RangeError','ReferenceError','SyntaxError','TypeError','URIError',
                    'Map','Set','WeakMap','WeakSet','WeakRef','Promise','Proxy','Reflect',
                    'JSON','Math','Intl','ArrayBuffer','DataView','console','globalThis']);
                return Object.keys(globalThis).filter(function(n) {
                    return !builtins.has(n) && n.indexOf('__') !== 0;
                }).sort();
            } catch(e) { return []; }
        })()
        """
        guard let raw = JSEngine.shared.evalSilently(js),
              let array = raw as? [Any] else { return nil }
        let names = array.compactMap { $0 as? String }
        return names.isEmpty ? nil : names
    }

    /// The globals the user's code created (the config, files it loads, Console lines), with
    /// their runtime type, so the TypeScript engine can type them: `typeName` of Hammerspoon
    /// objects (`HSHotkey`, the class name in hammerspoon.d.ts), else the constructor's name,
    /// with `typeof` as the fallback. Leaves out JavaScript's own globals and names the Console
    /// session declares, which TypeScript reads from the code itself.
    func runtimeGlobals() -> [TypeScriptRuntimeGlobal] {
        let js = """
        (function() {
            var identifier = /^[A-Za-z_$][A-Za-z0-9_$]*$/;
            var out = [];
            Object.getOwnPropertyNames(globalThis).forEach(function(n) {
                if (!identifier.test(n) || n.indexOf('__') === 0) return;
                var d = Object.getOwnPropertyDescriptor(globalThis, n);
                if (!d || !('value' in d)) return;
                var v = d.value, t = typeof v, c = '';
                if (v !== null && t === 'object') {
                    try {
                        if (typeof v.typeName === 'string') {
                            c = v.typeName;
                        } else if (Array.isArray(v)) {
                            c = 'Array';
                        } else {
                            var p = Object.getPrototypeOf(v);
                            c = p && p.constructor && p.constructor.name !== 'Object' ? p.constructor.name : '';
                        }
                    } catch (e) {}
                }
                out.push([n, c, t]);
            });
            return out;
        })()
        """
        guard let array = JSEngine.shared.evalSilently(js) as? [Any] else { return [] }
        let declared = Set(ConsoleSession.shared.declaredNames)
        return array.compactMap { item -> TypeScriptRuntimeGlobal? in
            guard let fields = item as? [String], fields.count == 3,
                  !Self.builtInGlobals.contains(fields[0]), !declared.contains(fields[0]) else { return nil }
            return TypeScriptRuntimeGlobal(name: fields[0], typeName: fields[1], typeOf: fields[2])
        }
        .sorted { $0.name < $1.name }
    }

    /// The globals of a fresh JavaScriptCore context: JavaScript's own, not the user's.
    private static let builtInGlobals: Set<String> = {
        let names = JSContext()?.evaluateScript("Object.getOwnPropertyNames(globalThis)")?.toArray() as? [String]
        return Set(names ?? [])
    }()

    /// Whether the value of the property chain `expression` has a property `name` (own or
    /// inherited); `nil` when it can't be evaluated or is `null`/`undefined`. Never call this
    /// with an expression that contains calls: it evaluates `expression`.
    func hasMember(_ name: String, of expression: String) -> Bool? {
        let nameLiteral = (try? JSONSerialization.data(withJSONObject: name, options: .fragmentsAllowed))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        let js = """
        (function() {
            try {
                var obj = \(Self.evalSource(expression));
                if (obj === null || obj === undefined) return [];
                return [(\(nameLiteral)) in Object(obj)];
            } catch (e) {
                return [];
            }
        })()
        """
        guard let array = JSEngine.shared.evalSilently(js) as? [Any] else { return nil }
        return array.first as? Bool
    }

    /// The members of `expression` along its prototype chain, with what each one holds:
    /// `typeof` of a plain value, or `"accessor"` for a getter/setter, which is not called.
    func members(of expression: String) -> [(name: String, kind: String)]? {
        let js = """
        (function() {
            try {
                var obj = \(Self.evalSource(expression));
                if (obj === null || obj === undefined) return [];
                var seen = Object.create(null);
                var cur = obj;
                // Stops before Object.prototype: hasOwnProperty, isPrototypeOf, … are on every
                // object and only clutter the list.
                while (cur !== null && cur !== undefined && cur !== Object.prototype) {
                    Object.getOwnPropertyNames(cur).forEach(function(n) {
                        if (n in seen) return;
                        var d = Object.getOwnPropertyDescriptor(cur, n);
                        seen[n] = d && 'value' in d ? typeof d.value : 'accessor';
                    });
                    var proto = Object.getPrototypeOf(cur);
                    if (!proto || proto === cur) break;
                    cur = proto;
                }
                // Only names that work after a dot: drops the indices of strings and arrays
                // ('abc' has own properties "0", "1", "2"), which can't be written as `.0`.
                var identifier = /^[A-Za-z_$][A-Za-z0-9_$]*$/;
                return Object.keys(seen).filter(function(n) {
                    return typeof n === 'string'
                        && identifier.test(n)
                        && n.indexOf('__') !== 0
                        && n !== 'constructor'
                        && n !== 'typeName';
                }).sort().map(function(n) { return [n, seen[n]]; });
            } catch (e) {
                return [];
            }
        })()
        """
        guard let raw = JSEngine.shared.evalSilently(js),
              let array = raw as? [Any] else { return nil }
        let names = array.compactMap { item -> (name: String, kind: String)? in
            guard let pair = item as? [Any], let name = pair.first as? String, let kind = pair.last as? String else { return nil }
            return (name, kind)
        }
        return names.isEmpty ? nil : names
    }
}
