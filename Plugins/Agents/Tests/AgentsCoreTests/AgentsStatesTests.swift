import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// The sessions by state in the title line (11-29): three numbers in one
/// capsule — working, waiting for the person, ready — and a click on it
/// opening them by state, each one a click from being shown.
@Suite("The sessions by state", .serialized)
@MainActor
struct AgentsStatesTests {
    final class Said {
        var lines: [String] = []
        var cards: [JSONValue] { lines.compactMap { JSONValue.line(Substring($0))?["card"] } }
    }

    func states(_ said: Said) -> JSONValue? {
        let items = said.cards.last?["rows"]?.array?.first?["bar"]?["items"]?.array ?? []
        return items.compactMap { $0["badge"] }.first { $0["parts"] != nil }
    }

    func numbers(_ badge: JSONValue?) -> [String] { badge?["parts"]?.array?.compactMap { $0["text"]?.string } ?? [] }
    func quiet(_ badge: JSONValue?) -> [Bool] { badge?["parts"]?.array?.map { $0["quiet"]?.bool == true } ?? [] }

    /// The menu's groups, each with its sessions' titles and notes.
    func menu(_ badge: JSONValue?) -> [(group: String, title: String, note: String)] {
        (badge?["menu"]?["options"]?.array ?? []).map {
            ($0["group"]?.string ?? "", $0["text"]?.string ?? "", $0["note"]?.string ?? "")
        }
    }

    @Test("working, waiting — a permission, a question, a new answer not seen — and ready; a click shows one")
    func counts() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-states-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)

        await app.newConversation(in: home, provider: .claude)
        let ready = try #require(app.conversations.first)
        try await until("idle") { ready.claude?.state == .idle }
        app.render()
        #expect(states(said) == nil, "one session: its dot by the title says it")

        await app.newConversation(in: home, provider: .claude)
        let asking = try #require(app.conversations.last)
        try await until("idle") { asking.claude?.state == .idle }
        await app.newConversation(in: home, provider: .claude)
        let shown = try #require(app.conversations.last)
        try await until("idle") { shown.claude?.state == .idle }
        #expect(app.selection == shown.id)

        // Asks for a permission while another one is shown.
        asking.send("Look at the folder")
        try await until("asks") { asking.current.waiting == 1 }
        app.render()
        var badge = try #require(states(said))
        #expect(numbers(badge) == ["0", "1", "2"])
        #expect(quiet(badge) == [true, false, false], "a zero is faint, and stays where it is")
        #expect(badge["text"]?.string == "Working: 0 · Waiting for you: 1 · Ready: 2")
        #expect(badge["parts"]?.array?.first?["busy"]?.bool == true)
        #expect(badge["menu"]?["id"]?.string == "states")
        #expect(badge["menu"]?["groups"]?.array?.compactMap { $0["name"]?.string } == ["Waiting for you", "Ready"])
        var lines = menu(badge)
        #expect(lines.first?.group == "Waiting for you" && lines.first?.title == asking.title)
        #expect(lines.first?.note == "Permission · under a minute")
        #expect(Set(lines.filter { $0.group == "Ready" }.map(\.title)) == [ready.title, shown.title])
        #expect(lines.filter { $0.group == "Ready" }.allSatisfy { $0.note == "Just now" }, "a note standing alone, with a capital")

        // Allowed: it works on, and its turn ends while another one is shown —
        // a new answer, not seen: it waits for the person.
        let request = try #require(asking.claude?.asks.first?.requestID)
        await app.handle(#"{"event":"press","id":"allow:\#(request)"}"#)
        try await until("its turn ends") { asking.claude?.state == .idle }
        app.render()
        badge = try #require(states(said))
        #expect(numbers(badge) == ["0", "1", "2"])
        lines = menu(badge)
        #expect(lines.first?.title == asking.title && lines.first?.note == "A new answer · under a minute")
        #expect(AgentsCard.stateWord(asking, app) == "waiting for you", "the session menu says it in the same words")
        #expect(AgentsCard.tone(asking, app) == "wait")

        // Chosen in the counter's menu: shown, and its answer seen.
        await app.handle(#"{"event":"choose","menu":"states","option":"s:\#(asking.id.uuidString)"}"#)
        #expect(app.selection == asking.id)
        app.render()
        #expect(numbers(states(said)) == ["0", "0", "3"])
        #expect(quiet(states(said)) == [true, true, false])

        // A question asked: «A question».
        let other = ready
        other.send("A question for you")
        try await until("asks") { other.current.waiting == 1 }
        app.render()
        lines = menu(states(said))
        #expect(lines.first?.title == other.title && lines.first?.note.hasPrefix("A question · ") == true)
    }
}
