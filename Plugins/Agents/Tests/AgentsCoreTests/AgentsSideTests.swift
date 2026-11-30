import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// The chats as a rail on the card's left (uDeck after 0.9.39, Q246 variant
/// 8): by state or by project, two letters on the group's colour, the state
/// on the corner, what waits in each answered there.
@Suite("The side rail", .serialized)
@MainActor
struct AgentsSideTests {
    final class Said {
        var lines: [String] = []
        var cards: [JSONValue] { lines.compactMap { JSONValue.line(Substring($0))?["card"] } }
    }

    func side(_ said: Said) -> JSONValue? { said.cards.last?["side"] }

    func sections(_ side: JSONValue?) -> [(title: String, ids: [String])] {
        (side?["sections"]?.array ?? []).map { section in
            (section["title"]?.string ?? "", (section["items"]?.array ?? []).compactMap { $0["id"]?.string })
        }
    }

    func item(_ side: JSONValue?, _ conversation: Conversation) -> JSONValue? {
        (side?["sections"]?.array ?? []).flatMap { $0["items"]?.array ?? [] }
            .first { $0["id"]?.string == "side:s:" + conversation.id.uuidString }
    }

    @Test("by state: waiting with its ask, ready; a square's code, mark, note and line; a press shows one; the mode kept")
    func byState() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-side-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)

        await app.newConversation(in: home, provider: .claude)
        let asking = try #require(app.conversations.first)
        try await until("idle") { asking.claude?.state == .idle }
        await app.newConversation(in: home, provider: .claude)
        let shown = try #require(app.conversations.last)
        try await until("idle") { shown.claude?.state == .idle }
        asking.first.name("Сертификаты на узлах", from: .person)
        shown.first.name("Плагины uDeck", from: .person)

        asking.send("Look at the folder")
        try await until("asks") { asking.current.waiting == 1 }
        app.render()
        let rail = try #require(side(said))
        #expect(sections(rail).map(\.title) == ["Ждут тебя", "Готовы"])
        #expect(rail["sections"]?.array?.first?["short"]?.string == "ЖДУТ")
        #expect(rail["sections"]?.array?.first?["tone"]?.string == "wait")
        #expect(rail["mode"]?.string == "side:mode:state")
        #expect(rail["modes"]?.array?.compactMap { $0["label"]?.string } == ["По состоянию", "По проектам"])
        #expect(rail["buttons"]?.array?.first?["id"]?.string == "side:new")
        #expect(rail["search"]?.string == "Найти чат")

        let waiting = try #require(item(rail, asking))
        #expect(waiting["text"]?.string == "Сертификаты на узлах")
        #expect(waiting["code"]?.string == "Се")
        #expect(waiting["mark"]?.string == "wait" && waiting["tone"]?.string == "wait")
        #expect(waiting["note"]?.string == "меньше минуты")
        let request = try #require(asking.claude?.asks.first?.requestID)
        #expect(waiting["ask"]?["buttons"]?.array?.compactMap { $0["id"]?.string }.contains("allow:" + request) == true,
                "what waits in it, answered from the side as anywhere")
        #expect(waiting["line"]?.string?.isEmpty == false)
        #expect(waiting["color"]?.string == "gray", "in no group: grey")
        #expect(waiting["selected"] == nil)

        let ready = try #require(item(rail, shown))
        #expect(ready["code"]?.string == "Пл" && ready["mark"]?.string == "idle" && ready["selected"]?.bool == true)

        // A press on a square shows it.
        await app.handle(#"{"event":"press","id":"side:s:\#(asking.id.uuidString)"}"#)
        #expect(app.selection == asking.id)

        // By project: one section, the chats in it waiting first; the choice kept.
        await app.handle(#"{"event":"press","id":"side:mode:project"}"#)
        #expect(app.sideMode == .project)
        let byProject = try #require(side(said))
        #expect(byProject["mode"]?.string == "side:mode:project")
        #expect(sections(byProject).map(\.title) == ["Без группы"])
        #expect(sections(byProject).first?.ids.first == "side:s:" + asking.id.uuidString)
        #expect(item(byProject, asking)?["corner"] == nil, "by project, the section is the group")
        #expect(SideMode.load(home: home) == .project)

        // Allowed from the side: it goes on.
        await app.handle(#"{"event":"press","id":"allow:\#(request)"}"#)
        try await until("its turn ends") { asking.claude?.state == .idle }
    }

    @Test("two letters of the name; two the same in one group, the first letters of two words")
    func codes() {
        #expect(AgentsCard.twoLetters("Плагины uDeck: этап 4") == "Пл")
        #expect(AgentsCard.twoLetters("PoP на thin-узлы") == "Po")
        #expect(AgentsCard.initials("PoP на thin-узлы") == "PН")
        #expect(AgentsCard.initials("Сертификаты") == nil)
        #expect(AgentsCard.twoLetters("…") == "·")
    }

    @Test("ready since before today: folded under «Давно без дела»")
    func longIdle() {
        let now = Date()
        #expect(AgentsCard.longIdle(Calendar.current.startOfDay(for: now).addingTimeInterval(-60), now: now))
        #expect(!AgentsCard.longIdle(now, now: now))
    }
}
