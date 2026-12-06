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
        let home = testHome("agents-side")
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

        #expect(rail["next"]?.string == "side:next" && rail["board"]?.string == "Все чаты")
        #expect(rail["sections"]?.array?.first?["note"]?.string == "⌥↓ следующий")
        #expect(waiting["actions"]?.array?.compactMap { $0["id"]?.string }
                    == ["side:rename:" + asking.id.uuidString, "close:" + asking.id.uuidString])

        // ⌥↓: the one waiting, from the one shown.
        await app.handle(#"{"event":"press","id":"side:next"}"#)
        #expect(app.selection == asking.id)
        await app.handle(#"{"event":"press","id":"side:s:\#(shown.id.uuidString)"}"#)
        #expect(app.selection == shown.id, "a press on a square shows it")
        await app.handle(#"{"event":"press","id":"side:s:\#(asking.id.uuidString)"}"#)
        #expect(app.selection == asking.id)

        // «Предложить имя»: a line while Haiku thinks, then three names; the one chosen is the person's.
        await app.handle(#"{"event":"press","id":"side:rename:\#(shown.id.uuidString)"}"#)
        #expect(app.nameChoices?.id == shown.id)
        try await until("three names") { app.nameChoices?.names?.count == 3 }
        let offer = try #require(said.cards.last?["rows"]?.array?.compactMap { $0["ask"] }
            .first { $0["id"]?.string == "name-" + shown.id.uuidString })
        #expect(offer["buttons"]?.array?.compactMap { $0["label"]?.string }
                    == ["Осмотр папки", "Заметки в папке", "Папка с заметками", "Оставить как есть"])
        await app.handle(#"{"event":"press","id":"side:name:\#(shown.id.uuidString):1"}"#)
        #expect(shown.title == "Заметки в папке" && shown.first.titleSource == .person)
        #expect(app.nameChoices == nil)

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

    @Test("with the list on the left the menu by the name is about this chat and the counter lists no chats; without the list both list them (Q300 «1»)")
    func chatMenuWithTheList() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-chat-menu")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        // A uDeck that does not say it draws the side's newer fields: the menu lists the chats, as before.
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        var chats: [Conversation] = []
        for name in ["Планирование", "Вызов Agents"] {
            await app.newConversation(in: home, provider: .claude)
            let chat = try #require(app.conversations.last)
            try await until("idle") { chat.claude?.state == .idle }
            chat.send("[rich] hi")
            try await until("answered") { chat.claude?.state == .idle && chat.first.nameKey != nil
                && chat.claude?.items.contains { if case .assistant = $0 { true } else { false } } == true }
            chat.first.name(name, from: .person)
            chats.append(chat)
        }
        app.render()
        func head() -> [JSONValue] {
            said.cards.last?["rows"]?.array?.first { $0["bar"]?["id"]?.string == "head" }?["bar"]?["items"]?.array ?? []
        }
        func menuIDs() -> [String] {
            head().first { $0["menu"] != nil }?["menu"]?["options"]?.array?.compactMap { $0["id"]?.string } ?? []
        }
        func counter() -> JSONValue? { head().first { $0["badge"]?["parts"] != nil }?["badge"] }
        #expect(menuIDs().contains("s:" + chats[0].id.uuidString), "\(menuIDs())")
        #expect(counter()?["menu"] != nil)

        // 0.9.54 says it draws the side's parts: the list picks the chats, the menu is about this one.
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru","fields":["side.sections.parent"]}"#)
        app.render()
        let ids = menuIDs()
        let shown = try #require(app.selected).id.uuidString
        #expect(!ids.contains { $0.hasPrefix("s:") }, "no chats to pick in the menu: \(ids)")
        #expect(Array(ids.prefix(5)) == ["chat:rename:" + shown, "side:rename:" + shown, "grp:pinchat:" + shown, "ctx:fresh", "close:" + shown],
                "\(ids)")
        #expect(ids.contains("grp:movenew:" + shown), "moved to a group from here too: \(ids)")
        #expect(counter() != nil && counter()?["menu"] == nil, "the counter lists no chats")
        await app.handle(#"{"event":"choose","menu":"session","option":"chat:rename:\#(shown)"}"#)
        #expect(app.selected?.fill?.text == "/rename ", "«Переименовать…» puts the command into the field")
        await app.handle(#"{"event":"choose","menu":"session","option":"grp:pinchat:\#(shown)"}"#)
        let key = try #require(app.selected?.first.nameKey)
        #expect(app.sessionGroups.pinnedChats == [key], "«Закрепить наверху» pins it")
        // Too low for the side: the menu lists the chats again.
        await app.handle(#"{"event":"size","size":{"columns":8,"rows":2}}"#)
        app.render()
        #expect(menuIDs().contains("s:" + chats[0].id.uuidString), "\(menuIDs())")
    }

    @Test("by project: pinned groups first, a group's parts right after it, pinned chats first, the headings' menus; an older uDeck gets «uDeck › Agents» (Q288–Q290)")
    func pinsAndParts() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = testHome("agents-side-parts")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        let fields = #"["menu.section","side.items.pinned","side.sections.actions","side.sections.parent","side.sections.pinned"]"#
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru","fields":\#(fields)}"#)
        var chats: [Conversation] = []
        for name in ["Планирование", "Вызов Agents", "Сборка Windows"] {
            await app.newConversation(in: home, provider: .claude)
            let chat = try #require(app.conversations.last)
            try await until("idle") { chat.claude?.state == .idle }
            chat.send("[rich] hi")
            try await until("answered") { chat.claude?.state == .idle && chat.first.nameKey != nil
                && chat.claude?.items.contains { if case .assistant = $0 { true } else { false } } == true }
            chat.first.name(name, from: .person)
            chats.append(chat)
        }
        let keys = chats.compactMap(\.first.nameKey)
        try #require(keys.count == 3)
        app.sessionGroups.place(keys[0], in: "udeck", name: "uDeck")
        app.sessionGroups.groups["udeck › agents"] = SessionGroups.Group(name: "Agents", parent: "udeck")
        app.sessionGroups.place(keys[1], in: "udeck › agents")
        app.sessionGroups.place(keys[2], in: "warren", name: "Warren")
        app.sessionGroups.pin("warren", true, name: "Warren")
        await app.handle(#"{"event":"press","id":"grp:pinchat:\#(chats[0].id.uuidString)"}"#)
        #expect(app.sessionGroups.pinnedChats == [keys[0]])
        await app.handle(#"{"event":"press","id":"side:mode:project"}"#)
        app.render()
        var rail = try #require(side(said))
        let list = rail["sections"]?.array ?? []
        #expect(sections(rail).map(\.title) == ["Warren", "uDeck", "Agents"], "\(sections(rail).map(\.title))")
        #expect(list.map { $0["pinned"]?.bool } == [true, nil, nil])
        #expect(list.map { $0["parent"]?.string } == [nil, nil, "uDeck"])
        #expect(list[2]["short"] == nil, "a part has no letter of its own")
        #expect(item(rail, chats[0])?["pinned"]?.bool == true && item(rail, chats[1])?["pinned"] == nil)
        #expect(item(rail, chats[0])?["actions"]?.array?.first?["id"]?.string == "grp:unpinchat:" + chats[0].id.uuidString)
        #expect(item(rail, chats[2])?["actions"]?.array?.first?["text"]?.string == "Закрепить наверху")
        let udeckMenu = list[1]["actions"]?.array?.compactMap { $0["id"]?.string } ?? []
        #expect(udeckMenu.first == "grp:pin:udeck")
        #expect(!udeckMenu.contains { $0.hasPrefix("grp:nest:") }, "a group with a part of its own goes in no other: \(udeckMenu)")
        #expect(list[2]["actions"]?.array?.first?["id"]?.string == "grp:unnest:udeck › agents")
        #expect(list[0]["actions"]?.array?.contains { $0["id"]?.string == "grp:nest:warren|udeck" && $0["group"]?.string == "Вложить в…" } == true)

        // Put into uDeck from Warren's menu: a part now, after uDeck's own; no longer pinned.
        await app.handle(#"{"event":"press","id":"grp:nest:warren|udeck"}"#)
        app.render()
        rail = try #require(side(said))
        #expect(sections(rail).map(\.title).first == "uDeck")
        #expect(Set(sections(rail).map(\.title).dropFirst()) == ["Agents", "Warren"])
        #expect(app.sessionGroups.groups["warren"]?.pinned == nil && app.sessionGroups.groups["warren"]?.parent == "udeck")
        #expect(SessionGroups.load(home: home).groups["warren"]?.parent == "udeck", "kept on disk")

        // An older uDeck: parts as groups named by their path, no pins, no menus on headings.
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        app.render()
        rail = try #require(side(said))
        #expect(sections(rail).map(\.title).contains("uDeck › Agents"))
        #expect((rail["sections"]?.array ?? []).allSatisfy { $0["parent"] == nil && $0["pinned"] == nil && $0["actions"] == nil })
        #expect(item(rail, chats[0])?["pinned"] == nil)
        #expect(AgentsApp.placingInstructions(groups: [.init(name: "uDeck"), .init(name: "uDeck › Agents")]).contains("«Group › Part»"))
        for chat in chats { for agent in chat.agents.values { await agent.close() } }
    }

    @Test("the counter and the chat menu stay in the title line by default; switched off, the history opens from the rail")
    func headStates() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        for shown in [true, false] {
            let home = testHome("agents-head")
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
            defer { try? FileManager.default.removeItem(at: home) }
            let said = Said()
            let app = AgentsApp(home: home) { said.lines.append($0) }
            await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
            // Told as uDeck tells a change in Settings — not by the environment,
            // which every suite running beside this one would see too.
            if !shown { await app.handle(#"{"event":"settings","settings":{"head_states":false}}"#) }
            await app.newConversation(in: home, provider: .claude)
            await app.newConversation(in: home, provider: .claude)
            try await until("idle") { app.conversations.allSatisfy { $0.claude?.state == .idle } }
            app.render()
            let items = said.cards.last?["rows"]?.array?.first?["bar"]?["items"]?.array ?? []
            let menu = items.contains { $0["menu"]?["id"]?.string == "session" }
            let counter = items.contains { $0["badge"]?["parts"] != nil }
            #expect(menu == shown && counter == shown, "shown: \(shown)")
            let buttons = side(said)?["buttons"]?.array?.compactMap { $0["id"]?.string } ?? []
            #expect(buttons == (shown ? ["side:new"] : ["side:new", "side:history"]))
            if !shown {
                await app.handle(#"{"event":"press","id":"side:history"}"#)
                #expect(app.showingHistory)
            }
            for conversation in app.conversations { for agent in conversation.agents.values { await agent.close() } }
        }
    }

    @Test("three names read without their numbers, each once")
    func suggested() {
        #expect(AgentsApp.suggested("1. Кондиционер днём\n2) Нагрев\n- Нагрев\n• Умный дом\nЕщё один")
                    == ["Кондиционер днём", "Нагрев", "Умный дом"])
        #expect(AgentsApp.suggested("").isEmpty)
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

/// Names at milestones, with the square's letters (Q246, Q247).
@Suite("Names at milestones")
@MainActor
struct AgentsMilestoneNamesTests {
    @Test("Haiku's answer: the name, the group and the two letters, in any order after the name")
    func reads() {
        let read = AgentsApp.named("Кондиционер днём не греет\nGroup: Умный дом\nLetters: Ко")
        #expect(read.name == "Кондиционер днём не греет" && read.group == "Умный дом" && read.letters == "Ко")
        #expect(AgentsApp.named("Release notes v2\nLetters: «rn».").letters == "Rn")
        #expect(AgentsApp.named("Release notes v2\nБуквы: RN").letters == "RN")
        #expect(AgentsApp.named("Flaky login test\nLetters: Fla").letters == nil, "two, or none")
        #expect(AgentsApp.named("Flaky login test").letters == nil && AgentsApp.named("Flaky login test").name == "Flaky login test")
        #expect(AgentsApp.nameAndGroup("A\nGroup: B\nLetters: AB") == ("A", "B"))
    }

    @Test("asked for the letters in both forms of the question")
    func asked() {
        #expect(AgentsApp.namingInstructions.contains("«Letters: »"))
        #expect(AgentsApp.namingInstructions(groups: [.init(name: "Warren")]).contains("«Group: »"))
        #expect(AgentsApp.namingInstructions(groups: [.init(name: "Warren")]).contains("«Letters: »"))
        #expect(AgentsApp.namingInstructions.contains(AgentsApp.nameOnly))
    }

    @Test("what it is about now: the summary's end and the last things said")
    func now() {
        let items: [FeedItem] = [
            .user(id: UUID(), text: "сделай полосу чатов"),
            .assistant(id: UUID(), text: "Сделал контракт side", streaming: false),
            .user(id: UUID(), text: "теперь имена по вехам"),
            .assistant(id: UUID(), text: "Имена теперь меняются после сжатия", streaming: false),
        ]
        let text = AgentsApp.nowExcerpt(String(repeating: "x", count: 4000) + "конец итога", items)
        #expect(text.contains("конец итога") && !text.contains(String(repeating: "x", count: 3500)))
        #expect(text.contains("Person, last: теперь имена по вехам"))
        #expect(text.contains("Agent, last: Имена теперь меняются после сжатия"))
        #expect(AgentsApp.nowExcerpt("", []).isEmpty)
    }

    @Test("why a session is named: in its first hour after each answer, the carried summary first; after it, only a missing name or letters")
    func reasons() throws {
        let home = testHome("agents-names")
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home) { _ in }
        let session = ChatSession(folder: home, account: ChatAccount(name: "main", configDir: nil), history: [
            .user(id: UUID(), text: "look at the build"),
        ])
        let conversation = Conversation(.claude(session))
        let key = "claude:test"
        let now = Date()
        app.names.born(key, now.addingTimeInterval(-600))
        // In a group the person chose (none): no placing by Haiku — that is below.
        app.sessionGroups.place(key, in: nil)
        app.sessionGroups.place("claude:mine", in: nil)

        #expect(app.namingReason(conversation, key: key, now: now) == .start, "first words only: named")
        session.name("Сборка падает", from: .model)
        #expect(app.namingReason(conversation, key: key, now: now) == .milestone(""), "in its first hour: again")
        #expect(app.namingReason(conversation, key: key, now: now) == .milestone(""), "after each answer")
        app.carriedForNaming[conversation.id] = "итог"
        #expect(app.namingReason(conversation, key: key, now: now) == .milestone("итог"), "the carried summary first")

        // After its first hour: its name stays; only letters it never got, a few tries.
        let later = now.addingTimeInterval(3600)
        for _ in 0..<AgentsApp.namingTries { #expect(app.namingReason(conversation, key: key, now: later) == .pass) }
        #expect(app.namingReason(conversation, key: key, now: later) == nil, "the pass is not asked for ever")

        // The person's name: never touched, young or not.
        let other = "claude:mine"
        app.names.born(other, now)
        app.names.letters(other, "Мо")
        app.names.sound(other, ChatSound.hashed(other))
        session.name("Мой чат", from: .person)
        #expect(app.namingReason(conversation, key: other, now: now) == nil)
        // With no sound yet (Q256): the pass, for it alone — the name stays.
        app.names.entries[other]?.sound = nil
        #expect(app.namingReason(conversation, key: other, now: now) == .pass)
        #expect(app.isYoung(other, now: now) && !app.isYoung(other, now: now.addingTimeInterval(3601)))

        // In no group of Haiku's or the person's (Q276 «1»): put in one by Haiku, a few tries — its name, letters
        // and sound asked for no more.
        let loose = "claude:loose"
        app.names.born(loose, now.addingTimeInterval(-7200))
        app.names.letters(loose, "Ло")
        app.names.sound(loose, ChatSound.hashed(loose))
        for _ in 0..<AgentsApp.namingTries { #expect(app.namingReason(conversation, key: loose, now: now) == .place) }
        #expect(app.namingReason(conversation, key: loose, now: now) == nil, "not asked for ever")
        app.sessionGroups.placeByHaiku("claude:placed", in: "Warren")
        app.names.letters("claude:placed", "Пл")
        app.names.sound("claude:placed", ChatSound.hashed("claude:placed"))
        #expect(app.namingReason(conversation, key: "claude:placed", now: now) == nil, "placed already")
        #expect(!app.isYoung("claude:unknown", now: now), "no birth known: not young")
    }
}
