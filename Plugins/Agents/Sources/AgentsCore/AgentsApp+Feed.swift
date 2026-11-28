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
extension AgentsApp {
    /// At most this many entries go: uDeck's own limit for a feed.
    static let feedMost = 300
    /// The earlier entries a scroll to the top brings.
    static let feedPage = 60

    /// The newest entries sent while the person follows them.
    func feedKeep() -> Int { size.rows <= 4 ? 30 : 60 }

    /// The index of the first entry of `session`'s feed sent here: the
    /// newest `feedKeep()`, or where the person's reading started.
    func feedStart(_ session: Conversation, count: Int) -> Int {
        let newest = max(0, count - feedKeep())
        guard let from = places[here]?.feedFrom, from.session == session.id else { return newest }
        return min(max(from.start, max(0, count - Self.feedMost)), newest)
    }

    /// How many earlier entries a scroll to the top can still bring.
    func feedBefore(_ start: Int, count: Int) -> Int {
        max(0, start - max(0, count - Self.feedMost))
    }

    /// The person scrolled the feed shown here (uDeck 0.9.37): `at` the
    /// `top`, the `middle` or the `bottom`, `first` the first entry drawn.
    func feedScrolled(at: String, first: String?) {
        guard let session = selected else { return }
        switch at {
        case "bottom":
            guard places[here]?.feedFrom != nil else { return }
            places[here]?.feedFrom = nil
        case "middle", "top":
            let feed = session.feed
            var start = first.flatMap { id in feed.firstIndex { $0.item.id == id } }
                ?? feedStart(session, count: feed.count)
            if at == "top" { start = max(max(0, feed.count - Self.feedMost), start - Self.feedPage) }
            places[here, default: Place()].feedFrom = (session.id, start)
        default:
            return
        }
        render()
    }
}
