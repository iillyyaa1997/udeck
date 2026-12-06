import Foundation
import UDeckAgents

/// What a new chat starts with (Q287 «1», 12-06: «я хочу чтобы дефолт можно
/// было менять на любую модель, или любой эффорт»): a model — `provider:value`,
/// any of Claude's or Codex's — and an effort, any level, «max» too, which
/// Claude Code will not keep in its own settings. Nil: as the CLI would have
/// it. Chosen in the chat's panel under the field, under «Новые чаты»; kept in
/// `~/.udeck/agents/new-chats.json`.
struct NewChatDefaults: Codable, Equatable, Sendable {
    var model: String?
    var effort: String?

    static func file(home: URL) -> URL {
        home.appendingPathComponent(".udeck/agents/new-chats.json")
    }

    static func load(home: URL) -> NewChatDefaults {
        guard let data = try? Data(contentsOf: file(home: home)),
              let read = try? JSONDecoder().decode(NewChatDefaults.self, from: data) else { return NewChatDefaults() }
        return read
    }

    func save(home: URL) {
        let file = Self.file(home: home)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: file, options: .atomic) }
    }

    /// The provider whose model new chats start with, when one was chosen.
    var provider: Provider? {
        model.flatMap { Provider(rawValue: String($0.split(separator: ":", maxSplits: 1).first ?? "")) }
    }

    /// The model a new chat of `provider` starts with: the one chosen when it
    /// is that provider's, else none — the provider's own default.
    func model(for provider: Provider) -> String? {
        guard let model, self.provider == provider else { return nil }
        let parts = model.split(separator: ":", maxSplits: 1)
        return parts.count == 2 ? String(parts[1]) : nil
    }

    /// Every level an effort can be, from the least: a level not offered is
    /// brought down to the highest that is.
    static let levels = ["none", "minimal", "low", "medium", "high", "xhigh", "max", "ultra"]

    /// The level a model offering `offered` starts at, for `wanted`: itself
    /// when offered; else the highest offered below it, or the lowest offered
    /// when none is below; with nothing known of the model, itself when it is
    /// Claude's — its CLI says what it does not take and goes on with its
    /// default — and none for Codex, whose server would fail the turn.
    static func level(_ wanted: String?, offered: [String], provider: Provider) -> String? {
        guard let wanted else { return nil }
        guard !offered.isEmpty else { return provider == .claude ? wanted : nil }
        if offered.contains(wanted) { return wanted }
        let rank = { (level: String) in levels.firstIndex(of: level) ?? -1 }
        let below = offered.filter { rank($0) >= 0 && rank($0) < rank(wanted) }
        return below.max { rank($0) < rank($1) } ?? offered.min { rank($0) < rank($1) }
    }
}
