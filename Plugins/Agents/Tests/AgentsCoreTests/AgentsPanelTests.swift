import Foundation
import Testing
import UDeckAgents
@testable import AgentsCore

/// Under the field, one picker for the session opening a panel of its
/// settings, and Chrome a setting of it (the operator, 11-28: «уже очень
/// много кнопок получается… нужно бы подумать как лучше организовать»).
@Suite("The session's panel under the field, and Chrome", .serialized)
@MainActor
struct AgentsPanelTests {
    final class Said {
        var lines: [String] = []
        var lastCard: JSONValue? {
            lines.reversed().compactMap { JSONValue.line(Substring($0))?["card"] }.first
        }
        var pickers: [JSONValue] {
            lastCard?["rows"]?.array?.compactMap { $0["input"]?["pickers"]?.array }.first ?? []
        }
    }

    func app(chromeNew: Bool = false) throws -> (AgentsApp, URL, Said, URL) {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        if chromeNew { setenv("UDECK_SETTING_CHROME_NEW", "true", 1) } else { unsetenv("UDECK_SETTING_CHROME_NEW") }
        let home = testHome("agents-panel")
        let log = home.appendingPathComponent(".claude/fake-claude-log")
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: log)
        let said = Said()
        return (AgentsApp(home: home) { said.lines.append($0) }, home, said, log)
    }

    func runs(_ log: URL) -> [[String]] {
        ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n")
            .compactMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) }
            // Not the runs that name a chat or ask an account (`--no-session-persistence`, `auth status`).
            .filter { !$0.contains("--no-session-persistence") && !$0.contains("auth") }
    }

    @Test("one picker under the field: the model and the effort in words, a panel of model, effort and Chrome; a pin puts one beside it")
    func panel() async throws {
        let (app, home, said, _) = try app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        try await until("idle") { conversation.claude?.state == .idle }
        app.render()
        #expect(said.pickers.compactMap { $0["id"]?.string } == ["panel"], "nothing pinned: one picker")
        let chip = try #require(said.pickers.first)
        #expect(chip["text"]?.string?.contains(" · ") == true)
        #expect(chip["settings"]?.string == "")
        #expect(chip["marks"] == nil, "Chrome off: no mark")
        let rows = try #require(chip["panel"]?.array)
        #expect(rows.compactMap { $0["id"]?.string } == ["model", "effort", "chrome", "new-model", "new-effort"])
        // A uDeck that does not head a panel's parts: the new chats' rows named so, no headings.
        let headings = rows.compactMap { $0["section"]?.string }
        #expect(headings == [])
        #expect(rows.suffix(2).compactMap { $0["text"]?.string } == ["Модель новых чатов", "Усилие новых чатов"])
        #expect(rows.first { $0["id"]?.string == "model" }?["text"]?.string == "Модель")
        #expect(rows.first { $0["id"]?.string == "model" }?["pin"]?.bool == false)
        let chrome = try #require(rows.first { $0["id"]?.string == "chrome" })
        #expect(chrome["style"]?.string == "switch" && chrome["selected"]?.string == "off")
        #expect(chrome["options"]?.array?.compactMap { $0["id"]?.string } == ["on", "off"])

        await app.handle(#"{"event":"press","id":"pin:model"}"#)
        app.render()
        #expect(said.pickers.compactMap { $0["id"]?.string } == ["model", "panel"], "the pinned model beside the panel's picker")
        #expect(PanelPins.load(home: home).pinned == ["model"], "kept on disk")
        await app.handle(#"{"event":"press","id":"pin:model"}"#)
        app.render()
        #expect(said.pickers.compactMap { $0["id"]?.string } == ["panel"])
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("new chats start with the model and effort chosen under «Новые чаты» — max too, kept by Agents; brought down to what a model offers; one going on from another keeps its own (Q287 «1»)")
    func newChats() async throws {
        // The stand-in Codex: its models' levels, low to xhigh, are among the new chats' too.
        setenv("UDECK_SETTING_CODEX", "\"\(fakeCodex.path)\"", 1)
        let (app, home, said, log) = try app()
        defer {
            try? FileManager.default.removeItem(at: home)
            unsetenv("UDECK_SETTING_CODEX")
        }
        // A uDeck that heads a panel's parts (the release after 0.9.52).
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"ru","fields":["menu.section"]}"#)
        await app.newConversation(in: home, provider: .claude)
        let first = try #require(app.conversations.first)
        try await until("idle") { first.claude?.state == .idle }
        #expect(runs(log).last?.contains("--effort") == false, "nothing chosen: as the CLI has it — \(runs(log))")
        app.render()
        var rows = try #require(said.pickers.last?["panel"]?.array)
        #expect(rows.compactMap { $0["id"]?.string } == ["model", "effort", "chrome", "new-model", "new-effort"])
        #expect(rows.first?["section"]?.string == "Этот чат")
        let model = try #require(rows.first { $0["id"]?.string == "new-model" })
        #expect(model["section"]?.string == "Новые чаты" && model["text"]?.string == "Модель")
        #expect(model["selected"]?.string == "auto")
        let models = model["options"]?.array?.compactMap { $0["id"]?.string } ?? []
        #expect(models.first == "auto" && models.contains("claude:fake") && models.contains("claude:quick"), "\(models)")
        #expect(!models.contains("claude:default"), "the CLI's own default is «Как в Claude Code»")
        #expect(model["options"]?.array?.first?["text"]?.string == "Как в Claude Code")
        let effort = try #require(rows.first { $0["id"]?.string == "new-effort" })
        #expect(effort["section"] == nil && effort["text"]?.string == "Усилие")
        #expect(effort["options"]?.array?.compactMap { $0["id"]?.string } == ["auto", "low", "medium", "high", "xhigh", "max"])
        #expect(effort["options"]?.array?.last?["text"]?.string == "Максимум")

        // Max and Quick, which offers low to high: max is brought down to high.
        await app.handle(#"{"event":"choose","row":"message","menu":"new-effort","option":"max"}"#)
        await app.handle(#"{"event":"choose","row":"message","menu":"new-model","option":"claude:quick"}"#)
        #expect(NewChatDefaults.load(home: home) == NewChatDefaults(model: "claude:quick", effort: "max"), "kept on disk")
        rows = try #require(said.pickers.last?["panel"]?.array)
        #expect(rows.first { $0["id"]?.string == "new-effort" }?["selected"]?.string == "max")
        await app.newConversation(in: home, provider: .claude)
        let second = try #require(app.conversations.last)
        try await until("the second idle") { second.claude?.state == .idle }
        #expect(second.claude?.chosenModel == "quick" && second.claude?.effort == "high")
        var run = try #require(runs(log).last)
        #expect(run.contains("--model") && run.contains("quick") && run.contains("--effort") && run.contains("high"), "\(run)")

        // Fake offers max: a new chat at max.
        await app.handle(#"{"event":"choose","row":"message","menu":"new-model","option":"claude:fake"}"#)
        await app.newConversation(in: home, provider: .claude)
        let third = try #require(app.conversations.last)
        try await until("the third idle") { third.claude?.state == .idle }
        run = try #require(runs(log).last)
        #expect(third.claude?.effort == "max" && run.contains("max"), "\(run)")

        // Going on from another: what was chosen in it goes on.
        app.show(second.id)
        await app.handle(#"{"event":"choose","row":"message","menu":"effort","option":"medium"}"#)
        try await until("medium") { second.claude?.effort == "medium" && second.claude?.state == .idle }
        // The new one takes the old one's place: the old one closes.
        let before = Set([first.id, second.id, third.id])
        app.pressContext("ctx:fresh")
        // It starts by itself with «Продолжи…», a turn the stand-in asks a permission in: started is enough.
        try await until("the one going on") {
            app.conversations.contains { !before.contains($0.id) && $0.claude.map { $0.state != .starting } == true }
        }
        let going = try #require(app.conversations.first { !before.contains($0.id) })
        #expect(going.claude?.chosenModel == "quick" && going.claude?.effort == "medium",
                "\(String(describing: going.claude?.chosenModel)) \(String(describing: going.claude?.effort))")

        // Back to the CLI's.
        await app.handle(#"{"event":"choose","row":"message","menu":"new-effort","option":"auto"}"#)
        await app.handle(#"{"event":"choose","row":"message","menu":"new-model","option":"auto"}"#)
        #expect(NewChatDefaults.load(home: home) == NewChatDefaults())
        for conversation in app.conversations { for agent in conversation.agents.values { await agent.close() } }
    }

    @Test("a model of Codex for new chats: ＋ on the side starts a Codex chat; an effort Codex does not take is brought down or left out")
    func newChatsCodex() async throws {
        let (app, home, said, _) = try app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"ru"}"#)
        await app.handle(#"{"event":"choose","row":"message","menu":"new-model","option":"codex:gpt-test"}"#)
        #expect(app.newChats.provider == .codex && app.newChats.model(for: .codex) == "gpt-test" && app.newChats.model(for: .claude) == nil)
        await app.handle(#"{"event":"press","id":"side:new"}"#)
        let pick = said.lines.reversed().compactMap { JSONValue.line(Substring($0))?["pick"]?["id"]?.string }.first
        #expect(pick?.hasPrefix("new:codex") == true, "\(String(describing: pick))")
        #expect(NewChatDefaults.level("max", offered: ["minimal", "low", "medium", "high", "xhigh"], provider: .codex) == "xhigh")
        #expect(NewChatDefaults.level("minimal", offered: ["low", "medium", "high"], provider: .claude) == "low")
        #expect(NewChatDefaults.level("max", offered: [], provider: .claude) == "max", "unknown models: the CLI says what it does not take")
        #expect(NewChatDefaults.level("max", offered: [], provider: .codex) == nil, "unknown models: Codex's server would fail the turn")
        #expect(NewChatDefaults.level(nil, offered: ["low"], provider: .claude) == nil)
    }

    @Test("Chrome: a new session with it as the setting says; switched off in the panel, it goes on without it")
    func chrome() async throws {
        let (app, home, said, log) = try app(chromeNew: true)
        defer {
            try? FileManager.default.removeItem(at: home)
            unsetenv("UDECK_SETTING_CHROME_NEW")
        }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let session = try #require(conversation.claude)
        try await until("idle") { session.state == .idle }
        #expect(runs(log).last?.contains("--chrome") == true, "the setting for new sessions: \(runs(log))")
        #expect(session.chrome == true)
        app.render()
        #expect(said.pickers.last?["marks"]?.array?.compactMap(\.string) == ["browser"])

        // Before a word was said: started again as it is.
        await app.handle(#"{"event":"choose","row":"message","menu":"chrome","option":"off"}"#)
        try await until("started again") { runs(log).count >= 2 && session.state == .idle }
        #expect(runs(log).last?.contains("--chrome") == false, "\(runs(log))")
        #expect(session.chrome == false)

        // After a turn: continued, with Chrome again.
        conversation.send("hello")
        try await until("the ask") { conversation.current.waiting > 0 }
        await app.handle(#"{"event":"press","id":"allow:\#(try #require(session.asks.first?.requestID))"}"#)
        try await until("a turn") { session.sessionID != nil && session.state == .idle && conversation.current.waiting == 0 }
        await app.handle(#"{"event":"choose","row":"message","menu":"chrome","option":"on"}"#)
        try await until("continued") { runs(log).count >= 3 && session.state == .idle }
        let again = try #require(runs(log).last)
        #expect(again.contains("--resume") && again.contains("--chrome"), "\(again)")
        #expect(Kept(Kept.of(conversation))?.chrome == true, "kept across a restart")
        for agent in conversation.agents.values { await agent.close() }
    }
}
