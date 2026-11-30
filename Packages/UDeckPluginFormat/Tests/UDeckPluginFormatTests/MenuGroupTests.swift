import Foundation
import Testing
@testable import UDeckPluginFormat

/// A menu's groups under headings of their own, and right-click menus
/// (the release after 0.9.36): Agents' sessions in groups by what they work on.
@Suite("A menu's group headings and right-click menus")
struct MenuGroupTests {
    let card = """
    {"rows":[{"bar":{"id":"head","items":[{"menu":{"id":"session","text":"",
      "options":[
        {"id":"s:1","text":"PoP migration","group":"Warren","tone":"run",
         "button":{"id":"close:1","label":"✕","note":"Close"},
         "actions":[{"id":"move:1:g2","text":"uDeck","group":"Move to…"},{"id":"move:1:none","text":"No group","group":"Move to…"},
                    {"id":"nope","group":"broken"}]},
        {"id":"s:2","text":"Plugins","group":"uDeck"}],
      "groups":[
        {"name":"Warren","badge":"Warren","color":"blue","count":true,"mark":"✦ Haiku","markNote":"Haiku put these here","drop":true,
         "button":{"id":"new:g1","label":"＋","note":"New chat in Warren"},
         "actions":[{"id":"new:g1","text":"New chat here"},{"id":"rename:g1","text":"Rename…"},
                    {"id":"color:g1:green","text":"Green","group":"Colour"},{"id":"drop:g1","text":"Dissolve","tone":"crit"}]},
        {"name":"uDeck","color":"magenta","button":{"label":"no id"}},
        {"badge":"no name"}]}}]}}]}
    """

    func menu(_ card: Card) throws -> CardMenu {
        guard case .bar(let bar) = card.rows.first, case .menu(let menu) = bar.items.first else { throw CardTestError("no menu") }
        return menu
    }

    @Test("headings and actions decode; a broken colour, button, action or heading is left out, not what holds it")
    func decoded() throws {
        let menu = try menu(try JSONDecoder().decode(Card.self, from: Data(card.utf8)))
        let groups = try #require(menu.groups)
        #expect(groups.map(\.name) == ["Warren", "uDeck"], "a heading with no name goes")
        #expect(groups[0].color == .blue)
        #expect(groups[0].count == true)
        #expect(groups[0].mark == "✦ Haiku")
        #expect(groups[0].markNote == "Haiku put these here")
        #expect(groups[1].markNote == nil)
        #expect(groups[0].button == MenuOptionButton(id: "new:g1", label: "＋", note: "New chat in Warren"))
        #expect(groups[0].actions?.map(\.id) == ["new:g1", "rename:g1", "color:g1:green", "drop:g1"])
        #expect(groups[0].actions?.last?.tone == .crit)
        #expect(groups[0].drop == true)
        #expect(groups[1].drop == nil)
        #expect(groups[1].color == nil, "an unknown colour")
        #expect(groups[1].button == nil, "a button with no id")
        let first = try #require(menu.options.first)
        #expect(first.actions?.map(\.id) == ["move:1:g2", "move:1:none"], "an action with no text goes")
        #expect(first.actions?.first?.group == "Move to…")
        #expect(first.button?.note == "Close")
        #expect(menu.options.last?.actions == nil)
    }

    @Test("drawn within limits: at most 32 headings, 16 actions each, a badge of two letters")
    func limits() throws {
        let drawn = try menu(try JSONDecoder().decode(Card.self, from: Data(card.utf8)).withinDrawingLimits())
        #expect(drawn.groups?.first?.badge == "Wa")
        #expect(drawn.groups?.first?.mark == "✦ Haiku")
        #expect(drawn.groups?.first?.markNote == "Haiku put these here", "kept within limits")
        let actions = (0 ..< 20).map { #"{"id":"a\#($0)","text":"a"}"# }.joined(separator: ",")
        let headings = (0 ..< 40).map { #"{"name":"g\#($0)","actions":[\#(actions)]}"# }.joined(separator: ",")
        let many = try menu(try JSONDecoder().decode(Card.self, from: Data(
            #"{"rows":[{"bar":{"id":"h","items":[{"menu":{"id":"m","text":"","options":[{"id":"o","text":"o","actions":[\#(actions)]}],"groups":[\#(headings)]}}]}}]}"#
                .utf8)).withinDrawingLimits())
        #expect(many.groups?.count == 32)
        #expect(many.groups?.first?.actions?.count == 16)
        #expect(many.options.first?.actions?.count == 16)
    }

    @Test("what they use is dated, and came with 0.9.37")
    func used() throws {
        let object = try #require(StrictJSON.parse(Array(card.utf8)).value?.object)
        let used = ContractFeatures.used(byCard: object)
        for feature: ContractFeature in [.rowField(row: "menu", field: "groups"), .rowField(row: "menu.groups", field: "badge"),
                                         .rowField(row: "menu.groups", field: "mark"), .menuColor("blue"),
                                         .rowField(row: "menu.options", field: "actions"),
                                         .rowField(row: "menu.actions", field: "group"), .tone("crit"),
                                         .rowField(row: "menu.options.button", field: "note")] {
            #expect(used.contains(feature), "\(feature)")
        }
        #expect(!used.contains(.menuColor("magenta")), "not a colour of the contract")
        #expect(ContractFeatures.release(of: .rowField(row: "menu", field: "groups")) == .released(SemanticVersion(major: 0, minor: 9, patch: 37)))
        #expect(ContractFeatures.release(of: .menuColor("teal")) == .released(SemanticVersion(major: 0, minor: 9, patch: 37)))
    }

    @Test("an option dropped on a group is told with the row, the menu, the option and the group")
    func dropped() {
        #expect(ResidentEvent.drop(row: "head", menu: "session", option: "s:1", group: "Warren").line
                == #"{"event":"drop","id":"Warren","menu":"session","option":"s:1","row":"head"}"#)
        let drawn = try? JSONDecoder().decode(Card.self, from: Data(card.utf8)).withinDrawingLimits()
        guard case .bar(let bar)? = drawn?.rows.first, case .menu(let menu) = bar.items.first else {
            Issue.record("no menu"); return
        }
        #expect(menu.groups?.first?.drop == true, "kept within limits")
    }

    @Test("a picker under a field may have them too")
    func inPickers() throws {
        let object = try #require(StrictJSON.parse(Array(#"""
            {"rows":[{"input":{"id":"m","pickers":[{"id":"p","text":"p","options":[{"id":"o","text":"o","actions":[{"id":"a","text":"A"}]}],
             "groups":[{"name":"g","color":"teal"}]}]}}]}
            """#.utf8)).value?.object)
        let used = ContractFeatures.used(byCard: object)
        #expect(used.contains(.rowField(row: "menu.actions", field: "text")))
        #expect(used.contains(.menuColor("teal")))
    }
}
