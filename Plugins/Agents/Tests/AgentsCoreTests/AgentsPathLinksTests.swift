import Foundation
import Testing
@testable import AgentsCore

/// Paths in answers made links, and what a click does (uDeck 0.9.27, the
/// operator's «1» to question 205).
@Suite("Paths in answers")
@MainActor
struct AgentsPathLinksTests {
    func folder() throws -> URL {
        let folder = testHome("agents-paths")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Sources/Views"), withIntermediateDirectories: true)
        try "x".write(to: folder.appendingPathComponent("Sources/Views/MessageEditor.swift"), atomically: true, encoding: .utf8)
        try "x".write(to: folder.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
        return folder
    }

    @Test("a path that exists becomes a file link with its line; one that does not, and versions, stay text")
    func links() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let base = URL(fileURLWithPath: folder.standardizedFileURL.path).absoluteString
        let text = "Причина в Sources/Views/MessageEditor.swift:154 — см. (notes.md). Вышла 0.9.24, а a/b.c нет."
        let linked = PathLinks.linkNow(text, folder: folder)
        #expect(linked == "Причина в [Sources/Views/MessageEditor.swift:154](\(base)Sources/Views/MessageEditor.swift#L154)"
            + " — см. ([notes.md](\(base)notes.md)). Вышла 0.9.24, а a/b.c нет.")
    }

    @Test("in backticks it stays code inside the link; fenced code and links already written are left alone")
    func code() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let base = URL(fileURLWithPath: folder.standardizedFileURL.path).absoluteString
        #expect(PathLinks.linkNow("Правка в `Sources/Views/MessageEditor.swift:12:3`", folder: folder)
            == "Правка в [`Sources/Views/MessageEditor.swift:12:3`](\(base)Sources/Views/MessageEditor.swift#L12)")
        let fenced = "```\ncat notes.md\n```"
        #expect(PathLinks.linkNow(fenced, folder: folder) == fenced)
        let written = "[сайт](https://example.com/a.b) и https://example.com/a.b, [нет такого](nothing.md)"
        #expect(PathLinks.linkNow(written, folder: folder) == written)
        let absolute = folder.appendingPathComponent("notes.md").path
        #expect(PathLinks.linkNow("Журнал: \(absolute).", folder: URL(fileURLWithPath: "/"))
            == "Журнал: [\(absolute)](\(base)notes.md).")
    }

    @Test("the .html files an answer speaks of are its pages: each once, only what exists, none from fenced code or a site")
    func pages() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let root = URL(fileURLWithPath: folder.standardizedFileURL.path).path
        for name in ["report.html", "Отчёт за день.htm", "fenced.html"] {
            try "<title>x</title>".write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("folder.html"), withIntermediateDirectories: true)
        let text = """
            Готово: report.html, он же `report.html:12`, ещё [за день](Отчёт%20за%20день.htm#top), folder.html, gone.html,
            notes.md и [сайт](https://example.com/a.html)
            ```
            [x](fenced.html)
            ```
            """
        let linked = PathLinks.linkNow(text, folder: folder)
        #expect(PathLinks.pagesNow(linked, folder: folder) == [root + "/report.html", root + "/Отчёт за день.htm"])
        #expect(PathLinks.pages("без страниц", folder: folder).isEmpty)
    }

    @Test("a link written to a file by its bare path gets the file's link: absolute, encoded, from the folder, with a line (12-04)")
    func written() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try "png".write(to: folder.appendingPathComponent("1-машины.png"), atomically: true, encoding: .utf8)
        let base = URL(fileURLWithPath: folder.standardizedFileURL.path).absoluteString
        let picture = folder.appendingPathComponent("1-машины.png").path
        let encoded = try #require(picture.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed))
        let file = URL(fileURLWithPath: picture).absoluteString
        #expect(PathLinks.linkNow("- [1-машины.png](\(picture)) — список машин", folder: URL(fileURLWithPath: "/"))
            == "- [1-машины.png](\(file)) — список машин")
        #expect(PathLinks.linkNow("[снимок](\(encoded))", folder: URL(fileURLWithPath: "/")) == "[снимок](\(file))")
        #expect(PathLinks.linkNow("[снимок](<\(picture)>)", folder: URL(fileURLWithPath: "/")) == "[снимок](\(file))")
        #expect(PathLinks.linkNow("[заметки](notes.md)", folder: folder) == "[заметки](\(base)notes.md)")
        #expect(PathLinks.linkNow("[строка](Sources/Views/MessageEditor.swift#L12)", folder: folder)
            == "[строка](\(base)Sources/Views/MessageEditor.swift#L12)")
        // And a bare path that reaches a click anyway opens the file.
        let resolved = folder.appendingPathComponent("1-машины.png").standardizedFileURL.path
        #expect(FileOpener.command(encoded, keys: [], editor: "system")! == ("/usr/bin/open", [resolved]))
        #expect(FileOpener.command(picture, keys: ["command"], editor: "system")! == ("/usr/bin/open", ["-R", resolved]))
        #expect(FileOpener.command("/no/such/file.png", keys: [], editor: "system") == nil)
        #expect(FileOpener.command("notes.md", keys: [], editor: "system") == nil, "a relative one is not guessed at a click")
    }

    @Test("a click: the editor at the line, ⌘ Finder, ⌥ Quick Look, a folder in Finder")
    func open() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Sources/Views/MessageEditor.swift").standardizedFileURL.path
        let link = URL(fileURLWithPath: file).absoluteString + "#L154"
        #expect(FileOpener.command(link, keys: [], editor: "vscode")! == ("/usr/bin/open", ["vscode://file" + file + ":154"]))
        #expect(FileOpener.command(link, keys: [], editor: "xcode")! == ("/usr/bin/xed", ["--line", "154", file]))
        #expect(FileOpener.command(link, keys: [], editor: "system")! == ("/usr/bin/open", [file]))
        #expect(FileOpener.command(link, keys: ["command"], editor: "vscode")! == ("/usr/bin/open", ["-R", file]))
        #expect(FileOpener.command(link, keys: ["option"], editor: "vscode")! == ("/usr/bin/qlmanage", ["-p", file]))
        let dir = URL(fileURLWithPath: folder.appendingPathComponent("Sources").path).absoluteString
        #expect(FileOpener.command(dir, keys: [], editor: "vscode")! == ("/usr/bin/open", [folder.appendingPathComponent("Sources").standardizedFileURL.path]))
        #expect(FileOpener.command("https://example.com", keys: [], editor: "vscode") == nil)
        #expect(FileOpener.command("file:///no/such/file", keys: [], editor: "vscode") == nil)
    }
}
