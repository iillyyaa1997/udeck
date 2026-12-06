import Foundation
import Testing
@testable import UDeckPluginFormat

/// A field's picker opening a panel of settings (0.9.35): Agents'
/// one picker under the field, «Opus 5.5 · очень высокое 🌐», and its rows.
@Suite("A picker's panel")
struct MenuPanelTests {
    let card = """
    {"rows":[{"input":{"id":"message","pickers":[
      {"id":"model","text":"Opus 5.5","options":[{"id":"claude:opus","text":"Opus 5.5"}]},
      {"id":"panel","text":"Opus 5.5 · very high","marks":["browser"],"settings":"","note":"The session continues",
       "panel":[
        {"id":"model","text":"Model","icon":"model","pin":true,"options":[{"id":"claude:opus","text":"Opus 5.5"}],"selected":"claude:opus"},
        {"id":"effort","text":"Effort","style":"levels","pin":false,"options":[{"id":"high","text":"high"},{"id":"max","text":"max"}],"selected":"high"},
        {"id":"chrome","text":"Chrome","icon":"browser","style":"switch","options":[{"id":"on","text":"on"},{"id":"off","text":"off"}],"selected":"on",
         "panel":[{"id":"deeper","text":"never drawn","options":[]}]}]}]}}]}
    """

    func pickers(_ card: Card) throws -> [CardMenu] {
        guard case .input(let input) = card.rows.first, let pickers = input.pickers else { throw CardTestError("no pickers") }
        return pickers
    }

    @Test("a picker with a panel needs no options of its own; its rows are menus, as lists, levels or a switch")
    func decoded() throws {
        let pickers = try pickers(try JSONDecoder().decode(Card.self, from: Data(card.utf8)))
        let panel = try #require(pickers.last)
        #expect(panel.options.isEmpty)
        #expect(panel.marks == [.browser])
        #expect(panel.settings == "")
        let rows = try #require(panel.panel)
        #expect(rows.map(\.id) == ["model", "effort", "chrome"])
        #expect(rows.map(\.style) == [nil, .levels, .switch])
        #expect(rows.map(\.pin) == [true, false, nil])
        #expect(pickers.first?.panel == nil, "a plain picker as before")
        // A plain picker still needs its options.
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(CardMenu.self, from: Data(#"{"id":"m","text":"M"}"#.utf8))
        }
    }

    @Test("a row may begin a part of the panel under a heading of its own: the chat's rows, then the new chats' (Q287 «1»)")
    func sections() throws {
        let line = #"{"id":"panel","text":"Opus 5.5 · Max","panel":["#
            + #"{"id":"model","text":"Model","section":"This chat","options":[{"id":"claude:opus","text":"Opus 5.5"}]},"#
            + #"{"id":"effort","text":"Effort","options":[{"id":"max","text":"Max"}]},"#
            + #"{"id":"new-model","text":"Model","section":"New chats","options":[{"id":"auto","text":"As in Claude Code"}]}]}"#
        let menu = try JSONDecoder().decode(CardMenu.self, from: Data(line.utf8))
        #expect(menu.panel?.map(\.section) == ["This chat", nil, "New chats"])
        // Written back as it came: the section with its row.
        let again = try JSONDecoder().decode(CardMenu.self, from: JSONEncoder().encode(menu))
        #expect(again == menu)
        let object = try #require(StrictJSON.parse(Array(#"{"rows":[{"input":{"id":"m","pickers":[\#(line)]}}]}"#.utf8)).value?.object)
        #expect(ContractFeatures.used(byCard: object).contains(.rowField(row: "menu", field: "section")))
        #expect(ContractFeatures.release(of: .rowField(row: "menu", field: "section")) == .released(SemanticVersion(major: 0, minor: 9, patch: 53)))
        #expect(ContractFeatures.fieldsSaidInHello.contains("menu.section"), "said in hello: sent only to a uDeck that draws it")
        #expect(!ContractFeatures.fieldsSaidInHello.contains("menu.panel"), "what came up to 0.9.52 is not said")
    }

    @Test("drawn within limits: one level of panel, at most 16 rows, at most 4 marks")
    func limits() throws {
        let drawn = try JSONDecoder().decode(Card.self, from: Data(card.utf8)).withinDrawingLimits()
        let rows = try #require(try pickers(drawn).last?.panel)
        #expect(rows.last?.panel == nil, "a row's own panel goes")
        let many = (0 ..< 20).map { #"{"id":"r\#($0)","text":"r","options":[]}"# }.joined(separator: ",")
        let marks = Array(repeating: #""browser""#, count: 6).joined(separator: ",")
        let long = try JSONDecoder().decode(Card.self, from: Data(
            #"{"rows":[{"input":{"id":"m","pickers":[{"id":"p","text":"p","marks":[\#(marks)],"panel":[\#(many)]}]}}]}"#.utf8))
            .withinDrawingLimits()
        let picker = try #require(try pickers(long).first)
        #expect(picker.panel?.count == 16)
        #expect(picker.marks?.count == 4)
    }

    @Test("what a panel uses is dated: its fields, its rows' styles, the marks' icons")
    func used() throws {
        let object = try #require(StrictJSON.parse(Array(card.utf8)).value?.object)
        let used = ContractFeatures.used(byCard: object)
        for feature: ContractFeature in [.rowField(row: "menu", field: "panel"), .rowField(row: "menu", field: "marks"),
                                         .rowField(row: "menu", field: "settings"), .rowField(row: "menu", field: "pin"),
                                         .rowField(row: "menu", field: "style"), .menuStyle("levels"), .menuStyle("switch"),
                                         .barIcon("browser"), .barIcon("model")] {
            #expect(used.contains(feature), "\(feature)")
        }
        #expect(ContractFeatures.release(of: .rowField(row: "menu", field: "panel"))
                == .released(SemanticVersion(major: 0, minor: 9, patch: 35)))
    }
}
