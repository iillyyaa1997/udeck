import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// The model's own line of what it does (Q253, step 2; variant A of page 77,
/// Q263): `status` keeps it with the turn, the list, the peek and the card
/// show it with ✦ in place of «Сейчас: …», and it goes with the turn.
@Suite("The model's status line", .serialized)
@MainActor
struct StatusTests {
    @Test("one line, no Markdown, 60 characters at most")
    func line() {
        #expect(ModelStatus.line("собираю **0.9.40**\nминут 10") == "собираю 0.9.40 минут 10")
        #expect(ModelStatus.line("  # `swift test`   по пакетам ") == "swift test по пакетам")
        #expect(ModelStatus.line("- проверяю udeck_actions_status") == "проверяю udeck_actions_status", "an identifier kept")
        let long = String(repeating: "слово ", count: 20)
        let cut = ModelStatus.line(long)
        #expect(cut.count == ModelStatus.longest && cut.hasSuffix("…"))
        #expect(ModelStatus.line("   ").isEmpty)
    }

    @Test("the step after the line: the tool run or prepared, not one of uDeck's own — Claude's by its prefix, Codex's by its server")
    func tail() {
        #expect(AgentsCard.statusTail(.tool("Bash"), steps: []) == "Bash")
        #expect(AgentsCard.statusTail(.preparing("Edit"), steps: []) == "Edit")
        #expect(AgentsCard.statusTail(.thinking, steps: []) == nil)
        #expect(AgentsCard.statusTail(.tool("mcp__udeck__status"), steps: []) == nil)
        // Codex: «status» or «here» alone, the server in the summary.
        let codex: [FeedItem] = [.tool(id: "1", name: "Shell", summary: "swift build", result: nil),
                                 .tool(id: "2", name: "here", summary: "udeck", result: nil)]
        #expect(AgentsCard.statusTail(.tool("here"), steps: codex) == nil)
        #expect(AgentsCard.statusTail(.tool("status"), steps: [.tool(id: "3", name: "status", summary: "udeck", result: nil)]) == nil)
        #expect(AgentsCard.statusTail(.tool("lookup"), steps: [.tool(id: "4", name: "lookup", summary: "plane", result: nil)]) == "lookup",
                "another server's tool")
        #expect(AgentsCard.statusTail(.tool("Shell"), steps: codex) == "Shell")
    }

    @Test("the server lists status only when it has it, not as only reading, and says when to call it")
    func listed() throws {
        func tools(_ status: Bool) throws -> [JSONValue] {
            let line = try #require(UDeckMCP.respond(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#, status: status) { _, _ in nil })
            return try #require(JSONValue.line(Substring(line))?["result"]?["tools"]?.array)
        }
        #expect(try tools(false).compactMap { $0["name"]?.string } == ["here", "chats"])
        let with = try tools(true)
        #expect(with.compactMap { $0["name"]?.string } == ["here", "chats", "status"])
        let status = try #require(with.last)
        #expect(status["annotations"]?["readOnlyHint"]?.bool == false, "it changes how the chat is shown")
        #expect(status["inputSchema"]?["required"]?.array == ["text"])
        #expect(status["inputSchema"]?["properties"]?["text"]?["maxLength"]?.int == 60)

        let call = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"status","arguments":{"text":"x"}}}"#
        let without = try #require(UDeckMCP.respond(call, status: false) { _, _ in "never" }.flatMap { JSONValue.line(Substring($0)) })
        #expect(without["error"]?["code"]?.int == -32602, "switched off: no such tool")
        var asked: JSONValue?
        let refused = try #require(UDeckMCP.respond(call, status: true) { _, arguments in
            asked = arguments
            return UDeckMCP.Reply("status needs a turn under way", isError: true)
        }.flatMap { JSONValue.line(Substring($0)) })
        #expect(asked?["text"]?.string == "x")
        #expect(refused["result"]?["isError"]?.bool == true)
        #expect(refused["result"]?["content"]?[0]?["text"]?.string == "status needs a turn under way")

        #expect(UDeckMCP.instructions(status: true).contains("status — строка «чем занят»"))
        #expect(!UDeckMCP.instructions(status: false).contains("status"))
        #expect(UDeckMCP.codexInstructions(status: true).hasSuffix(UDeckMCP.statusInstruction))
        #expect(!UDeckMCP.statusInstruction.contains("\n"), "one line")
    }

    @Test("run without asking: Claude by --allowedTools, Codex by the tool's approval_mode; the server told it has status")
    func allowed() throws {
        let agents = URL(fileURLWithPath: "/Users/me/.udeck/plugins/agents/agents")
        #expect(AgentsApp.claudeAllowed(status: true) == ["--allowedTools", "mcp__udeck__status"])
        #expect(AgentsApp.claudeAllowed(status: false).isEmpty)
        let line = AgentsApp.mcpConfig(executable: agents, socket: "/s.sock", status: true)
        #expect(JSONValue.line(Substring(line))?["mcpServers"]?["udeck"]?["args"]?.array?.compactMap(\.string)
            == ["mcp", "--socket", "/s.sock", "--status"])
        let chat = UUID()
        let codex = try #require(AgentsApp.codexMCPConfig(executable: agents, socket: "/s.sock", chat: chat, status: true)["mcp_servers"]?["udeck"])
        #expect(codex["args"]?.array?.compactMap(\.string) == ["mcp", "--socket", "/s.sock", "--chat", chat.uuidString, "--status"])
        #expect(codex["tools"]?["status"]?["approval_mode"]?.string == "approve")
        let plain = try #require(AgentsApp.codexMCPConfig(executable: agents, socket: "/s.sock", chat: chat)["mcp_servers"]?["udeck"])
        #expect(plain["tools"] == nil)
    }

    @Test("the hook: Agents' words to the model as context, nothing when it has none or cannot be reached; Claude's settings run the plugin's binary as it; status in Claude's prompt from the start")
    func hook() throws {
        var asked: (tool: String, arguments: JSONValue)?
        let out = try #require(UDeckMCP.hook(#"{"hook_event_name":"PostToolUse","tool_name":"Bash","session_id":"s"}"#) { tool, arguments in
            asked = (tool, arguments)
            return "Напоминание"
        })
        #expect(asked?.tool == "nudge" && asked?.arguments["tool"]?.string == "Bash" && asked?.arguments["event"]?.string == "PostToolUse")
        let given = JSONValue.line(Substring(out))
        #expect(given?["hookSpecificOutput"]?["hookEventName"]?.string == "PostToolUse")
        #expect(given?["hookSpecificOutput"]?["additionalContext"]?.string == "Напоминание")
        #expect(UDeckMCP.hook("{}") { _, _ in "" } == nil, "nothing to say: nothing printed")
        #expect(UDeckMCP.hook("{}") { _, _ in nil } == nil, "Agents away: quiet")
        #expect(UDeckMCP.hook("not json") { _, _ in UDeckMCP.Reply("x", isError: true) } == nil)

        let settings = JSONValue.line(Substring(AgentsApp.claudeSettings(executable: URL(fileURLWithPath: "/Users/me/it's/agents"),
                                                                         socket: "/s.sock")))
        let hook = settings?["hooks"]?["PostToolUse"]?[0]
        #expect(hook?["matcher"]?.string == "*")
        #expect(hook?["hooks"]?[0]?["type"]?.string == "command")
        #expect(hook?["hooks"]?[0]?["command"]?.string == #"'/Users/me/it'\''s/agents' hook --socket '/s.sock'"#)
        #expect(UDeckMCP.statusTool["_meta"]?["anthropic/alwaysLoad"]?.bool == true, "no ToolSearch first")
    }

    @Test("reminded once in a turn that goes on for a minute with no line of its own — the tool named as Claude has it; not when it said one, nor when switched off")
    func reminded() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        setenv("FAKE_CLAUDE_THINK", "3", 1)
        defer { unsetenv("FAKE_CLAUDE_THINK") }
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-remind-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home) { _ in }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let chat = try #require(app.conversations.first)
        try await until("idle") { chat.claude?.state == .idle }
        let pid = try #require(chat.claude?.processIdentifier)
        func nudge(_ after: TimeInterval, of turn: Date) -> String {
            app.mcpReply("nudge", callers: [pid], now: turn.addingTimeInterval(after)).text
        }
        #expect(app.mcpReply("nudge", callers: [pid]).text.isEmpty, "no turn")

        chat.send("[think] Build it")
        try await until("thinking") { chat.current.state == .working && chat.current.turnStartedAt != nil }
        let turn = try #require(chat.current.turnStartedAt)
        #expect(nudge(30, of: turn).isEmpty, "under a minute")
        let words = nudge(61, of: turn)
        #expect(words.hasPrefix("Напоминание uDeck, не слова человека") && words.contains("mcp__udeck__status"), "\(words)")
        #expect(nudge(90, of: turn).isEmpty, "once a turn, heeded or not")
        try await until("the turn over", timeout: .seconds(20)) {
            if let claude = chat.claude { for ask in claude.asks { claude.answer(ask, with: .allow) } }
            return chat.claude?.state == .idle
        }

        // A turn whose model said its line: no reminder.
        chat.send("[think] Again")
        try await until("thinking again") { chat.current.state == .working && chat.current.turnStartedAt != nil }
        let next = try #require(chat.current.turnStartedAt)
        #expect(!app.mcpReply("status", arguments: ["text": "собираю"], callers: [pid], now: next.addingTimeInterval(5)).isError)
        #expect(nudge(61, of: next).isEmpty)
        // Switched off: none either.
        await app.handle(#"{"event":"settings","settings":{"udeck_actions_status":false}}"#)
        chat.nudgedTurn = nil
        chat.modelStatus = nil
        #expect(nudge(61, of: next).isEmpty)
        for agent in chat.agents.values { await agent.close() }
    }

    @Test("Codex runs no hook: the reminder goes into its running turn as a developer message, once")
    func remindedCodex() async throws {
        setenv("UDECK_SETTING_CODEX", "\"\(fakeCodex.path)\"", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-remind-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let record = home.appendingPathComponent(".fake-codex-record")
        FileManager.default.createFile(atPath: record.path, contents: Data())
        func injected() throws -> [JSONValue] {
            try String(contentsOf: record, encoding: .utf8).split(separator: "\n").compactMap { JSONValue.line($0) }
                .filter { $0["method"]?.string == "thread/inject_items" }
        }
        let app = AgentsApp(home: home) { _ in }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .codex)
        let chat = try #require(app.conversations.first)
        let codex = try #require(chat.codex)
        try await until("idle") { codex.state == .idle }
        chat.send("Look at the folder")
        try await until("its question") { codex.state == .working && !codex.asks.isEmpty }
        let turn = try #require(codex.turnStartedAt)
        app.remindCodex(now: turn.addingTimeInterval(30))
        try await Task.sleep(for: .milliseconds(300))
        #expect(try injected().isEmpty, "under a minute")
        app.remindCodex(now: turn.addingTimeInterval(61))
        app.remindCodex(now: turn.addingTimeInterval(90))
        try await until("given") { (try? injected().count) == 1 }
        try await Task.sleep(for: .milliseconds(300))
        let given = try injected()
        #expect(given.count == 1, "once a turn")
        let item = given.first?["params"]?["items"]?[0]
        #expect(item?["role"]?.string == "developer")
        #expect(item?["content"]?[0]?["text"]?.string?.contains("status сервера udeck") == true)
        for ask in codex.asks { codex.answer(ask, with: "decline") }
        for agent in chat.agents.values { await agent.close() }
    }

    @Test("said in a turn: shown with ✦ in the list and the card, once in 20 s at most, for 30 minutes, gone with the turn; refused outside one and when switched off")
    func shown() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        setenv("FAKE_CLAUDE_THINK", "6", 1)
        defer { unsetenv("FAKE_CLAUDE_THINK") }
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-status-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home) { _ in }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let chat = try #require(app.conversations.first)
        try await until("idle") { chat.claude?.state == .idle }
        let pid = try #require(chat.claude?.processIdentifier)
        func status(_ text: String, at now: Date = Date()) -> UDeckMCP.Reply {
            app.mcpReply("status", arguments: ["text": .string(text)], callers: [pid], now: now)
        }

        #expect(status("собираю 0.9.40") == UDeckMCP.Reply("status needs a turn under way", isError: true))
        #expect(app.mcpReply("status", arguments: .object([:]), callers: [pid]).isError, "no text")

        chat.send("[think] Build it")
        try await until("thinking") { chat.current.state == .working && chat.current.turnStartedAt != nil && chat.current.activity != nil }
        let said = Date()
        #expect(status("собираю **0.9.40**, минут 10", at: said) == UDeckMCP.Reply("shown until the turn ends"))
        #expect(chat.modelStatus?.text == "собираю 0.9.40, минут 10")
        let doing = try #require(AgentsCard.doingNow(chat, app))
        #expect(doing == "✦ собираю 0.9.40, минут 10", "in place of «Сейчас: думает»; no tool to follow it")
        let live = try #require(AgentsCard.liveRow(chat, app)?["items"]?[0]?["badge"])
        #expect(live["text"]?.string?.hasPrefix("✦ собираю 0.9.40, минут 10 ") == true)
        #expect(live["shorter"]?.array?.last?.string?.hasSuffix("✦ собираю 0.9.40, минут 10") == true,
                "the narrowest keeps the line, after the time")

        // More often than once in 20 s: let go without a word.
        #expect(status("уже другое", at: said.addingTimeInterval(5)) == UDeckMCP.Reply("shown until the turn ends"))
        #expect(app.shownStatus(chat) == "собираю 0.9.40, минут 10")
        #expect(status("подписываю", at: said.addingTimeInterval(21)) == UDeckMCP.Reply("shown until the turn ends"))
        #expect(app.shownStatus(chat) == "подписываю")
        // Not said again for 30 minutes: gone.
        #expect(app.shownStatus(chat, now: said.addingTimeInterval(21 + 30 * 60 + 1)) == nil)
        // Taken back.
        #expect(status("", at: said.addingTimeInterval(45)) == UDeckMCP.Reply("taken back"))
        #expect(app.shownStatus(chat) == nil)
        #expect(AgentsCard.doingNow(chat, app)?.hasPrefix("Сейчас: ") == true, "Agents' own line again")
        #expect(status("проверяю", at: said.addingTimeInterval(70)) == UDeckMCP.Reply("shown until the turn ends"))

        // A question to the person says more: the model's line steps aside.
        try await until("asks", timeout: .seconds(20)) { chat.current.activity == .asking }
        #expect(AgentsCard.doingNow(chat, app)?.hasPrefix("✦") == false)
        try await until("the turn over", timeout: .seconds(20)) {
            if let claude = chat.claude { for ask in claude.asks { claude.answer(ask, with: .allow) } }
            return chat.claude?.state == .idle
        }
        // The turn over: gone, and not back in the next one.
        #expect(app.shownStatus(chat) == nil)
        #expect(AgentsCard.doingNow(chat, app) == nil)
        #expect(status("ещё").isError)

        // Switched off: refused, the server not given it.
        await app.handle(#"{"event":"settings","settings":{"udeck_actions_status":false}}"#)
        chat.send("[think] Again")
        try await until("thinking again") { chat.current.state == .working && chat.current.turnStartedAt != nil }
        #expect(status("собираю") == UDeckMCP.Reply("status is switched off in the settings of uDeck's Agents", isError: true))
        #expect(app.shownStatus(chat) == nil)
        for agent in chat.agents.values { await agent.close() }
    }
}
