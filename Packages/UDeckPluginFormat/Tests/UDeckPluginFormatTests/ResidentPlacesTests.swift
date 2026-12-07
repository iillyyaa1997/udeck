import Foundation
import Testing
@testable import UDeckPluginFormat

/// A resident plugin's card in several places: the card says which, and what
/// it shows there; uDeck's events say which place they are about.
@Suite("A resident card's places")
struct ResidentPlacesTests {
    @Test("a card names its place, what it keeps there and its name; one without names none")
    func cardPlace() {
        let line = #"{"card":{"title":"Agents","rows":[]},"view":"B5E1","keep":"{\"id\":\"x\"}","name":"Fix it"}"#
        guard case .card(let card, let place) = ResidentMessage(line: line) else {
            Issue.record("not a card")
            return
        }
        #expect(card.title == "Agents")
        #expect(place == CardPlace(view: "B5E1", keep: #"{"id":"x"}"#, name: "Fix it"))
        #expect(place.speaksOfPlaces)
        guard case .card(_, let none) = ResidentMessage(line: #"{"card":{"rows":[]}}"#) else {
            Issue.record("not a card")
            return
        }
        #expect(none == CardPlace())
        #expect(!none.speaksOfPlaces, "a plugin from before places is told of one")
    }

    @Test("a keep or a name too long for uDeck to hold is not held, and the card is still drawn")
    func limits() {
        let keep = String(repeating: "k", count: ResidentMessage.keepLimit + 1)
        let name = String(repeating: "n", count: ResidentMessage.nameLimit + 1)
        let line = #"{"card":{"rows":[]},"view":"v","keep":"\#(keep)","name":"\#(name)"}"#
        guard case .card(_, let place) = ResidentMessage(line: line) else {
            Issue.record("not a card")
            return
        }
        #expect(place == CardPlace(view: "v"))
        guard case .card(_, let empty) = ResidentMessage(line: #"{"card":{"rows":[]},"view":""}"#) else { return }
        #expect(empty.view == nil, "an empty name names no place")
    }

    @Test("a plugin asks for one of its places to be brought forward")
    func show() {
        #expect(ResidentMessage(line: #"{"show":{"view":"W"}}"#) == .show(view: "W"))
        #expect(ResidentMessage(line: #"{"show":{}}"#) == .unknown(#"{"show":{}}"#))
    }

    @Test("a plugin fills a setting itself: a line for each thing it found, kept as <key>.<id>; what does not read is left out")
    func list() {
        let line = #"{"list":{"key":"letters","label":"Буква","section":"Аккаунты","max":9,"items":[{"id":"main","text":"Основная","placeholder":"О"},{"id":"pers2","text":"pers2"},{"text":"no id"},{"id":"main","text":"twice"}]}}"#
        guard case .list(let list) = ResidentMessage(line: line) else { Issue.record("not a list"); return }
        #expect(list.items.map(\.id) == ["main", "pers2"], "no id, and a second main, left out")
        #expect(list.items.first?.placeholder == "О" && list.section == "Аккаунты" && list.max == 9)
        #expect(list.settingKey(list.items[1]) == "letters.pers2")
        #expect(SettingList(key: "letters", label: "Буква", max: 2, items: []).fitted("Лич") == "Ли")
        for bad in [#"{"list":{"key":"Bad Key","label":"x","items":[]}}"#, #"{"list":{"key":"k","label":" ","items":[]}}"#,
                    #"{"list":{"label":"x","items":[]}}"#] {
            #expect(ResidentMessage(line: bad) == .unknown(bad), "\(bad)")
        }
    }

    @Test("a badge drawn as rings: each its two shares and letter; what does not read costs the rings, not the badge")
    func rings() throws {
        let row = #"{"bar":{"id":"s","items":[{"badge":{"text":"Лимит 71%","tone":"warn","rings":[{"text":"Лич","help":"Основная","outer":1.4,"outerTone":"warn","inner":0.12,"innerTone":"info","selected":true,"note":"71%"},{"text":"C","outerTone":"someday"}]}}]}}"#
        let decoded = try JSONDecoder().decode(CardRow.self, from: Data(row.utf8))
        guard case .bar(let bar) = decoded, case .badge(let badge) = bar.items.first else { Issue.record("not a badge"); return }
        let rings = try #require(badge.rings)
        #expect(rings[0].text == "Ли" && rings[0].outer == 1 && rings[0].inner == 0.12 && rings[0].selected == true && rings[0].note == "71%")
        #expect(rings[1].outer == nil && rings[1].outerTone == nil, "not known: an empty grey ring; an unknown tone none")
        let broken = #"{"bar":{"id":"s","items":[{"badge":{"text":"Лимит 71%","rings":[{"outer":0.5}]}}]}}"#
        guard case .bar(let other) = try JSONDecoder().decode(CardRow.self, from: Data(broken.utf8)),
              case .badge(let plain) = other.items.first else { Issue.record("the badge is lost"); return }
        #expect(plain.text == "Лимит 71%" && plain.rings == nil)
        #expect(ContractFeatures.fieldsSaidInHello.contains("bar.badge.rings"), "said in hello: sent only to a uDeck that draws them")
    }

    @Test("events say which place they are about: hello and size where it is, hello and closed what it kept")
    func eventLines() {
        let about = ResidentEvent.About(view: "W", place: "window", keep: "k")
        #expect(ResidentEvent.hello(columns: 6, rows: 12, language: "ru").line(about: about)
            == #"{"event":"hello","fields":[\#(ContractFeatures.fieldsSaidInHello.map { "\"\($0)\"" }.joined(separator: ","))],"keep":"k","language":"ru","place":"window","rows":[\#(CardRow.Kind.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ","))],"size":{"columns":6,"rows":12},"view":"W"}"#)
        // The row types this uDeck draws, said in hello: a plugin sends a newer one only to a uDeck that says it.
        #expect(ResidentEvent.hello(columns: 6, rows: 12, language: "ru").line.contains(#""group","note""#))
        // And the fields of rows that came after 0.9.52: a panel's headings (Q287 «1»).
        let hello = ResidentEvent.hello(columns: 6, rows: 12, language: "ru").line
        #expect(hello.contains(#""fields":["#) && hello.contains(#""menu.section""#) && hello.contains(#""side.sections.parent""#))
        #expect(ResidentEvent.size(columns: 4, rows: 3).line(about: .init(view: "M", place: "mini"))
            == #"{"event":"size","place":"mini","size":{"columns":4,"rows":3},"view":"M"}"#)
        #expect(ResidentEvent.closed(to: "B").line(about: .init(view: "W", keep: "k"))
            == #"{"event":"closed","keep":"k","to":"B","view":"W"}"#)
        #expect(ResidentEvent.closed(to: nil).line(about: .init(view: "W"))
            == #"{"event":"closed","view":"W"}"#)
        #expect(ResidentEvent.press(id: "stop").line(about: .init(view: "B"))
            == #"{"event":"press","id":"stop","view":"B"}"#)
        #expect(ResidentEvent.press(id: "stop").line == #"{"event":"press","id":"stop"}"#, "and none without a place")
    }
}
