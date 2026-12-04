import Foundation

/// A `file:` link clicked in the feed (uDeck 0.9.27): the file in the editor
/// at its line, or with ⌘ in Finder, with ⌥ in Quick Look; a folder in
/// Finder. The editor is the setting's: the Mac's own choice for the file,
/// or VS Code, Xcode, Cursor, Zed by their own ways of opening at a line.
enum FileOpener {
    /// What runs for a link: the program and its arguments.
    static func command(_ link: String, keys: Set<String>, editor: String) -> (String, [String])? {
        guard let url = fileLink(link), url.isFileURL else { return nil }
        let path = url.path
        let line = url.fragment.flatMap { $0.hasPrefix("L") ? Int($0.dropFirst()) : nil }
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &directory) else { return nil }
        if keys.contains("command") { return ("/usr/bin/open", ["-R", path]) }
        if keys.contains("option") { return ("/usr/bin/qlmanage", ["-p", path]) }
        if directory.boolValue { return ("/usr/bin/open", [path]) }
        let at = line.map { ":\($0)" } ?? ""
        switch editor {
        case "vscode": return ("/usr/bin/open", ["vscode://file" + path + at])
        case "cursor": return ("/usr/bin/open", ["cursor://file" + path + at])
        case "zed": return ("/usr/bin/open", ["zed://file" + path + at])
        case "xcode": return line.map { ("/usr/bin/xed", ["--line", String($0), path]) } ?? ("/usr/bin/xed", [path])
        default: return ("/usr/bin/open", [path])
        }
    }

    /// The link as a `file:` URL — also a bare absolute or home path, as a
    /// link written by hand comes when it was not made a `file:` one (12-04:
    /// `/Users/…/1-%D0%BC….png`, nothing opened).
    static func fileLink(_ link: String) -> URL? {
        if let url = URL(string: link), url.scheme != nil { return url }
        var path = link
        var fragment: String?
        if let hash = path.lastIndex(of: "#") {
            fragment = String(path[path.index(after: hash)...])
            path = String(path[..<hash])
        }
        path = path.removingPercentEncoding ?? path
        if path.hasPrefix("~/") { path = FileManager.default.homeDirectoryForCurrentUser.path + String(path.dropFirst(1)) }
        guard path.hasPrefix("/") else { return nil }
        var components = URLComponents(url: URL(fileURLWithPath: path), resolvingAgainstBaseURL: false)
        components?.fragment = fragment
        return components?.url
    }

    /// A web page in the browser: a sign-in page `/mcp` was given (11-28).
    /// Set in tests, where nothing must open.
    nonisolated(unsafe) static var browser: (URL) -> Void = { url in run("/usr/bin/open", [url.absoluteString]) }

    static func openInBrowser(_ url: URL) { browser(url) }

    static func open(_ link: String, keys: Set<String>, editor: String) {
        guard let (program, arguments) = command(link, keys: keys, editor: editor) else { return }
        run(program, arguments)
    }

    private static func run(_ program: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}
