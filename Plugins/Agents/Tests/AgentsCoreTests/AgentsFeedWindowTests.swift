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
        let home = testHome("agents-feed")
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

    /// Scrolled as a uDeck that draws a window of a feed says it: with the last entry it drew.
    func windowed(_ app: AgentsApp, _ at: String) async throws {
        let entries = try feed(app)
        let event: [String: JSONValue] = ["event": "feed", "at": .string(at), "id": entries.first?["id"] ?? .null,
                                          "last": entries.last?["id"] ?? .null]
        await app.handle(try JSONValue.object(event).encodedLine())
    }

    /// Up one page, and the page there.
    func up(_ app: AgentsApp) async throws {
        try await windowed(app, "top")
        while app.selected?.earlier.loading == true { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test("up to the chat's beginning, 300 at a time, each entry once and in order; down again page by page; back at the newest what was read is let go")
    func wholeChat() async throws {
        // Long answers: more than the 3 MB read as the chat is opened.
        let home = testHome("agents-whole")
        let folder = home.appendingPathComponent(".claude/projects/-tmp-work")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let id = UUID().uuidString.lowercased()
        let output = String(repeating: "a line of what a command said\\n", count: 250)
        let turns = 900
        func line(_ type: String, _ content: String) -> String {
            #"{"type":"\#(type)","sessionId":"\#(id)","cwd":"/tmp","message":{"role":"\#(type)","content":\#(content)},"timestamp":"2026-11-20T10:00:00Z"}"#
        }
        let lines = (0 ..< turns).flatMap { turn in [
            line("user", "\"question \(turn)\""),
            line("assistant", #"[{"type":"tool_use","id":"t\#(turn)","name":"Bash","input":{"command":"ls"}}]"#),
            line("user", #"[{"type":"tool_result","tool_use_id":"t\#(turn)","content":"\#(output)"}]"#),
            line("assistant", #"[{"type":"text","text":"answer \#(turn)"}]"#),
        ] }
        try (lines.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent("\(id).jsonl"), atomically: true, encoding: .utf8)
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        let app = AgentsApp(home: home) { _ in }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.handle(#"{"event":"choose","row":"head","menu":"session","option":"h:\#(id)"}"#)
        let session = try #require(app.selected)
        for _ in 0 ..< 500 where session.earlierNext == nil { try await Task.sleep(for: .milliseconds(20)) }
        let kept = session.feed.count
        #expect(kept < turns * 3, "only the end of it in memory")
        #expect(try feed(app).first?["more"]?.bool == true)

        func questions() throws -> [Int] {
            try feed(app).compactMap { $0["text"]?.string }.filter { $0.hasPrefix("question ") }.compactMap { Int($0.dropFirst(9)) }
        }
        var pages = 0
        while try questions().first != 0, pages < 60 {
            try await up(app)
            pages += 1
            let shown = try questions()
            #expect(shown == Array((shown.first ?? 0) ..< (shown.first ?? 0) + shown.count), "in order, each once")
            #expect(try feed(app).count <= 300)
        }
        #expect(try questions().first == 0, "the chat's beginning, \(pages) pages up")
        let top = try feed(app)
        #expect(top.first?["more"] == nil && top.first?["before"] == nil, "nothing before it")
        #expect((top.last?["after"]?.int ?? 0) > 0, "newer ones held back")

        // Down: a page more below, what was last still there.
        let last = try #require(top.last?["id"]?.string)
        try await windowed(app, "bottom")
        let down = try feed(app)
        #expect(down.contains { $0["id"]?.string == last } && down.last?["id"]?.string != last)
        #expect(down.count <= 300)

        // To the newest: those alone, and nothing more than at first in memory.
        await app.handle(#"{"event":"feed","at":"bottom"}"#)
        #expect(try feed(app).count == 60 && questions().last == turns - 1)
        #expect(session.feed.count == kept && session.earlier.items.isEmpty)
        #expect(try feed(app).first?["more"]?.bool == true, "and up again")
    }
}
