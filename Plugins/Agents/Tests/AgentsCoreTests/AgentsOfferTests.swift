import Foundation
import Testing
import UDeckAgents
@testable import AgentsCore

/// A chat's model offers a new one with its summary (Q275 «1»).
@Suite("A new chat offered")
@MainActor
struct AgentsOfferTests {
    @Test("the summary as rows uDeck draws whole: none over 1,000 characters, 24 at most, not a word cut")
    func rows() {
        let words = (0..<2_600).map { "слово\($0)" }.joined(separator: " ")
        let text = String(words.prefix(FreshOffer.longest))
        let rows = FreshOffer.rows(text)
        #expect(rows.count <= 23 && rows.allSatisfy { $0.count <= 1_000 })
        #expect(rows.joined(separator: " ") == text)
        #expect(FreshOffer.rows("short") == ["short"])
        #expect(FreshOffer.rows(String(repeating: "x", count: 16_000)).joined().count == 16_000, "with nowhere to cut")
    }

    @Test("the tool: listed and run without asking unless switched off")
    func tool() {
        func names(_ fresh: Bool) -> [String] { UDeckMCP.tools(status: true, fresh: fresh).compactMap { $0["name"]?.string } }
        #expect(names(true).contains("offer_fresh") && !names(false).contains("offer_fresh"))
        #expect(AgentsApp.claudeAllowed(status: true, fresh: true) == ["--allowedTools", "mcp__udeck__status,mcp__udeck__offer_fresh"])
        let chat = AgentsApp.codexMCPConfig(executable: URL(fileURLWithPath: "/a"), socket: "/s", chat: UUID(), status: false, fresh: true)
        #expect(chat["mcp_servers"]?["udeck"]?["tools"]?["offer_fresh"]?["approval_mode"]?.string == "approve")
        #expect(UDeckMCP.instructions(status: false, fresh: true).contains("offer_fresh"))
    }

    @Test("too early; offered: over the field with the summary to read; not again at once; put aside; taken, a new chat goes on from it alone")
    func offered() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-offer")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home) { _ in }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let chat = try #require(app.conversations.first)
        try await until("idle") { chat.claude?.state == .idle }
        chat.send("[rich] what came out today?")
        try await until("the context known") { app.contextPercent(chat) != nil && chat.claude?.state == .idle }
        let percent = try #require(app.contextPercent(chat))
        let pid = try #require(chat.claude?.processIdentifier)
        func offer(_ summary: String) -> UDeckMCP.Reply {
            app.mcpReply("offer_fresh", arguments: ["summary": .string(summary), "why": "релиз вышел"], callers: [pid])
        }
        #expect(offer("Итог") == UDeckMCP.Reply("context \(percent)%: too early, from 60%", isError: true))
        #expect(AgentsCard.freshRows(chat, app).isEmpty)

        await app.handle(#"{"event":"settings","settings":{"fresh_at":5}}"#)
        #expect(offer("").isError && offer(String(repeating: "x", count: 16_001)).isError)
        #expect(offer("Делаем релиз. Осталось: DMG") == UDeckMCP.Reply("offered: the person decides"))
        let rows = AgentsCard.freshRows(chat, app)
        #expect(rows.first?["bar"]?["items"]?[0]?["badge"]?["text"]?.string
            == "✦ Контекст \(percent)%. Чат предлагает начать новый с итогом: 4 слова")
        let items = rows.last?["bar"]?["items"]?.array ?? []
        #expect(items.compactMap { $0["button"]?["id"]?.string } == ["ctx:offer", "ctx:later"])
        #expect(items[1]["badge"]?["details"]?.array?.compactMap { $0["text"]?.string } == ["релиз вышел", "Делаем релиз. Осталось: DMG"])
        #expect(offer("Другой") == UDeckMCP.Reply("offered 0 turns ago: not again before 10", isError: true))

        await app.handle(#"{"event":"press","id":"ctx:later"}"#)
        #expect(AgentsCard.freshRows(chat, app).isEmpty, "put aside")
        chat.freshOffer?.declined = false
        await app.handle(#"{"event":"press","id":"ctx:offer"}"#)
        try await until("the new chat") { app.conversations.count == 1 && app.conversations.first?.id != chat.id }
        let fresh = try #require(app.conversations.first)
        #expect(fresh.title == chat.title)
        #expect(app.carriedForNaming[fresh.id] == "Делаем релиз. Осталось: DMG", "the model's summary alone")
        for agent in fresh.agents.values { await agent.close() }
        await app.handle(#"{"event":"settings","settings":{"udeck_actions_fresh":false}}"#)
        #expect(app.offerFresh(["summary": "x"], of: fresh).isError)
    }
}
