import OSLog
import UDeckCore

/// uDeck's logging.
///
/// The panel's behaviour depends on things that leave no trace on screen —
/// which gate stopped the gesture, why the panel closed, what a producer said.
/// Reconstructing that from a bug report is hopeless without a record, so the
/// interesting transitions are logged through the unified logging system, where
/// they cost nothing when nobody is listening and can be read afterwards with:
///
///     log stream --predicate 'subsystem == "place.unicorns.udeck"' --level debug
///
/// Nothing here logs the contents of a card. A plugin's output is the
/// operator's data, and a system-wide log is the wrong place for it.
public enum DeckLog {
    public static let subsystem = "place.unicorns.udeck"

    public static let panel = Logger(subsystem: subsystem, category: "panel")
    public static let gesture = Logger(subsystem: subsystem, category: "gesture")
    public static let plugins = Logger(subsystem: subsystem, category: "plugins")
    /// What holds a restart into an update, each time that changes — at
    /// `notice`, which the system keeps, so that it can be read after the
    /// fact with `log show --predicate 'subsystem == "place.unicorns.udeck"'`.
    public static let updates = Logger(subsystem: subsystem, category: "updates")
    /// What a card's feed showed as it came into view or became another —
    /// how many entries, how tall, where it was scrolled — and when it showed
    /// nothing with entries to show (the operator, 11-30: «ничего не
    /// прогружается… сделай так, чтобы в следующий раз смог увидеть»). At
    /// `notice`: kept, readable after the fact.
    public static let feed = Logger(subsystem: subsystem, category: "feed")

    /// Said of a feed in the log and kept in uDeck's own feed log on disk
    /// (`FeedLog`), which outlives the system's: what a feed did that matters
    /// once a black feed is seen again — grew much shorter, stood past its
    /// end, was drawn empty — and not each feed that appears (the operator,
    /// 12-05: «1» — the system's log on his Mac kept less than a day).
    public static func feedKept(_ said: String, error: Bool = false) {
        if error {
            feed.error("\(said, privacy: .public)")
        } else {
            feed.notice("\(said, privacy: .public)")
        }
        FeedLogWriter.shared.write(said)
    }
}
