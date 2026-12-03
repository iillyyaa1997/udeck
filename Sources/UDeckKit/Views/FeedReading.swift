/// The conversations on the screen that are read above their newest words: a
/// restart into an update would lose the place in them (`PanelUse`).
@MainActor
final class FeedReading {
    static let shared = FeedReading()
    private var feeds: Set<ObjectIdentifier> = []

    var isAbove: Bool { !feeds.isEmpty }

    func reads(_ feed: AnyObject, above: Bool) {
        if above { feeds.insert(ObjectIdentifier(feed)) } else { feeds.remove(ObjectIdentifier(feed)) }
    }
}
