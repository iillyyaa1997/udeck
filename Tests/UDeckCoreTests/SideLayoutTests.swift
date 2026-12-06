import Foundation
import Testing
@testable import UDeckCore

/// How wide a card's side is drawn (the release after 0.9.39, Q246 picker3/5):
/// the rail, names, the whole list; a drag let go, a double-click, a search.
@Suite("Side layout")
struct SideLayoutTests {
    @Test("the rail up to 100 points, names and marks up to 240, the whole list past it")
    func tiers() {
        #expect(SideLayout.of(42) == .rail && SideLayout.of(100) == .rail)
        #expect(SideLayout.of(101) == .names && SideLayout.of(239) == .names)
        #expect(SideLayout.of(240) == .full && SideLayout.of(400) == .full)
    }

    @Test("let go narrower than 120 it goes back to the rail; never past what the card allows")
    func settled() {
        #expect(SideLayout.settled(119, widest: 400) == 42)
        #expect(SideLayout.settled(120, widest: 400) == 120)
        #expect(SideLayout.settled(500, widest: 300) == 300)
        #expect(SideLayout.settled(200, widest: 10) == 42, "a card too narrow for more keeps the rail")
    }

    @Test("the chat a question is from, by the question's id")
    func asking() {
        let ask = AskRow(id: "a1", title: "Wants to use Bash", buttons: [])
        let side = CardSide(sections: [SideSection(title: "", items: [SideItem(id: "1", text: "One")]),
                                       SideSection(title: "", items: [SideItem(id: "2", text: "Two", ask: ask)])])
        #expect(SideLayout.asking("a1", on: side)?.id == "2")
        #expect(SideLayout.asking("a2", on: side) == nil)
    }

    @Test("a double-click: open to the last width, or 280 the first time; open, back to the rail")
    func toggled() {
        #expect(SideLayout.toggled(42, last: nil, widest: 400) == 280)
        #expect(SideLayout.toggled(42, last: 190, widest: 400) == 190)
        #expect(SideLayout.toggled(42, last: 350, widest: 300) == 300)
        #expect(SideLayout.toggled(42, last: 60, widest: 400) == 120, "never opened to less than a list")
        #expect(SideLayout.toggled(260, last: 260, widest: 400) == 42)
    }

    @Test("beside the content while it keeps 360 points; over it when it would not; the rail always beside")
    func floats() {
        #expect(!SideLayout.floats(42, cardWidth: 300), "the rail is never over the content")
        #expect(!SideLayout.floats(170, cardWidth: 570))
        #expect(SideLayout.floats(280, cardWidth: 570), "a 283-point feed cut its field (lab 11-30)")
        #expect(!SideLayout.floats(280, cardWidth: 900))
    }

    @Test("drawn within what the card allows now")
    func shown() {
        #expect(SideLayout.shown(300, widest: 200) == 200)
        #expect(SideLayout.shown(150, widest: 200) == 150)
        #expect(SideLayout.shown(300, widest: 0) == 42)
    }

    @Test("a search keeps the sections with something found, by name in any case")
    func filtered() {
        let side = CardSide(sections: [
            SideSection(title: "Ждут тебя", items: [SideItem(id: "1", text: "Сертификаты"), SideItem(id: "2", text: "Кондиционер")]),
            SideSection(title: "Работают", items: [SideItem(id: "3", text: "Плагины uDeck")]),
        ])
        #expect(SideLayout.filtered(side, query: "") == side.sections)
        #expect(SideLayout.filtered(side, query: "  ") == side.sections)
        let found = SideLayout.filtered(side, query: "UDECK")
        #expect(found.map(\.title) == ["Работают"] && found.first?.items.map(\.id) == ["3"])
        #expect(SideLayout.filtered(side, query: "серт").first?.items.map(\.id) == ["1"])
        #expect(SideLayout.filtered(side, query: "нет такого").isEmpty)
    }

    @Test("the board's columns share the card while each keeps 200 points; more of them are scrolled to")
    func boardColumns() {
        #expect(SideLayout.boardColumn(of: 1, on: 640) == 640)
        #expect(SideLayout.boardColumn(of: 3, on: 640) == 208, "(640 − 2 gaps of 8) / 3")
        #expect(SideLayout.boardColumn(of: 4, on: 640) == 200, "154 each would hide the names")
        #expect(SideLayout.boardColumn(of: 16, on: 640) == 200)
        #expect(SideLayout.boardColumn(of: 0, on: 640) == 200)
    }

    @Test("by project: parts right after their section, counted in it; the pinned headed when some are not (Q288 «1», Q289 «1»)")
    func nested() {
        func section(_ title: String, _ items: Int, pinned: Bool? = nil, parent: String? = nil) -> SideSection {
            SideSection(title: title, items: (0 ..< items).map { SideItem(id: "\(title)\($0)", text: "\(title) \($0)") },
                        pinned: pinned, parent: parent)
        }
        // A part sent before its section, and one whose section is not there.
        let shown = SideLayout.nested([section("Agents", 2, parent: "uDeck"), section("uDeck", 1, pinned: true),
                                       section("Warren", 3), section("Сборки", 2, parent: "Warren"),
                                       section("Сайт", 1, parent: "Нет такой"), section("Кластер", 2)])
        #expect(shown.map(\.section.title) == ["uDeck", "Agents", "Warren", "Сборки", "Сайт", "Кластер"])
        #expect(shown.map(\.part) == [false, true, false, true, false, false])
        #expect(shown.map(\.count) == [3, 2, 5, 2, 1, 2], "a section counts its parts' chats")
        #expect(shown.map(\.pinsBegin) == [true, false, false, false, false, false])
        #expect(shown.map(\.pinsEnd) == [false, true, false, false, false, false], "the line after the pinned one's parts")
        // One level: a part of a part is a section of its own.
        let deep = SideLayout.nested([section("A", 1), section("B", 1, parent: "A"), section("C", 1, parent: "B")])
        #expect(deep.map(\.part) == [false, true, false])
        // All pinned, or none: no heading, no line.
        let all = SideLayout.nested([section("A", 1, pinned: true), section("B", 1, pinned: true)])
        #expect(!all.contains { $0.pinsBegin || $0.pinsEnd })
        #expect(SideLayout.nested([section("A", 1), section("B", 1)]).allSatisfy { !$0.pinsBegin && !$0.pinsEnd })
    }
}
