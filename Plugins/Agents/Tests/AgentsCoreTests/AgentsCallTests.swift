import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// The model calls the person (12-05): a turn's end said when it calls, by the
/// net when the person began the turn and it did not, never when the CLI
/// began it by itself — counted, and the model reminded after the net.
@Suite("The person called", .serialized)
@MainActor
struct AgentsCallTests {
    final class Said {
        var lines: [String] = []
        var values: [JSONValue] { lines.compactMap { JSONValue.line(Substring($0)) } }
        var notices: [JSONValue] { values.compactMap { $0["notify"] } }
    }

    /// Not by the environment, which every suite running beside this one reads
    /// (a Codex test saw calls off, CI 47580895123): calls are switched off,
    /// where wanted, by this app's own settings.
    func app() -> (AgentsApp, URL, Said) {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-call")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let said = Said()
        return (AgentsApp(home: home) { said.lines.append($0) }, home, said)
    }

    func counts(_ app: AgentsApp) -> CallCounts {
        app.callStats.days.values.flatMap(\.values).reduce(into: CallCounts()) { all, one in
            all.person += one.person; all.personCalled += one.personCalled; all.net += one.net
            all.background += one.background; all.backgroundCalled += one.backgroundCalled; all.quiet += one.quiet
        }
    }

    /// Until `condition`, the fake's asks allowed as they come: its turns run a command that asks first.
    func untilAllowing(_ what: String, _ claude: ChatSession, _ condition: () -> Bool) async throws {
        try await until(what) {
            for ask in claude.asks { claude.answer(ask, with: .allow) }
            return condition()
        }
    }

    func done(_ said: Said) -> [JSONValue] {
        said.notices.filter { $0["title"]?.string?.hasPrefix("Done — ") == true }
    }

    @Test("a turn of the person's with no call: said by the net, counted, and the model reminded once at its next step")
    func net() async throws {
        let (app, home, said) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        // The tests' claude has no uDeck server: given `call`, as one started by the plugin is.
        claude.calls = true
        conversation.send("Hello")
        try await untilAllowing("the turn's end", claude) { claude.state == .idle && counts(app).person == 1 }
        #expect(done(said).count == 1, "said by the net")
        #expect(counts(app).net == 1 && counts(app).personCalled == 0)
        #expect(conversation.remindCall)
        let reminder = app.nudge(conversation)
        #expect(reminder.text.contains("mcp__udeck__call"), "reminded, by the tool's full name")
        #expect(!app.nudge(conversation).text.contains("mcp__udeck__call"), "once")
        // Kept on disk, by day and model.
        #expect(CallStats.load(home: home) == app.callStats)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("the model calls: its words in the notification there and then, and the turn's end says nothing more")
    func called() async throws {
        let (app, home, said) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        // The tests' claude has no uDeck server: given `call`, as one started by the plugin is.
        claude.calls = true
        conversation.send("Hello")
        let reply = app.mcpReply("call", arguments: ["text": "  0.9.50 is out —\n look at the models' menu  "], callers: [],
                                 chat: conversation.id.uuidString)
        #expect(!reply.isError)
        #expect(done(said).last?["body"]?.string == "0.9.50 is out — look at the models' menu", "one line, trimmed")
        try await untilAllowing("the turn's end", claude) { claude.state == .idle && counts(app).person == 1 }
        #expect(done(said).count == 1, "not said again at the end")
        #expect(counts(app).personCalled == 1 && counts(app).net == 0)
        #expect(!conversation.remindCall)
        // No words: refused.
        #expect(app.mcpReply("call", arguments: ["text": "  "], callers: [], chat: conversation.id.uuidString).isError)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("a turn the CLI began by itself and nobody called at the end of ends quietly, counted")
    func quiet() async throws {
        let (app, home, said) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        // The tests' claude has no uDeck server: given `call`, as one started by the plugin is.
        claude.calls = true
        conversation.send("Hello [notice-turn]")
        try await untilAllowing("the CLI's own turn's end", claude) { claude.state == .idle && counts(app).background == 1 }
        #expect(counts(app).person == 1 && counts(app).net == 1)
        #expect(counts(app).quiet == 1 && counts(app).backgroundCalled == 0)
        #expect(done(said).count == 1, "the person's turn said by the net; the CLI's own, not at all")
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("calls switched off: every turn's end said, the CLI's own too, as before 12-05; the tool refused")
    func off() async throws {
        let (app, home, said) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.handle(#"{"event":"settings","settings":{"call_to_notify":false}}"#)
        #expect(!app.callEnabled)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        // The tests' claude has no uDeck server: given `call`, as one started by the plugin is.
        claude.calls = true
        conversation.send("Hello [notice-turn]")
        try await untilAllowing("the CLI's own turn's end", claude) { claude.state == .idle && done(said).count == 2 }
        #expect(!conversation.remindCall)
        #expect(app.mcpReply("call", arguments: ["text": "done"], callers: [], chat: conversation.id.uuidString).isError)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("a chat started before `call` — its claude without it: every turn's end said, as before; no reminder; the tool refused")
    func cannotCall() async throws {
        let (app, home, said) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        #expect(!claude.calls, "started without uDeck's server here: no `call`")
        conversation.send("Hello [notice-turn]")
        try await untilAllowing("the CLI's own turn's end", claude) { claude.state == .idle && done(said).count == 2 }
        #expect(counts(app) == CallCounts(), "not counted: the counts are of the new rule only")
        #expect(!conversation.remindCall)
        #expect(app.mcpReply("call", arguments: ["text": "done"], callers: [], chat: conversation.id.uuidString).isError)
        // A keeper's record says whether its claude was given `call`; one of before, nothing — it cannot.
        #expect(Keeper.calls(["--allowedTools", "mcp__udeck__status,mcp__udeck__call"]))
        #expect(!Keeper.calls(["--allowedTools", "mcp__udeck__status,mcp__udeck__offer_fresh"]))
        let old = #"{"id":"a","pid":1,"claudePid":2,"folder":"/","started":0,"version":1}"#
        #expect(try JSONDecoder().decode(Keeper.Record.self, from: Data(old.utf8)).calls == nil)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("an idle chat that cannot call is one to start anew; not one that can, waits, or runs more than the limit watcher")
    func restartable() async throws {
        let (app, home, said) = app()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        conversation.send("Hello")
        try await untilAllowing("the turn's end", claude) { claude.state == .idle && claude.sessionID != nil && done(said).count == 1 }
        #expect(AgentsApp.restartsForCalls(claude, conversation), "idle, cannot call, nothing running")
        let watcher = BackgroundTask(id: "b1", kind: "local_bash", description: "claude limit watcher", toolUseID: nil, startedAt: Date())
        claude.backgroundTasks = [watcher]
        #expect(AgentsApp.restartsForCalls(claude, conversation), "the limit watcher goes with the old claude")
        claude.backgroundTasks = [watcher, BackgroundTask(id: "b2", kind: "local_bash", description: "Бот print-lab", toolUseID: nil,
                                                          startedAt: Date())]
        #expect(!AgentsApp.restartsForCalls(claude, conversation), "anything else running: left alone")
        claude.backgroundTasks = []
        claude.calls = true
        #expect(!AgentsApp.restartsForCalls(claude, conversation), "it can call")
        claude.calls = false
        // The tests have no keeper's binary: none is started anew here.
        app.restartIdleForCalls(now: Date().addingTimeInterval(600))
        #expect(app.restartingForCalls == nil && app.restartedForCalls.isEmpty)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("the server: `call` listed and told of with --call, allowed without asking — Claude and Codex")
    func server() throws {
        #expect(UDeckMCP.tools(status: true, fresh: true, call: true).compactMap { $0["name"]?.string } == ["here", "chats", "status", "offer_fresh", "call"])
        #expect(!UDeckMCP.tools(status: true, fresh: true).contains { $0["name"]?.string == "call" })
        #expect(UDeckMCP.instructions(status: false, call: true).contains("call — позвать человека"))
        #expect(UDeckMCP.codexInstructions(status: false, call: true).contains("call — позвать человека"))
        let config = AgentsApp.mcpConfig(executable: URL(fileURLWithPath: "/x/agents"), socket: "/s", call: true)
        #expect(config.contains("\"--call\""))
        #expect(AgentsApp.claudeAllowed(status: true, call: true) == ["--allowedTools", "mcp__udeck__status,mcp__udeck__call"])
        let codex = AgentsApp.codexMCPConfig(executable: URL(fileURLWithPath: "/x/agents"), socket: "/s", chat: UUID(), call: true)
        #expect(codex["mcp_servers"]?["udeck"]?["tools"]?["call"]?["approval_mode"]?.string == "approve")
        let listed = try #require(UDeckMCP.respond(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#, call: true) { _, _ in nil })
        #expect(listed.contains("\"call\""))
    }

    @Test("counts by day and model; days past 60 let go")
    func stats() {
        var stats = CallStats()
        let day = Date(timeIntervalSince1970: 1_796_500_000)
        stats.note(model: "Opus 5.5", byThePerson: true, called: true, at: day)
        stats.note(model: "Opus 5.5", byThePerson: true, called: false, at: day)
        stats.note(model: "Opus 5.5", byThePerson: false, called: false, at: day)
        stats.note(model: "Haiku 5.5", byThePerson: false, called: true, at: day)
        let key = CallStats.day(day)
        #expect(stats.days[key]?["Opus 5.5"]?.person == 2 && stats.days[key]?["Opus 5.5"]?.net == 1)
        #expect(stats.days[key]?["Opus 5.5"]?.quiet == 1 && stats.days[key]?["Haiku 5.5"]?.backgroundCalled == 1)
        stats.note(model: "Opus 5.5", byThePerson: true, called: true, at: day.addingTimeInterval(61 * 86_400))
        #expect(stats.days[key] == nil)
        #expect(PersonCall.line(String(repeating: "a", count: 300)).count == PersonCall.longest)
    }
}
