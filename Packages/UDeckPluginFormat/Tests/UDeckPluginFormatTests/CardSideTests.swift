import Foundation
import Testing
@testable import UDeckPluginFormat

/// A card's side — the rail of its chats on the left (0.9.40, Q246
/// variant 8).
@Suite("Card side")
struct CardSideTests {
    static let json = #"""
        {"rows":[],"side":{
          "mode":"side:mode:state", "search":"Найти чат", "next":"side:next", "board":"Все чаты",
          "modes":[{"id":"side:mode:state","label":"По состоянию"},{"id":"side:mode:project","label":"По проектам"}],
          "buttons":[{"id":"new","label":"Новый чат","short":"＋"}],
          "sections":[
            {"title":"Ждут тебя","short":"ЖДУТ","tone":"wait","note":"⌥↓ следующий","items":[
              {"id":"show:1","text":"Сертификаты","code":"Се","color":"red","corner":"W","cornerColor":"red",
               "mark":"wait","note":"3 мин","tone":"wait","line":"Хочет запустить: ssh nl-2",
               "actions":[{"id":"rename:1","text":"Предложить имя"},{"id":"close:1","text":"Закрыть","tone":"crit"}],
               "ask":{"id":"perm-1","title":"Хочет запустить Bash","detail":"ssh nl-2 systemctl reload nginx",
                      "buttons":[{"id":"allow:1","label":"Разрешить","primary":true},{"id":"deny:1","label":"Отклонить"}]}}]},
            {"title":"Работают","short":"РАБОТ.","tone":"run","items":[
              {"id":"show:2","text":"Плагины uDeck: этап 4","color":"purple","mark":"run","note":"0:24","selected":true}]},
            {"title":"Давно без дела","folded":true,"note":"вчера и раньше","button":{"id":"g+","label":"＋"},"items":[
              {"id":"show:3","text":"Лаборатория","mark":"idle"}]}
          ]}}
        """#

    func card(_ json: String) throws -> Card {
        try JSONDecoder().decode(Card.self, from: Data(json.utf8))
    }

    @Test("a side is read as given: sections, items, modes, buttons, an item's ask")
    func reads() throws {
        let side = try #require(try card(Self.json).side)
        #expect(side.sections.map(\.title) == ["Ждут тебя", "Работают", "Давно без дела"])
        #expect(side.mode == "side:mode:state" && side.modes?.map(\.id) == ["side:mode:state", "side:mode:project"])
        #expect(side.buttons == [SideButton(id: "new", label: "Новый чат", short: "＋")])
        #expect(side.search == "Найти чат" && side.next == "side:next" && side.board == "Все чаты")
        let waiting = side.sections[0]
        #expect(waiting.short == "ЖДУТ" && waiting.tone == .wait && waiting.note == "⌥↓ следующий" && waiting.folded == nil)
        let first = try #require(waiting.items.first)
        #expect(first.square == "Се" && first.color == .red && first.corner == "W" && first.cornerColor == .red)
        #expect(first.mark == .wait && first.note == "3 мин" && first.tone == .wait)
        #expect(first.ask?.buttons.map(\.id) == ["allow:1", "deny:1"])
        #expect(first.actions?.map(\.id) == ["rename:1", "close:1"] && first.actions?.last?.tone == .crit)
        #expect(side.sections[1].items.first?.selected == true)
        #expect(side.sections[2].folded == true && side.sections[2].button?.id == "g+")
        #expect(side.items.map(\.id) == ["show:1", "show:2", "show:3"])
    }

    @Test("by project: groups pinned on top, a subgroup under its group, a heading's menu, a pinned chat (Q288 «1», Q289 «1»)")
    func pinsAndParts() throws {
        let side = try #require(try card(#"""
            {"rows":[],"side":{"sections":[
              {"title":"uDeck","short":"U","color":"purple","pinned":true,
               "actions":[{"id":"grp:unpin:udeck","text":"Открепить"},{"id":"grp:nest:udeck:warren","text":"Warren","group":"Вложить в…"}],
               "items":[{"id":"s:1","text":"Планирование","pinned":true},{"id":"s:2","text":"Отладка"}]},
              {"title":"Agents","parent":"uDeck","items":[{"id":"s:3","text":"Вызов Agents"}]},
              {"title":"Warren","pinned":"yes","parent":7,"actions":"no","items":[{"id":"s:4","text":"Сборка","pinned":1}]}
            ]}}
            """#).side)
        #expect(side.sections.map(\.pinned) == [true, nil, nil], "a pin that is not true or false is none")
        #expect(side.sections.map(\.parent) == [nil, "uDeck", nil])
        #expect(side.sections[0].actions?.map(\.id) == ["grp:unpin:udeck", "grp:nest:udeck:warren"])
        #expect(side.sections[0].actions?.last?.group == "Вложить в…")
        #expect(side.sections[2].actions == nil && side.sections[2].items.count == 1, "what cannot be read is left out, not the section")
        #expect(side.items.map(\.pinned) == [true, nil, nil, nil])
        // Written back as read.
        let again = try JSONDecoder().decode(CardSide.self, from: JSONEncoder().encode(side))
        #expect(again == side)
        // Dated: sent only to a uDeck that says it draws them.
        #expect(ContractFeatures.release(of: .rowField(row: "side.sections", field: "parent"))
                == .released(SemanticVersion(major: 0, minor: 9, patch: 54)))
        #expect(ContractFeatures.fieldsSaidInHello.contains("side.sections.pinned")
                && ContractFeatures.fieldsSaidInHello.contains("side.items.pinned"))
    }

    @Test("with no code, a square says the name's first two letters")
    func square() {
        #expect(SideItem(id: "a", text: "Плагины uDeck").square == "Пл")
        #expect(SideItem(id: "a", text: "«uDeck» плагины").square == "Ud")
        #expect(SideItem(id: "a", text: "9 мая").square == "9м")
        #expect(SideItem(id: "a", text: "—").square == "·")
        #expect(SideItem(id: "a", text: "Карта", code: "Кадр").square == "Ка")
    }

    @Test("a side never breaks a card: what cannot be read is dropped, an item with no id or text left out")
    func lenient() throws {
        let read = try card(#"""
            {"rows":[{"text":"still here"}],"side":{"sections":[
              {"title":"A","color":"chartreuse","tone":"loud","items":[
                {"id":"ok","text":"Kept","mark":"sparkly","color":12,"ask":{"nonsense":true}},
                {"text":"no id"}, {"id":"","text":"empty id"}, {"id":"no text"}, 7]},
              "not a section"],
             "modes":[{"id":"m"},{"id":"m2","label":"Two"}], "mode":5}}
            """#)
        #expect(read.rows == [.text("still here")])
        let side = try #require(read.side)
        #expect(side.sections.count == 1)
        #expect(side.sections[0].color == nil && side.sections[0].tone == nil)
        #expect(side.items.map(\.id) == ["ok"])
        #expect(side.items[0].mark == nil && side.items[0].color == nil && side.items[0].ask == nil)
        #expect(side.modes?.map(\.id) == ["m2"] && side.mode == nil)
        #expect(try card(#"{"rows":[],"side":"left"}"#).side == nil)
        #expect(try card(#"{"rows":[],"side":{}}"#).side?.sections == [])
    }

    @Test("written back as read")
    func roundTrip() throws {
        let original = try #require(try card(Self.json))
        let again = try JSONDecoder().decode(Card.self, from: JSONEncoder().encode(original))
        #expect(again == original)
        #expect(again.side != nil)
    }

    @Test("what a card's side uses is dated: 0.9.40, its colours and tones too")
    func used() throws {
        let object = try #require(StrictJSON.parse(Array(Self.json.utf8)).value?.object)
        let used = ContractFeatures.used(byCard: object)
        for feature: ContractFeature in [.cardField("side"), .rowField(row: "side", field: "modes"),
                                         .rowField(row: "side.sections", field: "folded"),
                                         .rowField(row: "side.items", field: "cornerColor"),
                                         .rowField(row: "side.items", field: "ask"),
                                         .rowField(row: "side.buttons", field: "short"),
                                         .rowField(row: "ask.buttons", field: "primary"),
                                         .rowField(row: "side", field: "next"), .rowField(row: "side.items", field: "actions"),
                                         .rowField(row: "menu.actions", field: "tone"),
                                         .menuColor("purple"), .tone("run")] {
            #expect(used.contains(feature), "\(feature)")
        }
        #expect(ContractFeatures.registry[.cardField("side")] == .released(SemanticVersion(major: 0, minor: 9, patch: 40)))
        #expect(used.allSatisfy { ContractFeatures.release(of: $0) != nil }, "everything it uses is in the registry")
    }
}
