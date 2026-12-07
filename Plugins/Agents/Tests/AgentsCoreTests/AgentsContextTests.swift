import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// The context on the card as the operator built it (11-28), each part a
/// setting: what is kept of it as a session goes, the badge and its details,
/// the settings told while Agents runs, the preview for Settings, and when it
/// compacts in the pause.
@Suite("The context, as the operator built it")
@MainActor
struct AgentsContextTests {
    @Test("settings: from the environment as JSON, then as the settings event says; his set by default")
    func settings() {
        var settings = AgentsSettings(environment: ["UDECK_SETTING_CTX_BADGE": "\"percent\"", "UDECK_SETTING_CTX_PAUSE_AT": "80",
                                                    "UDECK_SETTING_KEEP_AWAKE": "false", "PATH": "/usr/bin"])
        #expect(settings.context.badge == "percent")
        #expect(settings.context.pauseAt == 80)
        #expect(settings.bool("keep_awake", true) == false)
        settings.update(.object(["ctx_badge": .string("tokens"), "ctx_pause_at": .number(20), "sleep_show": .string("two")]))
        #expect(settings.context.badge == "tokens")
        #expect(settings.context.pauseAt == 40, "kept inside the declared range")
        #expect(settings.sleepShown == "two")
        let standard = AgentsSettings().context
        #expect(standard.badge == "tokens" && standard.tone && standard.details == "click")
        #expect([standard.parts, standard.graph, standard.turns, standard.heavy, standard.cache, standard.week, standard.cost,
                 standard.model, standard.account, standard.auto, standard.compactNow, standard.compactHint, standard.fresh,
                 standard.pause, standard.mark].allSatisfy { $0 })
        #expect(standard.pauseAt == 70)
        #expect(AgentsSettings().sleepShown == "icon")
    }

    @Test("the track: live from each call, a tool's share of the growth, a turn's growth, a compaction and what it left")
    func track() {
        var track = ContextTrack()
        let start = Date()
        track.call(ClaudeCallUsage(input: 2, cacheRead: 40_000, cacheWritten: 8_000, output: 500), at: start)
        #expect(track.tokens == 48_502)
        track.tool(id: "tool-1", label: "Read agents.log")
        track.tool(id: "tool-2", label: "Bash swift test")
        track.call(ClaudeCallUsage(input: 2, cacheRead: 48_000, cacheWritten: 30_500, output: 300), at: start.addingTimeInterval(5))
        // 78 502 − 48 002 − 500 = 30 000, shared by the two.
        #expect(track.heavy.map(\.tokens) == [15_000, 15_000])
        track.turnEnded(at: start.addingTimeInterval(6), costUSD: 1.5, durationMs: 6000, apiMs: 4000)
        #expect(track.points.count == 1)
        #expect(track.growth == [78_802 - 48_002], "from the first call of the turn")
        #expect(track.costUSD == 1.5 && track.wallMs == 6000 && track.apiMs == 4000)
        #expect(track.cacheCold(now: start.addingTimeInterval(60)) != nil, "an hour's cache, warm a minute after")
        #expect(track.cacheCold(now: start.addingTimeInterval(4000)) == nil)

        track.compacted(at: start.addingTimeInterval(10), from: 78_802)
        track.summary("This session is being continued from a previous conversation…")
        track.measured(9_000, at: start.addingTimeInterval(20))
        #expect(track.compactions.count == 1)
        #expect(track.compactions[0].fromTokens == 78_802 && track.compactions[0].toTokens == 9_000)
        #expect(track.compactions[0].summary?.hasPrefix("This session") == true)
        #expect(track.tokens == 9_000)
        #expect(track.points.last?.compacted == true)
        #expect(track.heavy.isEmpty, "what took the most was compacted away")
    }

    @Test("a continued session's track from its transcript: turns, the line, what took the most, a compaction, the cache")
    func rebuilt() throws {
        let file = testHome("transcript").appendingPathExtension("jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        func usage(_ read: Int, _ out: Int) -> String {
            #"{"input_tokens":2,"cache_read_input_tokens":\#(read),"cache_creation_input_tokens":100,"output_tokens":\#(out),"cache_creation":{"ephemeral_1h_input_tokens":100,"ephemeral_5m_input_tokens":0}}"#
        }
        let now = Date()
        let stamp = { (minutes: Double) in
            let format = ISO8601DateFormatter()
            format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return format.string(from: now.addingTimeInterval(minutes * 60))
        }
        let lines = [
            #"{"type":"user","timestamp":"\#(stamp(-50))","message":{"role":"user","content":"look at the log"}}"#,
            #"{"type":"assistant","timestamp":"\#(stamp(-49))","message":{"usage":\#(usage(20_000, 100)),"content":[{"type":"tool_use","id":"t1","name":"Read","input":{"file_path":"/tmp/agents.log"}}]}}"#,
            #"{"type":"user","timestamp":"\#(stamp(-49))","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"..."}]}}"#,
            #"{"type":"assistant","timestamp":"\#(stamp(-48))","message":{"usage":\#(usage(60_000, 300)),"content":[{"type":"text","text":"it says…"}]}}"#,
            #"{"type":"assistant","isSidechain":true,"timestamp":"\#(stamp(-47))","message":{"usage":\#(usage(900_000, 1)),"content":[]}}"#,
            #"{"type":"user","timestamp":"\#(stamp(-40))","message":{"role":"user","content":"and now?"}}"#,
            #"{"type":"assistant","timestamp":"\#(stamp(-39))","message":{"usage":\#(usage(70_000, 200)),"content":[{"type":"text","text":"now…"}]}}"#,
            #"{"type":"system","subtype":"compact_boundary","timestamp":"\#(stamp(-30))","compactMetadata":{"trigger":"manual","preTokens":70300}}"#,
            #"{"type":"user","timestamp":"\#(stamp(-29))","isCompactSummary":true,"message":{"role":"user","content":"This session is being continued…"}}"#,
            #"{"type":"user","timestamp":"\#(stamp(-20))","message":{"role":"user","content":"go on"}}"#,
            #"{"type":"assistant","timestamp":"\#(stamp(-19))","message":{"model":"claude-opus-5-5","usage":\#(usage(9_000, 100)),"content":[{"type":"text","text":"on it"}]}}"#,
            #"{"type":"assistant","timestamp":"\#(stamp(-18))","message":{"model":"<synthetic>","content":[{"type":"text","text":"No response requested."}]}}"#,
        ]
        try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        // Before the compaction: what the Read added.
        try (lines.prefix(7).joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        let before = ContextTrack.rebuilt(from: file)
        #expect(before.heavy.first?.label.hasPrefix("Read") == true, "\(before.heavy)")
        #expect(before.heavy.first?.tokens == 60_102 - 20_102 - 100)
        try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        let track = ContextTrack.rebuilt(from: file)
        #expect(track.points.filter { !$0.compacted }.count == 2, "two turns ended before the last words: \(track.points)")
        #expect(track.heavy.isEmpty, "what took the most was compacted away")
        #expect(track.compactions.count == 1)
        #expect(track.compactions.first?.fromTokens == 70_300)
        #expect(track.compactions.first?.toTokens == 9_102)
        #expect(track.tokens == 9_202, "the last call: its prompt and its answer")
        #expect(track.cacheCold(now: now) != nil, "an hour's cache from a call 19 minutes ago")
        #expect(!track.isEmpty)
        #expect(track.model == "claude-opus-5-5", "the last real answer's model, not a synthetic one's")
        #expect(ContextTrack.rebuilt(from: file.appendingPathExtension("missing")).isEmpty)
    }

    @Test("with nothing known yet every part chosen is still there, saying when it will be")
    func nothingYet() throws {
        let app = app()
        let bare = ContextCard.Facts(tokens: 250_000, window: 1_000_000, model: "Opus 5.5", account: "main")
        let rows = try #require(ContextCard.badge(bare, ContextLook.standard, app)?["details"]?.array)
        let labels = rows.compactMap { $0["kv"]?[0]?.string }
        for label in ["How it grew", "To compaction", "Cache", "Week", "Session", "Model", "Account"] {
            #expect(labels.contains(label), "\(label) missing: \(labels)")
        }
        #expect(rows.contains { $0["text"]?.string == "Nothing large yet" })
        #expect(rows.contains { $0["kv"]?[1]?.string == "main · its limit after a turn" })
    }

    func app() -> AgentsApp {
        let home = testHome("agents-context")
        return AgentsApp(home: home) { _ in }
    }

    @Test("for a uDeck that draws it, the window as chosen (Q292–Q295): the figure, three slim actions with the ones best now, why in a line, how it grew to the line with the forecast, what took the most without «cd …», four tiles, the auto line — every label with a capital")
    func window() async throws {
        let app = app()
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru","rows":["text","bar","meter","spark","group","note","figure","heading","actions","facts"],"fields":["spark.limit","actions.items"]}"#)
        func rows(_ facts: ContextCard.Facts) throws -> [JSONValue] {
            try #require(ContextCard.badge(facts, ContextLook.standard, app)?["details"]?.array)
        }
        func best(_ rows: [JSONValue]) -> [String] {
            (rows.first { $0["actions"] != nil }?["actions"]?["items"]?.array ?? []).filter { $0["now"]?.bool == true }.compactMap { $0["id"]?.string }
        }
        func why(_ rows: [JSONValue]) -> String? { rows.first { $0["note"]?["dot"]?.bool == true }?["note"]?["text"]?.string }
        // 18%, plenty of turns: nothing best, «Места хватает».
        var calm = facts(percent: 18)
        calm.turnGrowth = 10_000
        calm.points = (0..<5).map { .init(at: Date().addingTimeInterval(Double($0) * 60), tokens: 100_000 + $0 * 20_000, compacted: false) }
        let quiet = try rows(calm)
        #expect(quiet.first?["figure"]?["text"]?.string == "18%" && quiet.first?["figure"]?["note"]?.string == "180k из 1M")
        #expect(best(quiet).isEmpty && why(quiet) == "Места хватает — ничего делать не нужно")
        let actions = try #require(quiet.first { $0["actions"] != nil }?["actions"]?["items"]?.array)
        #expect(actions.compactMap { $0["text"]?.string } == ["Сжать", "С подсказкой", "Новый с итогом"])
        #expect(actions.compactMap { $0["note"]?.string } == ["Та же тема", "Что сохранить", "Новая тема"])
        let spark = try #require(quiet.first { $0["spark"] != nil }?["spark"])
        #expect(spark["style"]?.string == "area" && spark["top"]?.number == 100)
        #expect(spark["limit"]?["text"]?.string == "Сожму при 70%" && spark["forecast"]?["text"]?.string?.hasPrefix("≈ ") == true, "\(spark)")
        #expect(quiet.compactMap { $0["heading"]?.string } == ["Как рос", "Больше всего заняли"])
        let tiles = try #require(quiet.first { $0["facts"] != nil }?["facts"]?["items"]?.array)
        #expect(tiles.compactMap { $0["label"]?.string } == ["Кэш", "Неделя · pers2", "Сессия", "Модель"])
        #expect(tiles.first?["value"]?.string == "Тёплый" && tiles.first?["tone"]?.string == "ok")
        #expect(tiles.allSatisfy { ($0["note"]?.string ?? "A").first?.isLowercase == false }, "every note with a capital: \(tiles)")
        #expect(quiet.last?["note"]?["text"]?.string == "Сожму в паузе при 70% · Claude сам — при 97%", "\(String(describing: quiet.last))")
        // 81% with a turn of 24k: four turns to the line, the cache warm — «Сжать» best.
        let one = try rows(facts(percent: 75))
        #expect(best(one) == ["ctx:compact"])
        #expect(why(one)?.hasPrefix("Сжать: ≈ ") == true && why(one)?.hasSuffix(", кэш тёплый") == true)
        // Compacted twice and past 70% again: «Новый с итогом» too.
        var again = facts(percent: 82)
        again.compactions = [.init(at: Date(), fromTokens: 900_000, toTokens: 100_000, summary: nil), .init(at: Date(), fromTokens: 900_000, toTokens: 100_000, summary: nil)]
        let two = try rows(again)
        #expect(best(two) == ["ctx:compact", "ctx:fresh"])
        #expect(why(two)?.contains(" · Новый с итогом: сжимался уже 2 раза") == true)
        // Its model offered a new chat: best whatever the fill.
        var offered = facts(percent: 30)
        offered.offered = true
        #expect(best(try rows(offered)) == ["ctx:fresh"])
        // «С подсказкой» never by itself; «cd …» left out of what took the most.
        var heavy = facts(percent: 40)
        heavy.heavy = [.init(id: "b", label: "Bash cd ~/Workspace/udeck-tabs && swift test", tokens: 3_400)]
        let meter = try #require(try rows(heavy).first { $0["meter"]?["label"]?.string?.contains("swift test") == true }?["meter"])
        #expect(meter["label"]?.string == "swift test · udeck-tabs")
        // A uDeck that does not say it draws them: the details as before.
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        #expect(try rows(calm).allSatisfy { $0["figure"] == nil && $0["actions"] == nil })
    }

    func facts(percent: Int) -> ContextCard.Facts {
        ContextCard.Facts(tokens: percent * 10_000, window: 1_000_000,
                          parts: [.init(id: "messages", name: "", tokens: percent * 10_000 - 5_000, isBuffer: false),
                                  .init(id: "skills", name: "", tokens: 5_000, isBuffer: false),
                                  .init(id: "autocompact_buffer", name: "", tokens: 33_000, isBuffer: true)],
                          compactsAt: 967_000, turnGrowth: 24_000,
                          heavy: [.init(id: "a", label: "Read agents.log", tokens: 38_000)],
                          cacheCold: Date().addingTimeInterval(41 * 60), cacheWarm: true, costUSD: 114.5,
                          wallMs: 3_600_000, apiMs: 600_000, model: "Opus 5.5", effort: "xhigh", account: "pers2",
                          week: UsageWindow(used: 0.96, resetsAt: Date().addingTimeInterval(3600 * 30)), weekPerHour: 0.03)
    }

    @Test("the badge: each look, its tone as it fills, and on a click every part chosen, buttons last")
    func badge() throws {
        let app = app()
        var look = ContextLook.standard
        let badge = try #require(ContextCard.badge(facts(percent: 25), look, app))
        #expect(badge["text"]?.string == "25% · 250k / 1M")
        #expect(badge["shorter"]?.array?.first?.string == "25%")
        #expect(badge["tone"]?.string == "info")
        #expect(ContextCard.badge(facts(percent: 80), look, app)?["tone"]?.string == "warn")
        #expect(ContextCard.badge(facts(percent: 92), look, app)?["tone"]?.string == "crit")
        let details = try #require(badge["details"]?.array)
        #expect(details.first?["meter"]?["parts"]?.array?.count == 3)
        #expect(details.contains { $0["list"] != nil }, "what took the most")
        #expect(details.contains { $0["kv"]?[0]?.string == "Cache" })
        #expect(details.contains { $0["kv"]?[0]?.string == "Account" && $0["kv"]?[2]?.string == "crit" })
        #expect(details.last?["bar"]?["items"]?.array?.compactMap { $0["button"]?["id"]?.string }
                == ["ctx:compact", "ctx:hint", "ctx:fresh"])
        #expect(details.contains { $0["text"]?.string?.hasPrefix("≈ 18 turns") == true }, "(700k − 250k) / 24k at 70%")

        look.tone = false
        #expect(ContextCard.badge(facts(percent: 92), look, app)?["tone"]?.string == "info")
        look.badge = "percent"
        #expect(ContextCard.badge(facts(percent: 25), look, app)?["text"]?.string == "Context 25%")
        look.badge = "pie"
        #expect(ContextCard.badge(facts(percent: 25), look, app)?["text"]?.string == "◔ 25%")
        look.badge = "strip"
        #expect(ContextCard.badge(facts(percent: 25), look, app)?["text"]?.string == "ⓘ", "the details still a click away")
        #expect(ContextCard.rows(facts(percent: 25), look, app).first?["meter"] != nil, "the strip under the line")
        look.details = "line"
        #expect(ContextCard.badge(facts(percent: 25), look, app) == nil)
        let line = try #require(ContextCard.rows(facts(percent: 25), look, app).last?["text"]?.string)
        #expect(line.hasPrefix("25% · 250k/1M") && line.contains("$114.50") && line.contains("pers2"), "\(line)")
        look.details = "off"
        look.badge = "none"
        #expect(ContextCard.badge(facts(percent: 25), look, app) == nil)
        #expect(ContextCard.rows(facts(percent: 25), look, app).isEmpty)

        var some = ContextLook.standard
        some.parts = false; some.graph = false; some.turns = false; some.heavy = false; some.cache = false
        some.week = false; some.cost = false; some.model = false; some.account = false; some.auto = false
        some.compactNow = false; some.compactHint = false; some.fresh = false
        let bare = try #require(ContextCard.badge(facts(percent: 25), some, app)?["details"]?.array)
        #expect(bare.count == 1 && bare[0]["meter"]?["parts"] == nil, "only how full it is")
    }

    @Test("compacted in the pause: on, idle, nothing waiting, past the share, not again within five minutes")
    func pause() {
        let look = ContextLook.standard
        func asks(_ idle: Bool = true, waiting: Int = 0, tokens: Int = 750, last: Date? = nil, tried: Bool = false,
                  _ change: (inout ContextLook) -> Void = { _ in }) -> Int? {
            var look = look
            change(&look)
            return AgentsApp.compactsInThePause(look: look, idle: idle, waiting: waiting, tokens: tokens, window: 1000,
                                                lastCompaction: last, tried: tried)
        }
        // One stopped or failed is not sent again in the same pause (11-29: «не отменяется»).
        #expect(asks(tried: true) == nil)
        #expect(asks() == 75)
        #expect(asks(tokens: 690) == nil)
        #expect(asks(false) == nil)
        #expect(asks(waiting: 1) == nil)
        #expect(asks(last: Date().addingTimeInterval(-60)) == nil)
        #expect(asks(last: Date().addingTimeInterval(-600)) == 75)
        #expect(asks { $0.pause = false } == nil)
        #expect(asks { $0.pauseAt = 80 } == nil)
    }

    @Test("a compaction sent in the pause is not sent again until the person writes")
    func pauseTriedUntilWritten() {
        let home = testHome("agents-pause")
        let app = AgentsApp(home: home) { _ in }
        let session = ChatSession(folder: home, account: app.account)
        session.compactedInThePause = true
        session.send("What next?")
        #expect(!session.compactedInThePause)
    }

    @Test("a message written while uDeck compacts the chat in a pause does not wait for it: the compaction is stopped, the message goes (12-04)")
    func writtenWhileCompactingInThePause() async throws {
        let folder = testHome("udeck-chat")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let process = try AgentProcess(executable: URL(fileURLWithPath: "/usr/bin/python3"),
                                       arguments: [fakeClaude.path, "--replay-user-messages"],
                                       environment: ["PATH": "/usr/bin:/bin", "FAKE_CLAUDE_DELAY": "0", "FAKE_CLAUDE_COMPACT": "3"],
                                       directory: folder)
        let session = ChatSession(folder: folder, account: ChatAccount(name: "main", configDir: nil))
        await session.start(channel: process)
        try await until("idle") { session.state == .idle }
        // As the plugin begins it in a pause.
        session.send("/compact")
        session.compactingInThePause = session.state == .working
        #expect(session.compactingInThePause)
        session.send("1 пробуй")
        #expect(session.stopping == .now, "the compaction is stopped for it")
        #expect(session.waitingMessages.map(\.text) == ["1 пробуй"])
        try await until("the message's turn") {
            for ask in session.asks { session.answer(ask, with: .allow) }
            return session.items.contains { if case .user(_, "1 пробуй") = $0 { true } else { false } }
                && session.state == .idle && session.asks.isEmpty
        }
        #expect(!session.compactingInThePause)
        #expect(session.items.filter { if case .user(_, "1 пробуй") = $0 { true } else { false } }.count == 1)
        await session.close()
    }

    @Test("no compaction in a pause while the chat's offer of a new one waits for the person")
    func noCompactionWhileOffered() async throws {
        let home = testHome("agents-pause-offer")
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home) { _ in }
        let session = ChatSession(folder: home, account: app.account)
        let conversation = Conversation(.claude(session))
        conversation.freshOffer = FreshOffer(summary: "Всё нужное", why: "", turns: 3)
        app.compactInThePause(conversation)
        #expect(!session.compactedInThePause, "not compacted: the offer waits")
        // One the person stopped: none again for half an hour.
        conversation.freshOffer = nil
        session.pauseCompactStopped = Date().addingTimeInterval(-600)
        app.compactInThePause(conversation)
        #expect(!session.compactedInThePause, "not compacted again: the person stopped the last one")
    }

    @Test("Settings is told what the context group does, and the settings event changes it at once")
    func previewAndSettings() async throws {
        final class Said { var lines: [String] = [] }
        let said = Said()
        let home = testHome("agents-preview")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home) { said.lines.append($0) }
        await app.handle(#"{"event":"preview","id":"context"}"#)
        let previews = said.lines.compactMap { JSONValue.line(Substring($0))?["preview"] }
        let preview = try #require(previews.last)
        #expect(preview["group"]?.string == "context")
        let rows = try #require(preview["card"]?["rows"]?.array)
        let status = try #require(rows.first { $0["bar"]?["id"]?.string == "status" })
        let badges = status["bar"]?["items"]?.array?.compactMap { $0["badge"]?["text"]?.string } ?? []
        #expect(badges.contains("25% · 249k / 1M"), "\(badges)")
        #expect(badges.contains("☕"))
        #expect(rows.contains { $0["meter"]?["parts"] != nil }, "the details, shown under it")

        said.lines.removeAll()
        await app.handle(#"{"event":"settings","settings":{"ctx_badge":"pie","sleep_show":"none","ctx_details":"line"}}"#)
        #expect(app.settings.context.badge == "pie")
        await app.handle(#"{"event":"preview","id":"context"}"#)
        let answers = said.lines.compactMap { JSONValue.line(Substring($0))?["preview"] }
        let again = try #require(answers.last)
        let shown = again["card"]?["rows"]?.array ?? []
        let texts = shown.compactMap { $0["bar"]?["items"]?.array }.flatMap { $0 }.compactMap { $0["badge"]?["text"]?.string }
        #expect(texts.contains("◔ 25%") && !texts.contains("☕"), "\(texts)")
        #expect(shown.contains { $0["text"]?.string?.hasPrefix("25% · 249k/1M") == true }, "the line")
        said.lines.removeAll()
        await app.handle(#"{"event":"preview","id":"sleep"}"#)
        #expect(said.lines.isEmpty, "the sleep group draws no preview")
    }
}
