import Foundation
import UDeckPluginFormat

/// What is typed into cards' fields and not sent, with the files going with
/// it: kept in `~/.udeck/drafts.json`, readable to its owner alone, so that a
/// restart of uDeck — every update is one — loses none of it (the operator,
/// 12-03: «У каждого чата своя память того что я печатал в чате»).
public struct FieldDrafts: Equatable, Sendable {
    public struct Draft: Codable, Equatable, Sendable {
        public var text = ""
        public var files: [URL] = []
        /// The fill the field had last (`InputRow.fill`), by its id: not put
        /// there again.
        public var filled: String?
        var at = Date.distantPast

        public init(text: String = "", files: [URL] = [], filled: String? = nil) {
            self.text = text
            self.files = files
            self.filled = filled
        }

        public var isEmpty: Bool { text.isEmpty && files.isEmpty && filled == nil }
    }

    /// One not touched for this long is dropped.
    static let kept: TimeInterval = 30 * 86_400

    private var drafts: [String: Draft] = [:]

    public init() {}

    /// Whose the text of `input` is: its own (`InputRow.draft`), wherever the
    /// card is shown — or the field's, in the card's window.
    public static func key(_ input: InputRow, plugin: String, window: String) -> String {
        if let draft = input.draft { return plugin + "/" + input.id + "/" + draft }
        return window + "/" + plugin + "/" + input.id
    }

    public subscript(key: String) -> Draft { drafts[key] ?? Draft() }

    public mutating func change(_ key: String, now: Date = Date(), _ change: (inout Draft) -> Void) {
        var draft = self[key]
        change(&draft)
        draft.at = now
        drafts[key] = draft.isEmpty ? nil : draft
    }

    /// The text of a field that had none of its own until now — its plugin was
    /// updated — is the one's it is shown for.
    public mutating func move(_ key: String, to other: String) {
        guard key != other, let draft = drafts.removeValue(forKey: key), drafts[other] == nil else { return }
        drafts[other] = draft
    }

    // MARK: - On disk

    public static func file(in root: URL) -> URL { root.appendingPathComponent("drafts.json") }

    /// As they were left: without those too old, and without files gone since.
    public static func load(in root: URL, now: Date = Date()) -> FieldDrafts {
        var read = FieldDrafts()
        guard let data = try? Data(contentsOf: file(in: root)),
              let drafts = try? JSONDecoder().decode([String: Draft].self, from: data) else { return read }
        for (key, var draft) in drafts where now.timeIntervalSince(draft.at) < kept {
            draft.files = draft.files.filter { FileManager.default.fileExists(atPath: $0.path) }
            if !draft.isEmpty { read.drafts[key] = draft }
        }
        return read
    }

    /// Written beside and put in place whole, and never readable to others.
    public func save(in root: URL) {
        let manager = FileManager.default
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        let new = root.appendingPathComponent(".drafts.json.new")
        try? manager.createDirectory(at: root, withIntermediateDirectories: true)
        try? manager.removeItem(at: new)
        guard manager.createFile(atPath: new.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        if rename(new.path, Self.file(in: root).path) != 0 { try? manager.removeItem(at: new) }
    }
}
