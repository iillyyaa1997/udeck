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
public enum FeedWindow {
    /// How many are drawn at first, and added above at a time.
    public static let step = 14
    /// How many are drawn, at most, before those above are let go again.
    public static let most = 42

    /// The index of the first item drawn: the one with the entry `start`. With
    /// none, the newest `step`; with it gone, all — the person reads up there —
    /// unless the feed keeps to its newest.
    public static func first(_ items: [FeedLayout.Item], start: String?, following: Bool) -> Int {
        let newest = max(0, items.count - step)
        guard let start else { return newest }
        return index(of: start, in: items) ?? (following ? newest : 0)
    }

    /// Where the feed is drawn from once entries came: as it was, or — keeping
    /// to its newest with more than `most` drawn — the newest `step`.
    public static func start(_ items: [FeedLayout.Item], now: String?, following: Bool) -> String? {
        let first = first(items, start: now, following: following)
        return entry(following && items.count - first > most ? max(0, items.count - step) : first, in: items)
    }

    /// Where it is drawn from once `step` more are shown above.
    public static func earlier(_ items: [FeedLayout.Item], than first: Int) -> String? {
        entry(max(0, first - step), in: items)
    }

    public static func index(of entry: String, in items: [FeedLayout.Item]) -> Int? {
        items.firstIndex { $0.entries.contains { $0.id == entry } }
    }

    private static func entry(_ index: Int, in items: [FeedLayout.Item]) -> String? {
        items.indices.contains(index) ? items[index].entries.first?.id : nil
    }
}
