import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// Background tasks (11-29, Q233 «1»): shown among the status badges with a
/// list, Вывод and Остановить; kept on disk; a session continued is told what
/// of them stopped.
@Suite("Background tasks", .serialized)
@MainActor
struct AgentsTasksTests {
    final class Awake: SleepHolding {
        func hold(named name: String) -> Bool { true }
        func release() {}
        func others() -> [String] { [] }
        var hasALid: Bool { false }
    }

    func status(_ app: AgentsApp) -> [JSONValue] {
        AgentsCard.body(app).first { $0["bar"]?["id"]?.string == "status" }?["bar"]?["items"]?.array ?? []
    }

    @Test("a task left running is a badge with its list; its output and Stop work; it is kept on disk until it ends")
    func shown() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-tasks-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        await app.handle(try JSONValue.object(["event": "submit", "row": "message", "text": "[rich] [task] watch"]).encodedLine())
        // The [rich] turn is long: on a loaded machine (load average ~200) over 10 s.
        try await until("the task", timeout: .seconds(30)) { claude.state == .idle && claude.backgroundTasks.count == 1 }

        let badge = try #require(status(app).first { $0["badge"]?["text"]?.string == "◉ Background: 1" }?["badge"])
        let details = try #require(badge["details"]?.array)
        #expect(details.first?["text"]?.string == "Listens to the chat", "what it is, on a line of its own")
        let row = try #require(details.dropFirst().first?["bar"]?["items"]?.array)
        #expect(row.first?["tag"]?.string == "Shell")
        #expect(row.contains { $0["button"]?["id"]?.string == "task:stop:bg1" })
        let id = try #require(claude.sessionID)
        #expect(LiveTasks.load(home: home).sessions[id]?.map(\.id) == ["bg1"], "kept on disk")

        await app.handle(#"{"event":"press","id":"task:out:bg1"}"#)
        try await until("its output") { claude.taskOutputs["bg1"] != nil }
        #expect(claude.taskOutputs["bg1"]?.contains("how is the print?") == true)

        await app.handle(#"{"event":"press","id":"task:stop:bg1"}"#)
        try await until("stopped") { claude.backgroundTasks.isEmpty }
        #expect(!status(app).contains { $0["badge"]?["text"]?.string?.hasPrefix("◉") == true })
        #expect(LiveTasks.load(home: home).sessions[id] == nil, "forgotten once it ended")
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("closing every session on the way out keeps their tasks; continued, a session is told which stopped")
    func revived() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-revive-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let started = Date().addingTimeInterval(-3600)
        var store = LiveTasks()
        store.set([BackgroundTask(id: "bg1", kind: "local_bash", description: "Listens to the printer's chat",
                                  toolUseID: nil, startedAt: started, summary: nil)], for: "s-1", home: home)
        let text = AgentsApp.revivalText(store.sessions["s-1"] ?? [], now: started.addingTimeInterval(3600), russian: true)
        #expect(text.contains("— Listens to the printer's chat (оболочка, шла 1:00:00)"))
        #expect(text.hasSuffix("Запусти заново те, что ещё нужны, и продолжай с того места, где остановился."))

        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = AgentsApp(home: home) { _ in }
        app.reviveTasks(session, resume: "s-1")
        try await until("told") {
            session.items.contains { if case .user(_, let said) = $0 { said.contains("Listens to the printer's chat") } else { false } }
        }
        #expect(LiveTasks.load(home: home).sessions["s-1"] == nil, "told once")
        await session.close()
    }
}
