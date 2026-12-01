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
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-panel-" + UUID().uuidString)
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
        #expect(rows.compactMap { $0["id"]?.string } == ["model", "effort", "chrome"])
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
