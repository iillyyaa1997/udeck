import Testing
@testable import UDeckCore

@Suite("What was sent before, by ↑")
struct FieldHistoryTests {
    let history = ["third", "second", "first"]

    @Test("↑ back to the first, ↓ forward to the empty field")
    func through() {
        var field = FieldHistory()
        #expect(field.move(up: false, text: "", history: history, atEdge: true) == nil, "nothing later")
        #expect(field.move(up: true, text: "", history: history, atEdge: true) == "third")
        #expect(field.move(up: true, text: "third", history: history, atEdge: true) == "second")
        #expect(field.move(up: true, text: "second", history: history, atEdge: true) == "first")
        #expect(field.move(up: true, text: "first", history: history, atEdge: true) == nil, "no further")
        #expect(field.move(up: false, text: "first", history: history, atEdge: true) == "second")
        #expect(field.move(up: false, text: "second", history: history, atEdge: true) == "third")
        #expect(field.move(up: false, text: "third", history: history, atEdge: true) == "")
        #expect(field.move(up: true, text: "", history: history, atEdge: true) == "third", "from the last again")
    }

    @Test("the caret's: a text of one's own, one changed, a line above or below in the one brought back")
    func caret() {
        var field = FieldHistory()
        #expect(field.move(up: true, text: "typing", history: history, atEdge: true) == nil)
        #expect(field.move(up: true, text: "", history: ["a\nb", "c"], atEdge: true) == "a\nb")
        #expect(field.move(up: true, text: "a\nb", history: ["a\nb", "c"], atEdge: false) == nil, "to the line above")
        #expect(field.move(up: true, text: "a\nb", history: ["a\nb", "c"], atEdge: true) == "c")
        #expect(field.move(up: true, text: "c changed", history: ["a\nb", "c"], atEdge: true) == nil)
        #expect(field.move(up: false, text: "c changed", history: ["a\nb", "c"], atEdge: true) == nil)
        #expect(field.move(up: true, text: "", history: [], atEdge: true) == nil)
    }

    @Test("another conversation's history: from its own last")
    func another() {
        var field = FieldHistory()
        _ = field.move(up: true, text: "", history: history, atEdge: true)
        #expect(field.move(up: true, text: "third", history: ["other"], atEdge: true) == nil, "not this one's text")
        #expect(field.move(up: true, text: "", history: ["other"], atEdge: true) == "other")
    }
}
