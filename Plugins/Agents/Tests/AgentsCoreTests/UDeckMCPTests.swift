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

    func answer(_ line: String, ask: (String, JSONValue) -> String? = { _, _ in "text" }) throws -> JSONValue {
        try #require(UDeckMCP.respond(line, ask: ask).flatMap { JSONValue.line(Substring($0)) })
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
        #expect(UDeckMCP.respond(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#, ask: { _, _ in nil }) == nil)
        let tools = try answer(#"{"jsonrpc":"2.0","id":"t","method":"tools/list"}"#)
        #expect(tools["id"]?.string == "t")
        #expect(tools["result"]?["tools"]?.array?.compactMap { $0["name"]?.string } == ["here", "chats"])
        #expect(tools["result"]?["tools"]?.array?.allSatisfy { $0["inputSchema"]?["type"]?.string == "object" } == true)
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

    @Test("a question over the socket: the tool and the processes above the server in, the text back")
    func socket() async throws {
        let path = "/tmp/udeck-mcp-\(UUID().uuidString.prefix(8)).sock"
        let seen = Box()
        let listener = UDeckMCPListener(path: path) { tool, callers in
            seen.set(tool, callers)
            return "answer to \(tool)"
        }
        try listener.start()
        defer { listener.stop() }
        let text = await Task.detached { UDeckMCP.ask(socket: path, callers: [101, 202], tool: "chats") }.value
        #expect(text == "answer to chats")
        #expect(seen.tool == "chats" && seen.callers == [101, 202])
        #expect(await Task.detached { UDeckMCP.ask(socket: path + ".none", callers: [], tool: "here") }.value == nil,
                "no Agents listening: nil, said as an error")
        let path2 = listener.path
        #expect(FileManager.default.fileExists(atPath: path2))
    }

    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var tool: String?
        private(set) var callers: [Int32] = []
        func set(_ tool: String, _ callers: [Int32]) {
            lock.lock(); defer { lock.unlock() }
            self.tool = tool
            self.callers = callers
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

    @Test("here and chats: the chat found by its claude, its state and where it is shown; the others, waiting first")
    func answers() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-mcp-" + UUID().uuidString)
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
