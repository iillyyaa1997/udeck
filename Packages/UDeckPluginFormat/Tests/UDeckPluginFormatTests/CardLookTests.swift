import Foundation
import Testing
@testable import UDeckPluginFormat

/// A card's look (the release after 0.9.38, Q202/Q204/Q210) and the `color`
/// setting type.
@Suite("Card look")
struct CardLookTests {
    func card(_ json: String) throws -> Card {
        try JSONDecoder().decode(Card.self, from: Data(json.utf8))
    }

    @Test("a look is read as given; colours one for both panels or dark then light")
    func reads() throws {
        let look = try #require(try card(#"""
            {"rows":[],"look":{"style":"terminal","background":"#1d2027 #f5f6f8","mine":"#2f6fde","size":14,"spacing":1.6,"width":70}}
            """#).look)
        #expect(look.style == .terminal)
        #expect(look.background?.dark.text == "#1d2027" && look.background?.light.text == "#f5f6f8")
        #expect(look.mine?.dark == look.mine?.light)
        #expect(look.size == 14 && look.spacing == 1.6 && look.width == 70)
        #expect(look.field == nil && look.accent == nil)
    }

    @Test("a look never breaks a card: what cannot be read is dropped, what is out of range brought in")
    func lenient() throws {
        let read = try card(#"{"rows":[],"look":{"style":"comic","background":"blue","size":200,"spacing":0.2,"width":5}}"#)
        let look = try #require(read.look)
        #expect(look.style == nil && look.background == nil)
        #expect(look.size == 28 && look.spacing == 1 && look.width == 20)
        #expect(try card(#"{"rows":[],"look":"pretty"}"#).look == nil)
        #expect(LookColor("") == nil && LookColor("#12345") == nil && LookColor("#123456 #abcdef #000000") == nil)
        #expect(LookColor("#ABCDEF")?.text == "#abcdef")
    }

    @Test("written back as read")
    func roundTrip() throws {
        let original = Card(rows: [], look: CardLook(style: .reader, background: LookColor("#101010 #fafafa"), size: 15))
        let again = try JSONDecoder().decode(Card.self, from: JSONEncoder().encode(original))
        #expect(again == original)
    }

    @Test("a colour setting: empty or a colour, anything else refused and coerced to its default")
    func setting() {
        let ok = SettingDeclaration(key: "bg", type: .color, label: "Background", defaultValue: .string("#1d2027 #f5f6f8"))
        #expect(ok.problem == nil)
        #expect(SettingDeclaration(key: "bg", type: .color, label: "B", defaultValue: .string("")).problem == nil)
        #expect(SettingDeclaration(key: "bg", type: .color, label: "B", defaultValue: .string("red")).problem != nil)
        #expect(ok.coerce(.string("nonsense")) == .string("#1d2027 #f5f6f8"))
        #expect(ok.coerce(.string("#000000")) == .string("#000000"))
        #expect(ok.coerce(.string("")) == .string(""))
    }

    @Test("what it uses comes with the release after 0.9.38")
    func dated() {
        #expect(ContractFeatures.registry[.cardField("look")] == .released(SemanticVersion(major: 0, minor: 9, patch: 39)))
        #expect(ContractFeatures.registry[.settingType("color")] == .released(SemanticVersion(major: 0, minor: 9, patch: 39)))
        #expect(ContractFeatures.registry[.rowField(row: "look", field: "style")] == .released(SemanticVersion(major: 0, minor: 9, patch: 39)))
    }

    @Test("a group heading moved before another is told as `move`: the group as id, the one it goes before as to")
    func moved() throws {
        let line = ResidentEvent.move(row: "head", menu: "session", group: "Warren", before: "uDeck").line
        let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        #expect(object["event"] as? String == "move" && object["id"] as? String == "Warren")
        #expect(object["to"] as? String == "uDeck" && object["menu"] as? String == "session" && object["row"] as? String == "head")
    }
}

