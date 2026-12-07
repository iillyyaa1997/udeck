import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// Accounts: their limits, «Авто»'s pick, and a session going on under
/// another account — or later — when its own ran out (spec §10.7, §10.18).
@Suite("Accounts, limits and Auto", .serialized)
@MainActor
struct AgentsAccountsTests {
    /// A home with the main account; `pers2` and `pers3`, mirrors of it whose
    /// sessions are the main one's (`projects` linked); and `solo`, an account
    /// of its own. The stand-in reads its limits from the account's folder —
    /// the main one's is the real `~/.claude`, so the tests limit the mirrors.
    func home() throws -> URL {
        let home = testHome("agents-accounts")
        let manager = FileManager.default
        let main = home.appendingPathComponent(".claude")
        try manager.createDirectory(at: main.appendingPathComponent("projects"), withIntermediateDirectories: true)
        for name in ["pers2", "pers3", "solo"] {
            let folder = home.appendingPathComponent(".claude-" + name)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(#"{"oauthAccount": {"emailAddress": "\#(name)@example.com"}}"#.utf8).write(to: folder.appendingPathComponent(".claude.json"))
        }
        for name in ["pers2", "pers3"] {
            try manager.createSymbolicLink(at: home.appendingPathComponent(".claude-\(name)/projects"),
                                           withDestinationURL: main.appendingPathComponent("projects"))
        }
        try manager.createDirectory(at: home.appendingPathComponent(".claude-solo/projects"), withIntermediateDirectories: true)
        return home
    }

    func app(_ home: URL, said: Said = Said()) -> AgentsApp {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        unsetenv("UDECK_SETTING_ACCOUNT_MODE")
        return AgentsApp(home: home) { said.lines.append($0) }
    }

    final class Said {
        var lines: [String] = []
        var lastCard: JSONValue? {
            lines.reversed().compactMap { JSONValue.line(Substring($0))?["card"] }.first
        }
    }

    func usage(_ five: Double, _ week: Double, resets: Date = Date().addingTimeInterval(7200)) -> ClaudeUsage {
        let iso = ISO8601DateFormatter().string(from: resets)
        return ClaudeUsage(["rate_limits": ["five_hour": ["utilization": .number(five), "resets_at": .string(iso)],
                                            "seven_day": ["utilization": .number(week), "resets_at": .string(iso)]]])
    }

    @Test("limits are kept from what a turn says and what get_usage says, and a refusal holds until it resets")
    func limits() {
        let now = Date()
        var limits = AccountLimits()
        limits.note(ClaudeRateLimit(["status": "allowed", "rateLimitType": "five_hour", "utilization": 0.4]), at: now)
        #expect(limits.fiveHour?.used == 0.4)
        limits.note(ClaudeRateLimit(["status": "allowed", "rateLimitType": "seven_day_opus", "utilization": 0.7]), at: now)
        limits.note(ClaudeRateLimit(["status": "allowed", "rateLimitType": "seven_day", "utilization": 0.5]), at: now)
        #expect(limits.week?.used == 0.7, "a model's own week counts when it is the fuller one")
        let resets = now.addingTimeInterval(1800)
        limits.note(ClaudeRateLimit(["status": "rejected", "rateLimitType": "five_hour", "utilization": 1.0,
                                     "resetsAt": .number(resets.timeIntervalSince1970)]), at: now)
        #expect(limits.isLimited(at: now))
        #expect(!limits.isLimited(at: resets.addingTimeInterval(1)))
        #expect(limits.windows(now: now).contains { $0.name == "limit" && $0.used == 1 })
        limits.note(usage(20, 30), at: resets.addingTimeInterval(5))
        #expect(limits.limitedUntil == nil && limits.fiveHour?.used == 0.2)
    }

    @Test("Auto picks among the accounts, and a session goes on only where its sessions are shared")
    func pick() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = app(home)
        #expect(app.accounts.map(\.name) == ["main", "pers2", "pers3", "solo"])
        let main = app.accounts[0], pers2 = app.accounts[1], solo = app.accounts[3]
        app.limits["pers3"] = AccountLimits(limitedUntil: Date().addingTimeInterval(600))
        #expect(app.sharesSessions(main, pers2))
        #expect(!app.sharesSessions(main, solo))
        app.limits["main"] = AccountLimits(fiveHour: UsageWindow(used: 0.9, resetsAt: nil), week: UsageWindow(used: 0.7, resetsAt: nil))
        app.limits["pers2"] = AccountLimits(fiveHour: UsageWindow(used: 0.1, resetsAt: nil), week: UsageWindow(used: 0.3, resetsAt: nil))
        app.limits["solo"] = AccountLimits(fiveHour: UsageWindow(used: 0.0, resetsAt: nil), week: UsageWindow(used: 0.0, resetsAt: nil))
        setenv("UDECK_SETTING_ACCOUNT_MODE", "\"headroom\"", 1)
        defer { unsetenv("UDECK_SETTING_ACCOUNT_MODE") }
        #expect(app.autoPick()?.account == solo, "the most left")
        #expect(app.autoPick(excluding: ["main"], sharingWith: main)?.account == pers2, "solo does not share main's sessions")
        app.limits["pers2"]?.limitedUntil = Date().addingTimeInterval(600)
        #expect(app.autoPick(excluding: ["main"], sharingWith: main) == nil, "nothing to go on under")
    }

    @Test("with Auto on, a session whose account ran out goes on under a mirror, the message sent again and not shown twice")
    func movesOnTheLimit() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        // pers2 and solo at their limits, as the stand-in says to whoever asks.
        for name in ["pers2", "solo"] { try Data().write(to: home.appendingPathComponent(".claude-\(name)/fake-limited")) }
        let said = Said()
        let app = app(home, said: said)
        setenv("UDECK_SETTING_ACCOUNT_MODE", "\"spareMain\"", 1)
        defer { unsetenv("UDECK_SETTING_ACCOUNT_MODE") }
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        #expect(claude.account.name == "pers2", "the main one spared; nothing known yet: the user's order")
        try await until("idle") { claude.state == .idle }
        conversation.send("Look at the folder")
        // pers2 refuses; the session goes on under pers3 — not solo, whose
        // sessions are not pers2's, nor main, which is spared.
        try await until("going on under pers3") { claude.account.name == "pers3" && !claude.asks.isEmpty }
        let users = claude.items.filter { if case .user(_, "Look at the folder") = $0 { true } else { false } }
        #expect(users.count == 1)
        #expect(claude.items.contains { if case .note(_, let text) = $0 { text.hasPrefix("limit-move:pers2|pers3|") } else { false } })
        #expect(app.limits["pers2"]?.isLimited(at: Date()) == true)
        app.render()
        let note = try #require(said.lastCard.flatMap { card in
            card["rows"]?.array?.compactMap { $0["feed"]?.array }.first?.compactMap { $0["text"]?.string }
                .first { $0.contains("ran out of its limit") }
        })
        #expect(note.contains("pers2 ran out") && note.contains("went on under pers3"))
        claude.answer(claude.asks[0], with: .allow)
        try await until("the turn's end") { claude.state == .idle }
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("going on under a mirror after a limit with tasks that stopped: the person's message is sent again, the note of the tasks once")
    func movesOnKeepingTheMessage() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        for name in ["pers2", "solo"] { try Data().write(to: home.appendingPathComponent(".claude-\(name)/fake-limited")) }
        let said = Said()
        let app = app(home, said: said)
        setenv("UDECK_SETTING_ACCOUNT_MODE", "\"spareMain\"", 1)
        defer { unsetenv("UDECK_SETTING_ACCOUNT_MODE") }
        // A background task it ran, kept: started again, it is told of it.
        app.liveTasks.set([BackgroundTask(id: "bt1", kind: "local_bash", description: "Wait for CI", toolUseID: nil,
                                          startedAt: Date().addingTimeInterval(-60), summary: nil)],
                          for: "fake-session-0001", home: home)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        conversation.send("Look at the folder")
        try await until("going on under pers3") { claude.account.name == "pers3" && !claude.asks.isEmpty }
        // 12-01: the note went twice and the person's message not at all.
        try await until("the person's message sent again") { claude.lastSent?.text == "Look at the folder" }
        let notes = claude.items.filter { item in
            if case .user(_, let text) = item { text.hasPrefix("This session was started again") || text.hasPrefix("Эту сессию перезапустили") } else { false }
        }
        #expect(notes.count == 1, "the note of the stopped tasks once")
        let users = claude.items.filter { if case .user(_, "Look at the folder") = $0 { true } else { false } }
        #expect(users.count == 1, "not shown twice")
        for ask in claude.asks { claude.answer(ask, with: .allow) }
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("a week's limit met as claude 2.1.332 meets it — waiting for hours: the turn stops at once and goes on under a mirror, with what waited behind it")
    func movesOnAWeekLimit() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        try Data().write(to: home.appendingPathComponent(".claude-pers2/fake-limited-wait"))
        try Data().write(to: home.appendingPathComponent(".claude-solo/fake-limited"))
        let app = app(home)
        setenv("UDECK_SETTING_ACCOUNT_MODE", "\"spareMain\"", 1)
        defer { unsetenv("UDECK_SETTING_ACCOUNT_MODE") }
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        #expect(claude.account.name == "pers2")
        try await until("idle") { claude.state == .idle }
        conversation.send("Look at the folder")
        try await Task.sleep(for: .milliseconds(100))
        conversation.send("And the size?")
        try await until("going on under pers3") { claude.account.name == "pers3" }
        try await until("both answered") {
            for ask in claude.asks { claude.answer(ask, with: .allow) }
            return claude.state == .idle && claude.waitingMessages.isEmpty && claude.asks.isEmpty
        }
        let users = claude.items.compactMap { if case .user(_, let text) = $0 { text } else { nil } }
        #expect(users == ["Look at the folder", "And the size?"], "each once, in order")
        #expect(claude.unsentMessages.isEmpty)
        for agent in conversation.agents.values { await agent.close() }
    }

    /// 12-01: three chats drawn ready for two hours while claude, woken by a
    /// background task's notice, waited 6 h at a spent week — the limit said
    /// before anything echoed, so the session never saw a turn to stop.
    @Test("a turn claude began itself for a background task's notice meets a week's limit: it stops at once and goes on under a mirror, nothing of the person's sent again",
          arguments: ["[notice-limit]", "[notice-retry]"])
    func movesOnATurnOfItsOwn(_ mode: String) async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        try Data().write(to: home.appendingPathComponent(".claude-solo/fake-limited"))
        let said = Said()
        let app = app(home, said: said)
        setenv("UDECK_SETTING_ACCOUNT_MODE", "\"spareMain\"", 1)
        defer { unsetenv("UDECK_SETTING_ACCOUNT_MODE") }
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        #expect(claude.account.name == "pers2")
        try await until("idle") { claude.state == .idle }
        conversation.send(mode + " Look at the folder")
        try await until("going on under pers3") {
            for ask in claude.asks { claude.answer(ask, with: .allow) }
            return claude.account.name == "pers3"
        }
        try await until("idle under pers3") { claude.state == .idle }
        try await Task.sleep(for: .milliseconds(500))
        let users = claude.items.compactMap { if case .user(_, let text) = $0 { text } else { nil } }
        #expect(users == [mode + " Look at the folder"], "the person's message once: a turn claude began itself sends none again")
        #expect(claude.state == .idle && claude.unsentMessages.isEmpty)
        #expect(Self.notices(said).allSatisfy { $0["sound"]?.string != "pause" }, "gone on under another account: no pause")
        for agent in conversation.agents.values { await agent.close() }
    }

    static func notices(_ said: Said) -> [JSONValue] {
        said.lines.compactMap { JSONValue.line(Substring($0))?["notify"] }
    }

    /// Q264 «1»: uDeck's own sound for a chat paused at a limit.
    @Test("a chat that waits at a limit with nowhere to go: a notice of its pause, uDeck's own sound «pause», where it is shown — no «Готово» for that turn",
          arguments: ["", "[notice-limit] "])
    func pauseNotice(_ mode: String) async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        // Spent at once — or a turn claude begins itself for a background
        // task's notice meets the limit, after the person's own was answered.
        if mode.isEmpty { try Data().write(to: home.appendingPathComponent(".claude-pers2/fake-limited")) }
        let said = Said()
        let app = app(home, said: said)
        await app.handle(#"{"event":"hello","view":"B","place":"card","size":{"columns":8,"rows":6},"language":"ru"}"#)
        await app.handle(#"{"event":"choose","row":"message","menu":"account","option":"pers2"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        conversation.first.name("Сборка", from: .person)
        #expect(app.places["B"]?.selection == conversation.id)
        conversation.send(mode + "Look at the folder")
        try await until("the wait") {
            for ask in claude.asks { claude.answer(ask, with: .allow) }
            return app.waitingForLimit[conversation.id] != nil
        }
        try await until("the pause's notice") {
            Self.notices(said).contains { $0["id"]?.string == conversation.id.uuidString && $0["sound"]?.string == "pause" }
        }
        let mine = Self.notices(said).filter { $0["id"]?.string == conversation.id.uuidString }
        let pause = try #require(mine.last, "\(mine)")
        #expect(pause["sound"]?.string == "pause")
        #expect(pause["title"]?.string == "Пауза — Сборка")
        let body = try #require(pause["body"]?.string)
        #expect(body.hasPrefix("Ждёт сброса лимита до ") && body.hasSuffix(" — тогда продолжит сам"), "\(body)")
        #expect(pause["views"] == ["B"], "where it is shown, as «Готово» and «Ждёт ответа»")
        #expect(pause["actions"] == nil)
        #expect(mine.filter { $0["sound"]?.string == "pause" }.count == 1)
        // The turn stopped at the limit says nothing of being done: the only
        // «Готово» is the person's own turn's, before it, when claude began
        // the stopped one itself.
        let done = mine.filter { $0["title"]?.string?.hasPrefix("Готово — ") == true }
        #expect(done.count == (mode.isEmpty ? 0 : 1), "\(mine.map { $0["title"]?.string ?? "" })")
        // Said where the work is said, the dot grey: nothing goes on, and it
        // is not done either (Q269 «1»).
        app.render()
        let rows = said.lastCard?["rows"]?.array ?? []
        let live = rows.compactMap { $0["bar"] }.first { $0["id"]?.string == "live" }?["items"]?.array?.first?["badge"]
        let line = live?["text"]?.string ?? ""
        #expect(line.hasPrefix("Пауза: лимит, продолжит сам в "), "\(line)")
        let title = rows.first?["bar"]?["items"]?.array?.compactMap { $0["title"] }.first
        #expect(title?["tone"]?.string == "idle", "\(String(describing: title))")
        if let last = done.last { #expect(mine.lastIndex(of: last)! < mine.lastIndex(of: pause)!) }
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("a session continued from the history goes on under the account Auto picks, not the main one")
    func historyUnderAuto() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent(".claude/projects/-tmp")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID().uuidString.lowercased()
        let transcript = folder.appendingPathComponent("\(id).jsonl")
        try (#"{"type":"user","sessionId":"\#(id)","cwd":"/tmp","message":{"role":"user","content":"look at it"},"timestamp":"2026-11-22T10:00:00Z"}"#
            + "\n").write(to: transcript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: transcript.path)
        // The main account's week spent, as on 11-26; the mirrors with room.
        let week = { (used: Int) in #"{"five_hour":{"utilization":10,"resets_at":"2099-01-01T00:00:00Z"},"seven_day":{"utilization":\#(used),"resets_at":"2099-01-07T00:00:00Z"}}"# }
        try week(100).write(to: home.appendingPathComponent(".claude/fake-usage.json"), atomically: true, encoding: .utf8)
        try week(30).write(to: home.appendingPathComponent(".claude-pers2/fake-usage.json"), atomically: true, encoding: .utf8)
        try week(60).write(to: home.appendingPathComponent(".claude-pers3/fake-usage.json"), atomically: true, encoding: .utf8)
        let app = app(home)
        setenv("UDECK_SETTING_ACCOUNT_MODE", "\"headroom\"", 1)
        defer { unsetenv("UDECK_SETTING_ACCOUNT_MODE") }
        app.limits["main"] = AccountLimits(fiveHour: UsageWindow(used: 0.1, resetsAt: nil), week: UsageWindow(used: 1.0, resetsAt: nil))
        app.limits["pers2"] = AccountLimits(fiveHour: UsageWindow(used: 0.1, resetsAt: nil), week: UsageWindow(used: 0.3, resetsAt: nil))
        app.limits["pers3"] = AccountLimits(fiveHour: UsageWindow(used: 0.1, resetsAt: nil), week: UsageWindow(used: 0.6, resetsAt: nil))
        await app.handle(#"{"event":"select","id":"history"}"#)
        await app.handle(#"{"event":"select","id":"h:\#(id)"}"#)
        let claude = try #require(app.conversations.first?.claude)
        #expect(claude.account.name == "pers2", "Auto's pick among those that share the main one's sessions")
        for conversation in app.conversations { for agent in conversation.agents.values { await agent.close() } }
    }

    @Test("an account chosen by hand stays: the session waits for the reset and says so")
    func waitsWhenChosenByHand() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        try Data().write(to: home.appendingPathComponent(".claude-pers2/fake-limited"))
        let app = app(home)
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.handle(#"{"event":"choose","row":"message","menu":"account","option":"pers2"}"#)
        #expect(!app.autoAccount)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        conversation.send("Look at the folder")
        try await until("the wait") {
            claude.items.contains { if case .note(_, let text) = $0 { text.hasPrefix("limit-stop:pers2|") } else { false } }
        }
        #expect(claude.account.name == "pers2")
        #expect(app.waitingForLimit[conversation.id] != nil)
        await app.handle(#"{"event":"choose","row":"message","menu":"account","option":"auto"}"#)
        #expect(app.autoAccount)
        for agent in conversation.agents.values { await agent.close() }
    }

    /// What the stand-in says of an account's week, `used` percent of it.
    static func week(_ used: Int, resets: Date) -> String {
        let at = ISO8601DateFormatter().string(from: resets)
        return #"{"five_hour":{"utilization":10,"resets_at":"\#(at)"},"seven_day":{"utilization":\#(used),"resets_at":"\#(at)"}}"#
    }

    @Test("a window whose reset has passed since it was seen is spent no more")
    func windowPastItsReset() {
        let now = Date()
        let limits = AccountLimits(fiveHour: UsageWindow(used: 0.2, resetsAt: now.addingTimeInterval(600)),
                                   week: UsageWindow(used: 1.0, resetsAt: now.addingTimeInterval(-60)))
        #expect(limits.windows(now: now).first { $0.isWeekly }?.used == 0)
        #expect(limits.windows(now: now.addingTimeInterval(-120)).first { $0.isWeekly }?.used == 1.0)
        #expect(limits.windows(now: now).first { !$0.isWeekly }?.used == 0.2)
    }

    @Test("a chat stopped at a limit wakes when an account it may go on under has room again — the soonest, not its own's reset (12-04)")
    func wakesAtTheSoonestRoom() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = app(home)
        let now = Date()
        let main = app.accounts[0], pers2 = app.accounts[1]
        // As on 12-03: the account it ran on spent until Monday, the other
        // one's week until the night; pers3 spent for a day; solo shares nothing.
        let monday = now.addingTimeInterval(3 * 86_400), night = now.addingTimeInterval(7 * 3600)
        app.limits["pers2"] = AccountLimits(limitedUntil: monday)
        app.limits["main"] = AccountLimits(fiveHour: UsageWindow(used: 0.3, resetsAt: now.addingTimeInterval(3600)),
                                           week: UsageWindow(used: 1.0, resetsAt: night))
        app.limits["pers3"] = AccountLimits(fiveHour: UsageWindow(used: 1.0, resetsAt: now.addingTimeInterval(4 * 3600)),
                                            week: UsageWindow(used: 1.0, resetsAt: now.addingTimeInterval(86_400)))
        app.limits["solo"] = AccountLimits(week: UsageWindow(used: 0.1, resetsAt: nil))
        #expect(app.wakeAfterLimit(from: pers2, until: monday, now: now) == night)
        #expect(app.accountAfterLimit(from: pers2, until: monday, now: now) == nil)
        #expect(app.accountAfterLimit(from: pers2, until: monday, now: night.addingTimeInterval(1)) == main,
                "its week reset since it was seen: room again")
        // An account with nothing known spent: it may go on now.
        app.limits["pers3"] = nil
        #expect(app.wakeAfterLimit(from: pers2, until: monday, now: now) == now)
        // An account chosen by hand: its own reset.
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"en"}"#)
        await app.handle(#"{"event":"choose","row":"message","menu":"account","option":"pers2"}"#)
        #expect(!app.autoAccount)
        #expect(app.wakeAfterLimit(from: pers2, until: monday, now: now) == monday)
        #expect(app.accountAfterLimit(from: pers2, until: monday, now: monday) == pers2)
    }

    @Test("stopped where no account has room, a chat goes on by itself as soon as one has — not at its own account's reset (12-04)")
    func goesOnWhenOneHasRoom() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        for name in ["pers2", "pers3"] { try Data().write(to: home.appendingPathComponent(".claude-\(name)/fake-limited")) }
        let (look, after) = (AgentsApp.lookAgain, AgentsApp.afterReset)
        AgentsApp.lookAgain = 1
        AgentsApp.afterReset = 0.2
        defer { AgentsApp.lookAgain = look; AgentsApp.afterReset = after }
        // The main account's week spent, for a few seconds more — as it says
        // to whoever asks, and as the plugin knows.
        let frees = Date().addingTimeInterval(6)
        try Self.week(100, resets: frees).write(to: home.appendingPathComponent(".claude/fake-usage.json"), atomically: true, encoding: .utf8)
        let app = app(home)
        app.limits["main"] = AccountLimits(week: UsageWindow(used: 1.0, resetsAt: frees))
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        conversation.send("Look at the folder")
        // pers2 refuses, then pers3 it went on under: nothing has room.
        try await until("the pause") { app.pausedUntil[conversation.id] != nil }
        let wake = try #require(app.pausedUntil[conversation.id])
        #expect(wake <= frees.addingTimeInterval(1), "when main has room, not in the hour the mirrors reset")
        let key = try #require(conversation.first.nameKey)
        #expect(PausedStore.load(home: home).entries[key]?.stopped == "Look at the folder")
        try await until("going on under main") { claude.account.name == "main" && !claude.asks.isEmpty }
        #expect(app.pausedUntil[conversation.id] == nil)
        #expect(PausedStore.load(home: home).entries.isEmpty)
        let users = claude.items.filter { if case .user(_, "Look at the folder") = $0 { true } else { false } }
        #expect(users.count == 1)
        claude.answer(claude.asks[0], with: .allow)
        try await until("the turn's end") { claude.state == .idle }
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("a chat waiting at a limit that the person writes in, going on elsewhere, is paused no more — nothing of before sent again (12-04: «А почему сейчас?»)")
    func writtenInWhilePaused() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        for name in ["pers2", "pers3"] { try Data().write(to: home.appendingPathComponent(".claude-\(name)/fake-limited")) }
        let (look, after) = (AgentsApp.lookAgain, AgentsApp.afterReset)
        AgentsApp.lookAgain = 1
        AgentsApp.afterReset = 0.2
        defer { AgentsApp.lookAgain = look; AgentsApp.afterReset = after }
        let usage = home.appendingPathComponent(".claude/fake-usage.json")
        try Self.week(100, resets: Date().addingTimeInterval(3600)).write(to: usage, atomically: true, encoding: .utf8)
        let app = app(home)
        app.limits["main"] = AccountLimits(week: UsageWindow(used: 1.0, resetsAt: Date().addingTimeInterval(3600)))
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        conversation.send("Look at the folder")
        try await until("the pause") { app.pausedUntil[conversation.id] != nil }
        // The main account has room again, not yet looked at: the person writes.
        try Self.week(10, resets: Date().addingTimeInterval(7 * 86_400)).write(to: usage, atomically: true, encoding: .utf8)
        app.limits["main"] = AccountLimits(week: UsageWindow(used: 0.1, resetsAt: nil))
        conversation.send("Go on")
        try await until("going on under main") { claude.account.name == "main" && !claude.asks.isEmpty }
        #expect(app.pausedUntil[conversation.id] == nil, "no pause said once it went on")
        #expect(app.waitingForLimit[conversation.id] == nil)
        #expect(PausedStore.load(home: home).entries.isEmpty)
        claude.answer(claude.asks[0], with: .allow)
        try await until("the turn's end") { claude.state == .idle }
        // A wait of before, had it been left, would send its message again now.
        try await Task.sleep(for: .seconds(3))
        let before = claude.items.filter { if case .user(_, "Look at the folder") = $0 { true } else { false } }
        #expect(before.count == 1)
        #expect(claude.state == .idle && claude.asks.isEmpty)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("a chat whose program takes no stop is started again where it was, what waited put back to send (12-04: «■ не работает»)",
          arguments: [false, true])
    func hungStartsAgain(_ pressedAgain: Bool) async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let (answer, again) = (ChatSession.stopAnswer, ChatSession.stopAgainAfter)
        ChatSession.stopAnswer = pressedAgain ? .seconds(60) : .seconds(1)
        ChatSession.stopAgainAfter = 0.5
        defer { ChatSession.stopAnswer = answer; ChatSession.stopAgainAfter = again }
        let app = app(home)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        conversation.send("[deaf] look")
        try await until("the turn") { claude.state == .working }
        try await until("its id") { claude.sessionID != nil }
        conversation.send("1 пробуй")
        let id = try #require(claude.sessionID)
        claude.interrupt()
        if pressedAgain {
            // Pressed again at once: a double click, not a program that hangs.
            claude.interrupt()
            #expect(claude.state == .working)
            try await Task.sleep(for: .seconds(0.7))
            claude.interrupt()
        }
        try await until("started again") {
            claude.state == .idle && claude.items.contains { if case .note(_, "hung") = $0 { true } else { false } }
        }
        #expect(claude.sessionID == id, "where it was")
        #expect(claude.unsentMessages.map(\.text) == ["1 пробуй"])
        #expect(claude.waitingMessages.isEmpty)
        // And it takes a message again.
        conversation.send("Look at the folder")
        try await until("answered") {
            for ask in claude.asks { claude.answer(ask, with: .allow) }
            return claude.state == .idle && claude.items.contains { if case .user(_, "Look at the folder") = $0 { true } else { false } }
        }
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("every account's limits as rings to a uDeck that draws them: the week outside, the 5 hours inside, the letter the person set, the chat's selected with its figure (task 40)")
    func limitRings() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = app(home)
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru","fields":["bar.badge.rings"]}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        let now = Date()
        let mine = claude.account.name
        app.limits = [:]
        // Not known yet: the rings stand all the same, empty.
        var badge = try #require(AgentsCard.limitsBadge(claude, app, now: now))
        var rings = try #require(badge["rings"]?.array)
        #expect(rings.count == app.accounts.count, "an account a ring, in the order of the settings")
        #expect(rings.first?["outer"] == nil && rings.first?["inner"] == nil, "not known: empty grey rings")
        #expect(rings.first?["text"]?.string == "О" && rings.first?["help"]?.string == "Основная", "the name's first letter, a capital")
        app.limits[mine] = AccountLimits(fiveHour: UsageWindow(used: 0.12, resetsAt: now.addingTimeInterval(7200)),
                                         week: UsageWindow(used: 0.71, resetsAt: now.addingTimeInterval(3 * 86_400)))
        badge = try #require(AgentsCard.limitsBadge(claude, app, now: now))
        rings = try #require(badge["rings"]?.array)
        let chat = try #require(rings.first { $0["selected"]?.bool == true })
        #expect(chat["outer"]?.number == 0.71 && chat["outerTone"]?.string == "warn", "the week outside, yellow from 60%")
        #expect(chat["inner"]?.number == 0.12 && chat["innerTone"]?.string == "info", "the 5 hours inside, blue")
        #expect(chat["note"]?.string == "71%" && badge["text"]?.string == "Лимит 71%", "its fuller window after the rings; said aloud as before")
        #expect(badge["details"]?.array?.isEmpty == false, "a click: the tiles of every account")
        // The person's letter, two characters at most.
        await app.handle(#"{"event":"settings","settings":{"letters.\#(mine)":"Лич"}}"#)
        rings = try #require(AgentsCard.limitsBadge(claude, app, now: now)?["rings"]?.array)
        #expect(rings.first { $0["selected"]?.bool == true }?["text"]?.string == "Ли")
        // At its limit: when it ends.
        app.limits[mine] = AccountLimits(fiveHour: UsageWindow(used: 1, resetsAt: now.addingTimeInterval(3600)), week: nil,
                                         limitedUntil: now.addingTimeInterval(3600))
        rings = try #require(AgentsCard.limitsBadge(claude, app, now: now)?["rings"]?.array)
        #expect(rings.first { $0["selected"]?.bool == true }?["note"]?.string?.hasPrefix("до ") == true)
        // The list Settings shows: a line an account, «Буква» in it.
        let list = try #require(LimitRings.list(app)["list"])
        #expect(list["key"]?.string == "letters" && list["label"]?.string == "Буква" && list["section"]?.string == "Аккаунты")
        #expect(list["items"]?.array?.first?["text"]?.string == "Основная" && list["items"]?.array?.first?["placeholder"]?.string == "О")
        // A uDeck that does not draw rings: «Лимит N%» as before.
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        #expect(AgentsCard.limitsBadge(claude, app, now: now)?["rings"] == nil)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("how much of the chat's account is used beside its context: the fuller window, toned; a click lists every account, the chat's first (12-04, used 12-05)")
    func limitsLeft() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = app(home)
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        let now = Date()
        let mine = claude.account.name
        app.limits = [:]
        #expect(AgentsCard.limitsBadge(claude, app, now: now) == nil, "nothing until a limit is known")
        app.limits[mine] = AccountLimits(fiveHour: UsageWindow(used: 0.3, resetsAt: now.addingTimeInterval(7200)),
                                         week: UsageWindow(used: 0.08, resetsAt: now.addingTimeInterval(3 * 86_400)))
        var badge = try #require(AgentsCard.limitsBadge(claude, app, now: now))
        // Used, as the context's badge says it (12-05: «сколько потратилось»).
        #expect(badge["text"]?.string == "Лимит 30%", "the 5 hours, the fuller window")
        #expect(badge["tone"]?.string == "info")
        #expect(badge["fill"]?.number == 0.3)
        var details = try #require(badge["details"]?.array)
        // As drawn on the page of variants (12-04, «1»): a heading, the chat's
        // account first with «этот чат», two meters on a line each, one line
        // of the week's reset; an account nothing is known of left out.
        let heading = try #require(details.first?["bar"]?["items"]?.array)
        #expect(heading.first?["title"]?["text"]?.string == AgentsCard.accountName(claude.account, app))
        #expect(heading.dropFirst().first?["tag"]?.string == "этот чат")
        #expect(details.first?["bar"]?["divider"] == nil, "no line over the first")
        let meters = details.compactMap { $0["meter"] }
        #expect(meters.map { $0["label"]?.string } == ["5 часов", "Неделя"])
        #expect(meters.map { $0["caption"]?.string } == ["30%", "8%"])
        #expect(meters.allSatisfy { $0["inline"]?.bool == true })
        #expect(details.last?["text"]?.string?.hasPrefix("Неделя сбросится ") == true)
        // Codex, read without a Codex chat: last, a line over it, its plan.
        app.codexLimits = CodexRateLimits(["primary": ["usedPercent": 5, "windowDurationMins": 300, "resetsAt": .number(now.timeIntervalSince1970 + 3600)],
                                           "secondary": ["usedPercent": 19, "windowDurationMins": 10080,
                                                         "resetsAt": .number(now.timeIntervalSince1970 + 86_400)],
                                           "planType": "plus"])
        details = try #require(AgentsCard.limitsBadge(claude, app, now: now)?["details"]?.array)
        let codex = try #require(details.firstIndex { $0["bar"]?["id"]?.string == "limits-codex" })
        #expect(details[codex]["bar"]?["divider"]?.bool == true)
        #expect(details[codex]["bar"]?["items"]?.array?.first?["title"]?["text"]?.string == "Codex · Plus")
        #expect(details[(codex + 1)...].compactMap { $0["meter"]?["caption"]?.string } == ["5%", "19%"])
        app.codexLimits = nil
        // Much used: yellow, then red; a window past its reset counts as unused again.
        app.limits[mine] = AccountLimits(fiveHour: UsageWindow(used: 0.99, resetsAt: now.addingTimeInterval(-60)),
                                         week: UsageWindow(used: 0.7, resetsAt: now.addingTimeInterval(86_400)))
        badge = try #require(AgentsCard.limitsBadge(claude, app, now: now))
        #expect(badge["text"]?.string == "Лимит 70%" && badge["tone"]?.string == "warn")
        app.limits[mine]?.week = UsageWindow(used: 0.9, resetsAt: now.addingTimeInterval(86_400))
        #expect(AgentsCard.limitsBadge(claude, app, now: now)?["tone"]?.string == "crit")
        // At its limit: until when.
        app.limits[mine]?.limitedUntil = now.addingTimeInterval(3600)
        #expect(AgentsCard.limitsBadge(claude, app, now: now)?["text"]?.string?.hasPrefix("Лимит до ") == true)
        // The account menu says what is left too.
        app.limits[mine] = AccountLimits(fiveHour: UsageWindow(used: 0.3, resetsAt: nil), week: UsageWindow(used: 0.08, resetsAt: nil))
        #expect(AgentsCard.limitsText(claude.account, app, now: now) == "5 ч 30% · неделя 8%")
        // Switched off: none.
        setenv("UDECK_SETTING_LIMITS_BADGE", "false", 1)
        defer { unsetenv("UDECK_SETTING_LIMITS_BADGE") }
        let off = AgentsApp(home: home) { _ in }
        off.limits[mine] = app.limits[mine]
        #expect(AgentsCard.limitsBadge(claude, off, now: now) == nil)
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("for a uDeck that draws tiles, the list is tiles in small letters: the chat's tinted, ✳ and ◎, a week used up pink with its word, the pace only when it ends before the reset (12-05, «1»)")
    func limitsTiles() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = app(home)
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru","rows":["text","bar","meter","group","note"]}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        let now = Date()
        let mine = claude.account.name
        // The week at 31%, 19% of it spent in the last hour and a half: it ends before its reset in three days.
        var limits = AccountLimits(fiveHour: nil, week: UsageWindow(used: 0.31, resetsAt: now.addingTimeInterval(3 * 86_400)))
        limits.noteWeek(0.12, at: now.addingTimeInterval(-5400))
        limits.noteWeek(0.31, at: now)
        app.limits = [mine: limits, "pers2": AccountLimits(fiveHour: nil, week: UsageWindow(used: 1, resetsAt: now.addingTimeInterval(86_400)))]
        app.codexLimits = CodexRateLimits(["primary": ["usedPercent": 100, "windowDurationMins": 300, "resetsAt": .number(now.timeIntervalSince1970 + 3600)],
                                           "secondary": ["usedPercent": 17, "windowDurationMins": 10080,
                                                         "resetsAt": .number(now.timeIntervalSince1970 + 86_400)],
                                           "planType": "plus"])
        let tiles = try #require(AgentsCard.limitsBadge(claude, app, now: now)?["details"]?.array)
        let groups = tiles.compactMap { $0["group"] }
        #expect(groups.count == tiles.count, "tiles only: \(tiles)")
        // The chat's own first, tinted, «· этот чат» by its name; ✳; when the week resets at the right.
        let first = try #require(groups.first?["rows"]?.array)
        #expect(groups.first?["accent"]?.bool == true && groups.dropFirst().allSatisfy { $0["accent"] == nil })
        let head = try #require(first.first?["bar"]?["items"]?.array)
        #expect(head.first?["mark"]?["text"]?.string == "✳")
        #expect(head.dropFirst().first?["title"]?["text"]?.string == AgentsCard.accountName(claude.account, app))
        #expect(head.contains { $0["note"]?["text"]?.string == "· этот чат" && $0["note"]?["tone"]?.string == "info" })
        let resets = try #require(head.last?["note"]?["text"]?.string)
        // Capitals, as everywhere (Q240 «1»; 12-06: «я же просил с большой»): small only after «·».
        #expect(resets.hasPrefix("Сброс ") && resets.dropFirst(6).first?.isUppercase == true, "the day with a capital too: \(resets)")
        #expect(first.compactMap { $0["meter"]?["label"]?.string } == ["Неделя"], "no 5 hours when none is known")
        let pace = try #require(first.last?["note"])
        #expect(pace["dot"]?.bool == true && pace["tone"]?.string == "warn")
        #expect(pace["text"]?.string?.hasPrefix("Так неделя кончится через ") == true && pace["text"]?.string?.hasSuffix(" — раньше сброса") == true)
        // pers2's week used up: a spent meter, and its word under it.
        let second = try #require(groups.dropFirst().first?["rows"]?.array)
        let spent = try #require(second.compactMap { $0["meter"] }.first)
        #expect(spent["value"]?.number == 1 && spent["state"]?.string == "crit" && spent["caption"]?.string == "100%")
        #expect(second.last?["note"]?["text"]?.string?.hasPrefix("Исчерпана — до ") == true && second.last?["note"]?["tone"]?.string == "crit")
        // Codex last: ◎, «Plus», its 5 hours used up.
        let codex = try #require(groups.last?["rows"]?.array)
        let codexHead = try #require(codex.first?["bar"]?["items"]?.array)
        #expect(codexHead.first?["mark"]?["text"]?.string == "◎" && codexHead.contains { $0["note"]?["text"]?.string == "Plus" })
        #expect(codex.compactMap { $0["meter"]?["label"]?.string } == ["5 часов", "Неделя"])
        #expect(codex.contains { $0["note"]?["text"]?.string?.hasPrefix("Исчерпаны — до ") == true })
        // At a slower pace, no word of it: the week lasts until it resets.
        var slow = AccountLimits(fiveHour: nil, week: UsageWindow(used: 0.31, resetsAt: now.addingTimeInterval(3 * 86_400)))
        slow.noteWeek(0.30, at: now.addingTimeInterval(-5400))
        slow.noteWeek(0.31, at: now)
        app.limits[mine] = slow
        let calm = try #require(AgentsCard.limitsBadge(claude, app, now: now)?["details"]?.array?.first?["group"]?["rows"]?.array)
        #expect(!calm.contains { $0["note"]?["dot"]?.bool == true })
        // A uDeck that does not say it draws tiles gets the list it always did.
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        let plain = try #require(AgentsCard.limitsBadge(claude, app, now: now)?["details"]?.array)
        #expect(plain.allSatisfy { $0["group"] == nil } && plain.contains { $0["meter"] != nil })
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("a chat waiting at a limit when the plugin stopped waits again when it starts, and goes on by itself where there is room")
    func waitsAgainAfterAStart() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        for name in ["pers2", "pers3"] { try Data().write(to: home.appendingPathComponent(".claude-\(name)/fake-limited")) }
        let (look, after) = (AgentsApp.lookAgain, AgentsApp.afterReset)
        AgentsApp.lookAgain = 1
        AgentsApp.afterReset = 0.2
        defer { AgentsApp.lookAgain = look; AgentsApp.afterReset = after }
        let usage = home.appendingPathComponent(".claude/fake-usage.json")
        try Self.week(100, resets: Date().addingTimeInterval(3600)).write(to: usage, atomically: true, encoding: .utf8)
        let first = app(home)
        first.limits["main"] = AccountLimits(week: UsageWindow(used: 1.0, resetsAt: Date().addingTimeInterval(3600)))
        await first.newConversation(in: home, provider: .claude)
        let conversation = try #require(first.conversations.first)
        let claude = try #require(conversation.claude)
        try await until("idle") { claude.state == .idle }
        conversation.send("Look at the folder")
        try await until("the pause") { first.pausedUntil[conversation.id] != nil }
        let sessionID = try #require(claude.sessionID)
        let keep = Kept.of(conversation)
        for agent in conversation.agents.values { await agent.close() }
        // Its transcript, where the plugin started again looks for it.
        let folder = home.appendingPathComponent(".claude/projects/-tmp")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try (#"{"type":"user","sessionId":"\#(sessionID)","cwd":"\#(home.path)","message":{"role":"user","content":"Look at the folder"},"timestamp":"2026-12-04T10:00:00Z"}"#
            + "\n").write(to: folder.appendingPathComponent("\(sessionID).jsonl"), atomically: true, encoding: .utf8)
        // Started again: the main account's week has reset meanwhile.
        try Self.week(10, resets: Date().addingTimeInterval(7 * 86_400)).write(to: usage, atomically: true, encoding: .utf8)
        let second = app(home)
        second.limits["main"] = AccountLimits(week: UsageWindow(used: 0.1, resetsAt: nil))
        second.limits["pers2"] = AccountLimits(limitedUntil: Date().addingTimeInterval(3600))
        second.restore(keep)
        let restored = try #require(second.conversations.first)
        let again = try #require(restored.claude)
        #expect(second.pausedUntil[restored.id] != nil, "waiting again")
        try await until("going on under main") { again.account.name == "main" && !again.asks.isEmpty }
        #expect(second.pausedUntil[restored.id] == nil)
        #expect(PausedStore.load(home: home).entries.isEmpty)
        again.answer(again.asks[0], with: .allow)
        try await until("the turn's end") { again.state == .idle }
        // Paused again and opened from the history after the start: not waiting — its message is unsent.
        second.setPaused(try #require(restored.first.nameKey),
                         PausedStore.Entry(account: "pers2", until: Date().addingTimeInterval(3600), stopped: "Look again",
                                           told: nil, at: Date()))
        second.openRestored = true
        for agent in restored.agents.values { await agent.close() }
        let entries = second.paused
        second.forget(restored.id)
        second.paused = entries
        entries.save(home: home)
        second.restore(keep)
        let reopened = try #require(second.conversations.first?.claude)
        #expect(reopened.unsentMessages.map(\.text) == ["Look again"], "its message is the person's to send")
        #expect(second.pausedUntil.isEmpty && PausedStore.load(home: home).entries.isEmpty, "not waiting")
        for conversation in second.conversations { for agent in conversation.agents.values { await agent.close() } }
    }

    @Test("an account no session runs on is asked for its limits by a short run that sends nothing")
    func probe() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let json = #"{"five_hour":{"utilization":64,"resets_at":"2099-01-01T00:00:00Z"},"seven_day":{"utilization":12,"resets_at":"2099-01-07T00:00:00Z"}}"#
        try Data(json.utf8).write(to: home.appendingPathComponent(".claude-pers2/fake-usage.json"))
        let said = Said()
        let app = app(home, said: said)
        await app.refreshOtherLimits(force: true)
        #expect(app.limits["pers2"]?.fiveHour?.used == 0.64)
        #expect(app.limits["pers2"]?.week?.used == 0.12)
        #expect(app.limits["main"]?.week?.used == 0.2, "the stand-in's own default")
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":6},"language":"ru"}"#)
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        try await until("idle") { conversation.claude?.state == .idle }
        app.render()
        let pickers = try #require(said.lastCard?["rows"]?.array?.compactMap { $0["input"]?["pickers"]?.array }.first)
        // The account is a row of the session's panel since 11-28.
        let panel = try #require(pickers.first { $0["id"]?.string == "panel" }?["panel"]?.array)
        let menu = try #require(panel.first { $0["id"]?.string == "account" })
        #expect(menu["selected"]?.string == "auto")
        #expect(menu["text"]?.string == "Учётка")
        let options = try #require(menu["options"]?.array)
        #expect(options.compactMap { $0["id"]?.string } == ["auto", "main", "pers2", "pers3", "solo"])
        #expect(options[0]["note"]?.string?.hasPrefix("Сейчас ") == true)
        // Used, as the badge says it (12-05).
        #expect(options[2]["note"]?.string == "5 ч 64% · неделя 12%")
        for agent in conversation.agents.values { await agent.close() }
    }
}
