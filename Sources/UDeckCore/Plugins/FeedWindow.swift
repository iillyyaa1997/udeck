import UDeckPluginFormat

/// Which of a feed's items are drawn: the newest ones, and more above as the
/// person scrolls up to them.
///
/// The list is an ordinary one. A lazy one, scrolled to its end as it grew,
/// took its rows in and out in one update after another without end (SwiftUI's
/// `LazyLayoutCacheItem.AllItemsPhaseMutation`, in a sample of lab 47057844016):
/// uDeck hung, on 12-03 on macOS 26 in 22 of 26 chats of three messages. What
/// was tried on the lazy one hung in anything from 0 of 35 to 93 of 107; this,
/// in 0 of 104. An ordinary list costs by how much it draws — hence the window.
public struct FeedWindow: Equatable, Sendable {
    /// How many are drawn at first, and added at an end at a time.
    public static let step = 14
    /// How many are drawn at most: past that, those at the other end are let go.
    public static let most = 42

    /// The first and the last entry drawn; none: the newest `step`, to the newest.
    public private(set) var start: String?
    public private(set) var end: String?

    public init() {}

    /// The items drawn. The first one gone while the person reads, as far above
    /// the last as may be drawn.
    public func range(in items: [FeedLayout.Item], following: Bool) -> Range<Int> {
        let upper = following ? items.count : end.flatMap { Self.index(of: $0, in: items) }.map { $0 + 1 } ?? items.count
        let newest = max(0, upper - Self.step)
        guard let start else { return newest ..< upper }
        return min(Self.index(of: start, in: items) ?? (following ? newest : max(0, upper - Self.most)), upper) ..< upper
    }

    /// As entries came: where it was. Keeping to the newest with more than
    /// `most` drawn, the newest `step`; read above, no more than `most`.
    public mutating func settle(in items: [FeedLayout.Item], following: Bool) {
        let drawn = range(in: items, following: following)
        if following {
            set(drawn.count > Self.most ? max(0, items.count - Self.step) ..< items.count : drawn, in: items)
        } else {
            set(drawn.lowerBound ..< min(drawn.upperBound, drawn.lowerBound + Self.most), in: items)
        }
    }

    /// `step` more above; false when there are none.
    public mutating func earlier(in items: [FeedLayout.Item], following: Bool) -> Bool {
        let drawn = range(in: items, following: following)
        guard drawn.lowerBound > 0 else { return false }
        let lower = max(0, drawn.lowerBound - Self.step)
        set(lower ..< (following ? drawn.upperBound : min(drawn.upperBound, lower + Self.most)), in: items)
        return true
    }

    /// `step` more below; false when there are none.
    public mutating func later(in items: [FeedLayout.Item]) -> Bool {
        let drawn = range(in: items, following: false)
        guard drawn.upperBound < items.count else { return false }
        let upper = min(items.count, drawn.upperBound + Self.step)
        set(max(drawn.lowerBound, upper - Self.most) ..< upper, in: items)
        return true
    }

    private mutating func set(_ range: Range<Int>, in items: [FeedLayout.Item]) {
        start = range.isEmpty ? nil : items[range.lowerBound].entries.first?.id
        end = range.isEmpty || range.upperBound == items.count ? nil : items[range.upperBound - 1].entries.last?.id
    }

    public static func index(of entry: String, in items: [FeedLayout.Item]) -> Int? {
        items.firstIndex { $0.entries.contains { $0.id == entry } }
    }
}
