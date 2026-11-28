import Foundation

/// The settings of the session's panel pinned beside it under the field, as
/// pickers of their own (the operator, 11-28: one «session» button, its
/// panel, and a pin for what is changed often): `account`, `model`, `effort`.
/// Kept in `~/.udeck/agents/pins.json`.
struct PanelPins: Equatable {
    private(set) var pinned: [String] = []

    static let known = ["account", "model", "effort"]

    static func file(home: URL) -> URL {
        home.appendingPathComponent(".udeck/agents/pins.json")
    }

    static func load(home: URL) -> PanelPins {
        guard let data = try? Data(contentsOf: file(home: home)),
              let list = try? JSONDecoder().decode([String].self, from: data) else { return PanelPins() }
        return PanelPins(pinned: list.filter(known.contains))
    }

    func contains(_ id: String) -> Bool { pinned.contains(id) }

    /// Pinned, or no longer; in the order of `known`, and on disk.
    mutating func toggle(_ id: String, home: URL) {
        guard Self.known.contains(id) else { return }
        let set = contains(id) ? Set(pinned).subtracting([id]) : Set(pinned).union([id])
        pinned = Self.known.filter(set.contains)
        let file = Self.file(home: home)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        if let data = try? JSONEncoder().encode(pinned) { try? data.write(to: file, options: .atomic) }
    }
}
