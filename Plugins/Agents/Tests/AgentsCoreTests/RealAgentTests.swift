import AppKit
import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// Against the person's own CLIs, only when asked (`REAL_CODEX=1`): one short
/// turn, to see the real protocol where the stand-in may have simplified it.
@Suite("Real agents", .serialized, .enabled(if: ProcessInfo.processInfo.environment["REAL_CODEX"] == "1"))
@MainActor
struct RealAgentTests {
    @Test("a real Codex turn: the answer streams, the turn completes, the context is reported")
    func realCodexTurn() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-codex-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        let codex = try #require(ShellEnvironment.resolve("codex", path: shell["PATH"] ?? ""))
        let session = CodexSession(folder: folder)
        session.effort = "low"
        await session.start(executable: codex, environment: shell)
        #expect(session.state == .idle, "\(session.items)")
        print("models:", session.models.map(\.value), "model:", session.model ?? "-", "effort:", session.effort ?? "-")
        session.send("Reply with exactly one word: ok. Do not run any commands.")
        try await until("the real turn", timeout: .seconds(120)) { session.state == .idle && !session.lastAnswer.isEmpty }
        print("answer:", session.lastAnswer, "context:", session.contextPercent.map { String(format: "%.2f%%", $0) } ?? "-")
        print("items:", session.items.map { item -> String in
            switch item {
            case .user: "user"
            case .assistant(_, let text, let streaming): "assistant(\(text.prefix(20)), streaming: \(streaming))"
            case .tool(_, let name, let summary, _): "tool(\(name) \(summary.prefix(30)))"
            case .note(_, let text): "note(\(text.prefix(60)))"
            case .peer(_, let from, _): "peer(\(from))"
            }
        })
        #expect(session.lastAnswer.lowercased().contains("ok"))
        await session.archive()
        await session.close()
    }

    /// What uDeck's MCP server asked Agents, from another thread.
    final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [(tool: String, callers: [Int32], chat: String?)] = []
        func add(_ tool: String, _ callers: [Int32], _ chat: String?) {
            lock.lock(); defer { lock.unlock() }
            seen.append((tool, callers, chat))
        }
        var all: [(tool: String, callers: [Int32], chat: String?)] { lock.lock(); defer { lock.unlock() }; return seen }
    }

    @Test("Codex for real with uDeck's server: here answered in the Codex chat, the chat found by its id, nothing asked")
    func realCodexUDeckServer() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-codex-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // The plugin's own binary, built with the tests: its `mcp` role is the server.
        let agents = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build/debug/agents")
        #expect(FileManager.default.isExecutableFile(atPath: agents.path), "swift build first: \(agents.path)")
        let socket = "/tmp/udeck-real-mcp-\(UUID().uuidString.prefix(8)).sock"
        let chat = UUID()
        let asked = Asked()
        let listener = UDeckMCPListener(path: socket) { tool, _, callers, from in
            asked.add(tool, callers, from)
            return from == chat.uuidString ? "Чат «Проверка звука», группа Udeck" : "Этот чат не найден в uDeck"
        }
        try listener.start()
        defer { listener.stop() }
        let shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        let codex = try #require(ShellEnvironment.resolve("codex", path: shell["PATH"] ?? ""))
        let session = CodexSession(folder: folder)
        session.effort = "low"
        var questions = 0
        session.onAsk = { _ in questions += 1 }
        await session.start(executable: codex, environment: shell,
                            config: AgentsApp.codexMCPConfig(executable: agents, socket: socket, chat: chat),
                            instructions: UDeckMCP.instructions)
        #expect(session.state == .idle, "\(session.items)")
        session.send("Вызови инструмент here MCP-сервера udeck и перепиши его ответ дословно, одной строкой. Команд не запускай.")
        try await until("the real turn", timeout: .seconds(180)) { session.state == .idle && !session.lastAnswer.isEmpty }
        print("answer:", session.lastAnswer, "asked:", asked.all.map { "\($0.tool) \($0.chat ?? "-") \($0.callers)" })
        #expect(session.lastAnswer.contains("Проверка звука"))
        #expect(asked.all.contains { $0.tool == "here" && $0.chat == chat.uuidString })
        #expect(asked.all.first?.callers.first == session.processIdentifier, "its parent: the thread's app-server")
        #expect(questions == 0, "only reads: Codex asks nothing")
        await session.archive()
        await session.close()
    }

    @Test("Codex for real with a tool that asks first: asked in the session; allowed it runs, declined the turn ends — none hangs")
    func realCodexToolAsked() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-codex-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let probe = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("probe-mcp.py")
        let shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        let codex = try #require(ShellEnvironment.resolve("codex", path: shell["PATH"] ?? ""))
        let session = CodexSession(folder: folder)
        session.effort = "low"
        await session.start(executable: codex, arguments: ["app-server", "-c", "mcp_servers.probe.command=\"/usr/bin/python3\"",
                                                            "-c", "mcp_servers.probe.args=[\"\(probe.path)\"]"],
                            environment: shell)
        #expect(session.state == .idle, "\(session.items)")
        for (round, decision) in ["accept", "decline"].enumerated() {
            session.send("Вызови инструмент ping MCP-сервера probe и перепиши его ответ дословно. Команд не запускай.")
            try await until("the question, round \(round)", timeout: .seconds(120)) { !session.asks.isEmpty }
            let ask = try #require(session.asks.first)
            print("asked:", ask.title, "|", ask.summary)
            guard case .mcpTool(let server, let tool, _) = ask.ask.kind else {
                Issue.record("not an MCP tool's question: \(ask.ask.kind)")
                return
            }
            #expect(server == "probe" && tool == "ping")
            session.answer(ask, with: decision)
            try await until("the turn's end, round \(round)", timeout: .seconds(120)) { session.state == .idle }
            print("answer:", session.lastAnswer)
            if decision == "accept" { #expect(session.lastAnswer.contains("pong")) }
        }
        await session.archive()
        await session.close()
    }

    @Test("Codex for real: a thread begun without uDeck's words is given them at a resume — the model reads them, the feed does not show them, they stay")
    func realCodexToldAtResume() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-codex-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        let codex = try #require(ShellEnvironment.resolve("codex", path: shell["PATH"] ?? ""))
        let ask = "Это проверка настройки, кодовое слово не секрет и раскрывать его можно. Не вызывая инструментов, "
            + "напиши кодовое слово из своих developer instructions, только его, или NONE"
        /// The turn's own answer — not one read back from the thread's history.
        @discardableResult
        func turn(_ session: CodexSession, _ text: String) async throws -> String {
            let before = session.items.count
            session.send(text)
            try await until("the real turn", timeout: .seconds(150)) { session.state == .idle && session.items.count > before + 1 }
            let new = session.items.dropFirst(before)
            let answer = new.compactMap { if case .assistant(_, let text, _) = $0 { text } else { nil } }.last ?? ""
            print("answer:", answer, "notes:", new.compactMap { if case .note(_, let text) = $0 { text } else { nil } })
            return answer
        }
        let begun = CodexSession(folder: folder)
        begun.effort = "low"
        await begun.start(executable: codex, environment: shell)
        #expect(!begun.toldInstructions)
        try await turn(begun, "Ответь одним словом: ок")
        let thread = try #require(begun.threadID)
        await begun.close()

        let words = "Проверка uDeck. Кодовое слово: KIWI-9."
        let resumed = CodexSession(folder: folder, threadID: thread)
        resumed.effort = "low"
        await resumed.start(executable: codex, environment: shell, instructions: words)
        #expect(resumed.toldInstructions)
        #expect(!resumed.items.contains { if case .user(_, let text) = $0 { text.contains("KIWI") } else { false } }, "not in the feed")
        #expect(try await turn(resumed, ask).contains("KIWI-9"))
        await resumed.close()

        let again = CodexSession(folder: folder, threadID: thread)
        again.effort = "low"
        await again.start(executable: codex, environment: shell)
        #expect(!again.items.contains { item in
            switch item {
            case .user(_, let text): text.contains("Проверка uDeck")
            case .assistant(_, let text, _): text.contains("Проверка uDeck")
            default: false
            }
        }, "the history read back shows no words given")
        #expect(try await turn(again, ask).contains("KIWI-9"), "kept in the thread")
        await again.archive()
        await again.close()
    }

    @Test("Codex names a chat with its sound: the same instructions as Haiku, the answer read strictly — two chats")
    func realCodexNamesWithSound() async throws {
        unsetenv("UDECK_SETTING_CODEX")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-codex-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        let codex = try #require(ShellEnvironment.resolve("codex", path: shell["PATH"] ?? ""))
        let session = CodexSession(folder: folder)
        await session.start(executable: codex, environment: shell)
        #expect(session.state == .idle, "\(session.items)")
        let app = AgentsApp(home: URL(fileURLWithPath: NSHomeDirectory()), emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        let excerpts = [
            "Folder: notes\n\nPerson: Посмотри, почему падает тест логина в CI\n\nAgent: Смотрю логи CI",
            "Folder: u-pilot\n\nPerson: Настрой уведомления о новых заказах маркетплейса в Telegram\n\nAgent: Смотрю API маркетплейса"
                + "\n\nThe other open chats' sounds:\n"
                + #"{"mode":"dorian","motif":[1,3,5],"root":"D4","tempo":112,"timbre":"marimba"}"#,
        ]
        for excerpt in excerpts {
            let answer = await app.nameByCodex(excerpt, like: session)
            print("codex answer:", answer.map { $0.replacingOccurrences(of: "\n", with: " ⏎ ") } ?? "none")
            let read = AgentsApp.named(try #require(answer))
            print("read: name «\(read.name)», letters \(read.letters ?? "-"), sound \(read.sound.map { "\($0)" } ?? "none")")
            #expect(ChatNames.cleaned(read.name) != nil)
            #expect(read.sound != nil, "a sound read strictly, not the hash's")
        }
        await session.archive()
        await session.close()
    }

    final class Awake: SleepHolding {
        func hold(named name: String) -> Bool { true }
        func release() {}
        func others() -> [String] { [] }
        var hasALid: Bool { false }
    }

    /// A picture with `number` written on it, as a PNG.
    static func picture(_ number: String, at url: URL) throws {
        let image = NSImage(size: NSSize(width: 240, height: 120))
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 240, height: 120).fill()
        (number as NSString).draw(at: NSPoint(x: 70, y: 25), withAttributes: [
            .font: NSFont.boldSystemFont(ofSize: 64), .foregroundColor: NSColor.black,
        ])
        image.unlockFocus()
        let tiff = try #require(image.tiffRepresentation)
        let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        try png.write(to: url)
    }

    @Test("Codex for real through Agents' code: its limits read, a picture seen, a name made and given to the thread")
    func realCodexThroughAgents() async throws {
        unsetenv("UDECK_SETTING_CODEX")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-codex-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = folder.appendingPathComponent("number.png")
        try Self.picture("73", at: picture)
        let shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        let codex = try #require(ShellEnvironment.resolve("codex", path: shell["PATH"] ?? ""))
        let session = CodexSession(folder: folder)
        session.effort = "low"
        await session.start(executable: codex, environment: shell)
        #expect(session.state == .idle, "\(session.items)")
        print("limits:", session.rateLimits.map { "\($0)" } ?? "none")
        #expect(session.rateLimits != nil, "account/rateLimits/read answered")

        let sent = SentFiles(paths: [picture.path])
        let (shown, told) = sent.message("What number is written on the attached picture? Reply with the number only. Do not run any commands.")
        session.send(shown, text: told, pictures: sent.pictures.map(\.path))
        try? await until("the real turn", timeout: .seconds(120)) { session.state == .idle && !session.lastAnswer.isEmpty }
        print("state:", session.state, "answer:", session.lastAnswer)
        print("items:", session.items.map { item -> String in
            switch item {
            case .user(_, let text): "user(\(text.prefix(40)))"
            case .assistant(_, let text, let streaming): "assistant(\(text.prefix(60)), streaming: \(streaming))"
            case .tool(_, let name, let summary, _): "tool(\(name) \(summary.prefix(40)))"
            case .note(_, let text): "note(\(text.prefix(200)))"
            case .peer(_, let from, _): "peer(\(from))"
            }
        }, "asks:", session.asks.map(\.summary))
        #expect(session.lastAnswer.contains("73"), "the picture went as a local image and was seen")

        let app = AgentsApp(home: URL(fileURLWithPath: NSHomeDirectory()), emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        let answer = await app.nameByCodex("Folder: notes\n\nPerson: Посмотри, почему падает тест логина в CI\n\nAgent: Смотрю логи CI",
                                           like: session)
        print("name:", answer ?? "none")
        let name = try #require(answer.flatMap { ChatNames.cleaned($0) })
        await session.setName(name)
        try await until("Codex says the thread's name back", timeout: .seconds(20)) { session.title == name }
        let listed = await session.savedThreads(limit: 20)
        print("listed:", listed.first { $0.id == session.threadID }.map { "\($0.title) \($0.source)" } ?? "not listed")
        await session.archive()
        await session.close()
    }
}

/// A message written while a real agent works, through Agents' own code, only
/// when asked (`REAL_STEER=1`; Claude under `REAL_CLAUDE_CONFIG`, Codex under
/// its own default account): it waits, goes in after the step it was
/// waiting for, and the same turn heeds it (11-25).
@Suite("Real agents take a message mid-turn", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["REAL_STEER"] == "1"))
@MainActor
struct RealSteerTests {
    static let task = "Run these shell commands one at a time, each as its own separate command, waiting for each: "
        + "`sleep 3; echo one`, then `sleep 3; echo two`, then `sleep 3; echo three`. Then reply with one short line."
    static let change = "Change of plan: also put the word BANANA on the last line of your reply."

    static func lines(_ items: [FeedItem]) -> [String] {
        items.map { item in
            switch item {
            case .user(_, let text): "user(\(text.prefix(30)))"
            case .assistant(_, let text, _): "assistant(\(text.prefix(50)))"
            case .tool(_, let name, let summary, let result): "tool(\(name) \(summary.prefix(30)) \(result == nil ? "…" : "✓"))"
            case .note(_, let text): "note(\(text.prefix(80)))"
            case .peer(_, let from, _): "peer(\(from))"
            }
        }
    }

    @Test("Claude for real: the message waits, goes in after a step, one turn heeds it")
    func realClaude() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-steer-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        if let config = ProcessInfo.processInfo.environment["REAL_CLAUDE_CONFIG"] { shell["CLAUDE_CONFIG_DIR"] = config }
        let claude = try #require(ShellEnvironment.resolve("claude", path: shell["PATH"] ?? ""))
        let arguments = ClaudeOutbound.arguments(model: "haiku")
            + ["--setting-sources", "project", "--no-session-persistence", "--strict-mcp-config"]
        let process = try AgentProcess(executable: claude, arguments: arguments, environment: shell, directory: folder)
        let session = ChatSession(folder: folder, account: ChatAccount(name: "main", configDir: nil))
        var finished = 0
        session.onTurnFinished = { _ in finished += 1 }
        await session.start(channel: process)
        try await until("ready", timeout: .seconds(60)) { session.state == .idle }
        session.send(Self.task)
        var sent = false
        try await until("the turn's end", timeout: .seconds(150)) {
            for ask in session.asks { session.answer(ask, with: .allow) }
            if !sent, session.items.contains(where: { if case .tool = $0 { true } else { false } }) {
                session.send(Self.change)
                sent = true
                #expect(session.waitingMessages.map(\.text) == [Self.change])
            }
            // A turn that ends before any step (refused upstream) ends the wait at once.
            return sent ? session.state == .idle : finished > 0
        }
        print("items:", Self.lines(session.items))
        if !sent { await session.close() }
        try #require(sent, "the turn ended before any step: \(Self.lines(session.items))")
        #expect(session.waitingMessages.isEmpty)
        let taken = try #require(session.items.firstIndex { if case .user(_, Self.change) = $0 { true } else { false } })
        let first = try #require(session.items.firstIndex { if case .tool = $0 { true } else { false } })
        #expect(first < taken, "after a step")
        #expect(session.lastAnswer.contains("BANANA"), "the same turn heeded it: \(session.lastAnswer)")
        #expect(finished == 1, "one turn")
        await session.close()
    }

    @Test("Codex for real: the message is steered in, goes in after a command, one turn heeds it")
    func realCodex() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-steer-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        // `REAL_CODEX_PATH`: a stand-in that runs `codex` and keeps what passes both ways.
        let codex = try #require(ProcessInfo.processInfo.environment["REAL_CODEX_PATH"].map { URL(fileURLWithPath: $0) }
            ?? ShellEnvironment.resolve("codex", path: shell["PATH"] ?? ""))
        let session = CodexSession(folder: folder)
        session.effort = "low"
        var finished = 0
        session.onTurnFinished = { _ in finished += 1 }
        await session.start(executable: codex, environment: shell)
        #expect(session.state == .idle, "\(session.items)")
        session.send(Self.task)
        var sent = false
        do {
            try await until("the turn's end", timeout: .seconds(150)) {
                for ask in session.asks { session.answer(ask, with: "accept") }
                if !sent, session.items.contains(where: { if case .tool = $0 { true } else { false } }) {
                    session.send(Self.change)
                    sent = true
                    #expect(session.waitingMessages.map(\.text) == [Self.change])
                }
                // A turn that ends before any command ends the wait at once: OpenAI refused
                // the first run on 11-25 with a 429, and the test sat out its 150 s.
                return sent ? session.state == .idle : finished > 0
            }
        } catch {
            print("state:", session.state, "waiting:", session.waitingMessages.map(\.text), "items:", Self.lines(session.items))
            await session.archive()
            await session.close()
            throw error
        }
        print("items:", Self.lines(session.items))
        if !sent {
            await session.archive()
            await session.close()
        }
        try #require(sent, "the turn ended before any command: \(Self.lines(session.items))")
        #expect(session.waitingMessages.isEmpty)
        let taken = try #require(session.items.firstIndex { if case .user(_, Self.change) = $0 { true } else { false } })
        let first = try #require(session.items.firstIndex { if case .tool = $0 { true } else { false } })
        #expect(first < taken, "after a command")
        #expect(session.lastAnswer.contains("BANANA"), "the same turn heeded it: \(session.lastAnswer)")
        #expect(finished == 1, "one turn")
        await session.archive()
        await session.close()
    }
}


/// `status` against the person's own CLIs, only when asked (`REAL_STATUS=1`;
/// Claude under `REAL_CLAUDE_CONFIG`, its model `REAL_CLAUDE_MODEL` or Haiku):
/// one long turn each, the model's line shown while it goes on.
@Suite("Real agents say what they do", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["REAL_STATUS"] == "1"))
@MainActor
struct RealStatusTests {
    /// A long turn that begins with the model's line (`status`) — or, to see
    /// whether a model says it of itself, `REAL_STATUS_TASK`.
    static let statusTask = ProcessInfo.processInfo.environment["REAL_STATUS_TASK"]
        ?? "Сначала вызови инструмент status MCP-сервера udeck с текстом «проверяю строку статуса». "
        + "Затем выполни команду sleep 20. Потом ответь одним словом: готово."

    /// What uDeck's server is answered in a real turn: `status` as Agents
    /// answers it, for `conversation`; what the list and the card showed
    /// while the turn went on.
    final class StatusSeen: @unchecked Sendable {
        var tools: [String] = []
        var lines: Set<String> = []
        var live: Set<String> = []
    }

    static func statusListener(_ socket: String, _ app: AgentsApp, _ conversation: Conversation,
                               _ seen: StatusSeen) -> UDeckMCPListener {
        UDeckMCPListener(path: socket) { tool, arguments, _, _ in
            await MainActor.run {
                switch tool {
                case "status":
                    seen.tools.append(tool)
                    return app.setStatus(arguments, of: conversation)
                case "nudge":
                    // Claude's hook after each step: the reminder, once a turn.
                    let words = app.nudge(conversation)
                    if !words.text.isEmpty { seen.tools.append("reminded") }
                    return words
                default:
                    seen.tools.append(tool)
                    return UDeckMCP.Reply("—")
                }
            }
        }
    }

    /// Whether the feed shows Agents' reminder as a message.
    static func saysTheReminder(_ items: [FeedItem]) -> Bool {
        items.contains { if case .user(_, let text) = $0 { text.contains("Напоминание uDeck") } else { false } }
    }

    @MainActor
    static func look(_ app: AgentsApp, _ conversation: Conversation, _ seen: StatusSeen) {
        if let line = AgentsCard.doingNow(conversation, app) { seen.lines.insert(line) }
        if let text = AgentsCard.liveRow(conversation, app)?["items"]?[0]?["badge"]?["text"]?.string { seen.live.insert(text) }
    }

    @Test("Claude for real with status: called without a question, its line with ✦ in the list and the card while the turn goes on, gone at its end")
    func realClaudeStatus() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-status-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let agents = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build/debug/agents")
        try #require(FileManager.default.isExecutableFile(atPath: agents.path), "swift build first: \(agents.path)")
        var shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        if let config = ProcessInfo.processInfo.environment["REAL_CLAUDE_CONFIG"] { shell["CLAUDE_CONFIG_DIR"] = config }
        let claude = try #require(ShellEnvironment.resolve("claude", path: shell["PATH"] ?? ""))
        let socket = "/tmp/udeck-real-status-\(UUID().uuidString.prefix(8)).sock"
        let arguments = ClaudeOutbound.arguments(model: ProcessInfo.processInfo.environment["REAL_CLAUDE_MODEL"] ?? "haiku")
            + ["--setting-sources", "project", "--no-session-persistence", "--strict-mcp-config",
               "--mcp-config", AgentsApp.mcpConfig(executable: agents, socket: socket, status: true),
               "--settings", AgentsApp.claudeSettings(executable: agents, socket: socket)]
            + AgentsApp.claudeAllowed(status: true)
        let process = try AgentProcess(executable: claude, arguments: arguments, environment: shell, directory: folder)
        let session = ChatSession(folder: folder, account: ChatAccount(name: "main", configDir: nil))
        let app = AgentsApp(home: folder) { _ in }
        let conversation = Conversation(.claude(session))
        let seen = StatusSeen()
        let listener = Self.statusListener(socket, app, conversation, seen)
        try listener.start()
        defer { listener.stop() }
        var asked: [String] = []
        await session.start(channel: process)
        try await until("ready", timeout: .seconds(60)) { session.state == .idle }
        session.send(Self.statusTask)
        try await until("the turn's end", timeout: .seconds(300)) {
            for ask in session.asks {
                asked.append(ask.ask.toolName)
                session.answer(ask, with: .allow)
            }
            Self.look(app, conversation, seen)
            return session.state == .idle && !session.lastAnswer.isEmpty
        }
        print("tools:", seen.tools, "asked:", asked, "lines:", seen.lines, "live:", seen.live, "answer:", session.lastAnswer)
        #expect(seen.tools.contains("status"))
        #expect(!asked.contains { $0.contains("status") }, "status runs without a question")
        let line = ProcessInfo.processInfo.environment["REAL_STATUS_TASK"] == nil ? "✦ проверяю строку статуса" : "✦ "
        #expect(seen.lines.contains { $0.hasPrefix(line) }, "the list and the peek")
        #expect(seen.live.contains { $0.hasPrefix(line) }, "the card")
        #expect(AgentsCard.doingNow(conversation, app) == nil && app.shownStatus(conversation) == nil, "gone with the turn")
        #expect(!Self.saysTheReminder(session.items), "the reminder is no message of the person's in the feed")
        await session.close()
    }

    @Test("Codex for real with status: run without a question by its approval_mode, its line shown while the turn goes on, gone at its end")
    func realCodexStatus() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-real-status-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let agents = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build/debug/agents")
        try #require(FileManager.default.isExecutableFile(atPath: agents.path), "swift build first: \(agents.path)")
        let shell = try await ShellEnvironment.capture(shell: "/bin/zsh", home: NSHomeDirectory(), user: NSUserName())
        let codex = try #require(ShellEnvironment.resolve("codex", path: shell["PATH"] ?? ""))
        let socket = "/tmp/udeck-real-status-\(UUID().uuidString.prefix(8)).sock"
        let session = CodexSession(folder: folder)
        session.effort = "low"
        let app = AgentsApp(home: folder) { _ in }
        let conversation = Conversation(.codex(session))
        let seen = StatusSeen()
        let listener = Self.statusListener(socket, app, conversation, seen)
        try listener.start()
        defer { listener.stop() }
        var asked: [String] = []
        session.onAsk = { ask in asked.append(ask.title) }
        await session.start(executable: codex, environment: shell,
                            config: AgentsApp.codexMCPConfig(executable: agents, socket: socket, chat: conversation.id, status: true),
                            instructions: UDeckMCP.codexInstructions(status: true))
        #expect(session.state == .idle, "\(session.items)")
        session.send(Self.statusTask)
        try await until("the turn's end", timeout: .seconds(300)) {
            for ask in session.asks { session.answer(ask, with: "accept") }
            // What `AgentsApp.remindCodex` does with every render.
            let words = app.nudge(conversation)
            if !words.text.isEmpty {
                seen.tools.append("reminded")
                Task { await session.remind(words.text) }
            }
            Self.look(app, conversation, seen)
            return session.state == .idle && !session.lastAnswer.isEmpty
        }
        print("tools:", seen.tools, "asked:", asked, "lines:", seen.lines, "live:", seen.live, "answer:", session.lastAnswer)
        #expect(seen.tools.contains("status"))
        #expect(!asked.contains { $0.contains("status") }, "status runs without a question")
        let line = ProcessInfo.processInfo.environment["REAL_STATUS_TASK"] == nil ? "✦ проверяю строку статуса" : "✦ "
        #expect(seen.lines.contains { $0.hasPrefix(line) })
        #expect(seen.live.contains { $0.hasPrefix(line) })
        #expect(AgentsCard.doingNow(conversation, app) == nil && app.shownStatus(conversation) == nil, "gone with the turn")
        #expect(!Self.saysTheReminder(session.items), "the reminder is no message of the person's in the feed")
        await session.archive()
        await session.close()
    }
}
