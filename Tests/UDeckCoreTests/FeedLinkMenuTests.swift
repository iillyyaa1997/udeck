import Foundation
import Testing
@testable import UDeckCore

@Suite("A feed link's menu")
struct FeedLinkMenuTests {
    let folders: Set<String> = ["/Users/me/Workspace/udeck"]
    func kind(_ text: String) -> FeedLinkMenu.Kind {
        FeedLinkMenu.kind(of: URL(string: text)!) { folders.contains($0) }
    }

    @Test("a file:, a folder, a site, anything else; a file's line from #L")
    func kinds() {
        #expect(kind("file:///Users/me/Workspace/udeck/notes.md#L12") == .file(path: "/Users/me/Workspace/udeck/notes.md", line: 12))
        #expect(kind("file:///Users/me/Workspace/udeck/notes.md#L12-L20") == .file(path: "/Users/me/Workspace/udeck/notes.md", line: 12))
        #expect(kind("file:///Users/me/a%20b.md") == .file(path: "/Users/me/a b.md", line: nil), "a space in the path")
        #expect(kind("file:///Users/me/Workspace/udeck") == .folder(path: "/Users/me/Workspace/udeck"))
        #expect(kind("https://nexusmods.com") == .site("https://nexusmods.com"))
        #expect(kind("mailto:me@example.com") == .site("mailto:me@example.com"))
        #expect(kind("agents://session/1") == .other("agents://session/1"))
    }

    @Test("a file: the editor, Quick Look, Finder as a click with its keys; the path copied and put in the field — when there is one")
    func file() {
        let items = FeedLinkMenu.items(for: .file(path: "/a/notes.md", line: 3), hasField: true)
        #expect(items.map(\.phrase) == [.feedLinkOpenInEditor, .feedLinkQuickLook, .feedLinkShowInFinder, .feedLinkCopyPath,
                                         .feedLinkPutInTheField])
        #expect(items.map(\.action) == [.open(keys: []), .open(keys: ["option"]), .open(keys: ["command"]),
                                         .copy("/a/notes.md"), .putInTheField("/a/notes.md")])
        #expect(FeedLinkMenu.items(for: .file(path: "/a/notes.md", line: nil), hasField: false).map(\.phrase).last == .feedLinkCopyPath,
                "no field: nothing to put it in")
    }

    @Test("a folder: Finder, copied, put in the field; a site: the browser and copied; anything else: opened by its plugin and copied")
    func others() {
        #expect(FeedLinkMenu.items(for: .folder(path: "/a"), hasField: true).map(\.action)
            == [.open(keys: []), .copy("/a"), .putInTheField("/a")])
        #expect(FeedLinkMenu.items(for: .folder(path: "/a"), hasField: true).first?.phrase == .feedLinkOpenInFinder)
        #expect(FeedLinkMenu.items(for: .site("https://x.org"), hasField: true).map(\.action)
            == [.openInBrowser, .openInWindow, .copy("https://x.org")])
        #expect(FeedLinkMenu.items(for: .site("mailto:me@x.org"), hasField: true).map(\.action)
            == [.openInBrowser, .copy("mailto:me@x.org")], "a mail address is no page")
        #expect(FeedLinkMenu.items(for: .file(path: "/a/r.html", line: nil), hasField: false).map(\.action)
            == [.openInWindow, .openInBrowser, .open(keys: []), .open(keys: ["option"]), .open(keys: ["command"]), .copy("/a/r.html")])
        #expect(FeedLinkMenu.items(for: .other("agents://1"), hasField: true).map(\.action) == [.open(keys: []), .copy("agents://1")])
    }

    @Test("put in the field: after a space, unless it is empty or ends in one")
    func put() {
        #expect(FeedLinkMenu.put("/a/b.md", after: "") == "/a/b.md")
        #expect(FeedLinkMenu.put("/a/b.md", after: "look at") == "look at /a/b.md")
        #expect(FeedLinkMenu.put("/a/b.md", after: "look at ") == "look at /a/b.md")
        #expect(FeedLinkMenu.put("/a/b.md", after: "line one\n") == "line one\n/a/b.md")
    }

    @Test("every item said in both languages")
    func said() {
        for phrase in [Phrase.feedLinkOpenInEditor, .feedLinkQuickLook, .feedLinkShowInFinder, .feedLinkOpenInFinder, .feedLinkCopyPath,
                       .feedLinkPutInTheField, .feedLinkOpenInBrowser, .feedLinkCopyAddress, .feedLinkOpen, .feedLinkOpenInWindow] {
            #expect(!Strings(.english)(phrase).isEmpty && !Strings(.russian)(phrase).isEmpty)
            #expect(Strings(.english)(phrase) != Strings(.russian)(phrase) || phrase == .feedLinkQuickLook)
        }
    }
}
