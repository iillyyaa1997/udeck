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
        var window = FeedWindow()
        #expect(window.range(in: feed(0..<100), following: true) == 86..<100)
        window.settle(in: feed(0..<100), following: true)
        window.settle(in: feed(0..<128), following: true)
        #expect(window.range(in: feed(0..<128), following: true) == 86..<128, "42 drawn")
        window.settle(in: feed(0..<129), following: true)
        #expect(window.range(in: feed(0..<129), following: true) == 115..<129, "the newest again")
        #expect(FeedWindow().range(in: feed(0..<5), following: true) == 0..<5)
        window.settle(in: [], following: true)
        #expect(window == FeedWindow())
    }

    @Test("read above: more at the top, those far below let go; down again the same way; never more than 42")
    func reading() {
        let items = feed(0..<100)
        var window = FeedWindow()
        window.settle(in: items, following: false)
        var seen = [window.range(in: items, following: false)]
        while window.earlier(in: items, following: false) { seen.append(window.range(in: items, following: false)) }
        #expect(seen.prefix(4) == [86..<100, 72..<100, 58..<100, 44..<86])
        #expect(seen.last == 0..<42 && seen.allSatisfy { $0.count <= 42 })
        while window.later(in: items) {
            let now = window.range(in: items, following: false)
            #expect(now.count <= 42 && now.lowerBound >= (seen.last?.lowerBound ?? 0))
            seen.append(now)
        }
        #expect(seen.last == 58..<100 && window.end == nil)
    }

    @Test("read above while entries come: what is drawn stays, the new ones wait below")
    func coming() {
        var window = FeedWindow()
        window.settle(in: feed(0..<100), following: false)
        window.settle(in: feed(0..<140), following: false)
        #expect(window.range(in: feed(0..<140), following: false) == 86..<128)
        #expect(window.range(in: feed(0..<400), following: false) == 86..<128)
    }

    @Test("a page came above, or the plugin let some go: the same entries drawn")
    func pages() {
        var window = FeedWindow()
        window.settle(in: feed(100..<200), following: false)
        #expect(window.range(in: feed(40..<200), following: false) == 146..<160)
        #expect(window.range(in: feed(190..<300), following: false).upperBound == 110)
    }

    @Test("an operation that became one of a folded run is still where it was")
    func folded() {
        let tools = FeedLayout.items((0..<3).map { FeedEntry(id: "\($0)", role: .tool, text: "Read") })
        #expect(tools.count == 1 && FeedWindow.index(of: "1", in: tools) == 0)
    }
}
