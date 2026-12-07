import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// uDeck's MCP server in every session (Q253 «1»): the model knows where it
/// runs, and sees its chat and the others.
@Suite("uDeck's MCP server", .serialized)
@MainActor
struct UDeckMCPTests {
    final class Said {
        var lines: [String] = []
    }

    func answer(_ line: String, status: Bool = false,
                ask: (String, JSONValue) -> UDeckMCP.Reply? = { _, _ in "text" }) throws -> JSONValue {
        try #require(UDeckMCP.respond(line, status: status, ask: ask).flatMap { JSONValue.line(Substring($0)) })
    }

    @Test("initialize gives the instructions and the version asked for; a notification no answer; tools listed")
    func handshake() throws {
        let hello = try answer(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}"#)
        #expect(hello["id"]?.int == 1)
        #expect(hello["result"]?["protocolVersion"]?.string == "2025-06-18")
        #expect(hello["result"]?["serverInfo"]?["name"]?.string == "udeck")
        #expect(hello["result"]?["capabilities"]?["tools"] != nil)
        let instructions = try #require(hello["result"]?["instructions"]?.string)
        #expect(instructions.contains("uDeck") && instructions.contains("here") && instructions.contains("chats"))
        // A question only by buttons or as the turn's last words (12-06: «задай вопрос, я его не вижу» — the words
        // before a tool call reached nobody).
        #expect(instructions.contains("вопрос человеку задавай кнопками AskUserQuestion"))
        #expect(UDeckMCP.codexInstructions.contains("вопрос человеку задавай последним текстом хода, после всех вызовов инструментов"))
        #expect(UDeckMCP.respond(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#, ask: { _, _ in nil }) == nil)
        let tools = try answer(#"{"jsonrpc":"2.0","id":"t","method":"tools/list"}"#)
        #expect(tools["id"]?.string == "t")
        #expect(tools["result"]?["tools"]?.array?.compactMap { $0["name"]?.string } == ["here", "chats"])
        #expect(tools["result"]?["tools"]?.array?.allSatisfy { $0["inputSchema"]?["type"]?.string == "object" } == true)
        #expect(tools["result"]?["tools"]?.array?.allSatisfy { $0["annotations"]?["readOnlyHint"]?.bool == true } == true,
                "both only read: Codex calls them without asking")
        #expect(try answer(#"{"jsonrpc":"2.0","id":2,"method":"ping"}"#)["result"] == .object([:]))
    }

    @Test("a tool's text comes from Agents; Agents away is an error said in words; an unknown tool or method an error")
    func calls() throws {
        var asked: [String] = []
        let here = try answer(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"here","arguments":{}}}"#) {
            tool, _ in asked.append(tool); return "Чат «Сборка»"
        }
        #expect(asked == ["here"])
        #expect(here["result"]?["content"]?[0]?["type"]?.string == "text")
        #expect(here["result"]?["content"]?[0]?["text"]?.string == "Чат «Сборка»")
        #expect(here["result"]?["isError"] == nil)

        let away = try answer(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"chats"}}"#) { _, _ in nil }
        #expect(away["result"]?["isError"]?.bool == true)
        #expect(away["result"]?["content"]?[0]?["text"]?.string?.contains("restarting") == true)

        #expect(try answer(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"rm"}}"#)["error"]?["code"]?.int == -32602)
        #expect(try answer(#"{"jsonrpc":"2.0","id":6,"method":"resources/list"}"#)["error"]?["code"]?.int == -32601)
        #expect(UDeckMCP.respond("not json", ask: { _, _ in nil }) == nil)
    }

    @Test("Codex is told its own words: no AskUserQuestion, no messages of other sessions; a conversation taken over said")
    func codexWords() {
        let claude = UDeckMCP.instructions, codex = UDeckMCP.codexInstructions
        #expect(claude.contains("AskUserQuestion") && claude.contains("Another Claude session sent a message"))
        #expect(!codex.contains("AskUserQuestion"))
        #expect(!codex.contains("Another Claude session"))
        #expect(!codex.contains("Claude"))
        for words in ["uDeck", "here", "chats", "Новый с итогом", "[This conversation was carried on with another assistant"] {
            #expect(codex.contains(words), "\(words)")
        }
    }

    @Test("a question over the socket: the tool, the processes above the server and the chat's id in, the text back")
    func socket() async throws {
        let path = "/tmp/udeck-mcp-\(UUID().uuidString.prefix(8)).sock"
        let seen = Box()
        let listener = UDeckMCPListener(path: path) { tool, arguments, callers, chat in
            seen.set(tool, callers, chat, arguments)
            return UDeckMCP.Reply("answer to \(tool)", isError: tool == "status")
        }
        try listener.start()
        defer { listener.stop() }
        let text = await Task.detached { UDeckMCP.ask(socket: path, callers: [101, 202], tool: "chats") }.value
        #expect(text == UDeckMCP.Reply("answer to chats"))
        #expect(seen.tool == "chats" && seen.callers == [101, 202] && seen.chat == nil && seen.arguments == .object([:]))
        let chat = UUID().uuidString
        #expect(await Task.detached { UDeckMCP.ask(socket: path, callers: [303], chat: chat, tool: "here") }.value == "answer to here")
        #expect(seen.tool == "here" && seen.callers == [303] && seen.chat == chat)
        // A tool's arguments in, a refusal back as one.
        let refused = await Task.detached {
            UDeckMCP.ask(socket: path, callers: [404], tool: "status", arguments: ["text": "собираю 0.9.40"])
        }.value
        #expect(refused == UDeckMCP.Reply("answer to status", isError: true))
        #expect(seen.arguments?["text"]?.string == "собираю 0.9.40")
        #expect(await Task.detached { UDeckMCP.ask(socket: path + ".none", callers: [], tool: "here") }.value == nil,
                "no Agents listening: nil, said as an error")
        let path2 = listener.path
        #expect(FileManager.default.fileExists(atPath: path2))
    }

    @Test("a second listener does not take a live one's socket, and takes it once that one stops")
    func secondListenerWaits() async throws {
        let path = "/tmp/udeck-mcp-\(UUID().uuidString.prefix(8)).sock"
        let first = UDeckMCPListener(path: path) { tool, _, _, _ in UDeckMCP.Reply("first: \(tool)") }
        let second = UDeckMCPListener(path: path) { tool, _, _, _ in UDeckMCP.Reply("second: \(tool)") }
        try first.start()
        try second.start()
        defer { first.stop(); second.stop() }
        #expect(first.isListening && !second.isListening, "a live listener's name is not taken")
        #expect(await Task.detached { UDeckMCP.ask(socket: path, callers: [], tool: "here") }.value == "first: here")
        first.stop()
        #expect(!FileManager.default.fileExists(atPath: path), "the first took its own name away with it")
        second.claim()
        #expect(second.isListening)
        #expect(await Task.detached { UDeckMCP.ask(socket: path, callers: [], tool: "here") }.value == "second: here")
    }

    @Test("a name taken by a process that ended — a dead socket at the path — is taken back")
    func deadNameTakenBack() async throws {
        let path = "/tmp/udeck-mcp-\(UUID().uuidString.prefix(8)).sock"
        let listener = UDeckMCPListener(path: path) { tool, _, _, _ in UDeckMCP.Reply("back: \(tool)") }
        try listener.start()
        defer { listener.stop() }
        // Another process binds the path and ends without unlinking it (12-07: every chat's tools refused).
        let stolen = UDeckMCPListener(path: path) { _, _, _, _ in UDeckMCP.Reply("") }
        unlink(path)
        try stolen.start()
        #expect(stolen.isListening && !listener.isListening)
        stolen.abandon()
        #expect(FileManager.default.fileExists(atPath: path) && !UDeckMCPListener.listens(at: path), "a dead socket")
        #expect(await Task.detached { UDeckMCP.ask(socket: path, callers: [], tool: "here") }.value == nil)
        listener.claim()
        #expect(listener.isListening)
        #expect(await Task.detached { UDeckMCP.ask(socket: path, callers: [], tool: "here") }.value == "back: here")
    }

    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var tool: String?
        private(set) var callers: [Int32] = []
        private(set) var chat: String?
        private(set) var arguments: JSONValue?
        func set(_ tool: String, _ callers: [Int32], _ chat: String?, _ arguments: JSONValue) {
            lock.lock(); defer { lock.unlock() }
            self.tool = tool
            self.callers = callers
            self.chat = chat
            self.arguments = arguments
        }
    }

    @Test("the processes above this one: its parent first")
    func ancestors() {
        let chain = UDeckMCP.ancestors(of: getpid())
        #expect(chain.first == getppid())
    }

    @Test("--mcp-config names the plugin's own binary in its mcp role, with the socket")
    func config() throws {
        let line = AgentsApp.mcpConfig(executable: URL(fileURLWithPath: "/Users/me/.udeck/plugins/agents/agents"),
                                       socket: "/Users/me/.udeck/agents/udeck.sock")
        let config = try #require(JSONValue.line(Substring(line)))
        let server = try #require(config["mcpServers"]?["udeck"])
        #expect(server["type"]?.string == "stdio")
        #expect(server["command"]?.string == "/Users/me/.udeck/plugins/agents/agents")
        #expect(server["args"]?.array?.compactMap(\.string) == ["mcp", "--socket", "/Users/me/.udeck/agents/udeck.sock"])
    }

    @Test("a Codex thread's config names the same binary and socket, and the chat it serves")
    func codexConfig() throws {
        let chat = UUID()
        let config = AgentsApp.codexMCPConfig(executable: URL(fileURLWithPath: "/Users/me/.udeck/plugins/agents/agents"),
                                              socket: "/Users/me/.udeck/agents/udeck.sock", chat: chat)
        let server = try #require(config["mcp_servers"]?["udeck"])
        #expect(server["command"]?.string == "/Users/me/.udeck/plugins/agents/agents")
        #expect(server["args"]?.array?.compactMap(\.string)
            == ["mcp", "--socket", "/Users/me/.udeck/agents/udeck.sock", "--chat", chat.uuidString])
    }

    @Test("a Codex chat: no server without the plugin's own binary (the tests, the lab); with it, uDeck's server and the chat's id; here found by the id, or by its app-server")
    func codexChat() async throws {
        setenv("UDECK_SETTING_CODEX", "\"\(fakeCodex.path)\"", 1)
        let home = testHome("agents-mcp")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let record = home.appendingPathComponent(".fake-codex-record")
        FileManager.default.createFile(atPath: record.path, contents: Data())
        func starts() throws -> [JSONValue] {
            try String(contentsOf: record, encoding: .utf8).split(separator: "\n").compactMap { JSONValue.line($0) }
                .filter { $0["params"]?["ephemeral"]?.bool != true }
        }
        let app = AgentsApp(home: home) { _ in }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .codex)
        try await until("the plain one idle") { app.conversations.first?.codex?.state == .idle }
        let plain = try #require(starts().first)
        #expect(plain["params"]?["config"] == nil && plain["params"]?["developerInstructions"] == nil)

        app.keeperExecutable = URL(fileURLWithPath: "/Users/me/.udeck/plugins/agents/agents")
        await app.newConversation(in: home, provider: .codex)
        let mail = try #require(app.conversations.last)
        await app.newConversation(in: home, provider: .codex)
        let other = try #require(app.conversations.last)
        try await until("idle") { app.conversations.allSatisfy { $0.codex?.state == .idle } }
        mail.first.name("Почта", from: .person)
        other.first.name("Сборка", from: .person)

        let served = try starts().dropFirst()
        #expect(served.count == 2)
        let args = served.compactMap { $0["params"]?["config"]?["mcp_servers"]?["udeck"]?["args"]?.array?.compactMap(\.string) }
        #expect(Set(args) == Set([mail, other].map {
            ["mcp", "--socket", AgentsApp.mcpSocket(home: home), "--chat", $0.id.uuidString, "--status", "--fresh", "--call"]
        }))
        #expect(served.allSatisfy {
            $0["params"]?["config"]?["mcp_servers"]?["udeck"]?["tools"]?["status"]?["approval_mode"]?.string == "approve"
        })
        #expect(served.allSatisfy {
            $0["params"]?["config"]?["mcp_servers"]?["udeck"]?["tools"]?["call"]?["approval_mode"]?.string == "approve"
        })
        #expect(served.allSatisfy {
            $0["params"]?["developerInstructions"]?.string == UDeckMCP.codexInstructions(status: true, fresh: true, call: true)
        })
        // Told at their start: not again at a resume.
        for chat in [mail, other] {
            let key = try #require(chat.first.nameKey)
            #expect(app.names.entries[key]?.told == true)
            #expect(app.codexWords(for: try #require(chat.codex)) == nil)
        }
        let plainKey = try #require(app.conversations.first?.first.nameKey)
        #expect(app.names.entries[plainKey]?.told != true, "no server, no words")
        // A thread begun in the terminal, not told: the words at its resume.
        let resumed = CodexSession(folder: home, threadID: "from-the-terminal")
        #expect(app.codexWords(for: resumed) == UDeckMCP.codexInstructions(status: true, fresh: true, call: true))
        #expect(app.codexWords(for: CodexSession(folder: home)) == UDeckMCP.codexInstructions(status: true, fresh: true, call: true),
                "a new thread: at its start")
        app.names.told(ChatNames.key(.codex, "from-the-terminal"))
        #expect(app.codexWords(for: resumed) == nil)

        #expect(app.mcpAnswer("here", callers: [], chat: mail.id.uuidString).hasPrefix("Чат «Почта»"))
        let pid = try #require(other.codex?.processIdentifier)
        #expect(app.mcpAnswer("here", callers: [999_999, pid]).hasPrefix("Чат «Сборка»"), "no id: its app-server among the callers")
        #expect(app.mcpAnswer("here", callers: [pid], chat: mail.id.uuidString).hasPrefix("Чат «Почта»"), "the id first")
        #expect(app.mcpAnswer("chats", callers: [], chat: mail.id.uuidString).contains("«Сборка»"))
        #expect(app.mcpAnswer("here", callers: [1], chat: UUID().uuidString).contains("не найден"))
        for conversation in app.conversations { for agent in conversation.agents.values { await agent.close() } }
    }

    @Test("here and chats: the chat found by its claude, its state and where it is shown; the others, waiting first")
    func answers() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-mcp")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let asking = try #require(app.conversations.first)
        await app.newConversation(in: home, provider: .claude)
        let shown = try #require(app.conversations.last)
        try await until("idle") { app.conversations.allSatisfy { $0.claude?.state == .idle } }
        asking.first.name("Сертификаты", from: .person)
        shown.first.name("Плагины uDeck", from: .person)
        asking.send("Look at the folder")
        try await until("asks") { asking.current.waiting == 1 }

        let pid = try #require(shown.claude?.processIdentifier)
        let here = app.mcpAnswer("here", callers: [999_999, pid])
        #expect(here.hasPrefix("Чат «Плагины uDeck»"))
        #expect(here.contains("Состояние: готов"))
        #expect(here.contains("Показан: карточка на панели 8×8 клеток"))
        #expect(here.contains("Папка: " + home.path))
        #expect(here.contains("Человек: "))

        let chats = app.mcpAnswer("chats", callers: [pid])
        #expect(chats.hasPrefix("• «Сертификаты» — ждёт человека: разрешение"))
        #expect(!chats.contains("«Плагины uDeck»"), "not itself")

        let theirs = app.mcpAnswer("here", callers: [try #require(asking.claude?.processIdentifier)])
        #expect(theirs.contains("Показан: сейчас нигде"), "the board shows the other one")
        #expect(app.mcpAnswer("here", callers: [1]).contains("не найден"))
        for conversation in app.conversations { for agent in conversation.agents.values { await agent.close() } }
    }
}
