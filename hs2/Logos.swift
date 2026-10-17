//
//  Logos.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  The logo beside hs2's greeting, with `--logo NAME|NUMBER` and `--logo-list`. Self-contained:
//  main.swift creates a `GreetingLogo` before parsing its flags and calls `show(beside:)` or
//  `showList(beside:)`; removing this file and those lines removes the feature.
//
//  The default, "icon", shows the app icon as an image where the terminal can draw one (iTerm2's
//  image protocol, or kitty's graphics protocol after asking the terminal) and the "boxed" logo
//  everywhere else.
//

import Foundation
import ImageIO
import UniformTypeIdentifiers
import CommandLineKit

// MARK: - Logos

private nonisolated enum SGR {
    static let gold = "\u{1B}[38;5;178;1m"   // the app icon's gold, bold
    static let blue = "\u{1B}[94;1m"         // the 2, bold
    static let bold = "\u{1B}[1m"
    static let notBold = "\u{1B}[22m"
    static let reset = "\u{1B}[0m"
    static let dim = "\u{1B}[90m"
}

private nonisolated struct Logo: Sendable {
    enum Art: Sendable {
        /// Three rows of characters, `width` columns wide.
        case rows([String], width: Int)
        /// One line in double height above the greeting.
        case doubleHeight(String)
        /// The app icon as an image, or the logo with this name where the terminal can't draw one.
        case appIcon(fallback: String)
    }

    let name: String
    let summary: String
    let art: Art

    static let defaultName = "icon"
    /// Shown where the chosen logo can't be drawn.
    static let fallbackName = "boxed"

    static let all: [Logo] = {
        let (g, b, two) = (SGR.gold, SGR.blue, SGR.blue + "2" + SGR.gold)
        let superTwo = SGR.blue + "²" + SGR.gold
        return [
            Logo(name: "icon", summary: "the app icon where the terminal can draw images, else \(fallbackName)",
                 art: .appIcon(fallback: fallbackName)),
            Logo(name: "hammer", summary: "a hammer at 45°, a bold blue 2",
                 art: .rows([g + "▄█▀▀ " + b + SGR.bold + "2" + g, g + "█ ▀▄", g + "    ▀▄"], width: 6)),
            Logo(name: "hs", summary: "HS in blocks, a blue 2",
                 art: .rows([g + "█ █ █▀▀ " + two, g + "█▀█ ▀▀█", g + "▀ ▀ ▀▀▀"], width: 9)),
            Logo(name: "pick", summary: "a pick, a blue ²",
                 art: .rows(["", g + "⛏" + superTwo, ""], width: 2)),
            Logo(name: "boxed", summary: "⛏ hs² in a thin frame",
                 art: .rows([g + SGR.notBold + "╭───────╮",
                             g + SGR.notBold + "│" + SGR.bold + " ⛏ hs" + superTwo + " " + SGR.notBold + "│",
                             g + SGR.notBold + "╰───────╯"], width: 9)),
            Logo(name: "heavy", summary: "⛏ hs² in a heavy frame",
                 art: .rows([g + "┏━━━━━━━┓", g + "┃ ⛏ hs" + superTwo + " ┃", g + "┗━━━━━━━┛"], width: 9)),
            Logo(name: "tall", summary: "⛏ hs² in a double-height line, in terminals known to draw one",
                 art: .doubleHeight(g + "⛏ hs" + superTwo)),
        ]
    }()

    var isDoubleHeight: Bool { if case .doubleHeight = art { true } else { false } }
    var isAppIcon: Bool { if case .appIcon = art { true } else { false } }

    /// The logo with this name, or with this number in `--logo-list` (from 1).
    static func named(_ nameOrNumber: String) -> Logo? {
        if let number = Int(nameOrNumber) { return all.indices.contains(number - 1) ? all[number - 1] : nil }
        return all.first { $0.name == nameOrNumber.lowercased() }
    }
}

// MARK: - Greeting

/// The logo beside hs2's greeting and the flags that pick it.
final class GreetingLogo {
    private let logoFlag: SingletonArgument<String>
    private let listFlag: Option

    init(flags: Flags) {
        let names = Logo.all.map(\.name).joined(separator: ", ")
        logoFlag = flags.string(nil, "logo", paramIdent: "NAME",
                                description: "Logo beside the greeting, by name or number: \(names)\n(default: \(Logo.defaultName), the app icon where the terminal can show images).\nSee --logo-list")
        listFlag = flags.option(nil, "logo-list", description: "Show what this terminal supports and every logo, then quit")
    }

    /// Whether `--logo-list` was given.
    var listRequested: Bool { listFlag.wasSet }

    /// Prints the chosen logo with the three lines of `text` beside it. Returns whether the
    /// terminal's background is dark (asked in the same go, for the colors of the diagnostics);
    /// `nil` when the terminal didn't say.
    @discardableResult
    func show(beside text: [String]) -> Bool? {
        let name = logoFlag.value ?? Logo.defaultName
        let logo = Logo.named(name) ?? {
            FileHandle.standardError.write(Data("hs2: unknown logo '\(name)', see --logo-list\n".utf8))
            return Logo.named(Logo.defaultName)!
        }()
        let terminal = TerminalQuery.run(images: logo.isAppIcon, version: false, background: true)
        if logo.isDoubleHeight && !terminal.doubleSizeLines {
            FileHandle.standardError.write(Data("hs2: this terminal isn't known to draw double-height lines, showing the \(Logo.fallbackName) logo\n".utf8))
            draw(Logo.named(Logo.fallbackName)!, beside: text, terminal: terminal)
            return terminal.isDarkBackground
        }
        draw(logo, beside: text, terminal: terminal)
        return terminal.isDarkBackground
    }

    /// Prints what the terminal supports, then every logo beside `text`.
    func showList(beside text: [String]) {
        let terminal = TerminalQuery.run(images: true, version: true, background: true)
        print(SGR.dim + "── Terminal ──" + SGR.reset)
        for (label, value) in terminal.report { print("  " + label.padding(toLength: 22, withPad: " ", startingAt: 0) + value) }
        for (number, logo) in zip(1..., Logo.all) {
            print()
            let isDefault = logo.name == Logo.defaultName ? " (default)" : ""
            print(SGR.dim + "── \(number)  \(logo.name)\(isDefault): \(logo.summary) ──" + SGR.reset)
            if logo.isDoubleHeight && !terminal.doubleSizeLines {
                print("  not available: this terminal isn't known to draw double-height lines")
                continue
            }
            draw(logo, beside: text, terminal: terminal)
        }
    }

    private func draw(_ logo: Logo, beside text: [String], terminal: TerminalInfo) {
        switch logo.art {
        case let .rows(rows, width):
            // The text starts at a fixed column: some characters (⛏) take one column or two
            let column = "\u{1B}[\(width + 5)G"
            for (row, line) in zip(rows, text) { print(" " + row + SGR.reset + column + line) }
        case let .doubleHeight(line):
            // Make room first: some terminals keep the double-height mark at its screen row while
            // the text scrolls on, so it would land on the next line
            print("\n\n\u{1B}[2A", terminator: "")
            print("\u{1B}#3" + line + SGR.reset)
            print("\u{1B}#4" + line + SGR.reset)
            for line in text { print(line) }
        case let .appIcon(fallback):
            if let format = terminal.imageFormat, let png = AppIcon.png() {
                print("\n\n\n\u{1B}[3A", terminator: "")
                AppIcon.draw(png, rows: 3, format: format)
                for line in text { print("\u{1B}[9G" + line) }
            } else if let fallback = Logo.named(fallback) {
                draw(fallback, beside: text, terminal: terminal)
            }
        }
    }
}

// MARK: - App icon

private enum ImageFormat { case iTerm2, kitty }

private enum AppIcon {
    /// The app's icon as PNG, from the bundle hs2 is in (or the app next to it in a build folder).
    static func png() -> Data? {
        guard let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        let dir = exe.deletingLastPathComponent()
        let candidates = [
            dir.deletingLastPathComponent().appendingPathComponent("Resources/AppIcon.icns"),
            dir.appendingPathComponent("Hammerspoon 2.app/Contents/Resources/AppIcon.icns"),
        ]
        guard let url = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // The size closest to 256 pixels: sharp enough for three rows, small to send
        let index = (0..<CGImageSourceGetCount(source)).min { a, b in
            abs(width(source, a) - 256) < abs(width(source, b) - 256)
        } ?? 0
        guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    private static func width(_ source: CGImageSource, _ index: Int) -> Int {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
    }

    /// Draws `png` `rows` high at the cursor and leaves the cursor where it was.
    static func draw(_ png: Data, rows: Int, format: ImageFormat) {
        let base64 = png.base64EncodedString()
        switch format {
        case .iTerm2:
            print("\u{1B}7\u{1B}]1337;File=inline=1;height=\(rows);preserveAspectRatio=1:\(base64)\u{07}\u{1B}8", terminator: "")
        case .kitty:
            // Sent in chunks of 4096; C=1 keeps the cursor still, q=2 silences the replies
            var chunks = stride(from: 0, to: base64.count, by: 4096).map { start -> Substring in
                let from = base64.index(base64.startIndex, offsetBy: start)
                return base64[from..<(base64.index(from, offsetBy: 4096, limitedBy: base64.endIndex) ?? base64.endIndex)]
            }
            let first = chunks.removeFirst()
            print("\u{1B}_Gf=100,a=T,r=\(rows),C=1,q=2,m=\(chunks.isEmpty ? 0 : 1);\(first)\u{1B}\\", terminator: "")
            for (i, chunk) in chunks.enumerated() {
                print("\u{1B}_Gm=\(i == chunks.count - 1 ? 0 : 1);\(chunk)\u{1B}\\", terminator: "")
            }
        }
    }
}

// MARK: - What the terminal supports

private struct TerminalInfo {
    var program: String?
    var version: String?
    var xtversion: String?
    var kittyGraphics = false
    var deviceAttributes: [Int] = []
    /// The background color from OSC 11, red, green and blue from 0 to 1; `nil` without an answer.
    var background: (red: Double, green: Double, blue: Double)?

    /// Whether the background is dark (relative luminance below one half); `nil` if unknown.
    var isDarkBackground: Bool? {
        background.map { 0.2126 * $0.red + 0.7152 * $0.green + 0.0722 * $0.blue < 0.5 }
    }

    /// iTerm2's image protocol can't be asked for: known terminals only.
    var iTerm2Images: Bool {
        ["iTerm.app", "WezTerm", "WarpTerminal"].contains(program ?? "")
            || ProcessInfo.processInfo.environment["LC_TERMINAL"] == "iTerm2"
    }

    /// Double-height lines can't be asked for either: the cursor position on such a line is the
    /// same as on any other in Terminal.app and iTerm2, so known terminals only.
    var doubleSizeLines: Bool {
        let env = ProcessInfo.processInfo.environment
        return ["Apple_Terminal", "iTerm.app", "mintty"].contains(program ?? "")
            || env["LC_TERMINAL"] == "iTerm2" || env["XTERM_VERSION"] != nil
    }

    /// The image format to use: iTerm2's needs no reply, so it comes first where it's known to work.
    var imageFormat: ImageFormat? { iTerm2Images ? .iTerm2 : kittyGraphics ? .kitty : nil }

    var report: [(String, String)] {
        let yes = "yes", no = "no"
        return [
            ("Program", [program, version].compactMap { $0 }.joined(separator: " ").ifEmpty("–")),
            ("Name and version", xtversion ?? "– (no answer)"),
            ("kitty graphics", kittyGraphics ? "\(yes), confirmed by a test query" : no),
            ("iTerm2 images", iTerm2Images ? "\(yes), known terminal" : "unknown, can't be asked"),
            ("Double-height lines", doubleSizeLines ? "\(yes), known terminal" : "unknown, can't be asked"),
            ("Device attributes", DeviceAttributes.describe(deviceAttributes)),
            ("Background", background.map { color in
                let hex = [color.red, color.green, color.blue].map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
                return "#\(hex), \(isDarkBackground == true ? "dark" : "light")"
            } ?? "– (no answer)"),
            ("Logo shown by default", imageFormat.map { "icon, the app icon (\($0 == .kitty ? "kitty" : "iTerm2") protocol)" } ?? "boxed"),
        ]
    }
}

private extension String {
    func ifEmpty(_ replacement: String) -> String { isEmpty ? replacement : self }
}

private enum DeviceAttributes {
    private static let levels = [1: "VT100", 6: "VT102", 62: "VT220", 63: "VT320", 64: "VT420", 65: "VT510"]
    private static let features = [
        1: "132 columns", 2: "printer", 3: "ReGIS graphics", 4: "sixel graphics", 6: "selective erase",
        7: "soft fonts", 8: "user-defined keys", 9: "national character sets", 15: "technical characters",
        16: "locator port", 17: "terminal state interrogation", 18: "user windows", 21: "horizontal scrolling",
        22: "ANSI color", 28: "rectangular editing", 29: "ANSI text locator", 52: "clipboard (OSC 52)",
    ]

    /// `[62, 22, 52]` → "VT220: ANSI color, clipboard (OSC 52)".
    static func describe(_ attributes: [Int]) -> String {
        guard let level = attributes.first else { return "– (no answer)" }
        let name = levels[level] ?? "level \(level)"
        // A VT100's 2 means its "advanced video option" (bold, blink, underline, inverse)
        let rest = attributes.dropFirst().map { level == 1 && $0 == 2 ? "advanced video" : features[$0] ?? "\($0)" }
        let codes = "[?" + attributes.map(String.init).joined(separator: ";") + "c]"
        return (rest.isEmpty ? name : name + ": " + rest.joined(separator: ", ")) + "  " + SGR.dim + codes + SGR.reset
    }
}

/// Asks the terminal through stdin and stdout. Each query is followed by "primary device attributes",
/// which every terminal answers, so one that ignores a query doesn't make us wait. Typed-input
/// echo is off meanwhile, late replies are read away, and the line is cleared afterwards: a
/// terminal that doesn't know a query may print it as text.
private enum TerminalQuery {
    /// Asks only what's needed: `images` for the app icon, `version` for the terminal's name,
    /// `background` for its background color (OSC 11).
    static func run(images: Bool, version: Bool, background: Bool) -> TerminalInfo {
        let env = ProcessInfo.processInfo.environment
        var info = TerminalInfo(program: env["TERM_PROGRAM"], version: env["TERM_PROGRAM_VERSION"])
        // Known to show iTerm2 images: no need to ask for kitty's
        let askKitty = images && (version || !info.iTerm2Images)
        guard askKitty || version || background,
              isatty(STDIN_FILENO) == 1, isatty(STDOUT_FILENO) == 1, let tty = TTY() else { return info }
        defer { tty.finish() }

        if askKitty {
            let kitty = tty.ask("\u{1B}_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\u{1B}\\")
            info.kittyGraphics = kitty.contains("_Gi=31;OK")
            info.deviceAttributes = parseDeviceAttributes(kitty)
        }
        if background {
            info.background = parseBackground(tty.ask("\u{1B}]11;?\u{1B}\\"))
        }
        if version {
            let version = tty.ask("\u{1B}[>0q")
            if let start = version.range(of: "\u{1B}P>|"), let end = version.range(of: "\u{1B}\\", range: start.upperBound..<version.endIndex) {
                info.xtversion = String(version[start.upperBound..<end.lowerBound])
            }
        }
        return info
    }

    /// The color of an OSC 11 reply in `text`, "ESC ] 11 ; rgb:RRRR/GGGG/BBBB" (1 to 4 hex digits
    /// each, ended by BEL or ST), as fractions from 0 to 1.
    static func parseBackground(_ text: String) -> (red: Double, green: Double, blue: Double)? {
        guard let start = text.range(of: "\u{1B}]11;rgb:") else { return nil }
        let parts = text[start.upperBound...].prefix { $0.isHexDigit || $0 == "/" }.split(separator: "/")
        guard parts.count == 3 else { return nil }
        let values = parts.compactMap { part -> Double? in
            guard (1...4).contains(part.count), let value = Int(part, radix: 16) else { return nil }
            return Double(value) / Double((1 << (4 * part.count)) - 1)
        }
        return values.count == 3 ? (values[0], values[1], values[2]) : nil
    }

    /// The numbers of the last "ESC [ ? … c" reply in `text`.
    private static func parseDeviceAttributes(_ text: String) -> [Int] {
        guard let start = text.range(of: "\u{1B}[?", options: .backwards),
              let end = text[start.upperBound...].firstIndex(of: "c") else { return [] }
        return text[start.upperBound..<end].split(separator: ";").compactMap { Int($0) }
    }
}

private nonisolated final class TTY {
    // stdin, not /dev/tty: macOS's poll() doesn't work on /dev/tty
    private let fd = STDIN_FILENO
    private var saved = termios()

    init?() {
        guard unsafe tcgetattr(fd, &saved) == 0 else { return nil }
        var raw = saved
        raw.c_lflag &= ~tcflag_t(ICANON | ECHO)
        // read() returns at once with what's there, also if poll() is wrong about it
        withUnsafeMutableBytes(of: &raw.c_cc) { cc in
            unsafe cc[Int(VMIN)] = 0
            unsafe cc[Int(VTIME)] = 0
        }
        _ = unsafe tcsetattr(fd, TCSANOW, &raw)
    }

    /// Sends `query` and the device-attributes request; returns what came back, up to and with
    /// the device attributes, or whatever arrived within half a second.
    func ask(_ query: String) -> String {
        send("\r" + query + "\u{1B}[c")
        var reply = ""
        let deadline = Date().addingTimeInterval(0.5)
        while Date() < deadline, !hasDeviceAttributes(reply) {
            reply += receive(timeout: deadline.timeIntervalSinceNow)
        }
        return reply
    }

    /// Reads late replies away, clears the line and restores the terminal.
    func finish() {
        _ = receive(timeout: 0.05)
        send("\r\u{1B}[2K")
        _ = unsafe tcsetattr(fd, TCSANOW, &saved)
    }

    private func hasDeviceAttributes(_ text: String) -> Bool {
        guard let start = text.range(of: "\u{1B}[?", options: .backwards) else { return false }
        return text[start.upperBound...].contains("c")
    }

    private func send(_ text: String) {
        let bytes = Array(text.utf8)
        _ = bytes.withUnsafeBufferPointer { unsafe write(STDOUT_FILENO, $0.baseAddress, $0.count) }
    }

    private func receive(timeout: TimeInterval) -> String {
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        guard unsafe poll(&descriptor, 1, Int32(max(0, timeout) * 1000)) > 0,
              descriptor.revents & Int16(POLLIN) != 0 else { return "" }
        var buffer = [UInt8](repeating: 0, count: 256)
        let count = buffer.withUnsafeMutableBufferPointer { unsafe read(fd, $0.baseAddress, $0.count) }
        return count > 0 ? String(decoding: buffer[..<count], as: UTF8.self) : ""
    }
}
