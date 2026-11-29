import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// `/mcp` in the card (11-28, Q229–Q231 «1»): the servers, what each takes of
/// the context and how often it was called; signed in, connected again,
/// switched off and on from the card; a button among the badges while one is
/// down.
@Suite("/mcp in the card", .serialized)
@MainActor
struct AgentsMcpTests {
    final class Awake: SleepHolding {
        func hold(named name: String) -> Bool { true }
        func release() {}
        func others() -> [String] { [] }
        var hasALid: Bool { false }
    }

    @Test("servers, their costs and calls are read as the CLI says them")
    func reading() {
        let servers = McpPanel.servers(.object(["mcpServers": [
            ["name": "claude.ai Claude Docs", "status": "connected", "scope": "claudeai", "tools": [["name": "read"], ["name": "query"]]],
            ["name": "home-assistant", "status": "failed", "scope": "user", "error": "HTTP 403"]]]))
        #expect(servers.map(\.name) == ["claude.ai Claude Docs", "home-assistant"])
        #expect(servers[0].tools == 2 && servers[1].error == "HTTP 403")
        #expect(McpPanel.key("claude.ai Claude Docs") == "claude_ai_Claude_Docs")
        let (costs, context) = McpPanel.costs(.object([
            "totalTokens": 217_000,
            "mcpTools": [["name": "mcp__claude_ai_Claude_Docs__read", "serverName": "claude_ai_Claude_Docs", "tokens": 200, "isLoaded": true],
                         ["name": "mcp__claude_ai_Claude_Docs__query", "serverName": "claude_ai_Claude_Docs", "tokens": 178, "isLoaded": false]],
            "mcpInstructions": [["serverName": "claude.ai Claude Docs", "tokens": 717]]]))
        #expect(context == 217_000)
        #expect(costs["claude_ai_Claude_Docs"] == McpPanel.Cost(tokens: 917, loaded: 1, tools: ["read": 200]),
                "a tool not loaded takes nothing; the instructions count by the server's own name")
        let calls = McpPanel.calls([.tool(id: "1", name: "mcp__plane__workitem", summary: "", result: nil),
                                    .tool(id: "2", name: "mcp__plane__workitem", summary: "", result: nil),
                                    .tool(id: "3", name: "mcp__plane__cycle", summary: "", result: nil),
                                    .tool(id: "4", name: "Bash", summary: "ls", result: nil)])
        #expect(calls["plane"]?.count == 3 && calls["plane"]?.tools == ["workitem": 2, "cycle": 1])
    }

    @Test("why a server failed, in a few words")
    func reasons() {
        let app = AgentsApp(home: FileManager.default.temporaryDirectory) { _ in }
        #expect(AgentsCard.mcpReason("getaddrinfo ENOTFOUND pc-ilya", app) == "Host not found")
        #expect(AgentsCard.mcpReason("ECONNRESET: The socket connection was closed unexpectedly", app) == "Connection reset")
        #expect(AgentsCard.mcpReason("Server rejected the configured Authorization header (HTTP 403)", app) == "Access denied (403)")
        #expect(AgentsCard.mcpReason(nil, app) == "Failed")
    }

    @Test("nine servers: six rows and «N more», so that the field stays in sight")
    func many() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-mcp-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try Data().write(to: home.appendingPathComponent(".fake-mcp-many"))
        let app = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        await app.handle(try JSONValue.object(["event": "submit", "row": "message", "text": "/mcp"]).encodedLine())
        try await until("the list") { claude.mcp?.servers.count == 9 }
        let shown = rows(app).compactMap { $0["bar"]?["id"]?.string }.filter { $0.hasPrefix("mcp-s-") }
        #expect(shown.count == McpPanel.rowsShown)
        #expect(bar(app, "mcp-more")?["items"]?.array?.first?["button"]?["label"]?.string == "3 more")
        await app.handle(#"{"event":"press","id":"mcp:more"}"#)
        try await until("all") { claude.mcp?.all == true }
        #expect(rows(app).compactMap { $0["bar"]?["id"]?.string }.filter { $0.hasPrefix("mcp-s-") }.count == 9)
        #expect(bar(app, "mcp-more")?["items"]?.array?.first?["button"]?["id"]?.string == "mcp:less")
        for agent in conversation.agents.values { await agent.close() }
    }

    func rows(_ app: AgentsApp) -> [JSONValue] { AgentsCard.body(app) }
    func bar(_ app: AgentsApp, _ id: String) -> JSONValue? { rows(app).first { $0["bar"]?["id"]?.string == id }?["bar"] }
    func status(_ app: AgentsApp) -> [JSONValue] { bar(app, "status")?["items"]?.array ?? [] }

    @Test("a server down puts a button among the badges; /mcp opens the list; its buttons do what they say")
    func panel() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-mcp-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        var opened: [URL] = []
        FileOpener.browser = { opened.append($0) }
        defer { FileOpener.browser = { _ in } }
        let app = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        await app.handle(try JSONValue.object(["event": "submit", "row": "message", "text": "[rich] [mcp] look"]).encodedLine())
        try await until("the turn") { claude.state == .idle && !claude.mcpStates.isEmpty }

        // Two down: said among the badges, a click away from the list.
        let alert = try #require(status(app).first { $0["button"]?["id"]?.string == "mcp:open" })
        #expect(alert["button"]?["label"]?.string == "MCP: 2 down")

        await app.handle(try JSONValue.object(["event": "submit", "row": "message", "text": "/mcp"]).encodedLine())
        try await until("the list") { claude.mcp?.servers.count == 3 && claude.mcp?.contextTokens ?? 0 > 0 }
        #expect(!status(app).contains { $0["button"]?["id"]?.string == "mcp:open" }, "no button while the list is open")
        let counts = (bar(app, "mcp-head")?["items"]?.array ?? []).compactMap { $0["badge"]?["text"]?.string }
        #expect(counts == ["1 works", "1 needs a sign-in", "1 failed", "Calls 1"])
        let meter = try #require(rows(app).first { $0["meter"] != nil }?["meter"])
        #expect(meter["caption"]?.string?.hasPrefix("1.3k of") == true, "plane: two loaded tools and its instructions")
        #expect(meter["parts"]?.array?.count == 1)
        let plane = try #require(bar(app, "mcp-s-plane")?["items"]?.array)
        let badge = try #require(plane.first { $0["badge"] != nil }?["badge"])
        #expect(badge["text"]?.string == "1 call · 1.3k")
        #expect(badge["details"]?.array?.first?["kv"]?.array?.first?.string == "workitem")
        #expect(plane.contains { $0["button"]?["id"]?.string == "mcp:off:plane" })
        // Down ones first, each with its button.
        let ids = rows(app).compactMap { $0["bar"]?["id"]?.string }.filter { $0.hasPrefix("mcp-s-") }
        #expect(ids == ["mcp-s-claude_ai_Gmail", "mcp-s-home-assistant", "mcp-s-plane"])
        let failed = try #require(bar(app, "mcp-s-home-assistant")?["items"]?.array)
        #expect(failed.contains { $0["button"]?["id"]?.string == "mcp:reconnect:home-assistant" })
        let reason = try #require(failed.first { $0["badge"] != nil }?["badge"])
        #expect(reason["text"]?.string == "Access denied (403)", "a few words; the error itself on a click")
        #expect(reason["details"]?.array?.first?["text"]?.string == "HTTP 403")

        // Off, then on again.
        await app.handle(#"{"event":"press","id":"mcp:off:plane"}"#)
        try await until("off") { claude.mcp?.servers.first { $0.name == "plane" }?.status == "disabled" }
        #expect(bar(app, "mcp-s-plane")?["items"]?.array?.contains { $0["button"]?["id"]?.string == "mcp:on:plane" } == true)
        await app.handle(#"{"event":"press","id":"mcp:on:plane"}"#)
        try await until("on") { claude.mcp?.servers.first { $0.name == "plane" }?.status == "connected" }

        // A claude.ai connector whose sign-in holds comes back connected; no page opened.
        await app.handle(#"{"event":"press","id":"mcp:login:claude.ai Gmail"}"#)
        try await until("signed in") { claude.mcp?.servers.first { $0.name == "claude.ai Gmail" }?.status == "connected" }
        #expect(opened.isEmpty)

        // Only the ones down.
        await app.handle(#"{"event":"choose","row":"mcp-view","menu":"mcp-show","option":"broken"}"#)
        #expect(rows(app).compactMap { $0["bar"]?["id"]?.string }.filter { $0.hasPrefix("mcp-s-") } == ["mcp-s-home-assistant"])

        // Closed: the button among the badges again, for the one still down.
        await app.handle(#"{"event":"press","id":"mcp:close"}"#)
        try await until("closed") { claude.mcp == nil }
        #expect(!rows(app).contains { $0["bar"]?["id"]?.string == "mcp-head" })
        #expect(status(app).first { $0["button"]?["id"]?.string == "mcp:open" }?["button"]?["label"]?.string == "MCP: 1 down")
        for agent in conversation.agents.values { await agent.close() }
    }
}
