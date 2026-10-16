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
/// `hs.docs.get()` returns formatted plain-text documentation from the bundled `api.json`.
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

    /// Return documentation for a module, method, or property
    /// - Parameter identifier: Dot-separated path such as `"hs.camera"` or `"hs.camera.all"`
    /// - Returns: A plain-text summary of the item, or `null` if not found
    /// - Example:
    /// ```js
    /// console.log(hs.docs.get("hs.application"))
    /// console.log(hs.docs.get("hs.camera.all"))
    /// ```
    @objc func get(_ identifier: String) -> String?

    /// Return the filesystem path to the bundled documentation directory
    /// - Returns: Absolute path to the docs folder inside the app bundle, or `null`
    /// - Example:
    /// ```js
    /// console.log(hs.docs.docsPath())
    /// ```
    @objc func docsPath() -> String?

    /// Return the contents of the bundled `api.json` file
    /// - Returns: JSON string containing the full API specification, or `null`
    /// - Example:
    /// ```js
    /// const data = JSON.parse(hs.docs.apiJSON())
    /// console.log(data.modules.length)
    /// ```
    @objc func apiJSON() -> String?
}

// MARK: - Implementation

@_documentation(visibility: private)
@MainActor
@objc class HSDocsModule: NSObject, HSModuleAPI, HSDocsModuleAPI {
    var moduleName = "hs.docs"
    let engineID: UUID

    private var cachedModules: [[String: Any]]? = nil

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

    func shutdown() {
        cachedModules = nil
    }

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

    @objc func get(_ identifier: String) -> String? {
        guard !identifier.isEmpty, let modules = parsedModules() else { return nil }

        // api.json names modules by their full name ("hs.camera", "hs", "console")
        let parts = identifier.split(separator: ".", omittingEmptySubsequences: false).map(String.init)

        // Walk longest-prefix-first so "hs.camera.all" matches module "hs.camera" with
        // member "all" before falling back to module "hs" with member "camera.all".
        for splitAt in stride(from: parts.count, through: 1, by: -1) {
            let modName = parts[0..<splitAt].joined(separator: ".")
            guard let mod = modules.first(where: { $0["name"] as? String == modName }) else { continue }
            if splitAt == parts.count { return formatModule(mod) }
            return formatMember(parts[splitAt...].joined(separator: "."), in: mod, moduleName: modName)
        }
        return nil
    }

    @objc func docsPath() -> String? {
        Bundle.main.resourcePath.map { "\($0)/ts/html" }
    }

    @objc func apiJSON() -> String? {
        guard let url = Bundle.main.url(forResource: "api", withExtension: "json") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    // MARK: - Private helpers

    /// The docs page (relative to `basePath`) and anchor for a module or member path.
    ///
    /// TypeDoc puts namespace pages under modules/ and renders members inline, anchored by
    /// their lowercased name. Walks longest-prefix-first like `get()`, so "hs.camera.all"
    /// opens modules/hs.camera.html#all. Unknown names open the index.
    private func docsPage(for identifier: String?, basePath: String) -> (file: String, anchor: String?) {
        guard let identifier, !["undefined", "null", ""].contains(identifier) else { return ("index.html", nil) }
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

    private func parsedModules() -> [[String: Any]]? {
        if let cached = cachedModules { return cached }
        guard let jsonString = apiJSON(),
              let data = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let modules = root["modules"] as? [[String: Any]] else { return nil }
        cachedModules = modules
        return cachedModules
    }

    private func formatModule(_ mod: [String: Any]) -> String {
        let modName = mod["name"] as? String ?? ""
        var lines = ["# \(modName)\n"]
        let methods = mod["methods"] as? [[String: Any]] ?? []
        let props = mod["properties"] as? [[String: Any]] ?? []
        for item in methods + props {
            if let n = item["name"] as? String { lines.append("## \(n)") }
            if let d = item["description"] as? String { lines.append(d) }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private func formatMember(_ memberName: String, in mod: [String: Any], moduleName: String) -> String? {
        let methods = mod["methods"] as? [[String: Any]] ?? []
        let props = mod["properties"] as? [[String: Any]] ?? []
        guard let item = (methods + props).first(where: { $0["name"] as? String == memberName }) else { return nil }

        var lines = ["## \(moduleName).\(memberName)\n"]
        if let d = item["description"] as? String { lines.append(d); lines.append("") }
        for p in item["params"] as? [[String: Any]] ?? [] {
            let pName = p["name"] as? String ?? ""
            let pDesc = p["description"] as? String ?? ""
            lines.append("- Parameter \(pName): \(pDesc)")
        }
        if let ret = item["returns"] as? [String: Any], let rDesc = ret["description"] as? String {
            lines.append("- Returns: \(rDesc)")
        }
        for ex in item["examples"] as? [String] ?? [] {
            lines.append("\n```js\n\(ex)\n```")
        }
        return lines.joined(separator: "\n")
    }
}
