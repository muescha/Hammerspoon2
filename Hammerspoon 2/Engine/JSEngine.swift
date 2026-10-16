//
//  HammerCore.swift
//  Hammerspoon 2 Demo
//
//  Created by Chris Jones on 23/09/2025.
//

import Foundation
import JavaScriptCore
import JavaScriptCoreExtras
import os

// MARK: - JSContext lifetime diagnostics

private var contextTrackerKey: UInt8 = 0

private final class ContextLifetimeTracker {
    let id: UUID
    init(id: UUID) { self.id = id }
    isolated deinit { AKGarbage("JSContext freed: \(id)") }
}

// MARK: -

/// Which text ``JSEngine/runCode(_:origin:source:echoesToOrigin:output:)`` returns besides logging.
@_documentation(visibility: private)
enum RunCodeOutput {
    /// None: the caller sees the result through the log (the Console, interactive hs2)
    case none
    /// A string result as it is, anything else as it was logged (piped hs2, hs2's completion)
    case plain
    /// `JSON.stringify` of the result, two-space indented (`hs2 --json`). Hammerspoon objects
    /// bring `__type` and `__description` through their `toJSON()`.
    case json
    /// Like ``json``, without the `__` meta keys (`hs2 --json-data`, like `hs.jsonData`)
    case jsonData
}

@_documentation(visibility: private)
class JSEngine {
    static let shared = JSEngine()

    private(set) var id = UUID()
    /// Counts JavaScript exceptions reported by the context, so callers can tell whether an
    /// evaluation failed (the exception handler only logs them).
    private(set) var exceptionCount = 0
    /// While ``runCode(_:origin:source:echoesToOrigin:output:)`` evaluates, its uncaught exception
    /// is kept here instead of being logged by the exception handler, so `runCode` reports it once,
    /// as coming from the session that sent the code.
    private var isRunningCode = false
    private var runCodeException: JSValue?
    /// Callers of `runCodeAndWait` waiting for a promise; answered if the context goes away first
    private(set) var promiseWaiters: [PromiseWaiter] = []
    private var vm: JSVirtualMachine?
    private var context: JSContext?

    // MARK: - JSContext Managing
    private func createContext() throws(HammerspoonError) {
        id = UUID()
        // A line in the log where a fresh context starts (first launch or after a reload's cleanup).
        AKInfo("──────────── Starting a new JavaScript context ────────────")
        AKDebug("Creating JSContext: \(id)")
        vm = JSVirtualMachine()
        guard vm != nil else {
            throw HammerspoonError(.vmCreation, msg: "Unknown error (vm)")
        }

        context = JSContext(virtualMachine: vm)
        guard let context else {
            throw HammerspoonError(.vmCreation, msg: "Unknown error (context)")
        }

        context.name = "Hammerspoon \(id)"

        // Attach a sentinel so we can observe exactly when this JSContext's ARC drops to 0.
        unsafe objc_setAssociatedObject(context, &contextTrackerKey, ContextLifetimeTracker(id: id), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        // Set up exception handler to catch JavaScript errors
        context.exceptionHandler = { [weak self] context, exception in
            guard let self else { return }
            self.exceptionCount += 1
            if self.isRunningCode, self.runCodeException == nil {
                self.runCodeException = exception
                return
            }
            if let exception = exception {
                AKError("JavaScript Exception: \(exception.toString() ?? "unknown")")
                if let stack = exception.objectForKeyedSubscript("stack") {
                    AKError("Stack trace: \(stack)")
                }
            }
        }

        // This is our startup sequence - install all components in order
        do {
            try context.install([
                .fetch,
                ConsoleModuleInstaller(),      // console namespace
                NodeBuiltinModulesInstaller(), // native backing for require('util') etc.
                RequireInstaller(),            // require() function
                TypeBridgesInstaller(),        // HSPoint, HSSize, HSRect, HSFont, HSAlert
                .bundled(path: "engine.js", in: .main),  // EventEmitter class
                ModuleRootInstaller(engineID: id),  // hs namespace
            ])
        } catch {
            throw HammerspoonError(.vmCreation, msg: "Failed to install context components: \(error.localizedDescription)")
        }
    }

    private func deleteContext() {
        AKDebug("Destroying JSContext: \(id)")
        abandonPromiseWaiters()

        SettingsManager.shared.removeAllDelegates()

        if let hs = self["hs"] as? JSValue, let moduleRoot = hs.toObjectOf(ModuleRoot.self) as? ModuleRoot {
            moduleRoot.shutdown()
            self["hs"] = nil
        }

        // ConsoleModule has no shutdown() so we can just nil it out
        self["console"] = nil

        // require() isn't even an object, so we can just nil it out
        self["require"] = nil

        if let context = context {
            // Remove global properties from the lexical environment.
            context.globalObject.deleteProperty("hs")
            context.globalObject.deleteProperty("console")
            context.globalObject.deleteProperty("require")
            // Defensively remove require primitives in case require.js failed before its IIFE ran
            context.globalObject.deleteProperty("_hs_readFile")
            context.globalObject.deleteProperty("_hs_fileExists")
            context.globalObject.deleteProperty("_hs_expandPath")
            context.globalObject.deleteProperty("_hs_eval")
            context.globalObject.deleteProperty("_hs_configDir")

            // Force a synchronous full GC cycle (mark → sweep → finalize) before
            // tearing down the VM. JSC's concurrent GC defers ObjC bridge finalizers
            // (CFRelease) to a background sweep thread; if VM teardown races with that
            // thread, the finalizer never runs and Swift objects leak permanently.
            // After shutdown() above, all managed references are removed and all JS
            // variables referencing module proxies are cleared, so every proxy is
            // now GC-unreachable. The synchronous GC collects them and calls each
            // proxy's destructor (CFRelease) before this line returns.
            // Do NOT use JSGarbageCollect here — it schedules an asynchronous
            // collection and returns immediately, re-introducing the same race.
            unsafe JSSynchronousGarbageCollectForDebugging(context.jsGlobalContextRef)
        }

        context = nil
        vm = nil
    }
}

// MARK: - JSEngineProtocol Conformance
extension JSEngine: JSEngineProtocol {
    subscript(key: String) -> Any? {
        get {
            AKGarbage("JSEngine subscript get for: \(key)")
            return context?.objectForKeyedSubscript(key as (NSCopying & NSObjectProtocol))
        }
        set {
            AKGarbage("JSEngine subscript set for: \(key)")
            context?.setObject(newValue, forKeyedSubscript: key as (NSCopying & NSObjectProtocol))
        }
    }

    /// Evaluates code silently: nothing is logged and the raw result is returned.
    /// For the app's own queries (e.g. completion). Code a user sends from the Console
    /// or hs2 goes through ``runCode(_:origin:source:echoesToOrigin:output:)`` instead.
    @discardableResult func evalSilently(_ script: String) -> Any? {
        return context?.evaluateScript(script)?.toObject()
    }

    @discardableResult func evalFromURL(_ url: URL, wrapInIIFE: Bool = false) throws -> Any? {
        guard url.isFileURL else {
            throw HammerspoonError(.jsEvalURLKind, msg: "Refusing to eval remote URL")
        }

        var script = try String(contentsOf: url, encoding: .utf8)
        if wrapInIIFE {
            // Wrapping in an IIFE scopes top-level `const`/`let` bindings to the function
            // rather than the global lexical environment. Without this, every `const t = hs.timer.new(...)`
            // creates a permanent GC root that prevents the JS proxy from
            // being collected until the entire JSContext is torn down — which only happens after reload
            // unwinds completely. With the IIFE, JSC's incremental GC can collect the proxy once the
            // function returns, allowing moduleRoot.shutdown() to be the sole cleanup path.
            //
            // The opening brace is placed on the same line as the script's first line so that
            // JSC line numbers match the user's file exactly (line N in the error = line N in the file).
            // The only artefact is a +12-column offset for errors on line 1, which is far less
            // confusing than every line number being off by one.
            script = "(function(){" + script + "\n})();"
        }
        return context?.evaluateScript(script, withSourceURL: url)
    }

    func resetContext() throws {
        if hasContext() {
            AKGarbage("resetContext()")
            deleteContext()
        }
        try createContext()
    }

    func hasContext() -> Bool {
        return vm != nil || context != nil
    }

    func shutdown() {
        deleteContext()
    }

    /// Creates a Promise that wraps an async operation
    /// - Parameter body: A closure that receives a JSPromiseHolder to resolve/reject the promise
    /// - Returns: A JSPromise representing the Promise, or nil if context is unavailable
    @MainActor
    func createPromise(body: @escaping @MainActor (JSPromiseHolder) -> Void) -> JSPromise? {
        guard let context = context else {
            AKError("JSEngine.createPromise: No context available")
            return nil
        }
        return wrapAsyncInJSPromise(in: context, body: body)
    }

    /// Creates a Promise that resolves immediately with the given value
    /// - Parameter value: The value to resolve with
    /// - Returns: A JSPromise representing the resolved Promise
    func createResolvedPromise(with value: Any?) -> JSPromise? {
        return context?.createResolvedPromise(with: value)
    }

    /// Creates a Promise that rejects immediately with the given error
    /// - Parameter error: The error message
    /// - Returns: A JSPromise representing the rejected Promise
    func createRejectedPromise(with error: String) -> JSPromise? {
        return context?.createRejectedPromise(with: error)
    }
}

// MARK: - JSContextInstallable Implementations

struct RequireInstaller: JSContextInstallable {
    func install(in context: JSContext) throws {
        // Five primitives used by require.js. They are captured in its IIFE closure
        // and then deleted from global scope, so user code cannot reach them.

        let readFile: @convention(block) (String) -> String? = { path in
            let expanded = NSString(string: path).expandingTildeInPath
            return try? String(contentsOfFile: expanded, encoding: .utf8)
        }

        let fileExists: @convention(block) (String) -> Bool = { path in
            let expanded = NSString(string: path).expandingTildeInPath
            var isDir: ObjCBool = false
            let exists = unsafe FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir)
            return exists && !isDir.boolValue
        }

        let expandPath: @convention(block) (String) -> String = { path in
            NSString(string: path).expandingTildeInPath
        }

        let evalScript: @convention(block) (String, String) -> JSValue? = { [weak context] source, filename in
            guard let context else { return nil }
            return context.evaluateScript(source, withSourceURL: URL(fileURLWithPath: filename))
        }

        context.setObject(readFile,   forKeyedSubscript: "_hs_readFile"   as NSString)
        context.setObject(fileExists, forKeyedSubscript: "_hs_fileExists" as NSString)
        context.setObject(expandPath, forKeyedSubscript: "_hs_expandPath" as NSString)
        context.setObject(evalScript, forKeyedSubscript: "_hs_eval"       as NSString)

        // The directory containing the user's config file, wherever they chose to put it.
        let configDir = SettingsManager.shared.configLocation.deletingLastPathComponent().path
        context.setObject(configDir, forKeyedSubscript: "_hs_configDir" as NSString)

        guard let requireURL = Bundle.main.url(forResource: "require", withExtension: "js") else {
            throw HammerspoonError(.vmCreation, msg: "require.js not found in bundle")
        }
        context.evaluateScript(try String(contentsOf: requireURL, encoding: .utf8), withSourceURL: requireURL)
    }
}

// MARK: - Code a user sends

/// Waits for one promise for ``JSEngine/runCodeAndWait(_:origin:source:echoesToOrigin:output:)``.
/// Resumed once: when the promise settles, or with an error when the context goes away first.
@_documentation(visibility: private)
final class PromiseWaiter {
    private var continuation: CheckedContinuation<(text: String?, isError: Bool), Never>?

    init(_ continuation: CheckedContinuation<(text: String?, isError: Bool), Never>) {
        self.continuation = continuation
    }

    func resume(_ result: (text: String?, isError: Bool)) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}

extension JSEngine {
    /// Runs code a user sent from the Console or hs2: logs the input, evaluates it, and logs the
    /// result or the error, formatted by `inspect`. Both places show the same text that way.
    ///
    /// The code runs in the global scope (no `eval` wrapper), so what it declares stays defined for
    /// the next input; top-level `let`, `const` and `class` may be declared again
    /// (``RedeclarableDeclarations``). A promise's state can't be read synchronously: it is logged
    /// as `Promise { <unknown> }`, and its outcome follows once it settles.
    ///
    /// A line starting with `?` isn't code: `?hs.camera.all` logs that documentation, as
    /// `hs.docs.help("hs.camera.all")` does, once it was looked up.
    /// - Parameters:
    ///   - code: The JavaScript to run
    ///   - origin: The hs2 session that sent it; nil for the Console
    ///   - source: The session's name, shown in its Input line
    ///   - echoesToOrigin: Whether the session gets its own lines back through the log
    ///   - output: Which text to return, for callers that don't see the log
    /// - Returns: The text for `output` (nil for `.none`), and whether the code threw
    @discardableResult
    func runCode(_ code: String, origin: ObjectIdentifier? = nil, source: String? = nil,
                 echoesToOrigin: Bool = true, output: RunCodeOutput = .none) -> (text: String?, isError: Bool) {
        if let identifier = Self.helpIdentifier(in: code) {
            logInput(code, origin: origin, source: source, echoesToOrigin: echoesToOrigin)
            Task { await HSDocsHelp.log(identifier, origin: origin, echoesToOrigin: echoesToOrigin) }
            return (nil, false)
        }
        let run = evaluateUserCode(code, origin: origin, source: source, echoesToOrigin: echoesToOrigin)
        return outputText(run, output: output)
    }

    /// Like ``runCode(_:origin:source:echoesToOrigin:output:)``, but when the result is a promise
    /// and the caller wants text, it answers with the promise's value or rejection once it settles,
    /// as `node -p` with `await` would. For piped hs2, which sees only the reply.
    func runCodeAndWait(_ code: String, origin: ObjectIdentifier? = nil, source: String? = nil,
                        echoesToOrigin: Bool = true, output: RunCodeOutput) async -> (text: String?, isError: Bool) {
        if let identifier = Self.helpIdentifier(in: code) {
            logInput(code, origin: origin, source: source, echoesToOrigin: echoesToOrigin)
            let text = await HSDocsHelp.log(identifier, origin: origin, echoesToOrigin: echoesToOrigin)
            switch output {
            case .none:
                return (nil, false)
            case .plain:
                return (text, false)
            case .json, .jsonData:
                let data = try? JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed)
                return (data.map { String(decoding: $0, as: UTF8.self) }, false)
            }
        }
        let run = evaluateUserCode(code, origin: origin, source: source, echoesToOrigin: echoesToOrigin)
        guard output != .none, !run.isError, let promise = run.value,
              promise.isInstanceOf(className: "Promise") else {
            return outputText(run, output: output)
        }
        return await withCheckedContinuation { continuation in
            let waiter = PromiseWaiter(continuation)
            promiseWaiters.append(waiter)
            let onFulfilled: @convention(block) (JSValue) -> Void = { [weak self] value in
                waiter.resume(self?.text(of: value, output: output) ?? (nil, false))
                self?.promiseWaiters.removeAll { $0 === waiter }
            }
            let onRejected: @convention(block) (JSValue) -> Void = { [weak self] reason in
                waiter.resume((Self.describeException(reason), true))
                self?.promiseWaiters.removeAll { $0 === waiter }
            }
            promise.invokeMethod("then", withArguments: [JSValue(object: onFulfilled, in: promise.context) as Any,
                                                         JSValue(object: onRejected, in: promise.context) as Any])
        }
    }

    /// Answers every caller still waiting for a promise, before its context goes away.
    func abandonPromiseWaiters() {
        let waiters = promiseWaiters
        promiseWaiters.removeAll()
        for waiter in waiters {
            waiter.resume(("The JavaScript context was reset before the promise settled", true))
        }
    }

    private struct UserCodeRun {
        var value: JSValue?
        var text: String
        var isError: Bool
    }

    /// The name after a `?` at the very start of the input, which asks for its documentation;
    /// `nil` for code.
    nonisolated static func helpIdentifier(in code: String) -> String? {
        guard code.first == "?" else { return nil }
        return String(code.dropFirst())
    }

    private func logInput(_ code: String, origin: ObjectIdentifier?, source: String?, echoesToOrigin: Bool) {
        // The system log gets the input and the result too, as the Console's AKInput/AKJavaScript did
        Logger.Hammerspoon.info("Input: \(code)")
        HammerspoonLog.shared.log(.input, code, origin: origin, source: source, echoesToOrigin: echoesToOrigin)
    }

    private func evaluateUserCode(_ code: String, origin: ObjectIdentifier?, source: String?,
                                  echoesToOrigin: Bool) -> UserCodeRun {
        let log = HammerspoonLog.shared
        logInput(code, origin: origin, source: source, echoesToOrigin: echoesToOrigin)
        guard let context else {
            let message = "No JavaScript context"
            log.log(.error, message, origin: origin, echoesToOrigin: echoesToOrigin)
            return UserCodeRun(value: nil, text: message, isError: true)
        }

        isRunningCode = true
        runCodeException = nil
        let value = context.evaluateScript(RedeclarableDeclarations.rewrite(code))
        isRunningCode = false

        if let exception = runCodeException {
            runCodeException = nil
            let message = Self.describeException(exception)
            Logger.Hammerspoon.error("\(message)")
            log.log(.error, message, origin: origin, echoesToOrigin: echoesToOrigin)
            return UserCodeRun(value: nil, text: message, isError: true)
        }

        let text = value.map { NodeUtil.inspect($0, options: .runCode) } ?? "undefined"
        if text != "undefined" {
            Logger.Hammerspoon.info("JavaScript: \(text)")
            log.log(.javaScript, text, origin: origin, isResult: true, echoesToOrigin: echoesToOrigin)
        }
        if let value, value.isInstanceOf(className: "Promise") {
            logSettlement(of: value, in: context, origin: origin, echoesToOrigin: echoesToOrigin)
        }
        return UserCodeRun(value: value, text: text, isError: false)
    }

    private func outputText(_ run: UserCodeRun, output: RunCodeOutput) -> (text: String?, isError: Bool) {
        guard output != .none else { return (nil, run.isError) }
        if run.isError { return (run.text, true) }
        guard let value = run.value else { return (nil, false) }
        return text(of: value, output: output)
    }

    /// The text a caller without the log gets; nil when there is no result (`undefined`), so that
    /// it can't be mistaken for the string "undefined".
    private func text(of value: JSValue, output: RunCodeOutput) -> (text: String?, isError: Bool) {
        switch output {
        case .none:
            return (nil, false)
        case .plain:
            if value.isUndefined { return (nil, false) }
            return (value.isString ? value.toString() : NodeUtil.inspect(value, options: .runCode), false)
        case .json:
            return json(of: value, withMeta: true)
        case .jsonData:
            return json(of: value, withMeta: false)
        }
    }

    /// `JSON.stringify(value, replacer, 2)`. Values JSON has no form for (`undefined`, a function)
    /// give nil; what it can't serialize (a cycle, a BigInt) gives the error.
    /// - Parameter withMeta: Keep the `__` meta keys (`__type`, `__description`) that Hammerspoon
    ///   objects' `toJSON()` adds; without them it gives the same as `hs.jsonData`.
    private func json(of value: JSValue, withMeta: Bool) -> (text: String?, isError: Bool) {
        guard let context = value.context else { return (nil, false) }
        let replacer: @convention(block) (JSValue, JSValue) -> JSValue = { key, member in
            if !withMeta, key.isString, key.toString().hasPrefix("__") {
                return JSValue(undefinedIn: member.context)
            }
            return member
        }
        isRunningCode = true
        runCodeException = nil
        let json = context.objectForKeyedSubscript("JSON")?
            .invokeMethod("stringify", withArguments: [value, JSValue(object: replacer, in: context) as Any, 2])
        isRunningCode = false
        if let exception = runCodeException {
            runCodeException = nil
            return (Self.describeException(exception), true)
        }
        guard let json, json.isString else { return (nil, false) }
        return (json.toString(), false)
    }

    /// `ReferenceError: Can't find variable: x` for an error, without its stack: for typed code
    /// the frames only point into the input itself. Anything else that was thrown is shown as it is.
    private static func describeException(_ exception: JSValue) -> String {
        if exception.isInstanceOf(className: "Error") {
            return exception.toString() ?? "Error"
        }
        return NodeUtil.inspect(exception, options: .runCode)
    }

    /// Logs a promise's value or rejection once it settles, as coming from the same session.
    private func logSettlement(of promise: JSValue, in context: JSContext, origin: ObjectIdentifier?,
                               echoesToOrigin: Bool) {
        let onFulfilled: @convention(block) (JSValue) -> Void = { value in
            HammerspoonLog.shared.log(.javaScript, "Promise resolved: " + NodeUtil.inspect(value, options: .runCode),
                                      origin: origin, isResult: true, echoesToOrigin: echoesToOrigin)
        }
        let onRejected: @convention(block) (JSValue) -> Void = { reason in
            HammerspoonLog.shared.log(.error, "Promise rejected: " + Self.describeException(reason),
                                      origin: origin, echoesToOrigin: echoesToOrigin)
        }
        promise.invokeMethod("then", withArguments: [JSValue(object: onFulfilled, in: context) as Any,
                                                     JSValue(object: onRejected, in: context) as Any])
    }
}
