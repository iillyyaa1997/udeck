import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// Each chat has what was typed in it and not sent: the field says whose its
/// text is, and it is the same one for as long as there is the chat.
@Suite("What is typed is the chat's own", .serialized)
@MainActor
struct AgentsDraftTests {
    func app(_ home: URL) -> AgentsApp {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        return AgentsApp(home: home) { _ in }
    }

    func home() throws -> URL {
        let home = testHome("agents-drafts")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        // Each session its own id.
        try Data().write(to: home.appendingPathComponent(".fake-unique-session"))
        return home
    }

    /// uDeck says where the card is, and what it kept for the place.
    func hello(_ app: AgentsApp, keep: String? = nil) async {
        var event: [String: JSONValue] = ["event": "hello", "language": "en", "size": ["columns": 8, "rows": 6]]
        if let keep { event["keep"] = .string(keep) }
        await app.handle(try! JSONValue.object(event).encodedLine())
    }

    /// Whose the field's text is, on the card.
    func draft(_ app: AgentsApp) -> String? {
        AgentsCard.card(for: app)["rows"]?.array?.compactMap { $0["input"]?["draft"]?.string }.first
    }

    func begin(_ app: AgentsApp, in home: URL) async throws -> ChatSession {
        await app.newConversation(in: home, provider: .claude)
        let session = try #require(app.selected?.claude)
        try await until("started") { session.state == .idle }
        return session
    }

    @Test("one for a chat and another for another; the same before its session has an id and after, after a restart, and from the history")
    func stays() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let first = app(home)
        await hello(first)
        let session = try await begin(first, in: home)
        let before = try #require(draft(first))
        #expect(session.sessionID == nil)
        session.send("Hello")
        try await until("its question") { !session.asks.isEmpty }
        session.answer(session.asks[0], with: .allow)
        try await until("its session") { session.state == .idle && session.sessionID != nil }
        #expect(draft(first) == before, "a session's id does not take the text away")
        first.render()
        let kept = Kept.of(try #require(first.selected)), id = try #require(session.sessionID)
        _ = try await begin(first, in: home)
        #expect(draft(first) != before, "another chat's field is its own")
        await first.closeAll()

        // Its transcript, as the real one writes it: to be continued from.
        let folder = home.appendingPathComponent(".claude/projects/-tmp")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let transcript = folder.appendingPathComponent("\(id).jsonl")
        try (#"{"type":"user","sessionId":"\#(id)","cwd":"\#(home.path)","message":{"role":"user","content":"Hello"},"timestamp":"2026-11-22T10:00:00Z"}"#
            + "\n").write(to: transcript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: transcript.path)
        let second = app(home)
        await hello(second, keep: kept)
        #expect(second.selected?.claude?.sessionID == id && draft(second) == before, "after Agents started again")
        second.closeSession(try #require(second.selected?.id))
        await second.closeAll()

        let third = app(home)
        await hello(third)
        await third.handle(#"{"event":"select","id":"history"}"#)
        await third.handle(#"{"event":"select","id":"h:\#(id)"}"#)
        #expect(third.selected?.claude?.sessionID == id && draft(third) == before, "closed, and opened from the history")
        await third.closeAll()
    }

    @Test("a chat nothing was sent in yet is the same one after Agents started again; one closed is not back")
    func notBegun() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let first = app(home)
        await hello(first)
        try await until("the last run's chats back") { first.openRestored }
        let session = try await begin(first, in: home)
        session.chosenModel = "opus"
        let before = try #require(draft(first)), shown = try #require(first.selected)
        let kept = Kept.of(shown)
        first.render()
        await first.closeAll()

        let second = app(home)
        await hello(second, keep: kept)
        #expect(second.selected?.id == shown.id && draft(second) == before)
        #expect(second.selected?.claude?.chosenModel == "opus" && second.selected?.folder.path == home.path)
        try await until("the rest back") { second.openRestored }
        #expect(second.conversations.count == 1, "once, not also from the list of those open")
        try await until("started") { second.selected?.claude?.state == .idle }
        second.closeSession(shown.id)
        second.render()

        // uDeck still keeps it for the place.
        let third = app(home)
        await hello(third, keep: kept)
        try await until("nothing to bring back") { third.openRestored }
        #expect(third.conversations.isEmpty)
    }
}
