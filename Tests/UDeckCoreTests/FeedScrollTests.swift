import Foundation
import Testing
@testable import UDeckCore

@Suite("Feed scroll")
struct FeedScrollTests {
    @Test("past the end is more than 40 pt below what it holds, a short feed's end being its top")
    func pastTheEnd() {
        // 1000 pt in 300: its end is at 700.
        #expect(!FeedScroll.isPastTheEnd(offset: 700, contentHeight: 1000, visibleHeight: 300))
        #expect(!FeedScroll.isPastTheEnd(offset: 740, contentHeight: 1000, visibleHeight: 300))
        #expect(FeedScroll.isPastTheEnd(offset: 741, contentHeight: 1000, visibleHeight: 300))
        // 300 entries' offset over 60 of them: the black stretch.
        #expect(FeedScroll.isPastTheEnd(offset: 14_000, contentHeight: 3_000, visibleHeight: 500))
        // Shorter than it shows: from the top.
        #expect(!FeedScroll.isPastTheEnd(offset: 0, contentHeight: 120, visibleHeight: 500))
        #expect(FeedScroll.isPastTheEnd(offset: 41, contentHeight: 120, visibleHeight: 500))
    }

    @Test("much shorter at once is more than a screenful, and more than 120 pt in a small one")
    func muchShorter() {
        #expect(!FeedScroll.grewMuchShorter(from: 10_000, to: 9_600, visibleHeight: 500))
        #expect(FeedScroll.grewMuchShorter(from: 10_000, to: 9_499, visibleHeight: 500))
        #expect(!FeedScroll.grewMuchShorter(from: 1_000, to: 900, visibleHeight: 60))
        #expect(FeedScroll.grewMuchShorter(from: 1_000, to: 879, visibleHeight: 60))
        #expect(!FeedScroll.grewMuchShorter(from: 1_000, to: 2_000, visibleHeight: 500))
    }

    @Test("the log's words: entries, height, offset in the room shown, following — as ac7bf9c says them")
    func measures() {
        #expect(FeedScroll.measures(entries: 60, contentHeight: 3_012.7, offset: 14_000.2, visibleHeight: 512.9, following: true)
                == "60 entries, 3012 pt tall, scrolled 14000 in 512, following true")
        #expect(FeedScroll.measures(entries: 0, contentHeight: .nan, offset: .infinity, visibleHeight: 0, following: false)
                == "0 entries, 0 pt tall, scrolled 0 in 0, following false")
    }
}
