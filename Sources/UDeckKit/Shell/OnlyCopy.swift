import AppKit
import UDeckCore

/// One uDeck for a home folder: a second one started — by the binary itself,
/// which macOS does not stop — shows the panel of the first and goes, before
/// it touches a plugin.
///
/// Not at once: an update starts the new uDeck as the old one goes. The old
/// one, going, answers nobody; the new one waits for its lock and runs.
@MainActor
public enum OnlyCopy {
    private static var lock: CopyLock?
    private static var leaving = false
    private static let ask = Notification.Name("place.unicorns.udeck.show")
    private static let shown = Notification.Name("place.unicorns.udeck.shown")

    /// Whether this is the one: at once with no other, else once the other is
    /// gone — and not if it answers, or is still there after `wait`.
    public static func enter(_ root: URL, wait: TimeInterval = 15) -> Bool {
        lock = CopyLock(in: root)
        guard lock == nil else { return true }
        var answered = false
        let token = DistributedNotificationCenter.default().addObserver(forName: shown, object: root.path, queue: .main) { _ in
            MainActor.assumeIsolated { answered = true }
        }
        defer { DistributedNotificationCenter.default().removeObserver(token) }
        let deadline = Date().addingTimeInterval(wait)
        while !answered, Date() < deadline {
            DistributedNotificationCenter.default().postNotificationName(ask, object: root.path, userInfo: nil, deliverImmediately: true)
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            lock = answered ? nil : CopyLock(in: root)
            if lock != nil { return true }
        }
        DeckLog.panel.notice("another uDeck runs: \(answered ? "its panel is shown" : "it does not answer", privacy: .public); this one goes")
        return false
    }

    /// The one that runs: asked by another, it shows its panel and says so.
    public static func answer(_ root: URL, show: @escaping @MainActor () -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: ask, object: root.path, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard !leaving else { return }
                DistributedNotificationCenter.default().postNotificationName(shown, object: root.path, userInfo: nil, deliverImmediately: true)
                show()
            }
        }
    }

    /// It is going: another may come after it.
    public static func leave() { leaving = true }
}
