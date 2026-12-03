import Foundation
import Testing
@testable import UDeckPluginFormat

/// A feed that holds earlier entries back, and what uDeck says of its
/// scrolling (the release after 0.9.36): Agents' long conversations.
@Suite("A feed's earlier entries")
struct FeedBeforeTests {
    @Test("the first entry says how many come before it; past the limit, the ones left out are counted with them")
    func before() throws {
        let card = try JSONDecoder().decode(Card.self, from: Data(
            #"{"rows":[{"feed":[{"id":"a","role":"user","text":"hi","before":40},{"id":"b","role":"assistant","text":"hello"}]}]}"#.utf8))
        guard case .feed(let entries) = card.rows.first else { throw CardTestError("no feed") }
        #expect(entries.first?.before == 40)
        let many = (0 ..< 310).map { #"{"id":"e\#($0)","role":"note","text":"n"\#($0 == 0 ? #","before":5"# : "")}"# }
            .joined(separator: ",")
        let long = try JSONDecoder().decode(Card.self, from: Data(#"{"rows":[{"feed":[\#(many)]}]}"#.utf8)).withinDrawingLimits()
        guard case .feed(let kept) = long.rows.first else { throw CardTestError("no feed") }
        #expect(kept.count == 300)
        #expect(kept.first?.id == "e10")
        #expect(kept.first?.before == 15, "the five held back and the ten left out")
        // A plugin that says nothing of it: nothing is said for it.
        let plain = (0 ..< 310).map { #"{"id":"e\#($0)","role":"note","text":"n"}"# }.joined(separator: ",")
        let cut = try JSONDecoder().decode(Card.self, from: Data(#"{"rows":[{"feed":[\#(plain)]}]}"#.utf8)).withinDrawingLimits()
        guard case .feed(let plainKept) = cut.rows.first else { throw CardTestError("no feed") }
        #expect(plainKept.first?.before == nil)
    }

    @Test("the feed event says where it was scrolled to, and the first entry drawn")
    func event() {
        #expect(ResidentEvent.feed(at: .top, first: "a").line == #"{"at":"top","event":"feed","id":"a"}"#)
        #expect(ResidentEvent.feed(at: .bottom, first: "a", last: "z").line == #"{"at":"bottom","event":"feed","id":"a","last":"z"}"#)
        #expect(ResidentEvent.feed(at: .bottom, first: nil).line == #"{"at":"bottom","event":"feed"}"#)
    }

    @Test("what it uses is dated, with 0.9.37")
    func used() throws {
        let object = try #require(StrictJSON.parse(Array(
            #"{"rows":[{"feed":[{"id":"a","role":"user","text":"hi","before":40}]}]}"#.utf8)).value?.object)
        #expect(ContractFeatures.used(byCard: object).contains(.rowField(row: "feed", field: "before")))
        #expect(ContractFeatures.release(of: .rowField(row: "feed", field: "before")) == .released(SemanticVersion(major: 0, minor: 9, patch: 37)))
    }
}
