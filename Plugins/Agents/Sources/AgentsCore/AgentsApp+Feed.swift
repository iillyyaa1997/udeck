import Foundation

/// What of a session's feed goes to uDeck (11-28). The card is sent whole on
/// every change, five times a second while words stream in, so normally only
/// the newest entries go. The operator: «хочется чтобы чат подгружался, но
/// при этом лишнее выгружалось для экономии», and «когда агент работает, а я
/// что-то читаю выше, то чат сдвигается постоянно». So, with uDeck 0.9.37's
/// `feed` event: scrolled away from the newest, the entries sent start where
/// they started then — new ones are added after, none dropped above what is
/// read; scrolled to the top, a page of earlier ones comes; back at the
/// newest, only the newest go again.
///
/// Up to the chat's beginning (12-03): past what is in memory, pages are read
/// from its transcript. No more than `feedMost` go at once, so a uDeck that can
/// be told that newer ones are held back (`feedWindows`) is sent those around
/// what is read; an older one, the newest `feedMost` and no further, as before.
extension AgentsApp {
    /// At most this many entries go: uDeck's own limit for a feed.
    static let feedMost = 300
    /// The earlier — or later — entries a scroll to an end brings.
    static let feedPage = 60

    /// The newest entries sent while the person follows them.
    func feedKeep() -> Int { size.rows <= 4 ? 30 : 60 }

    /// The entries of `session`'s feed sent here, of `count`: the newest
    /// `feedKeep()`, or those around what the person reads.
    func feedRange(_ session: Conversation, count: Int) -> Range<Int> {
        let newest = max(0, count - feedKeep())
        guard let place = places[here], let from = place.feedFrom, from.session == session.id else { return newest ..< count }
        guard place.feedWindows else { return min(max(from.start, max(0, count - Self.feedMost)), newest) ..< count }
        let start = min(max(0, from.start), newest)
        return start ..< max(start, min(from.end ?? count, count, start + Self.feedMost))
    }

    /// How many earlier entries a scroll to the top can still bring.
    func feedBefore(_ start: Int, count: Int) -> Int {
        places[here]?.feedWindows == true ? start : max(0, start - max(0, count - Self.feedMost))
    }

    /// Whether a chat has more than its feed in memory, for a uDeck that can be
    /// shown it.
    func feedHasMore(_ session: Conversation) -> Bool {
        session.earlierNext != nil
    }

    /// The person scrolled the feed shown here (uDeck 0.9.37): `at` the
    /// `top`, the `middle` or the `bottom`, `first` the first entry sent it and
    /// `last` the last — none from a uDeck that draws no such window, and from
    /// any when the newest are asked for.
    func feedScrolled(at: String, first: String?, last: String? = nil) {
        guard let session = selected else { return }
        if last != nil { places[here, default: Place()].feedWindows = true }
        let feed = session.feed
        let sent = feedRange(session, count: feed.count)
        func index(_ id: String?, _ fallback: Int) -> Int { id.flatMap { id in feed.firstIndex { $0.item.id == id } } ?? fallback }
        func read(_ range: Range<Int>) {
            places[here, default: Place()].feedFrom = (session.id, range.lowerBound, range.upperBound < feed.count ? range.upperBound : nil)
        }
        switch at {
        case "bottom":
            let end = index(last, feed.count - 1) + 1
            if last != nil, end < feed.count {
                // The end of what was sent, not the newest: what comes after it.
                let next = min(feed.count, end + Self.feedPage)
                read(max(sent.lowerBound, next - Self.feedMost) ..< next)
            } else {
                guard places[here]?.feedFrom != nil else { return }
                places[here]?.feedFrom = nil
                letEarlierGo(session)
            }
        case "middle":
            read(index(first, sent.lowerBound) ..< sent.upperBound)
        case "top":
            let start = index(first, sent.lowerBound)
            guard places[here]?.feedWindows == true else {
                places[here, default: Place()].feedFrom = (session.id, max(max(0, feed.count - Self.feedMost), start - Self.feedPage), nil)
                break
            }
            if start == 0, session.earlierNext != nil {
                readEarlier(session)
                return
            }
            let from = max(0, start - Self.feedPage)
            read(from ..< min(sent.upperBound, from + Self.feedMost))
        default:
            return
        }
        render()
    }

    /// A page of what came before `session`'s feed in memory, read from its
    /// transcript off the main thread and put above what is read here.
    private func readEarlier(_ session: Conversation) {
        guard let next = session.earlierNext, !session.earlier.loading else { return }
        session.earlier.loading = true
        let here = here
        Task {
            let items: [FeedItem]
            let further: EarlierSource?
            switch next {
            case .file(let file, let end):
                let page = await Task.detached(priority: .userInitiated) {
                    SessionHistory.page(of: file, before: end)
                }.value
                items = page.items.map(\.over)
                further = page.start > 0 && page.start < end ? .file(file, before: page.start) : nil
            case .turns(let cursor):
                guard case .codex(let codex) = session.first else { return }
                (items, further) = await codex.earlierTurns(after: cursor)
            }
            session.earlier.loading = false
            // Back at the newest while it was read: let go again.
            guard let from = places[here]?.feedFrom, from.session == session.id else { return letEarlierGo(session) }
            session.earlier.begun = true
            session.earlier.items = items + session.earlier.items
            session.earlier.next = further
            for (place, shown) in places {
                guard let from = shown.feedFrom, from.session == session.id else { continue }
                places[place]?.feedFrom = (from.session, from.start + items.count, from.end.map { $0 + items.count })
            }
            let start = max(0, items.count - Self.feedPage)
            let end = min(session.feed.count, (places[here]?.feedFrom?.end ?? session.feed.count), start + Self.feedMost)
            places[here]?.feedFrom = (session.id, start, end < session.feed.count ? end : nil)
            render()
        }
    }

    /// What was read of `session` from before its feed in memory, let go once
    /// nobody reads above its newest entries.
    private func letEarlierGo(_ session: Conversation) {
        guard session.earlier.begun, !places.values.contains(where: { $0.feedFrom?.session == session.id }) else { return }
        session.earlier = EarlierFeed()
    }
}
