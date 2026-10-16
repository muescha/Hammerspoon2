//
//  HSDocsModule.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

// MARK: - JavaScript API Protocol

/// # hs.docs
///
/// **Offline API documentation browser**
///
/// Browse and query the Hammerspoon 2 API documentation from within the app.
///
/// `hs.docs.show()` opens an `hs.ui.webview` window with the bundled API reference.
/// `hs.docs.help()` writes the documentation of a module or member into the Console, also in
/// `hs2`; typing `?hs.camera.all` there does the same. `hs.docs.get()` returns it as Markdown.
/// Both read the bundled `hammerspoon.d.ts`, as the Console's completion does.
@objc protocol HSDocsModuleAPI: JSExport {
    /// Open the Hammerspoon 2 API documentation in a window
    ///
    /// The docs open in one window: a later call shows the requested page in it and brings it
    /// to the front, also after it was closed.
    /// - Parameter moduleName?: Optional module or member to navigate to directly (e.g. `"hs.application"` or `"hs.camera.all"`). Omit to open the index page.
    /// - Example:
    /// ```js
    /// hs.docs.show()
    /// hs.docs.show("hs.application")
    /// hs.docs.show("hs.camera.all")
    /// ```
    @objc func show(_ moduleName: String?)

    /// Write the documentation of a module, function, property or class member into the log
    ///
    /// The documentation shows in the Console, in every `hs2` session and in the log file, at the
    /// log level `help`, which every filter shows. Typing `?hs.camera.all` in the Console or in
    /// `hs2` does the same. It is written once it was looked up: the first lookup can take about
    /// a second.
    /// - Parameter identifier?: Dot-separated path such as `"hs.camera"`, `"hs.camera.all"` or `"HSCamera.name"`. Omit for `hs`.
    /// - Example:
    /// ```js
    /// hs.docs.help("hs.camera.all")
    /// hs.docs.help("HSCamera.name")
    /// ```
    @objc func help(_ identifier: String?)

    /// Return the documentation of a module, function, property or class member as Markdown
    /// - Parameter identifier: Dot-separated path such as `"hs.camera"`, `"hs.camera.all"` or `"HSCamera.name"`
    /// - Returns: {Promise<string|null>} A Promise resolving to the documentation as Markdown, or `null` if nothing has that name; it rejects if the documentation isn't available
    /// - Example:
    /// ```js
    /// hs.docs.get("hs.camera.all").then(text => console.log(text))
    /// ```
    @objc func get(_ identifier: String) -> JSPromise?

    /// Return the filesystem path to the bundled documentation directory
    /// - Returns: Absolute path to the docs folder inside the app bundle, or `null`
    /// - Example:
    /// ```js
    /// console.log(hs.docs.docsPath())
    /// ```
    @objc func docsPath() -> String?
}

// MARK: - Implementation

@_documentation(visibility: private)
@MainActor
@objc class HSDocsModule: NSObject, HSModuleAPI, HSDocsModuleAPI {
    var moduleName = "hs.docs"
    let engineID: UUID

    required init(engineID: UUID) {
        self.engineID = engineID
        super.init()
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    isolated deinit {
        AKGarbage("Deinit of \(moduleName): \(engineID)")
    }

    @objc func toString() -> String {
        return "<\(moduleName): API documentation viewer>"
    }

    @objc func toJSON() -> JSValue? { hammerspoonJSON() }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    func shutdown() {}

    // MARK: - Public API

    @objc func show(_ moduleName: String?) {
        guard let context = JSContext.current() else { return }
        guard let basePath = docsPath() else {
            AKWarning("hs.docs.show: documentation not bundled")
            return
        }
        let (htmlFile, anchor) = docsPage(for: moduleName, basePath: basePath)
        // Percent-encode the filename to handle any special characters in moduleName,
        // then pass via a JS variable to avoid string-literal injection entirely.
        let encodedFile = htmlFile.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "index.html"
        let fileURL = "file://\(basePath)/\(encodedFile)" + (anchor.map { "#\($0)" } ?? "")
        context.setObject(fileURL, forKeyedSubscript: "__hsDsUrl" as NSString)
        // One docs window: a later call loads its page into the same window and brings it to
        // the front (also after it was closed), instead of opening another.
        context.evaluateScript("""
            (function(url) {
                const viewer = globalThis.__hsDocsViewer;
                if (viewer) {
                    viewer.webview.loadURL(url);
                    viewer.window.show();
                    return;
                }
                const wv = hs.ui.webview()
                    .toolbar(["back", "forward", "reload", "url"])
                    .loadURL(url);
                const win = hs.ui.window({x: 100, y: 100, w: 1200, h: 800})
                    .titled(true).closable(true).allowResize(true)
                    .level("normal").webview(wv).show();
                globalThis.__hsDocsViewer = { webview: wv, window: win };
            })(__hsDsUrl);
        """)
        context.setObject(NSNull(), forKeyedSubscript: "__hsDsUrl" as NSString)
        if let exception = context.exception {
            AKError("hs.docs.show: JS exception: \(exception)")
        }
    }

    @objc func help(_ identifier: String?) {
        let name = Self.jsArgument(identifier) ?? ""
        Task { await HSDocsHelp.log(name) }
    }

    @objc func get(_ identifier: String) -> JSPromise? {
        guard let context = JSContext.current() else { return nil }
        return wrapAsyncInJSPromise(in: context) { holder in
            Task { @MainActor in
                switch await HSDocsLookup.documentation(for: identifier) {
                case .found(let documentation):
                    holder.resolveWith(documentation.markdown)
                case .notFound:
                    holder.resolveWith(NSNull())
                case .unavailable:
                    holder.rejectWithMessage("hs.docs.get: the TypeScript language service could not be loaded")
                }
            }
        }
    }

    @objc func docsPath() -> String? {
        Bundle.main.resourcePath.map { "\($0)/ts/html" }
    }

    // MARK: - Private helpers

    /// An optional string argument: JavaScriptCore passes an omitted one as "undefined".
    private static func jsArgument(_ value: String?) -> String? {
        guard let value, !["undefined", "null", ""].contains(value) else { return nil }
        return value
    }

    /// The docs page (relative to `basePath`) and anchor for a module or member path.
    ///
    /// TypeDoc puts namespace pages under modules/ and renders members inline, anchored by
    /// their lowercased name. Walks longest-prefix-first, so "hs.camera.all"
    /// opens modules/hs.camera.html#all. Unknown names open the index.
    private func docsPage(for identifier: String?, basePath: String) -> (file: String, anchor: String?) {
        guard let identifier = Self.jsArgument(identifier) else { return ("index.html", nil) }
        let parts = identifier.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        for splitAt in stride(from: parts.count, through: 1, by: -1) {
            let file = "modules/\(parts[0..<splitAt].joined(separator: ".")).html"
            let path = "\(basePath)/\(file)"
            guard FileManager.default.fileExists(atPath: path) else { continue }
            guard splitAt < parts.count else { return (file, nil) }
            // Only the first member segment can be an anchor on this page; skip it if the
            // page has no such member, so the page still opens at the top.
            let anchor = parts[splitAt].lowercased()
            let html = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            return (file, html.contains("id=\"\(anchor)\"") ? anchor : nil)
        }
        return ("index.html", nil)
    }
}
