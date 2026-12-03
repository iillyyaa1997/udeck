import Foundation
import Testing
import UDeckPluginFormat
import UDeckPluginFormatFixtures
@testable import UDeckCore

/// What is typed and not sent: each conversation's its own, and there after a
/// restart.
@Suite("What is typed and not sent")
struct FieldDraftsTests {
    func key(_ draft: String?, window: String = "w1") -> String {
        FieldDrafts.key(InputRow(id: "message", draft: draft), plugin: "agents", window: window)
    }

    @Test("each conversation's is its own, in every window; without one, the field's in its window")
    func whose() {
        #expect(key("a") != key("b"))
        #expect(key("a", window: "w1") == key("a", window: "w2"))
        #expect(key(nil, window: "w1") != key(nil, window: "w2"))
        var drafts = FieldDrafts()
        drafts.change(key("a")) { $0.text = "for a" }
        #expect(drafts[key("b")].isEmpty && drafts[key("a")].text == "for a")
        // Sent: nothing is left of it.
        drafts.change(key("a")) { $0.text = "" }
        #expect(drafts == FieldDrafts())
    }

    @Test("a field's text goes to the conversation it is shown for, once its plugin says which — never over one's own")
    func moved() {
        var drafts = FieldDrafts()
        drafts.change(key(nil)) { $0.text = "half a" }
        drafts.move(key(nil), to: key("a"))
        #expect(drafts[key("a")].text == "half a" && drafts[key(nil)].isEmpty)
        drafts.change(key(nil)) { $0.text = "other" }
        drafts.move(key(nil), to: key("a"))
        #expect(drafts[key("a")].text == "half a")
    }

    @Test("kept through a restart: the text, the files still there, the fill had; its owner's alone; a month old, dropped")
    func onDisk() throws {
        let temp = TemporaryDirectory()
        defer { withExtendedLifetime(temp) {} }
        let root = temp.url.appendingPathComponent("home/.udeck")
        #expect(FieldDrafts.load(in: root) == FieldDrafts())
        let file = temp.url.appendingPathComponent("a.png"), gone = temp.url.appendingPathComponent("gone.png")
        try Data().write(to: file)
        var drafts = FieldDrafts()
        drafts.change(key("a")) { $0 = .init(text: "one\ntwo", files: [file, gone], filled: "unsent-1") }
        drafts.change(key("old"), now: Date(timeIntervalSinceNow: -31 * 86_400)) { $0.text = "long ago" }
        drafts.save(in: root)
        let path = FieldDrafts.file(in: root).path
        #expect(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int == 0o600)
        let read = FieldDrafts.load(in: root)
        #expect(read[key("a")].text == "one\ntwo" && read[key("a")].files == [file] && read[key("a")].filled == "unsent-1")
        #expect(read[key("old")].isEmpty)
        // Written again in its place, nothing left beside it.
        read.save(in: root)
        #expect(FieldDrafts.load(in: root) == read)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["drafts.json"])
        // A file that cannot be read is none.
        try Data("{".utf8).write(to: FieldDrafts.file(in: root))
        #expect(FieldDrafts.load(in: root) == FieldDrafts())
    }
}
