import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

@Suite("A chat behind a bot that stopped listening (Q283)", .serialized)
@MainActor
struct ListenersTests {
    /// A chat idle with a transcript of a bot's: thirty turns begun by its inbox, watched anew ten times.
    func listening() async throws -> (app: AgentsApp, session: ChatSession, home: URL) {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-listeners")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let app = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: AgentsTasksTests.Awake()))
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let session = try #require(app.conversations.first?.claude)
        try await until("idle") { session.state == .idle }
        session.send("answer the shop's customers")
        try await finish(session)
        let id = try #require(session.sessionID)
        let folder = session.account.folder(home: home).appendingPathComponent("projects/lab")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let notes = (0..<30).map { index in
            #"{"type":"user","message":{"role":"user","content":"<task-notification>\n<task-id>b\#(index / 3)</task-id>\n<summary>Monitor event: \"shop bot inbox\"</summary>"}}"#
        }
        try notes.joined(separator: "\n").write(to: folder.appendingPathComponent(id + ".jsonl"), atomically: true, encoding: .utf8)
        return (app, session, home)
    }

    /// The turn under way, its permission given.
    func finish(_ session: ChatSession) async throws {
        try await until("at work") { session.state != .idle || !session.asks.isEmpty }
        try await until("the turn's end") {
            if let ask = session.asks.first { session.answer(ask, with: .allow) }
            return session.state == .idle && session.asks.isEmpty
        }
    }

    func told(_ session: ChatSession) -> Int {
        session.items.filter { if case .user(_, let text) = $0 { return text.hasPrefix(AgentsApp.revivalLeads[3]) } else { return false } }.count
    }

    @Test("idle five minutes with nothing running, it is told to listen again, once, and the feed says so; having started nothing, it is left — after a start of Agents too")
    func again() async throws {
        let (app, session, home) = try await listening()
        defer { try? FileManager.default.removeItem(at: home) }
        let now = Date()
        await app.lookAfterListeners(now: now)
        await app.lookAfterListeners(now: now + 240)
        #expect(told(session) == 0, "what it runs may be on its way")
        await app.lookAfterListeners(now: now + 301)
        #expect(told(session) == 1)
        #expect(session.items.contains { if case .note(_, let text) = $0 { return text == "listener-revived:shop bot inbox" } else { return false } })
        try await finish(session)
        await app.lookAfterListeners(now: now + 400)
        await app.lookAfterListeners(now: now + 1200)
        #expect(told(session) == 1, "it answered and listens to nothing: it was asked to stop")
        #expect(Unlistening.load(home: home) == [try #require(session.sessionID)])
        app.listeners = [:]
        await app.lookAfterListeners(now: now + 2000)
        await app.lookAfterListeners(now: now + 4000)
        #expect(told(session) == 1)
        for agent in app.conversations.flatMap(\.agents.values) { await agent.close() }
    }

    @Test("while it listens, while it works and with the setting off nothing is said")
    func left() async throws {
        let (app, session, home) = try await listening()
        defer { try? FileManager.default.removeItem(at: home) }
        let now = Date()
        // Its own task runs: it listens, whatever was said before.
        app.unlistening = [try #require(session.sessionID)]
        session.send("[rich] [task] watch")
        try await until("the task") { session.state == .idle && session.backgroundTasks.count == 1 }
        await app.lookAfterListeners(now: now)
        await app.lookAfterListeners(now: now + 600)
        #expect(told(session) == 0 && app.unlistening.isEmpty)
        #expect(!AgentsSettings(environment: ["UDECK_SETTING_REVIVE_LISTENERS": "false"]).bool("revive_listeners", true))
        for agent in app.conversations.flatMap(\.agents.values) { await agent.close() }
    }
}
