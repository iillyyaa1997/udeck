import Foundation

/// The chats waiting for an account to have room, by session (`claude:<id>`):
/// waiting again once this plugin started again — an install restarts it —
/// instead of standing until somebody writes in them (12-04: four did, one
/// of them for a day). `~/.udeck/agents/paused.json`, written whole and
/// atomically when it changes; one older than eight days is dropped, past
/// any week's reset.
public struct PausedStore: Sendable, Equatable, Codable {
    public struct Entry: Sendable, Equatable, Codable {
        /// The account it stopped at, by name, and when that one resets.
        public var account: String
        public var until: Date
        /// What the turn stopped at, sent again where it goes on: its text and
        /// what the CLI was told, without pictures. None for a turn the CLI
        /// began itself.
        public var stopped: String?
        public var told: String?
        public var at: Date

        public init(account: String, until: Date, stopped: String?, told: String?, at: Date) {
            self.account = account
            self.until = until
            self.stopped = stopped
            self.told = told
            self.at = at
        }
    }

    public var entries: [String: Entry] = [:]
    static let kept: TimeInterval = 8 * 86_400

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    public static func file(home: URL) -> URL {
        home.appendingPathComponent(".udeck/agents/paused.json")
    }

    public static func load(home: URL, now: Date = Date()) -> PausedStore {
        guard let data = try? Data(contentsOf: file(home: home)) else { return PausedStore() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        var store = (try? decoder.decode(PausedStore.self, from: data)) ?? PausedStore()
        store.entries = store.entries.filter { now.timeIntervalSince($0.value.at) < Self.kept }
        return store
    }

    public func save(home: URL) {
        let file = Self.file(home: home)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// `entry` as the session's pause now: none removes it.
    public mutating func set(_ key: String, _ entry: Entry?, now: Date = Date()) {
        entries[key] = entry
        entries = entries.filter { now.timeIntervalSince($0.value.at) < Self.kept }
    }
}
