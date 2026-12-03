import CoreGraphics
import Foundation
import Testing
@testable import UDeckCore

@Suite("A grid row's height")
struct GridRowsTests {
    /// 11-26: an 8-row card in cozy density at text size 13.5 — rows of 54 pt,
    /// 14 between — in some 510 points of panel: 22 points too tall, and its
    /// top or its bottom was cut off.
    @Test("a tab taller than the panel: its rows shrink so that all of it shows")
    func shrinks() {
        let height = GridRows.height(available: 510, rows: 8, nominal: 54, spacing: 14)
        #expect(height * 8 + 14 * 7 <= 510.0001)
        #expect(height * 8 + 14 * 7 > 509.99)
        #expect(height < 54)
    }

    @Test("a tab with room to spare: rows of the theme's height, stretched a little to fill the panel exactly")
    func fills() {
        let height = GridRows.height(available: 600, rows: 3, nominal: 54, spacing: 14)
        // (600 + 14) / (54 + 14) = 9.03: nine rows of the theme's fit.
        let shown = 9
        #expect(height >= 54)
        #expect(abs(height * CGFloat(shown) + 14 * CGFloat(shown - 1) - 600) < 0.0001)
    }

    @Test("a tab far taller than the panel stops shrinking at 60% of a row, and scrolls")
    func floor() {
        #expect(GridRows.height(available: 300, rows: 40, nominal: 54, spacing: 14) == 54 * 0.5)
    }

    @Test("nothing to measure yet: the theme's height")
    func unmeasured() {
        #expect(GridRows.height(available: 0, rows: 8, nominal: 54, spacing: 14) == 54)
    }

    @Test("a card of 12 rows in the cozy density still fits a laptop's panel: it was cut off at the top (the operator, 12-03)")
    func twelveRows() {
        // 520 points for the cards, 54-point rows, 14 between them: shrunk to
        // 30.5 — with the least at 0.6 of 54 the card was 543 points tall.
        let height = GridRows.height(available: 520, rows: 12, nominal: 54, spacing: 14)
        #expect(height * 12 + 14 * 11 <= 520.001)
    }

    private func reachesBottom(_ window: GridWindow, among windows: [GridWindow]? = nil) -> Bool {
        GridRows.reachesBottom(window, among: windows ?? [window])
    }

    private func card(column: Int = 0, row: Int = 0, width: Int = 12, height: Int) -> GridWindow {
        GridWindow(pluginID: PluginIdentifier(rawValue: "sample")!, column: column, row: row, width: width, height: height)
    }

    @Test("a chat grows with the panel: dragged lower, the panel was empty under its ten rows; a compact one stays small")
    func growsWithThePanel() {
        #expect(reachesBottom(card(height: 10)))
        #expect(reachesBottom(card(height: 4)))
        #expect(!reachesBottom(card(height: 3)))
    }

    @Test("a chat with another card under it ends at its rows; one beside it changes nothing")
    func onlyTheLowest() {
        let upper = card(width: 8, height: 7), under = card(column: 4, row: 7, width: 4, height: 3)
        let beside = card(column: 8, width: 4, height: 12)
        #expect(!reachesBottom(upper, among: [upper, under]))
        #expect(reachesBottom(upper, among: [upper, beside]))
    }

    @Test("a card made shorter than the panel stays as short, until it is dragged down to the bottom again; moved, it stays what it was")
    func madeShorter() {
        var layout = DeckLayout.firstRun()
        let tab = layout.tabs[0].id
        let id = layout.addWindow(pluginID: PluginIdentifier(rawValue: "sample")!, to: tab)!
        func window() -> GridWindow { layout.window(withID: id)!.window }
        layout.place(windowID: id, in: tab, column: 0, row: 0, width: 12, height: 8, isShort: true)
        #expect(!reachesBottom(window()))
        layout.place(windowID: id, in: tab, column: 2, row: 0, width: 10, height: 8)
        #expect(!reachesBottom(window()))
        layout.place(windowID: id, in: tab, column: 2, row: 0, width: 10, height: 10, isShort: false)
        #expect(reachesBottom(window()))
    }

    @Test("its corner dragged: by the width alone, or below the panel, its rows stay its own; up, it is as short as it was made; down to the bottom, short no more")
    func cornerDragged() {
        let chat = card(height: 10)
        func dragged(_ window: GridWindow, by moved: Int, room: Int = 16, reaching: Bool = true) -> [Int] {
            let height = GridRows.dragged(window, by: moved, room: room, reaching: reaching, within: 2...12)
            return [height.rows, height.isShort ? 1 : 0]
        }
        #expect(dragged(chat, by: 0) == [10, 0], "sixteen rows are shown, ten are its own: written down, sixteen would shrink the whole tab on a lower panel")
        #expect(dragged(chat, by: 3) == [10, 0])
        #expect(dragged(chat, by: -2) == [14, 1])
        #expect(dragged(chat, by: -40) == [2, 1])
        var short = card(height: 7)
        short.isShort = true
        #expect(dragged(short, by: 0, reaching: false) == [7, 1], "only wider: as short as before")
        #expect(dragged(short, by: 2, reaching: false) == [9, 1])
        #expect(dragged(short, by: 5, room: 12, reaching: false) == [12, 0], "down to the bottom again")
        #expect(dragged(chat, by: -1, room: 0, reaching: false) == [9, 0], "with a card under it there is no bottom to end over")
    }

    @Test("a layout of before says nothing of it, and is written as it was")
    func oldLayout() throws {
        let old = try JSONEncoder().encode(card(height: 10))
        #expect(!String(decoding: old, as: UTF8.self).contains("isShort"))
        #expect(try JSONDecoder().decode(GridWindow.self, from: old).isShort == nil)
    }
}
