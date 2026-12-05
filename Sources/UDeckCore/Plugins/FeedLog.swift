import Foundation
import UDeckPluginFormat

/// What a card's feed did that is worth keeping longer than the system's log
/// keeps it: grew much shorter at once, stood past its end, was drawn empty.
/// In `<uDeck folder>/feed.log`, one line each — when, which uDeck, and the
/// words `DeckLog.feed` says them in.
///
/// The system's log on a busy Mac keeps a day or less (the operator's, 12-05:
/// back to 01:34 of the same day), and the black feed of 12-01 was looked
/// into a day after it was seen: the numbers it would have left were gone.
/// Here they stay until the file is turned over twice.
///
/// Numbers only: how many entries, how tall, where scrolled. Never what an
/// entry says — the operator's data is not a log's.
public struct FeedLog: Sendable {
    /// One file is at most this, and is then turned over: `feed.log` becomes
    /// `feed.log.1`, replacing the one before. A feed that grows much shorter
    /// some seventy times a day, as the operator's did on 12-05, writes about
    /// 10 KiB a day: two files hold weeks of it.
    public static let maximumBytes = 256 << 10

    public let file: URL
    /// The one before it, kept when it was turned over.
    public var previous: URL { file.appendingPathExtension("1") }

    public init(root: URL) {
        file = root.appendingPathComponent("feed.log")
    }

    /// One line of the log: the moment, to the millisecond and in the Mac's
    /// time zone, which uDeck said it, and what it said.
    public static func entry(_ said: String, at time: Date, version: String, timeZone: TimeZone = .current) -> String {
        let format = ISO8601DateFormatter()
        format.timeZone = timeZone
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let line = said.split(whereSeparator: \.isNewline).joined(separator: " ")
        return "\(format.string(from: time)) \(version) \(line)\n"
    }

    /// Appends `entry`, turning the file over first when it would take it
    /// past `maximumBytes`. Not through a link put at the log's place.
    public func append(_ entry: String, maximumBytes: Int = Self.maximumBytes) throws {
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bytes = Array(entry.utf8)
        let kind = RunLog.kind(file.path)
        if let kind, kind != S_IFREG { throw RunLog.Refusal.notAFile(file.path) }
        if kind == S_IFREG, let size = RunLog.size(file.path), size > 0, size + bytes.count > maximumBytes {
            if let older = RunLog.kind(previous.path), older != S_IFREG { throw RunLog.Refusal.notAFile(previous.path) }
            guard rename(file.path, previous.path) == 0 else {
                throw RunLog.Refusal.cannotWrite(previous.path, because: RunLog.Refusal.because(errno))
            }
        }
        let descriptor = open(file.path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { throw RunLog.Refusal.cannotWrite(file.path, because: RunLog.Refusal.because(errno)) }
        defer { close(descriptor) }
        var written = 0
        while written < bytes.count {
            let count = bytes[written...].withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
            if count < 0 {
                if errno == EINTR { continue }
                throw RunLog.Refusal.cannotWrite(file.path, because: RunLog.Refusal.because(errno))
            }
            written += count
        }
    }
}

/// Writes the feed log on a queue of its own, never on the main thread: a
/// feed says what it did as it is drawn, and a disk that answers slowly must
/// not hold the panel. Nowhere until it is told the uDeck folder, at launch.
public final class FeedLogWriter: @unchecked Sendable {
    public static let shared = FeedLogWriter()

    private let queue = DispatchQueue(label: "place.unicorns.udeck.feed-log", qos: .utility)
    /// Read and written on `queue` only.
    private var log: FeedLog?

    public init() {}

    /// From now on, into `<root>/feed.log`.
    public func keep(in root: URL) {
        queue.async { self.log = FeedLog(root: root) }
    }

    /// `said` appended, later, in the order written; a log that cannot be
    /// written is let go — the system's log has it still.
    public func write(_ said: String, at time: Date = Date(), version: String = UDeckRelease.version) {
        queue.async {
            guard let log = self.log else { return }
            try? log.append(FeedLog.entry(said, at: time, version: version))
        }
    }

    /// Returns once everything written before it is on disk.
    public func drain() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { continuation.resume() }
        }
    }
}
