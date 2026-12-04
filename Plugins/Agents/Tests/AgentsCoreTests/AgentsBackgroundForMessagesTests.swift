import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// A message written while the turn waits for a long command (12-04, the
/// operator: «лучше если бы это уходило в бекграунд», «обрывать я тоже не
/// хочу»): the command goes to the background — as Ctrl+B — and the message is
/// read at once; nothing is stopped.
@Suite("A message does not wait behind a long command", .serialized)
@MainActor
struct AgentsBackgroundForMessagesTests {
    final class Awake: SleepHolding {
        func hold(named name: String) -> Bool { true }
        func release() {}
        func others() -> [String] { [] }
        var hasALid: Bool { false }
    }

    func start(_ name: String, background: Bool) async throws -> (AgentsApp, Conversation, ChatSession, URL) {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        if background { unsetenv("UDECK_SETTING_BACKGROUND_FOR_MESSAGES") } else {
            setenv("UDECK_SETTING_BACKGROUND_FOR_MESSAGES", "false", 1)
        }
        let home = testHome(name)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        let app = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        return (app, conversation, claude, home)
    }

    func noted(_ claude: ChatSession) -> Bool {
        claude.items.contains { if case .note(_, let text) = $0 { text.hasPrefix("to-background:") } else { false } }
    }

    func said(_ claude: ChatSession, _ text: String) -> Bool {
        claude.items.contains { if case .user(_, let said) = $0 { said == text } else { false } }
    }

    @Test("the command goes to the background and goes on; the message is read at once; nothing is stopped")
    func backgrounded() async throws {
        let after = ChatSession.backgroundAfter
        ChatSession.backgroundAfter = 0.5
        defer { ChatSession.backgroundAfter = after }
        let (app, conversation, claude, home) = try await start("agents-bg-messages", background: true)
        defer { try? FileManager.default.removeItem(at: home) }
        conversation.send("[fg 12] run the tests")
        try await until("the command") { !claude.foregroundTasks.isEmpty }
        let begun = Date()
        conversation.send("И ещё одно")
        #expect(claude.waitingMessages.map(\.text) == ["И ещё одно"])
        try await until("read") { claude.waitingMessages.isEmpty && said(claude, "И ещё одно") }
        #expect(Date().timeIntervalSince(begun) < 10, "read while the command still runs, not after its 12 s")
        #expect(noted(claude), "the feed says the command went to the background")
        let asked = try String(contentsOf: home.appendingPathComponent(".claude/fake-backgrounded"), encoding: .utf8)
        #expect(asked.contains("toolu_fg"), "that command only")
        #expect(asked.split(separator: "\n").count == 1, "asked once")
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(".claude/fake-interrupted").path),
                "no interrupt")
        try await until("the turn ends") {
            for ask in claude.asks { claude.answer(ask, with: .allow) }
            return claude.state == .idle
        }
        #expect(claude.backgroundTasks.map(\.description) == ["Long tests"], "it goes on in the background")
        try await until("it ends", timeout: .seconds(60)) { claude.backgroundTasks.isEmpty }
        #expect(!claude.items.contains { if case .note(_, "stopped") = $0 { true } else { false } })
        _ = app
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("switched off, or with no message waiting, the command is not sent to the background")
    func left() async throws {
        let after = ChatSession.backgroundAfter
        ChatSession.backgroundAfter = 0.5
        defer { ChatSession.backgroundAfter = after }
        let (app, conversation, claude, home) = try await start("agents-bg-off", background: false)
        defer { try? FileManager.default.removeItem(at: home); unsetenv("UDECK_SETTING_BACKGROUND_FOR_MESSAGES") }
        // No message: the command runs to its end.
        conversation.send("[fg 1.5] run the tests")
        try await until("done") {
            for ask in claude.asks { claude.answer(ask, with: .allow) }
            return claude.state == .idle
        }
        // Switched off: the message waits for the command, as before.
        conversation.send("[fg 2] run them again")
        try await until("the command") { !claude.foregroundTasks.isEmpty }
        conversation.send("И ещё одно")
        try await until("read") {
            for ask in claude.asks { claude.answer(ask, with: .allow) }
            return claude.state == .idle && said(claude, "И ещё одно")
        }
        #expect(!noted(claude))
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(".claude/fake-backgrounded").path))
        #expect(claude.items.contains { if case .tool(_, "Bash", _, let result) = $0 { result?.preview.contains("All tests passed") == true } else { false } },
                "the command ran to its end")
        _ = app
        for agent in conversation.agents.values { await agent.close() }
    }
}
