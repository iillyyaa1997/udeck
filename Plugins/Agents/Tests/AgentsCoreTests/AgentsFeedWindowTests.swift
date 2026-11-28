import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// What of a long feed goes to uDeck (11-28, uDeck 0.9.37's `feed` event):
/// the newest entries; scrolled away from them, none dropped above what is
/// read; scrolled to the top, a page of earlier ones; back at the newest,
/// the newest alone again.
@Suite("A long feed's window", .serialized)
@MainActor
struct AgentsFeedWindowTests {
    /// A saved session of `turns` questions and answers, opened to be read.
    func app(turns: Int) async throws -> (AgentsApp, URL) {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-feed-\(UUID().uuidString)")
        let folder = home.appendingPathComponent(".claude/projects/-tmp-work")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID().uuidString.lowercased()
        var lines: [String] = []
        for turn in 0 ..< turns {
            let minute = String(format: "%02d", turn % 60)
            lines.append(#"{"type":"user","sessionId":"\#(id)","cwd":"/tmp","message":{"role":"user","content":"question \#(turn)"},"timestamp":"2026-11-20T10:\#(minute):00Z"}"#)
            lines.append(#"{"type":"assistant","sessionId":"\#(id)","cwd":"/tmp","message":{"role":"assistant","content":[{"type":"text","text":"answer \#(turn)"}]},"timestamp":"2026-11-20T10:\#(minute):30Z"}"#)
        }
        try (lines.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent("\(id).jsonl"), atomically: true,
                                                         encoding: .utf8)
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        let app = AgentsApp(home: home) { _ in }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.handle(#"{"event":"choose","row":"head","menu":"session","option":"h:\#(id)"}"#)
        // Its transcript is read off the main thread.
        for _ in 0 ..< 200 where (app.selected?.feed.count ?? 0) < turns * 2 {
            try await Task.sleep(for: .milliseconds(20))
        }
        return (app, home)
    }

    func feed(_ app: AgentsApp) throws -> [JSONValue] {
        let feeds = AgentsCard.body(app).compactMap { $0["feed"]?.array }
        return try #require(feeds.first)
    }

    func scrolled(_ app: AgentsApp, _ at: String, first: String?) async throws {
        var event: [String: JSONValue] = ["event": "feed", "at": .string(at)]
        if let first { event["id"] = .string(first) }
        await app.handle(try JSONValue.object(event).encodedLine())
    }

    @Test("the newest 60 go, the first saying how many come before; a scroll to the top brings 60 more, back down the newest again")
    func pages() async throws {
        let (app, home) = try await app(turns: 100)
        defer { try? FileManager.default.removeItem(at: home) }
        let session = try #require(app.selected)
        let all = session.feed.count
        #expect(all >= 200)
        var entries = try feed(app)
        #expect(entries.count == 60)
        #expect(entries.first?["before"]?.int == all - 60)
        #expect(entries.suffix(3).contains { $0["text"]?.string == "answer 99" })
        // Away from the newest: the same first entry stays first.
        let first = try #require(entries.first?["id"]?.string)
        try await scrolled(app, "middle", first: first)
        #expect(try feed(app).first?["id"]?.string == first)
        // At the top: a page earlier, and fewer before it.
        try await scrolled(app, "top", first: first)
        entries = try feed(app)
        #expect(entries.count == 120)
        #expect(entries.first?["before"]?.int == all - 120)
        #expect(entries.contains { $0["id"]?.string == first })
        // Back at the newest: the newest alone.
        try await scrolled(app, "bottom", first: nil)
        entries = try feed(app)
        #expect(entries.count == 60)
        #expect(entries.suffix(3).contains { $0["text"]?.string == "answer 99" })
    }

    @Test("no more than uDeck draws, 300, and nothing said before when nothing more can come")
    func most() async throws {
        let (app, home) = try await app(turns: 200)
        defer { try? FileManager.default.removeItem(at: home) }
        let all = try #require(app.selected).feed.count
        for _ in 0 ..< 8 {
            let first = try feed(app).first?["id"]?.string
            try await scrolled(app, "top", first: first)
        }
        let entries = try feed(app)
        #expect(entries.count == min(all, 300))
        #expect(entries.first?["before"] == nil)
    }

    @Test("a short feed says nothing of before")
    func short() async throws {
        let (app, home) = try await app(turns: 10)
        defer { try? FileManager.default.removeItem(at: home) }
        let entries = try feed(app)
        #expect(entries.count == (try #require(app.selected)).feed.count)
        #expect(entries.first?["before"] == nil)
    }
}
