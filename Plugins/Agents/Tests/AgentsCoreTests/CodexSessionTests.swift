import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

let fakeCodex = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("fake-codex.py")

@Suite("A chat session over a Codex thread", .serialized)
@MainActor
struct CodexSessionTests {
    func started() async throws -> (CodexSession, URL) {
        let folder = testHome("udeck-codex")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let session = CodexSession(folder: folder)
        await session.start(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: [fakeCodex.path, "app-server"],
                            environment: ["PATH": "/usr/bin:/bin"])
        return (session, folder)
    }

    @Test("Codex's requests sorted: an MCP tool's approval, an elicitation of no kind, a method unknown — and the shape of each answer")
    func requestsSorted() throws {
        let message = "Allow the probe MCP server to run tool \"here\"?"
        let tool = CodexInbound(["id": 7, "method": "mcpServer/elicitation/request",
                                 "params": ["serverName": "probe", "message": .string(message), "mode": "form",
                                            "_meta": ["codex_approval_kind": "mcp_tool_call", "persist": ["session", "always"]]]])
        let approval = try #require(tool.approval)
        #expect(approval.kind == .mcpTool(server: "probe", tool: "here", message: message))
        #expect(approval.offersSession)
        #expect(CodexOutbound.decide(approval, "accept") == ["id": 7, "result": ["action": "accept", "content": .object([:])]])
        #expect(CodexOutbound.decide(approval, "acceptForSession")
            == ["id": 7, "result": ["action": "accept", "content": .object([:]), "_meta": ["persist": "session"]]])
        #expect(CodexOutbound.decide(approval, "decline") == ["id": 7, "result": ["action": "decline"]])
        #expect(CodexOutbound.refusal(tool) == nil, "an approval has an answer of its own")

        let once = CodexInbound(["id": 9, "method": "mcpServer/elicitation/request",
                                 "params": ["serverName": "probe", "message": "Allow the probe MCP server to run tool?",
                                            "_meta": ["codex_approval_kind": "mcp_tool_call"]]])
        #expect(once.approval?.offersSession == false, "no session to keep it for unless Codex offers one")
        #expect(once.approval?.kind == .mcpTool(server: "probe", tool: nil, message: "Allow the probe MCP server to run tool?"))

        let colour = CodexInbound(["id": 8, "method": "mcpServer/elicitation/request", "params": ["message": "Pick a colour"]])
        #expect(colour.approval == nil)
        #expect(CodexOutbound.refusal(colour) == ["id": 8, "result": ["action": "decline"]])
        let unknown = CodexInbound(["id": "x", "method": "item/tool/call", "params": .object([:])])
        #expect(unknown.approval == nil)
        #expect(CodexOutbound.refusal(unknown)?["id"] == "x")
        #expect(CodexOutbound.refusal(unknown)?["error"]?["code"]?.int == -32601)
        #expect(CodexOutbound.refusal(CodexInbound(["method": "turn/started", "params": .object([:])])) == nil, "a notification")

        let command = try #require(CodexInbound(["id": 3, "method": "item/commandExecution/requestApproval",
                                                 "params": ["command": "ls"]]).approval)
        #expect(command.offersSession)
        #expect(CodexOutbound.decide(command, "acceptForSession") == ["id": 3, "result": ["decision": "acceptForSession"]])
    }

    @Test("a long thread's turns: the last 30 as it is opened, the rest in pages up to its first, in order")
    func earlierTurns() async throws {
        let folder = testHome("udeck-codex-long")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = CodexSession(folder: folder, threadID: "long-1")
        await session.start(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: [fakeCodex.path, "app-server"],
                            environment: ["PATH": "/usr/bin:/bin"])
        func questions(_ items: [FeedItem]) -> [Int] {
            items.compactMap { if case .user(_, let text) = $0 { Int(text.dropFirst("question ".count)) } else { nil } }
        }
        #expect(questions(session.items) == Array(61...90))
        var all = questions(session.items)
        var next = session.earlier
        while case .turns(let cursor)? = next {
            let page = await session.earlierTurns(after: cursor)
            all = questions(page.items) + all
            next = page.next
        }
        #expect(all == Array(1...90))
        await session.close()
    }

    @Test("an MCP tool Codex asks about: its tool and server asked; allowed for the session it runs and Codex keeps it, declined the turn goes on")
    func mcpToolAsked() async throws {
        let (session, folder) = try await started()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("[mcp] Where am I?")
        try await until("the approval") { !session.asks.isEmpty }
        let ask = try #require(session.asks.first)
        let message = "Allow the udeck MCP server to run tool \"here\"?"
        #expect(ask.ask.kind == .mcpTool(server: "udeck", tool: "here", message: message))
        #expect(ask.title == "here · udeck")
        #expect(ask.summary == message)
        session.answer(ask, with: "acceptForSession")
        try await until("the turn's end") { session.state == .idle }
        #expect(session.asks.isEmpty)
        #expect(session.lastAnswer == "here: Чат «Сборка». Kept for the session.")
        #expect(session.items.contains { if case .tool(_, "here", "udeck", let result) = $0 { result != nil } else { false } })

        session.send("[mcp] Once more")
        try await until("the second approval") { !session.asks.isEmpty }
        session.answer(try #require(session.asks.first), with: "decline")
        try await until("the second turn's end") { session.state == .idle }
        #expect(session.lastAnswer == "All right, I will not call it.")
        await session.close()
    }

    @Test("more permissions asked: the network and the paths read; granted as asked, for the turn or the session, or none")
    func permissionsAsked() throws {
        let asked: JSONValue = ["network": ["enabled": true],
                                "fileSystem": ["write": ["/tmp/out"],
                                               "entries": [["access": "read", "path": ["type": "path", "path": "/etc/hosts"]],
                                                           ["access": "write", "path": ["type": "glob_pattern", "pattern": "/tmp/*.log"]]]]]
        let request = CodexInbound(["id": 5, "method": "item/permissions/requestApproval",
                                    "params": ["threadId": "t", "turnId": "u", "itemId": "i", "cwd": "/tmp", "startedAtMs": 1,
                                               "reason": "проверка связи", "permissions": asked]])
        let ask = try #require(request.approval)
        #expect(ask.kind == .permissions(network: true, write: ["/tmp/out", "/tmp/*.log"], read: ["/etc/hosts"]))
        #expect(!ask.offersSession, "granted for the session, codex asked again all the same")
        #expect(CodexOutbound.refusal(request) == nil, "an approval has an answer of its own")
        #expect(CodexOutbound.decide(ask, "accept") == ["id": 5, "result": ["permissions": asked, "scope": "turn"]])
        #expect(CodexOutbound.decide(ask, "acceptForSession") == ["id": 5, "result": ["permissions": asked, "scope": "session"]])
        #expect(CodexOutbound.decide(ask, "decline") == ["id": 5, "result": ["permissions": .object([:])]])
        #expect(CodexOutbound.decide(ask, "decline")["result"]?["decision"] == nil, "no decision: codex cannot read one there")
        #expect(CodexAsk(requestID: "5", ask: ask).summary == "network, write /tmp/out, write /tmp/*.log, read /etc/hosts — проверка связи")
    }

    @Test("more permissions in a turn: granted for the turn or the session the turn goes on with them; declined it goes on without")
    func permissionsInATurn() async throws {
        let (session, folder) = try await started()
        defer { try? FileManager.default.removeItem(at: folder) }
        for (decision, said) in [("accept", "GRANTED for the turn."), ("acceptForSession", "GRANTED for the session."), ("decline", "DENIED.")] {
            session.send("[permissions] Check the network")
            try await until("the question, \(decision)") { !session.asks.isEmpty }
            let ask = try #require(session.asks.first)
            #expect(ask.ask.kind == .permissions(network: true, write: [], read: []))
            session.answer(ask, with: decision)
            try await until("the turn's end, \(decision)") { session.state == .idle }
            #expect(session.lastAnswer == said)
        }
        await session.close()
    }

    @Test("requests uDeck does not take up are answered at once — an elicitation declined, an unknown method an error — so the turn ends")
    func unknownRequests() async throws {
        let (session, folder) = try await started()
        defer { try? FileManager.default.removeItem(at: folder) }
        var finished = 0
        session.onTurnFinished = { _ in finished += 1 }
        session.send("[unknown] Anything")
        try await until("the turn's end") { session.state == .idle && finished == 1 }
        #expect(session.lastAnswer == "Answered: decline, -32601.")
        #expect(session.asks.isEmpty, "nothing asked of the person")
        await session.close()
    }

    @Test("uDeck's server and words go with the thread's start; at a resume the server again, the words put into its history; none without them")
    func startedWithServer() async throws {
        let folder = testHome("udeck-codex")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let record = folder.appendingPathComponent(".fake-codex-record")
        FileManager.default.createFile(atPath: record.path, contents: Data())
        let environment = ["PATH": "/usr/bin:/bin"]
        let chat = UUID()
        let config = AgentsApp.codexMCPConfig(executable: URL(fileURLWithPath: "/Users/me/.udeck/plugins/agents/agents"),
                                              socket: "/Users/me/.udeck/agents/udeck.sock", chat: chat)
        for threadID in [nil, "saved-thread-1"] {
            let session = CodexSession(folder: folder, threadID: threadID)
            await session.start(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: [fakeCodex.path, "app-server"],
                                environment: environment, config: config, instructions: UDeckMCP.codexInstructions)
            #expect(session.state == .idle)
            #expect(session.toldInstructions)
            await session.close()
        }
        let plain = CodexSession(folder: folder)
        await plain.start(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: [fakeCodex.path, "app-server"],
                          environment: environment)
        #expect(!plain.toldInstructions)
        await plain.close()

        let lines = try String(contentsOf: record, encoding: .utf8).split(separator: "\n").compactMap { JSONValue.line($0) }
        #expect(lines.map { $0["method"]?.string } == ["thread/start", "thread/resume", "thread/inject_items", "thread/start"])
        let start = lines[0]["params"], resume = lines[1]["params"], told = lines[2]["params"], bare = lines[3]["params"]
        #expect(told?["threadId"]?.string == "saved-thread-1")
        #expect(told?["items"] == [["type": "message", "role": "developer",
                                    "content": [["type": "input_text", "text": .string(UDeckMCP.codexInstructions)]]]])
        #expect(start?["cwd"]?.string == folder.path)
        #expect(start?["config"] == config)
        #expect(start?["config"]?["mcp_servers"]?["udeck"]?["args"]?.array?.compactMap(\.string)
            == ["mcp", "--socket", "/Users/me/.udeck/agents/udeck.sock", "--chat", chat.uuidString])
        #expect(start?["developerInstructions"]?.string == UDeckMCP.codexInstructions)
        #expect(resume?["threadId"]?.string == "saved-thread-1")
        #expect(resume?["config"] == config, "Codex keeps no config with the thread: given again")
        #expect(resume?["developerInstructions"] == nil, "Codex takes none at a resume: put into its history instead")
        #expect(bare?["config"] == nil && bare?["developerInstructions"] == nil)
    }

    @Test("a turn: the answer streamed, a command asked about, allowed, its output, the closing words, the context")
    func allowedTurn() async throws {
        let (session, folder) = try await started()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(session.state == .idle)
        #expect(session.models.map(\.value) == ["fake-codex-1", "fake-codex-mini"])
        #expect(session.effort == "medium", "the thread's effort, as the server said")
        session.send("What changed?")
        try await until("the approval") { !session.asks.isEmpty }
        let ask = try #require(session.asks.first)
        #expect(ask.summary == "git status --short")
        session.answer(ask, with: "accept")
        try await until("the turn's end") { session.state == .idle }
        #expect(session.items.contains { if case .tool(_, "Shell", "git status --short", let result) = $0 { result?.preview.contains("Notes.md") == true } else { false } })
        #expect(session.lastAnswer == "One file changed: Notes.md.")
        let percent = try #require(session.contextPercent)
        #expect(abs(percent - 41000.0 / 272000.0 * 100) < 0.01)
        await session.close()
    }

    @Test("what Codex is told can differ from what the feed shows: the conversation handed over")
    func handedText() async throws {
        let (session, folder) = try await started()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("Go on", text: "[This conversation was carried on with another assistant…]\n\nGo on")
        try await until("the answer") { session.items.contains { if case .assistant(_, let text, false) = $0 { text.contains("handed over") } else { false } } }
        #expect(session.items.first == .user(id: { if case .user(let id, _) = session.items.first! { id } else { UUID() } }(), text: "Go on"))
        // The approval comes after the answer's words: waited for, not looked for once.
        try await until("the approval") { !session.asks.isEmpty }
        session.answer(try #require(session.asks.first), with: "decline")
        try await until("the turn's end") { session.state == .idle }
        await session.close()
    }

    func index(_ session: CodexSession, _ match: (FeedItem) -> Bool) throws -> Int {
        let found = session.items.firstIndex(where: match)
        return try #require(found)
    }

    func answers(_ session: CodexSession, _ text: String) -> Int {
        session.items.filter { if case .assistant(_, text, false) = $0 { true } else { false } }.count
    }

    @Test("a message sent while a command waits is steered into the turn: it waits, goes in after the command, one turn")
    func steered() async throws {
        let (session, folder) = try await started()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("What changed?")
        try await until("the approval") { !session.asks.isEmpty }
        session.send("Also say which file")
        #expect(session.waitingMessages.map(\.text) == ["Also say which file"])
        try await Task.sleep(for: .milliseconds(300))
        session.answer(try #require(session.asks.first), with: "accept")
        try await until("the turn's end") { session.state == .idle }
        #expect(session.waitingMessages.isEmpty)
        let command = try index(session) { if case .tool(_, "Shell", _, let result) = $0 { result != nil } else { false } }
        let taken = try index(session) { if case .user(_, "Also say which file") = $0 { true } else { false } }
        let closing = try index(session) { if case .assistant(_, "One file changed: Notes.md.", false) = $0 { true } else { false } }
        #expect(command < taken && taken < closing, "after the command, before the words that follow it")
        #expect(answers(session, "Looking at it.") == 1, "one turn")
        await session.close()
    }

    @Test("a message the turn refuses to take waits for its end, and starts the next turn")
    func refusedSteer() async throws {
        let (session, folder) = try await started()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("What changed?")
        try await until("the approval") { !session.asks.isEmpty }
        session.send("[refuse] and then?")
        try await Task.sleep(for: .milliseconds(300))
        #expect(session.waitingMessages.map(\.text) == ["[refuse] and then?"])
        session.answer(try #require(session.asks.first), with: "accept")
        try await until("the next turn's approval") { answers(session, "Looking at it.") == 2 && !session.asks.isEmpty }
        let closing = try index(session) { if case .assistant(_, "One file changed: Notes.md.", false) = $0 { true } else { false } }
        let taken = try index(session) { if case .user(_, "[refuse] and then?") = $0 { true } else { false } }
        #expect(closing < taken, "after the first turn")
        session.answer(try #require(session.asks.first), with: "decline")
        try await until("the second turn's end") { session.state == .idle }
        #expect(session.waitingMessages.isEmpty)
        await session.close()
    }

    @Test("a turn OpenAI refuses ends at once: its error shown once, the session ready for the next message")
    func refusedTurn() async throws {
        let (session, folder) = try await started()
        defer { try? FileManager.default.removeItem(at: folder) }
        var finished = 0
        session.onTurnFinished = { _ in finished += 1 }
        session.send("[429] What changed?")
        try await until("the turn's end") { session.state == .idle && finished == 1 }
        let error = "exceeded retry limit, last status: 429 Too Many Requests"
        #expect(session.items.filter { if case .note(_, error) = $0 { true } else { false } }.count == 1, "\(session.items)")
        session.send("What changed?")
        try await until("the next turn's approval") { !session.asks.isEmpty }
        session.answer(try #require(session.asks.first), with: "decline")
        try await until("the next turn's end") { session.state == .idle }
        await session.close()
    }

    @Test("a saved thread continued: its turns read back oldest first, then the resume noted; the saved list leaves ephemeral ones out")
    func savedThread() async throws {
        let folder = testHome("udeck-codex")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = CodexSession(folder: folder, title: "Fix the notes", threadID: "saved-thread-1")
        await session.start(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: [fakeCodex.path, "app-server"],
                            environment: ["PATH": "/usr/bin:/bin"])
        let texts = session.items.map { item -> String in
            switch item {
            case .user(_, let text): "user:" + text
            case .assistant(_, let text, _): "assistant:" + text
            case .tool(_, let name, let summary, _): "tool:" + name + " " + summary
            case .note(_, let text): "note:" + text
            case .peer(_, let from, let text): "peer:" + from + " " + text
            }
        }
        #expect(texts == ["user:Fix the notes", "tool:Shell ls", "assistant:Fixed.", "user:and now?", "assistant:Done.", "note:resumed"])
        let saved = await session.savedThreads()
        #expect(saved.map(\.id) == ["saved-thread-1"])
        #expect(saved.first?.title == "Fix the notes")
        await session.close()
    }
}

