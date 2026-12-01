import Foundation
import Testing
@testable import UDeckCore

/// Whether what a notice is about is in front of the person (Q257 «1»: a
/// chat's sound only when he does not look at that chat).
@Suite("A notice's places in front of the person")
struct PlaceSightTests {
    let card = UUID(), other = UUID(), tab = UUID(), window = UUID(), mini = UUID()
    let first = UUID(), second = UUID()

    /// Two tabs: on the first the chat's card, a whole-tab card and a card in
    /// a window and one in a mini window; on the second another plugin's card.
    func layout(selected: UUID? = nil) -> DeckLayout {
        func grid(_ id: UUID, _ plugin: String, _ place: WindowPlace = .card) -> GridWindow {
            var window = GridWindow(id: id, pluginID: PluginIdentifier(rawValue: plugin)!, column: 0, row: 0, width: 4, height: 3)
            window.place = place
            return window
        }
        return DeckLayout(tabs: [
            DeckTab(id: first, name: "Work", windows: [grid(card, "agents"), grid(tab, "agents", .tab),
                                                      grid(window, "agents", .window), grid(mini, "agents", .mini)]),
            DeckTab(id: second, name: "Home", windows: [grid(other, "weather")]),
        ], selectedTabID: selected ?? first)
    }

    func inFront(_ views: [UUID], layout: DeckLayout? = nil, panel: Bool = true, tabShown: UUID? = nil,
                 onScreen: Set<UUID> = []) -> Bool {
        PlaceSight.inFront(views.map(\.uuidString), layout: layout ?? self.layout(), panelVisible: panel, tabShown: tabShown,
                           onScreen: { onScreen.contains($0) })
    }

    @Test("a card on its cell: in front while the panel shows its tab, and no whole tab over it")
    func onItsCell() {
        #expect(inFront([card]))
        #expect(!inFront([card], panel: false), "the panel closed")
        #expect(!inFront([card], layout: layout(selected: second)), "another tab shown")
        #expect(!inFront([card], tabShown: tab), "a whole tab over the board")
    }

    @Test("a whole tab: in front while the panel shows it")
    func wholeTab() {
        #expect(inFront([tab], tabShown: tab))
        #expect(!inFront([tab]), "the board shown, not the tab")
        #expect(!inFront([tab], panel: false, tabShown: tab), "the panel closed")
    }

    @Test("a window of its own or a mini window: in front while it is seen, the panel open or not")
    func ownWindows() {
        #expect(inFront([window], panel: false, onScreen: [window]))
        #expect(inFront([mini], panel: false, onScreen: [mini]))
        #expect(!inFront([window, mini]), "behind others, in the Dock or on another desktop")
    }

    @Test("any of its places will do; one uDeck does not know, or not a place, is none")
    func anyPlace() {
        #expect(inFront([UUID(), window, card], panel: false, onScreen: [window]))
        #expect(!inFront([UUID()]))
        #expect(!PlaceSight.inFront(["not a place"], layout: layout(), panelVisible: true, tabShown: nil, onScreen: { _ in true }))
    }

    @Test("silent only with the person at the screen: away a minute, it sounds whatever is shown")
    func atTheScreen() {
        let views = [card.uuidString]
        func silent(idle: TimeInterval) -> Bool {
            PlaceSight.silent(views, idle: idle, layout: layout(), panelVisible: true, tabShown: nil, onScreen: { _ in false })
        }
        #expect(silent(idle: 5))
        #expect(!silent(idle: PlaceSight.away), "away")
        #expect(!silent(idle: .infinity))
        #expect(!PlaceSight.silent([], idle: 0, layout: layout(), panelVisible: true, tabShown: nil, onScreen: { _ in true }),
                "a notice that names no place sounds as before")
    }
}
