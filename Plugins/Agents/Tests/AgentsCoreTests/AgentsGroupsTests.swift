import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// Sessions in groups (11-28, Q223 «1», Q224 «1», drag): gathered by the files
/// a session works with, put by the person, by Haiku with the naming call.
@Suite("Session groups", .serialized)
@MainActor
struct AgentsGroupsTests {
    final class Awake: SleepHolding {
        func hold(named name: String) -> Bool { true }
        func release() {}
        func others() -> [String] { [] }
        var hasALid: Bool { false }
    }

    let home = "/Users/me"
    let folder = "/Users/me/work"
    let repos: Set<String> = ["/Users/me/work", "/Users/me/work/.workspace-sources/someone/udeck", "/Users/me/.claude"]

    func place(_ path: String) -> WorkPlace.Place? {
        WorkPlace.of(path, folder: folder, home: home, isDirectory: { !$0.contains(".") || $0.hasSuffix(".claude") },
                     gitRoot: { directory in
                         var directory = directory
                         while directory.count > 1 {
                             if repos.contains(directory) { return directory }
                             directory = (directory as NSString).deletingLastPathComponent
                         }
                         return nil
                     })
    }

    @Test("a file's place: a repository of its own, else the second folder down, hidden ones and Claude's own folders not counted")
    func places() {
        #expect(place("/Users/me/work/.workspace-sources/someone/udeck/Sources/App.swift")
            == WorkPlace.Place(path: "/Users/me/work/.workspace-sources/someone/udeck", name: "udeck"))
        #expect(place("/Users/me/work/architecture/warren/specs/DESIGN.md")
            == WorkPlace.Place(path: "/Users/me/work/architecture/warren", name: "warren"))
        // Claude's and Codex's own folders — skills, plans — say the tool, not the work (Q276 «1»): six chats on
        // six subjects had gathered in «Planning-workflow».
        #expect(place("/Users/me/work/.claude/skills/print-lab/SKILL.md") == nil)
        #expect(place("/Users/me/.claude/skills/planning-workflow/plans/a.md") == nil)
        #expect(place("/Users/me/.claude-pers/skills/x/SKILL.md") == nil)
        #expect(place("/Users/me/.codex/sessions/a.jsonl") == nil)
        #expect(place("/Users/me/work/cypilot/config.toml")?.name == "cypilot")
        #expect(place("/Users/me/.claude/skills/print-lab/SKILL.md") == nil, "~/.claude kept in git: still Claude's own")
        #expect(place("/Users/me/work/CLAUDE.md") == nil, "a file at the top says nothing")
        #expect(place("/tmp/x/y.txt") == nil)
        #expect(place("/Users/me/.claude/projects/-Users-me-work/memory/a.md") == nil, "Claude's own records")
        #expect(place("/Users/me/Library/Preferences/a.plist") == nil)
        #expect(WorkPlace.paths(in: "cd /Users/me/work/a && cat ~/notes/b.md | grep x", home: home)
            == ["/Users/me/work/a", "/Users/me/notes/b.md"])
        #expect(WorkPlace.weight(of: "Edit") == 3 && WorkPlace.weight(of: "Read") == 1 && WorkPlace.weight(of: "Task") == 0)
    }

    @Test("kept groups: the person's place beats Haiku's, a dissolved group takes no one, colours are menu colours")
    func kept() {
        var groups = SessionGroups()
        groups.placeByHaiku("claude:1", in: "Умный дом")
        #expect(groups.placed["claude:1"] == .init(group: "умный дом", by: .haiku, rules: SessionGroups.haikuRules))
        groups.place("claude:1", in: "warren", name: "Warren")
        groups.placeByHaiku("claude:1", in: "Умный дом")
        #expect(groups.placed["claude:1"] == .init(group: "warren", by: .person), "Haiku does not move what the person put")
        groups.groups["warren"]?.name = "Варрен"
        #expect(groups.key(named: "варрен") == "warren", "found by the name it was given")
        groups.dissolve("warren", name: "Варрен")
        #expect(groups.placed["claude:1"] == nil && groups.isDissolved("warren"))
        groups.placeByHaiku("claude:2", in: "Варрен")
        #expect(groups.placed["claude:2"] == nil, "a dissolved group is not gathered into again")
        groups.place("claude:2", in: "warren")
        #expect(!groups.isDissolved("warren"), "the person's move brings it back")
        #expect(SessionGroups.colors.dropLast().contains(groups.color("udeck")))
        #expect(groups.color("udeck") == SessionGroups().color("udeck"), "the same colour every time")
        #expect(SessionGroups.badge("умный дом") == "У")
        var ordered = SessionGroups()
        ordered.move("c", before: "a", shown: ["a", "b", "c"])
        #expect(ordered.order == ["c", "a", "b"], "dragged before the one it was dropped on")
        ordered.move("a", before: "nowhere", shown: ["c", "a", "b"])
        #expect(ordered.order == ["c", "b", "a"], "a group not shown: last")

        // Haiku's placements by older rules let go once, to be made again (Q276 «1»); the person's and the new stay.
        var old = SessionGroups()
        old.placed["claude:old"] = .init(group: "planning-workflow", by: .haiku)
        old.placed["claude:mine"] = .init(group: "session-log", by: .person)
        old.placeByHaiku("claude:new", in: "Warren")
        let forgot = old.forgetOldHaikuPlacements()
        #expect(forgot)
        #expect(old.placed["claude:old"] == nil && old.placed["claude:mine"]?.by == .person && old.placed["claude:new"] != nil)
        let again = old.forgetOldHaikuPlacements()
        #expect(!again, "nothing more to let go")
    }

    @Test("a part of a group (Q290 «1»): made when a second chat is about it, never for one; pins and parts kept, one level deep")
    func parts() {
        var groups = SessionGroups()
        #expect(SessionGroups.path("uDeck › Agents") == ("uDeck", "Agents") && SessionGroups.path("Warren") == ("Warren", nil))
        groups.placeByHaiku("a", in: "uDeck › Agents")
        #expect(groups.placed["a"]?.group == "udeck" && groups.placed["a"]?.candidate == "Agents", "one chat: in the group, the part remembered")
        #expect(groups.subgroup(named: "agents", of: "udeck") == nil)
        groups.placeByHaiku("b", in: "uDeck › agents")
        let part = groups.subgroup(named: "Agents", of: "udeck")
        #expect(part != nil && groups.groups[part ?? ""]?.parent == "udeck" && groups.groups[part ?? ""]?.name == "agents")
        #expect(groups.placed["a"]?.group == part && groups.placed["b"]?.group == part, "both moved into the part")
        #expect(groups.placed["a"]?.candidate == nil)
        groups.placeByHaiku("c", in: "uDeck › Agents")
        #expect(groups.placed["c"]?.group == part, "a third goes into the part there is")
        // A part of a part is not made: the chat goes into the part as it is.
        groups.placeByHaiku("d", in: "\(groups.groups[part ?? ""]?.name ?? "") › Deeper")
        #expect(groups.placed["d"]?.group == part)
        // The person's placement stays.
        groups.place("e", in: "warren", name: "Warren")
        groups.placeByHaiku("e", in: "uDeck › Agents")
        #expect(groups.placed["e"]?.group == "warren")

        // Pins: a group, and chats in the order pinned.
        groups.pin("warren", true, name: "Warren")
        #expect(groups.groups["warren"]?.pinned == true)
        groups.pinChat("c", true)
        groups.pinChat("a", true)
        groups.pinChat("c", true)
        #expect(groups.pinnedChats == ["a", "c"])
        groups.pinChat("a", false)
        groups.pinChat("c", false)
        #expect(groups.pinnedChats == nil)

        // One level: no group in itself, none in a part, none with parts of its own in another.
        let inItself = groups.nest("warren", in: "warren", name: "Warren")
        let inAPart = groups.nest("warren", in: part ?? "", name: "Warren")
        let withParts = groups.nest("udeck", in: "warren", name: "uDeck")
        #expect(!inItself && !inAPart && !withParts, "uDeck has a part")
        let nested = groups.nest("warren", in: "udeck", name: "Warren")
        #expect(nested && groups.groups["warren"]?.parent == "udeck")
        let out = groups.nest("warren", in: nil, name: "Warren")
        #expect(out && groups.groups["warren"]?.parent == nil)

        // Dissolved, its parts stand on their own; kept across a sort of all.
        groups.dissolve("udeck", name: "uDeck")
        #expect(groups.groups[part ?? ""]?.parent == nil && groups.groups["udeck"]?.pinned == nil)
        groups.pin("warren", true, name: "Warren")
        groups.sort([])
        #expect(groups.groups["warren"]?.pinned == true, "a pinned group is kept when all are sorted again")
    }

    @Test("Haiku's answer: the name, then the group")
    func haikuAnswer() {
        #expect(AgentsApp.nameAndGroup("Кондиционер днём не греет\nGroup: Умный дом") == ("Кондиционер днём не греет", "Умный дом"))
        #expect(AgentsApp.nameAndGroup("Flaky login test\n\ngroup: «uDeck».") == ("Flaky login test", "uDeck"))
        #expect(AgentsApp.nameAndGroup("Flaky login test") == ("Flaky login test", nil))
        let groups: [AgentsApp.GroupSketch] = [.init(name: "Warren", chats: ["Сборка Windows-версии Warren", "Лаборатория телефонов Warren"]),
                                               .init(name: "uDeck")]
        let instructions = AgentsApp.namingInstructions(groups: groups)
        #expect(instructions.contains("- Warren: Сборка Windows-версии Warren; Лаборатория телефонов Warren\n- uDeck: no other open chats"),
                "each group with some of its chats: what it is about, not only its name (12-06)")
        #expect(instructions.contains("«Group: »") && !instructions.contains(AgentsApp.nameOnly))
        #expect(instructions.contains("never a tool's, a skill's, a folder's or a single chat's"), "the group is what the work is for (Q276 «1»)")
        #expect(instructions.contains("whatever part of it the chat is about: a plugin"), "a plugin goes with its product (12-06: «Agents» beside «uDeck»)")
        #expect(!instructions.contains("It is in «"), "a chat in no group is told of none")
        #expect(AgentsApp.namingInstructions(groups: groups, current: "uDeck").contains("It is in «uDeck» now: keep it there"))
        #expect(AgentsApp.namingInstructions(groups: []).contains("no groups of chats yet")
                && AgentsApp.namingInstructions(groups: []).contains("in the language the person writes in"))
        // Placing only: the groups, the rule, one line back — no name, letters or sound asked for.
        let placing = AgentsApp.placingInstructions(groups: groups, current: "Warren")
        #expect(placing.contains("- uDeck: no other open chats") && placing.contains("never a tool's, a skill's"))
        #expect(placing.contains("It is in «Warren» now"))
        #expect(placing.contains("Reply with one line: «Group: »") && !placing.contains("Letters") && !placing.contains("Sound"))
        #expect(AgentsApp.named("Group: Warren").group == "Warren")
    }

    @Test("the menu: sessions under their groups' headings, dragged and moved, coloured, dissolved, renamed")
    func menu() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-groups")
        let work = home.appendingPathComponent("work")
        let repo = work.appendingPathComponent("repos/udeck")
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: work.appendingPathComponent("architecture/warren"),
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        FileManager.default.createFile(atPath: work.appendingPathComponent(".fake-unique-session").path, contents: Data())
        let app = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)
        let touches = [repo.path + "/Sources/A.swift " + repo.path + "/B.swift",
                       work.path + "/architecture/warren/DESIGN.md", nil]
        for touch in touches {
            await app.newConversation(in: work, provider: .claude)
            let conversation = try #require(app.conversations.last)
            let claude = try #require(conversation.claude)
            try await until("idle") { claude.state == .idle }
            app.show(conversation.id)
            await app.handle(try JSONValue.object(["event": "submit", "row": "message",
                                                   "text": .string(touch.map { "[touch \($0)]" } ?? "[rich]")]).encodedLine())
            try await until("answered") {
                claude.state == .idle && claude.sessionID != nil
                    && claude.items.contains { if case .assistant = $0 { true } else { false } }
            }
        }
        let (udeck, warren, loose) = (app.conversations[0], app.conversations[1], app.conversations[2])
        func menu() -> JSONValue { AgentsCard.sessionMenu(app) }
        func group(of conversation: Conversation) -> String? {
            menu()["options"]?.array?.first { $0["id"]?.string == "s:" + conversation.id.uuidString }?["group"]?.string
        }
        func heading(_ name: String) -> JSONValue? { menu()["groups"]?.array?.first { $0["name"]?.string == name } }

        #expect(menu()["groups"]?.array?.compactMap { $0["name"]?.string } == ["Udeck", "Warren", "No group"])
        #expect(group(of: udeck) == "Udeck" && group(of: warren) == "Warren" && group(of: loose) == "No group")
        let head = try #require(heading("Udeck"))
        #expect(head["badge"]?.string == "U" && head["count"]?.bool == true && head["drop"]?.bool == true)
        #expect(head["button"]?["id"]?.string == "grp:new:udeck" && head["button"]?["label"]?.string == "＋")
        #expect(head["actions"]?.array?.last?["tone"]?.string == "crit")
        let moves = menu()["options"]?.array?.first { $0["id"]?.string == "s:" + loose.id.uuidString }?["actions"]?.array ?? []
        #expect(moves.compactMap { $0["text"]?.string } == ["Udeck", "Warren", "New group…"])

        // Put there by Haiku: «✦ Haiku», and what it means on hover (11-30, Q243 «3»).
        #expect(heading("Warren")?["mark"] == nil)
        app.sessionGroups.placeByHaiku(try #require(loose.first.nameKey), in: "Warren")
        #expect(group(of: loose) == "Warren")
        #expect(heading("Warren")?["mark"]?.string == "✦ Haiku")
        #expect(heading("Warren")?["markNote"]?.string?.hasPrefix("Haiku put these chats here") == true)
        #expect(heading("Udeck")?["markNote"] == nil, "the person's or the files' group has none")

        // Dragged onto «Udeck»: there by the person's choice, kept on disk.
        await app.handle(try JSONValue.object(["event": "drop", "row": "head", "menu": "session",
                                               "option": .string("s:" + loose.id.uuidString), "id": "Udeck"]).encodedLine())
        #expect(group(of: loose) == "Udeck")
        let looseKey = try #require(loose.first.nameKey)
        #expect(SessionGroups.load(home: home).placed[looseKey] == .init(group: "udeck", by: .person))
        // «Перенести в…» → out of any group.
        await app.handle(#"{"event":"press","id":"grp:move:\#(loose.id.uuidString):-"}"#)
        #expect(group(of: loose) == "No group")

        // A heading dragged before another: the person's order, kept.
        await app.handle(#"{"event":"move","row":"head","menu":"session","id":"Warren","to":"Udeck"}"#)
        #expect(menu()["groups"]?.array?.compactMap { $0["name"]?.string } == ["Warren", "Udeck", "No group"])
        #expect(SessionGroups.load(home: home).order == ["warren", "udeck"])

        await app.handle(#"{"event":"press","id":"grp:color:udeck:teal"}"#)
        #expect(heading("Udeck")?["color"]?.string == "teal")
        #expect(heading("Udeck")?["actions"]?.array?.contains { $0["text"]?.string == "✓ Teal" } == true)

        await app.handle(#"{"event":"press","id":"grp:dissolve:warren"}"#)
        #expect(group(of: warren) == "No group", "a dissolved group gathers no one")

        app.show(warren.id)
        await app.handle(#"{"event":"submit","row":"message","text":"/move-to Ops"}"#)
        #expect(group(of: warren) == "Ops")
        await app.handle(#"{"event":"submit","row":"message","text":"/rename-group Ops -> Операции"}"#)
        #expect(group(of: warren) == "Операции")
        #expect(SessionGroups.load(home: home).groups["ops"]?.name == "Операции")

        // ＋ on a heading: a new chat in that group's folder, in the group.
        await app.handle(#"{"event":"press","id":"grp:new:udeck"}"#)
        try await until("a fourth") { app.conversations.count == 4 }
        let fresh = try #require(app.conversations.last)
        #expect(fresh.folder.standardizedFileURL == work.standardizedFileURL)
        #expect(group(of: fresh) == "Udeck")
        try await until("idle") { fresh.claude?.state == .idle }
        app.show(fresh.id)
        await app.handle(#"{"event":"submit","row":"message","text":"[rich]"}"#)
        try await until("its id") { fresh.claude?.sessionID != nil }
        _ = menu()
        let freshKey = try #require(fresh.first.nameKey)
        #expect(SessionGroups.load(home: home).placed[freshKey]?.group == "udeck", "kept once it has an id")

        await app.handle(#"{"event":"settings","settings":{"groups_auto":false}}"#)
        #expect(group(of: udeck) == "Open" || group(of: udeck) == "No group", "nothing gathers by itself when switched off")
        for conversation in app.conversations {
            for agent in conversation.agents.values { await agent.close() }
        }
    }
}
