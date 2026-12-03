import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// Q269 «1» (the mock-up's variant 1): how a session goes is the dot by its
/// name — blue while it works, orange while it waits for the person, green
/// when it is done — and what it does, the line above the field, the time
/// said once; no «Работает 3:10» or «Готово» among the badges.
@Suite("The work said in one place", .serialized)
@MainActor
struct AgentsWorkLineTests {
    final class Said {
        var lines: [String] = []
        var lastCard: JSONValue? { lines.reversed().compactMap { JSONValue.line(Substring($0))?["card"] }.first }
    }

    func rows(_ said: Said) -> [JSONValue] { said.lastCard?["rows"]?.array ?? [] }
    func bar(_ said: Said, _ id: String) -> JSONValue? {
        rows(said).compactMap { $0["bar"] }.first { $0["id"]?.string == id }
    }
    func dot(_ said: Said) -> String? {
        bar(said, "head")?["items"]?.array?.compactMap { $0["title"] }.first?["tone"]?.string
    }
    func badges(_ said: Said) -> [String] {
        bar(said, "status")?["items"]?.array?.compactMap { $0["badge"]?["text"]?.string } ?? []
    }
    func live(_ said: Said) -> JSONValue? { bar(said, "live")?["items"]?.array?.first?["badge"] }

    @Test("working: a blue dot, the line above the field with the time once; waiting: an orange dot and the question, no line; done: a green dot")
    func states() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-work")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":10},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        app.render()
        #expect(dot(said) == "ok", "done: green")
        #expect(!badges(said).contains { $0.hasPrefix("Готово") || $0.hasPrefix("Работает") || $0.hasPrefix("Ждёт") }, "\(badges(said))")

        // Working: the dot blue, what it does above the field.
        await app.handle(#"{"event":"submit","row":"message","text":"Look at the folder"}"#)
        try await until("the turn") { claude.state == .working }
        app.render()
        #expect(dot(said) == "info", "working: blue")
        #expect(!badges(said).contains { $0.hasPrefix("Работает") }, "\(badges(said))")
        let line = try #require(live(said))
        #expect(line["tone"]?.string == "info" && line["busy"] == true)
        let text = line["text"]?.string ?? ""
        #expect(text.components(separatedBy: "всего").count <= 2, "the turn's time once: \(text)")

        // Waiting for the person: the dot orange, the question says it — no line.
        try await until("the ask") { !claude.asks.isEmpty }
        app.render()
        #expect(dot(said) == "wait", "waiting: orange")
        #expect(live(said) == nil, "the question with its buttons says it")
        #expect(!badges(said).contains { $0.hasPrefix("Ждёт тебя") }, "\(badges(said))")

        // Done: green again, nothing above the field.
        for ask in claude.asks { claude.answer(ask, with: .allow) }
        try await until("the turn's end") { claude.state == .idle }
        app.render()
        #expect(dot(said) == "ok")
        #expect(live(said) == nil)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("the model's own line, said through uDeck's server as claude calls it: ✦, its words, the step with its time, the turn's — in one line")
    func said() async throws {
        let agents = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build/debug/agents")
        try #require(FileManager.default.isExecutableFile(atPath: agents.path), "build the agents product first")
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        // Short: a socket's path has 104 bytes.
        let home = URL(fileURLWithPath: "/tmp/ws-" + UUID().uuidString.prefix(8), isDirectory: true)
        // As on a Mac Agents never ran on: no `.udeck/agents` yet.
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home) { _ in }
        app.keeperExecutable = agents
        app.startMCP()
        #expect(app.mcpListener != nil, "it listens on its first start too")
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":10},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        await app.handle(#"{"event":"submit","row":"message","text":"[say-status building 0.9.41] [busy 3] build it"}"#)
        func line() -> String { AgentsCard.liveRow(conversation, app)?["items"]?[0]?["badge"]?["text"]?.string ?? "" }
        try await until("the line") { line().hasPrefix("✦ building 0.9.41 · Bash 0:0") }
        #expect(line().contains(" · всего 0:0"), "\(line())")
        try await until("the turn's end") { claude.state == .idle }
        #expect(AgentsCard.liveRow(conversation, app) == nil, "gone with the turn")
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("the counter in the title line, when shown, in the dot's colours: working blue, waiting orange, done green")
    func counter() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-work-counter")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":10},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        await app.newConversation(in: home, provider: .claude)
        try await until("both idle") { app.conversations.count == 2 && app.conversations.allSatisfy { $0.current.state == .idle } }
        app.render()
        let counter = try #require(bar(said, "head")?["items"]?.array?.compactMap { $0["badge"] }.first { $0["parts"] != nil })
        let tones = counter["parts"]?.array?.compactMap { $0["tone"]?.string }
        #expect(tones == ["info", "wait", "ok"])
        for conversation in app.conversations {
            for agent in conversation.agents.values { await agent.close() }
        }
    }
}
