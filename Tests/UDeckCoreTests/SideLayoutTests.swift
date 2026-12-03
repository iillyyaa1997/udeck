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
}
