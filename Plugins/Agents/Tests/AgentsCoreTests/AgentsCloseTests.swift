import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// Closing a session: ✕ in the title line and by each open session in the
/// menu; every ✕ asks first (11-25)
@Suite("Closing a session", .serialized)
@MainActor
struct AgentsCloseTests {
    final class Said {
        var lines: [String] = []
        var cards: [JSONValue] { lines.compactMap { JSONValue.line(Substring($0))?["card"] } }
    }

    func app(delay: String = "0") -> (AgentsApp, URL, Said) {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", delay, 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-close-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let said = Said()
        return (AgentsApp(home: home, emit: { said.lines.append($0) }), home, said)
    }

    func head(_ said: Said) -> [JSONValue] {
        said.cards.last?["rows"]?.array?.first?["bar"]?["items"]?.array ?? []
    }

    /// The fake CLI's turn asks to run a command: allowed until the turn ends.
    func allowUntilIdle(_ conversation: Conversation) async throws {
        try await until("idle") {
            guard let claude = conversation.claude else { return false }
            for ask in claude.asks { claude.answer(ask, with: .allow) }
            return claude.state == .idle && claude.lastSent != nil
        }
    }

    func closeAsk(_ said: Said, for conversation: Conversation) -> JSONValue? {
        let rows = said.cards.last?["rows"]?.array ?? []
        return rows.compactMap { $0["ask"] }.first { $0["id"]?.string == "close-" + conversation.id.uuidString }
    }

    @Test("✕ in the title line and by each open session in the menu; every ✕ asks here, naming the session")
    func asksFirst() async throws {
        let (app, home, said) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        await app.newConversation(in: home, provider: .claude)
        let first = try #require(app.conversations.first)
        let second = try #require(app.conversations.last)
        let claude = try #require(first.claude)
        try await until("idle") { claude.state == .idle && second.claude?.state == .idle }
        app.render()

        let items = head(said)
        #expect(items.contains { $0["button"]?["id"]?.string == "close" && $0["button"]?["label"]?.string == "✕" })
        let menu = try #require(items.compactMap { $0["menu"] }.first)
        let buttons = menu["options"]?.array?.compactMap { $0["button"]?["id"]?.string } ?? []
        #expect(Set(buttons) == ["close:" + first.id.uuidString, "close:" + second.id.uuidString])

        // By the menu: the one not shown — asked about here, without switching to it.
        let shown = try #require(app.selected?.id)
        let other = shown == first.id ? second : first
        await app.handle(#"{"event":"press","id":"close:\#(other.id.uuidString)"}"#)
        #expect(app.conversations.contains { $0.id == other.id }, "not closed without asking")
        #expect(app.selected?.id == shown, "the one shown stays shown")
        let asked = try #require(closeAsk(said, for: other))
        #expect(asked["title"]?.string == "Close «" + other.title + "»? The conversation stays in the history")
        #expect(asked["detail"] == nil, "said in the question: a detail is drawn as a command")
        #expect(asked["buttons"]?.array?.compactMap { $0["label"]?.string } == ["Close", "Keep it"])
        await app.handle(#"{"event":"press","id":"closenow:\#(other.id.uuidString)"}"#)
        #expect(!app.conversations.contains { $0.id == other.id })
        try await until("the closed one's CLI ends") { other.claude?.isEnded == true }

        // By the title line: the one shown.
        await app.handle(#"{"event":"press","id":"close"}"#)
        #expect(app.conversations.count == 1)
        await app.handle(#"{"event":"press","id":"closenow:\#(shown.uuidString)"}"#)
        #expect(app.conversations.isEmpty)
        #expect(app.selected == nil)
        app.render()
        #expect(!head(said).contains { $0["button"]?["id"]?.string == "close" }, "nothing to close: no ✕")
    }

    @Test("a session in a turn asks first: Keep it keeps it, Stop and close closes it")
    func asksWhileWorking() async throws {
        let (app, home, said) = app(delay: "0.3")
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        conversation.send("Look at the folder")
        try await until("working") { claude.state == .working }

        await app.handle(#"{"event":"press","id":"close"}"#)
        #expect(app.conversations.count == 1, "not closed in a turn without asking")
        app.render()
        let ask = try #require(closeAsk(said, for: conversation))
        #expect(ask["title"]?.string == "«" + conversation.title + "» сейчас работает — остановить и закрыть? Разговор останется в истории")
        #expect(ask["buttons"]?.array?.compactMap { $0["id"]?.string }
                    == ["closenow:" + conversation.id.uuidString, "keepopen:" + conversation.id.uuidString])

        await app.handle(#"{"event":"press","id":"keepopen:\#(conversation.id.uuidString)"}"#)
        #expect(app.confirmingClose == nil && app.conversations.count == 1)

        await app.handle(#"{"event":"press","id":"close"}"#)
        await app.handle(#"{"event":"press","id":"closenow:\#(conversation.id.uuidString)"}"#)
        #expect(app.conversations.isEmpty)
        try await until("its CLI ends") { claude.isEnded }
    }

    @Test("«Новый с итогом» closes the old session: at once when idle, asked about first in a turn")
    func freshClosesTheOld() async throws {
        let (app, home, said) = app(delay: "0.3")
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let old = try #require(app.conversations.first)
        try await until("idle") { old.claude?.state == .idle }

        await app.handle(#"{"event":"press","id":"ctx:fresh"}"#)
        try await until("the new one is shown") { app.selected.map { $0.id != old.id } ?? false }
        try await until("the old one is closed") { !app.conversations.contains { $0.id == old.id } }
        #expect(app.conversations.count == 1)
        try await until("its CLI ends") { old.claude?.isEnded == true }

        // In a turn: asked about, as ✕ asks — not stopped behind the person's back.
        let busy = try #require(app.selected)
        try await allowUntilIdle(busy)
        busy.send("Look at the folder")
        try await until("working") { busy.claude?.state == .working }
        await app.handle(#"{"event":"press","id":"ctx:fresh"}"#)
        try await until("the new one is shown") { app.selected.map { $0.id != busy.id } ?? false }
        try await until("asked") { app.confirmingClose == busy.id }
        #expect(app.conversations.contains { $0.id == busy.id }, "not closed in a turn without asking")
        app.render()
        #expect(closeAsk(said, for: busy) != nil)
    }

    @Test("«Новый с итогом» starts the new chat by itself: under the old name, the summary told with a first message, said in the log")
    func freshStartsByItself() async throws {
        let (app, home, _) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let old = try #require(app.conversations.first)
        try await until("idle") { old.claude?.state == .idle }
        old.send("Look at the folder")
        try await allowUntilIdle(old)
        old.first.name("Smart home map", from: .model)

        await app.handle(#"{"event":"press","id":"ctx:fresh"}"#)
        try await until("the new one is shown") { app.selected.map { $0.id != old.id } ?? false }
        let fresh = try #require(app.selected)
        try await until("its first message sent without the person") { fresh.claude?.lastSent != nil }
        let sent = try #require(fresh.claude?.lastSent)
        #expect(sent.text == "Go on from where the conversation stopped")
        let told = try #require(sent.payload)
        #expect(told.hasPrefix("This goes on from the conversation «Smart home map». What happened in it:"))
        #expect(told.contains("Person: Look at the folder"))
        #expect(told.contains("[What was said and done in it"))
        #expect(!told.contains("another assistant"), "the same assistant, a new conversation")
        #expect(told.hasSuffix("Go on from where the conversation stopped"))
        #expect(fresh.title == "Smart home map", "not a name made up from «Go on…»")

        try await allowUntilIdle(fresh)
        try await until("the name is kept") {
            fresh.first.nameKey.flatMap { app.names.entries[$0]?.name } == "Smart home map"
        }
        let log = try String(contentsOf: home.appendingPathComponent(".udeck/agents/agents.log"), encoding: .utf8)
        #expect(log.contains("fresh «Smart home map»: new conversation \(fresh.id.uuidString)"))
        #expect(log.contains("first message sent"))
    }
}
