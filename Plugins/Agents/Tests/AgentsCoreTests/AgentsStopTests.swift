import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// Stop, and a week's limit (11-26). claude 2.1.332 does not end a turn at a
/// limit: it waits hours for the reset, and the card said «Working»; Stop
/// reached it, but what was written meanwhile ran right after and met the
/// same limit. Now Stop stops everything and leaves what waited unsent — sent
/// again on «Send all», or put back into the field — and a limit stops the
/// turn at once, to go on elsewhere or later. Nothing is lost.
@Suite("Stop, unsent messages and a week's limit", .serialized)
@MainActor
struct AgentsStopTests {
    func fake(config: URL? = nil) async throws -> (ChatSession, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-stop-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var environment = ["PATH": "/usr/bin:/bin", "FAKE_CLAUDE_DELAY": "0"]
        if let config { environment["CLAUDE_CONFIG_DIR"] = config.path }
        let process = try AgentProcess(executable: URL(fileURLWithPath: "/usr/bin/python3"),
                                       arguments: [fakeClaude.path, "--replay-user-messages"],
                                       environment: environment, directory: folder)
        let session = ChatSession(folder: folder, account: ChatAccount(name: "main", configDir: nil))
        await session.start(channel: process)
        return (session, folder)
    }

    func users(_ session: ChatSession) -> [String] {
        session.items.compactMap { if case .user(_, let text) = $0 { text } else { nil } }
    }

    @Test("Stop stops everything: what waited is unsent and nothing runs after; «Send all» sends it, oldest first")
    func stopLeavesUnsent() async throws {
        let (session, folder) = try await fake()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("[hang] look")
        try await until("the turn") { session.state == .working }
        try await Task.sleep(for: .milliseconds(200))
        session.send("second")
        session.send("third")
        #expect(session.waitingMessages.map(\.text) == ["second", "third"])
        session.interrupt()
        try await until("the stop") { session.state == .idle }
        #expect(session.unsentMessages.map(\.text) == ["second", "third"])
        #expect(session.waitingMessages.isEmpty)
        #expect(session.items.contains { if case .note(_, "stopped") = $0 { true } else { false } })
        // Before, the CLI ran them right after the stop: now nothing runs.
        try await Task.sleep(for: .milliseconds(500))
        #expect(session.state == .idle)
        #expect(!session.items.contains { if case .assistant = $0 { true } else { false } })
        session.sendUnsent()
        #expect(session.unsentMessages.isEmpty)
        try await until("both answered", timeout: .seconds(20)) {
            for ask in session.asks { session.answer(ask, with: .allow) }
            return session.state == .idle && session.waitingMessages.isEmpty && session.asks.isEmpty
        }
        #expect(users(session) == ["[hang] look", "second", "third"])
        await session.close()
    }

    @Test("«Into the field» takes the unsent ones out; none is left anywhere else")
    func takeUnsent() async throws {
        let (session, folder) = try await fake()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("[hang] look")
        try await until("the turn") { session.state == .working }
        try await Task.sleep(for: .milliseconds(200))
        session.send("second")
        session.interrupt()
        try await until("the stop") { session.state == .idle && !session.unsentMessages.isEmpty }
        #expect(session.takeUnsent().map(\.text) == ["second"])
        #expect(session.unsentMessages.isEmpty)
        await session.close()
    }

    @Test("a week's limit stops the turn at once — not «working» for hours; what waited behind it waits for the person")
    func weekLimit() async throws {
        let config = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-week-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: config) }
        try Data().write(to: config.appendingPathComponent("fake-limited-wait"))
        let (session, folder) = try await fake(config: config)
        defer { try? FileManager.default.removeItem(at: folder) }
        var resets: [Date?] = []
        session.onLimit = { resets.append($0) }
        session.send("look")
        try await Task.sleep(for: .milliseconds(100))
        session.send("second")
        // A deadline, not a wait: on a loaded runner (CI 46664342283) over 5 s.
        try await until("the limit", timeout: .seconds(30)) { resets.count == 1 }
        #expect(session.state == .idle)
        let reset = try #require(resets.first ?? nil)
        #expect(reset.timeIntervalSinceNow > 5 * 86_400, "the week's reset, as the CLI said it")
        #expect(session.lastSent?.text == "look", "what goes again where it goes on")
        #expect(users(session) == ["look"])
        // Nothing to go on under now: what waited behind it is the person's.
        session.keepHeldAsUnsent()
        #expect(session.unsentMessages.map(\.text) == ["second"])
        await session.close()
    }

    @Test("Codex: Stop ends the turn, and what was steered and not taken is unsent")
    func codexStop() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-codex-stop-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = CodexSession(folder: folder)
        await session.start(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: [fakeCodex.path, "app-server"],
                            environment: ["PATH": "/usr/bin:/bin"])
        session.send("What changed?")
        try await until("the approval") { !session.asks.isEmpty }
        session.send("Also say which file")
        try await Task.sleep(for: .milliseconds(300))
        session.interrupt()
        try await until("the stop") { session.state == .idle }
        #expect(session.unsentMessages.map(\.text) == ["Also say which file"])
        #expect(session.waitingMessages.isEmpty)
        #expect(session.asks.isEmpty)
        #expect(session.items.contains { if case .note(_, "stopped") = $0 { true } else { false } })
        await session.close()
    }

    final class Said {
        var lines: [String] = []
        var lastCard: JSONValue? { lines.reversed().compactMap { JSONValue.line(Substring($0))?["card"] }.first }
    }

    @Test("the card: unsent messages labelled, «Send all» and «Into the field» under the feed; the field gets their text until sent from it")
    func card() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-unsent-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":10},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        await app.handle(#"{"event":"submit","row":"message","text":"[hang] look"}"#)
        try await until("the turn") { claude.state == .working }
        try await Task.sleep(for: .milliseconds(200))
        // Above the field, what it does: a call out, nothing back yet.
        app.render()
        let live = try #require(said.lastCard?["rows"]?.array?.compactMap { $0["bar"] }.first { $0["id"]?.string == "live" })
        let badge = try #require(live["items"]?.array?.first?["badge"])
        let doing = badge["text"]?.string ?? ""
        #expect(doing.hasPrefix("Отправляет запрос 0:0"), "\(doing)")
        #expect(doing.contains("всего 0:0"), "\(doing)")
        #expect(badge["busy"] == true, "uDeck turns the ✻")
        #expect(badge["tone"]?.string == "run")
        // Shorter for a narrow card, the step kept in each.
        let shorter = badge["shorter"]?.array?.compactMap(\.string) ?? []
        #expect(shorter.dropLast().last?.hasPrefix("Отправляет запрос 0:0") == true
            && shorter.dropLast().last?.contains("·") == false, "\(shorter)")
        #expect(shorter.last?.hasPrefix("0:0") == true && shorter.last?.hasSuffix("· Отправляет запрос") == true,
                "the narrowest keeps the time first: \(shorter)")
        #expect(shorter.count <= 4, "uDeck keeps four")
        // Nothing from claude for 45 s while a call is out: said, in yellow.
        let later = try #require(AgentsCard.liveRow(conversation, app, now: Date().addingTimeInterval(45)))
        let quiet = try #require(later["items"]?.array?.first?["badge"])
        #expect(quiet["tone"]?.string == "warn")
        #expect(quiet["text"]?.string?.contains("тишина 0:4") == true, "\(quiet)")
        #expect(quiet["shorter"]?.array?.last?.string?.hasPrefix("Тишина 0:4") == true, "first in the narrowest form")
        await app.handle(#"{"event":"submit","row":"message","text":"second"}"#)
        await app.handle(#"{"event":"submit","row":"message","text":"third"}"#)
        await app.handle(#"{"event":"press","id":"stop"}"#)
        try await until("the stop") { claude.state == .idle && claude.unsentMessages.count == 2 }
        app.render()
        func rows() throws -> [JSONValue] { try #require(said.lastCard?["rows"]?.array) }
        let feed = try #require(try rows().compactMap { $0["feed"]?.array }.first)
        let unsent = feed.filter { $0["label"]?.string == "Не отправлено" }.compactMap { $0["text"]?.string }
        #expect(unsent == ["second", "third"])
        #expect(feed.contains { $0["role"]?.string == "note" && $0["text"]?.string == "Остановлено" })
        #expect(try rows().allSatisfy { $0["bar"]?["id"]?.string != "live" }, "nothing runs")
        let bar = try #require(try rows().compactMap { $0["bar"] }.first { $0["id"]?.string == "unsent" })
        let items = bar["items"]?.array ?? []
        #expect(items.compactMap { $0["badge"]?["text"]?.string } == ["2 сообщения не отправлены"])
        #expect(items.compactMap { $0["button"]?["id"]?.string } == ["unsent:send", "unsent:field"])
        // Kept on disk: an update of uDeck restarts this plugin.
        let kept = UnsentStore.load(home: home)
        #expect(kept.entries.values.map(\.texts) == [["second", "third"]])
        await app.handle(#"{"event":"press","id":"unsent:field"}"#)
        let input = try #require(try rows().compactMap { $0["input"] }.first)
        #expect(input["fill"]?["text"]?.string == "second\nthird")
        #expect(try rows().allSatisfy { $0["bar"]?["id"]?.string != "unsent" })
        #expect(UnsentStore.load(home: home).entries.isEmpty)
        // Sent from the field: the fill is the person's text now, and goes.
        await app.handle(#"{"event":"submit","row":"message","text":"second and third, edited"}"#)
        let after = try #require(try rows().compactMap { $0["input"] }.first)
        #expect(after["fill"] == nil)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("unsent messages come back when the session is open again — after this plugin started again")
    func restoredAfterARestart() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-unsent-back-" + UUID().uuidString)
        let folder = home.appendingPathComponent(".claude/projects/-tmp")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let id = UUID().uuidString.lowercased()
        let transcript = folder.appendingPathComponent("\(id).jsonl")
        try (#"{"type":"user","sessionId":"\#(id)","cwd":"/tmp","message":{"role":"user","content":"look at it"},"timestamp":"2026-11-22T10:00:00Z"}"#
            + "\n").write(to: transcript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: transcript.path)
        var store = UnsentStore()
        store.set(ChatNames.key(.claude, id), ["second", "third"])
        store.save(home: home)
        let app = AgentsApp(home: home) { _ in }
        await app.handle(#"{"event":"select","id":"history"}"#)
        await app.handle(#"{"event":"select","id":"h:\#(id)"}"#)
        let conversation = try #require(app.conversations.first)
        #expect(conversation.unsentMessages.map(\.text) == ["second", "third"])
        for agent in conversation.agents.values { await agent.close() }
    }
}

/// The line above the field (the operator's «1», 11-26): what the agent
/// does, the turn's time and its tokens, as the terminal shows them.
@Suite("What the agent does now", .serialized)
@MainActor
struct AgentsLiveLineTests {
    @Test("a turn's activities in order, its tokens counted, nothing once it ends")
    func activities() async throws {
        let (session, folder) = try await startFake(delay: 0.02)
        defer { try? FileManager.default.removeItem(at: folder) }
        var seen: [AgentActivity] = []
        func look() { if let now = session.activity, seen.last != now { seen.append(now) } }
        session.send("Look at the folder")
        try await until("the ask") { look(); return !session.asks.isEmpty }
        #expect(session.activity == .asking)
        #expect(session.tokens.counted > 0, "the call's own count")
        session.answer(try #require(session.asks.first), with: .allow)
        try await until("the turn's end") { look(); return session.state == .idle }
        #expect(session.activity == nil)
        #expect(seen.first == .requesting)
        #expect(seen.contains(.writing))
        #expect(seen.contains(.preparing("Bash")) || seen.contains(.tool("Bash")))
        #expect(seen.contains(.asking))
        await session.close()
    }

    @Test("a call tried again is said: why, which attempt, when — not «working»")
    func retrying() async throws {
        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("[retry] Look at the folder")
        try await until("the retry") {
            if case .retrying = session.activity { true } else { false }
        }
        guard case .retrying(let status, _, let attempt, let next)? = session.activity else { return }
        #expect(status == 529 && attempt == 1)
        #expect((next?.timeIntervalSinceNow ?? 0) > 5)
        try await until("going on") { session.activity != nil && !{ if case .retrying = session.activity { true } else { false } }() }
        try await until("the ask") { !session.asks.isEmpty }
        session.answer(try #require(session.asks.first), with: .deny)
        try await until("the turn's end") { session.state == .idle }
        await session.close()
    }

    @Test("the card's line: words, time and tokens; a retry in its own words")
    func line() throws {
        let app = AgentsApp(home: FileManager.default.temporaryDirectory) { _ in }
        #expect(AgentsCard.retryReason(status: 529, error: "overloaded_error", app) == "The server is overloaded (529)")
        #expect(AgentsCard.retryReason(status: nil, error: "", app) == "No connection to the server")
        var tokens = TurnTokens()
        tokens.call(87_200)
        #expect(AgentsCard.tokenCount(tokens, app) == "↓ 87.2k tokens")
        tokens.streamed(String(repeating: "a", count: 400))
        #expect(AgentsCard.tokenCount(tokens, app) == "↓ ~87.3k tokens")
        #expect(AgentsCard.tokenCount(tokens, app, short: true) == "↓ ~87.3k")
        var few = TurnTokens()
        few.streamed("abcdefgh")
        #expect(AgentsCard.tokenCount(few, app) == "↓ ~2 tokens")
        // Thinking: its size as the CLI estimates it, until the call's own count.
        var thinking = TurnTokens()
        thinking.thought(150)
        thinking.thought(150)
        #expect(thinking.total == 300 && thinking.estimated)
        thinking.call(420)
        #expect(thinking.total == 420 && !thinking.estimated, "the call's count has its thinking in it")
    }

    @Test("thinking: its tokens grow while it thinks, and the step is «Думает» with its own time")
    func thinking() async throws {
        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("[think] Look at the folder")
        try await until("thinking") { session.activity == .thinking }
        let began = session.activitySince
        try await until("its size", timeout: .seconds(10)) { session.tokens.thought >= 300 }
        #expect(session.activity == .thinking, "still the same step")
        #expect(session.activitySince == began, "the step's time runs from its start")
        #expect(Date().timeIntervalSince(session.lastHeard) < 1.5, "heard every second while it thinks")
        try await until("the ask", timeout: .seconds(10)) { !session.asks.isEmpty }
        session.answer(try #require(session.asks.first), with: .deny)
        try await until("the turn's end") { session.state == .idle }
        await session.close()
    }
}

/// 11-27: «Отправить сейчас», every open session back after a restart, and
/// the effort the CLI runs with on the card.
@Suite("Send now, sessions back, the effort shown", .serialized)
@MainActor
struct AgentsSendNowTests {
    func users(_ items: [FeedItem]) -> [String] {
        items.compactMap { if case .user(_, let text) = $0 { text } else { nil } }
    }

    @Test("Claude: «Отправить сейчас» stops the step and sends what waited, at once")
    func claudeNow() async throws {
        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("[hang] look")
        try await until("the turn") { session.state == .working }
        try await Task.sleep(for: .milliseconds(200))
        session.send("second")
        #expect(session.waitingMessages.map(\.text) == ["second"])
        session.sendNow()
        try await until("it answered", timeout: .seconds(20)) {
            for ask in session.asks { session.answer(ask, with: .allow) }
            return session.state == .idle && users(session.items).contains("second") && session.asks.isEmpty
        }
        #expect(users(session.items) == ["[hang] look", "second"])
        #expect(session.unsentMessages.isEmpty && session.waitingMessages.isEmpty)
        await session.close()
    }

    @Test("Claude: «Отправить все сразу» sends what waited as one message")
    func claudeTogether() async throws {
        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        session.send("[hang] look")
        try await until("the turn") { session.state == .working }
        try await Task.sleep(for: .milliseconds(200))
        session.send("second")
        session.send("third")
        #expect(session.waitingMessages.map(\.text) == ["second", "third"])
        session.sendNow(together: true)
        try await until("it answered", timeout: .seconds(20)) {
            for ask in session.asks { session.answer(ask, with: .allow) }
            return session.state == .idle && users(session.items).contains("second\n\nthird") && session.asks.isEmpty
        }
        #expect(users(session.items) == ["[hang] look", "second\n\nthird"])
        #expect(session.unsentMessages.isEmpty && session.waitingMessages.isEmpty)
        await session.close()
    }

    @Test("Codex: «Отправить сейчас» ends the turn and what was steered starts the next at once")
    func codexNow() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-codex-now-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = CodexSession(folder: folder)
        await session.start(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: [fakeCodex.path, "app-server"],
                            environment: ["PATH": "/usr/bin:/bin"])
        session.send("What changed?")
        try await until("the approval") { !session.asks.isEmpty }
        session.send("Also say which file")
        try await Task.sleep(for: .milliseconds(300))
        session.sendNow()
        try await until("the next turn's approval", timeout: .seconds(10)) {
            users(session.items).contains("Also say which file") && !session.asks.isEmpty
        }
        session.answer(try #require(session.asks.first), with: "decline")
        try await until("its end") { session.state == .idle }
        #expect(session.waitingMessages.isEmpty && session.unsentMessages.isEmpty)
        await session.close()
    }

    @Test("every session open before is back after the plugin starts again, not only a place's")
    func openBack() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-open-" + UUID().uuidString)
        let folder = home.appendingPathComponent(".claude/projects/-tmp")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        var lines: [String] = []
        for (index, text) in ["look at it", "and the notes"].enumerated() {
            let id = UUID().uuidString.lowercased()
            let transcript = folder.appendingPathComponent("\(id).jsonl")
            try (#"{"type":"user","sessionId":"\#(id)","cwd":"/tmp","message":{"role":"user","content":"\#(text)"},"timestamp":"2026-11-22T10:0\#(index):00Z"}"#
                + "\n").write(to: transcript, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: transcript.path)
            lines.append(Kept(claude: id, account: "main", folder: "/tmp", title: text).text)
        }
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".udeck/agents"), withIntermediateDirectories: true)
        try JSONEncoder().encode(lines).write(to: AgentsApp.openFile(home: home))
        let app = AgentsApp(home: home) { _ in }
        // The place keeps the second; the first comes back with it.
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"keep":\#(JSONValue.string(lines[1]).encodedLineOrEmpty)}"#)
        try await until("both back", timeout: .seconds(10)) { app.conversations.count == 2 }
        #expect(app.selected?.claude?.sessionID == Kept(lines[1])?.claude, "the place shows what it kept")
        #expect(Set(AgentsApp.loadOpen(home: home)).count == 2, "and both are still written down")
        for conversation in app.conversations { for agent in conversation.agents.values { await agent.close() } }
    }

    @Test("a message written while the session starts again goes once it is up — not to the closed process, lost (11-27)")
    func whileRestarting() async throws {
        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(session.state == .idle)
        session.beginRestart("effort:xhigh")
        session.send("written meanwhile")
        #expect(session.startingMessages.map(\.text) == ["written meanwhile"])
        #expect(!users(session.items).contains("written meanwhile"), "not shown as sent")
        await session.close()
        let process = try AgentProcess(executable: URL(fileURLWithPath: "/usr/bin/python3"),
                                       arguments: [fakeClaude.path, "--replay-user-messages"],
                                       environment: ["PATH": "/usr/bin:/bin", "FAKE_CLAUDE_DELAY": "0"], directory: folder)
        await session.start(channel: process)
        try await until("taken once up") { users(session.items).contains("written meanwhile") && !session.asks.isEmpty }
        #expect(session.startingMessages.isEmpty)
        session.answer(try #require(session.asks.first), with: .deny)
        try await until("its end") { session.state == .idle }
        await session.close()
    }

    @Test("the effort the CLI runs with, from the account's settings, when none was chosen here")
    func effortShown() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-effort-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try #"{"effortLevel": "xhigh"}"#.write(to: home.appendingPathComponent(".claude/settings.json"), atomically: true, encoding: .utf8)
        let app = AgentsApp(home: home) { _ in }
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        #expect(app.effortShown(conversation.current) == "xhigh")
        for agent in conversation.agents.values { await agent.close() }
    }
}

private extension JSONValue {
    var encodedLineOrEmpty: String { (try? encodedLine()) ?? "\"\"" }
}

/// 11-27: uDeck's update stopped Agents and its `claude` lived on, an orphan
/// still writing the session the new Agents then held back.
@Suite("No claude left behind", .serialized)
@MainActor
struct AgentsOrphansTests {
    @Test("an orphan is a resumed session's process with this plugin's flags whose parent is launchd")
    func found() {
        let listing = """
          123     1 /Users/me/.local/bin/claude --output-format stream-json --verbose --input-format stream-json --resume 46c04e29-x --effort xhigh
          124   999 /Users/me/.local/bin/claude --output-format stream-json --verbose --input-format stream-json --resume 46c04e29-x
          125     1 /Users/me/.local/bin/claude --resume 46c04e29-x
          126     1 /Users/me/.local/bin/claude --output-format stream-json --verbose --input-format stream-json --resume 0ccbd977-y
        """
        #expect(Orphans.resuming("46c04e29-x", in: listing) == [123])
    }

    @Test("closing everything, as the plugin stops, leaves no claude running")
    func closeAll() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-close-all-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home) { _ in }
        await app.newConversation(in: home, provider: .claude)
        await app.newConversation(in: home, provider: .claude)
        let pids = app.conversations.compactMap { $0.claude?.processIdentifier }
        #expect(pids.count == 2)
        try await until("both up") { app.conversations.allSatisfy { $0.claude?.state == .idle } }
        await app.closeAll()
        for pid in pids { #expect(kill(pid, 0) != 0, "claude \(pid) still runs") }
    }
}

/// 11-27, Agents' log: «restore claude 46c04e29…: no transcript under pers2».
@Suite("A mirrored account's sessions")
struct MirroredSessionsTests {
    @Test("a session is found under an account whose projects folder links to the main one's")
    func throughTheLink() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("agents-mirror-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let main = root.appendingPathComponent(".claude"), mirror = root.appendingPathComponent(".claude-pers2")
        let folder = main.appendingPathComponent("projects/-Users-me-work")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mirror, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: mirror.appendingPathComponent("projects"),
                                                   withDestinationURL: main.appendingPathComponent("projects"))
        let id = UUID().uuidString.lowercased()
        try (#"{"type":"user","sessionId":"\#(id)","cwd":"/Users/me/work","message":{"role":"user","content":"look"}}"# + "\n")
            .write(to: folder.appendingPathComponent("\(id).jsonl"), atomically: true, encoding: .utf8)
        #expect(SessionHistory.saved(id, config: mirror)?.sessionID == id)
        #expect(SessionHistory.transcript(ofSession: id, config: mirror) != nil)
        var glances: SessionHistory.Glances = [:]
        #expect(SessionHistory.recent(config: mirror, limit: 5, glances: &glances).map(\.sessionID) == [id])
    }
}
