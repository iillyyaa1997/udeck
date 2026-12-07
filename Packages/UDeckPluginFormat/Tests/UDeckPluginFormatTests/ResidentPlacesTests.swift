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

    @Test("a plugin asks for a site, a picture or a file in a window of uDeck's own; what is neither is no request")
    func open() {
        let line = #"{"open":{"url":"file:///Users/a/2.png","set":["file:///Users/a/1.png","file:///Users/a/2.png","https://x.test/","notes"],"line":0,"editor":"VS Code"}}"#
        guard case .open(let request) = ResidentMessage(line: line) else { Issue.record("not an open"); return }
        #expect(request.url == URL(string: "file:///Users/a/2.png"))
        #expect(request.set.map(\.lastPathComponent) == ["1.png", "2.png"], "the files only, as the url is one")
        #expect(request.line == nil, "a line under 1 is none")
        #expect(request.editor == "VS Code")
        guard case .open(let site) = ResidentMessage(line: #"{"open":{"url":"https://github.com/a/b"}}"#) else {
            Issue.record("a site is a request"); return
        }
        #expect(site.url.host() == "github.com" && site.set.isEmpty && site.line == nil && site.editor == nil)
        for bad in [#"{"open":{"url":"javascript:alert(1)"}}"#, #"{"open":{"url":"notes.md"}}"#, #"{"open":{"url":"file:relative"}}"#,
                    #"{"open":{"url":"https://"}}"#, #"{"open":{}}"#] {
            #expect(ResidentMessage(line: bad) == .unknown(bad), "\(bad)")
        }
        // Said in hello: a plugin prints it only to a uDeck that reads it.
        #expect(ContractFeatures.messagesSaidInHello == ["open"])
        #expect(ContractFeatures.release(of: .message("open")) == .next && ContractFeatures.release(of: .linkKey("editor")) == .next)
    }

    @Test("events say which place they are about: hello and size where it is, hello and closed what it kept")
    func eventLines() {
        let about = ResidentEvent.About(view: "W", place: "window", keep: "k")
        #expect(ResidentEvent.hello(columns: 6, rows: 12, language: "ru").line(about: about)
            == #"{"event":"hello","fields":[\#(ContractFeatures.fieldsSaidInHello.map { "\"\($0)\"" }.joined(separator: ","))],"keep":"k","language":"ru","messages":["open"],"place":"window","rows":[\#(CardRow.Kind.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ","))],"size":{"columns":6,"rows":12},"view":"W"}"#)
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
