import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// The app driven by events, over the stand-in CLIs: what the card's buttons
/// and menus do.
@Suite("The app over the stand-ins", .serialized)
@MainActor
struct AgentsAppFlowTests {
    func app() -> (AgentsApp, URL) {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("UDECK_SETTING_CODEX", "\"\(fakeCodex.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-flow")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return (AgentsApp(home: home) { _ in }, home)
    }

    @Test("a question answered from its button; then the conversation moves to Codex and back, each told what it missed")
    func questionThenHandoff() async throws {
        let (app, home) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        guard case .claude(let claude) = conversation.current else { Issue.record("not Claude"); return }
        try await until("idle") { claude.state == .idle }
        conversation.send("Ask me a question")
        try await until("the question") { !claude.asks.isEmpty }
        let request = try #require(claude.asks.first?.requestID)
        await app.handle(#"{"event":"press","id":"opt:\#(request):1"}"#)
        #expect(claude.asks.isEmpty, "the answer took the question away")
        try await until("the turn's end") { claude.state == .idle }
        #expect(claude.lastAnswer.contains("Orange"))

        await app.handle(#"{"event":"choose","row":"message","menu":"model","option":"codex:fake-codex-1"}"#)
        try await until("Codex") { conversation.active == .codex && conversation.codex?.state == .idle }
        #expect(conversation.feed.contains { if case .note(_, let text) = $0.item { text.hasPrefix("handoff:codex|") } else { false } })
        conversation.send("What changed?")
        let codex = try #require(conversation.codex)
        try await until("Codex's approval") { !codex.asks.isEmpty }
        await app.handle(#"{"event":"press","id":"allow:\#(codex.asks[0].requestID)"}"#)
        try await until("Codex's turn") { codex.state == .idle && codex.lastAnswer.contains("Notes.md") }
        #expect(codex.lastAnswer.contains("Notes.md"))

        await app.handle(#"{"event":"choose","row":"message","menu":"model","option":"claude:fake"}"#)
        try await until("Claude again") { conversation.active == .claude }
        let labels = conversation.feed.compactMap(\.label)
        #expect(Set(labels) == ["Claude", "Codex"], "once both answered, each answer says who gave it")
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("⏎⏎: a uDeck that sends a field's Return twice gets «twice» = «Отправить сейчас»; an older one does not")
    func returnTwice() async throws {
        let (app, home) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        guard case .claude(let claude) = conversation.current else { Issue.record("not Claude"); return }
        try await until("idle") { claude.state == .idle }
        let older = try #require(AgentsCard.body(app).compactMap { $0["input"] }.first)
        #expect(older["twice"] == nil, "a uDeck that does not say input.twice gets no twice")
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"ru","fields":["input.twice"]}"#)
        let newer = try #require(AgentsCard.body(app).compactMap { $0["input"] }.first)
        #expect(newer["twice"]?.string == "waiting:now", "⏎⏎ presses what «Отправить сейчас» presses")
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("Codex asks for more permissions: the card says which and why, in the person's language; «Разрешить» grants them")
    func codexPermissionsAsked() async throws {
        let (app, home) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .codex)
        let conversation = try #require(app.conversations.first)
        let codex = try #require(conversation.codex)
        try await until("idle") { codex.state == .idle }
        conversation.send("[permissions] Проверь сеть")
        try await until("the question") { !codex.asks.isEmpty }
        let ask = try #require(AgentsCard.body(app).compactMap { $0["ask"] }.first)
        #expect(ask["title"]?.string == "Просит больше прав")
        #expect(ask["detail"]?.string == "сеть — проверка связи")
        let request = codex.asks[0].requestID
        #expect(ask["buttons"]?.array?.compactMap { $0["id"]?.string } == ["allow:" + request, "deny:" + request],
                "no «В сессии»: codex asks again all the same")
        await app.handle(#"{"event":"press","id":"allow:\#(request)"}"#)
        try await until("the turn's end") { codex.state == .idle && codex.lastAnswer == "GRANTED for the turn." }
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("Codex asks to call an MCP tool: the card names the tool and its server with three buttons; «Разрешить» lets it run")
    func codexToolAsked() async throws {
        let (app, home) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .codex)
        let conversation = try #require(app.conversations.first)
        let codex = try #require(conversation.codex)
        try await until("idle") { codex.state == .idle }
        conversation.send("[mcp] Где я?")
        try await until("the approval") { !codex.asks.isEmpty }
        let ask = try #require(AgentsCard.body(app).compactMap { $0["ask"] }.first)
        #expect(ask["title"]?.string == "Хочет вызвать here сервера udeck")
        #expect(ask["detail"]?.string == "Allow the udeck MCP server to run tool \"here\"?")
        let request = codex.asks[0].requestID
        #expect(ask["buttons"]?.array?.compactMap { $0["id"]?.string } == ["allow:" + request, "always:" + request, "deny:" + request])
        await app.handle(#"{"event":"press","id":"allow:\#(request)"}"#)
        try await until("the turn's end") { codex.state == .idle && codex.lastAnswer.hasPrefix("here:") }
        #expect(codex.asks.isEmpty)
        for agent in conversation.agents.values { await agent.close() }
    }
}
