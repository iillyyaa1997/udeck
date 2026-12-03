import Testing
import UDeckPluginFormat
@testable import UDeckCore

@Suite("What of a feed is drawn")
struct FeedWindowTests {
    func feed(_ range: Range<Int>) -> [FeedLayout.Item] {
        FeedLayout.items(range.map { FeedEntry(id: "\($0)", role: .assistant, text: "x") })
    }

    @Test("at first the newest; entries come below it, none let go until there are many")
    func following() {
        var items = feed(0..<100)
        #expect(FeedWindow.first(items, start: nil, following: true) == 86)
        let start = FeedWindow.start(items, now: nil, following: true)
        #expect(start == "86")
        items = feed(0..<128)
        #expect(FeedWindow.start(items, now: start, following: true) == "86", "42 drawn")
        items = feed(0..<129)
        #expect(FeedWindow.start(items, now: start, following: true) == "115", "the newest again")
        #expect(FeedWindow.start(items, now: start, following: false) == "86", "read above: nothing taken away")
        #expect(FeedWindow.first(feed(0..<5), start: nil, following: true) == 0)
        #expect(FeedWindow.start([], now: nil, following: true) == nil)
    }

    @Test("more above, up to the first; an entry gone from the feed")
    func earlier() {
        let items = feed(0..<20)
        #expect(FeedWindow.earlier(items, than: 18) == "4")
        #expect(FeedWindow.earlier(items, than: 4) == "0")
        #expect(FeedWindow.first(items, start: "gone", following: false) == 0, "the person reads up there")
        #expect(FeedWindow.first(items, start: "gone", following: true) == 6)
    }

    @Test("an operation that became one of a folded run is still where it was")
    func folded() {
        let tools = FeedLayout.items((0..<3).map { FeedEntry(id: "\($0)", role: .tool, text: "Read") })
        #expect(tools.count == 1 && FeedWindow.index(of: "1", in: tools) == 0)
    }
}
