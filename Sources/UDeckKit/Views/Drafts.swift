import AppKit
import UDeckCore

/// What is typed into cards' fields (`FieldDrafts`), kept outside the views
/// that show them: the panel's content goes when the panel collapses, and the
/// text did with it — an application switched to, the cursor leaving a held
/// panel — so the panel came back whole with its field empty.
@MainActor @Observable
public final class Drafts {
    public static let shared = Drafts()

    private var fields = FieldDrafts()
    /// Where they are kept; nil: in memory alone.
    @ObservationIgnored private var root: URL?
    @ObservationIgnored private var saving: Task<Void, Never>?
    /// One write after another, the newest last.
    private static let disk = DispatchQueue(label: "uDeck drafts", qos: .utility)

    /// Those of the last run, kept on disk from now on: written soon after the
    /// last key typed, and as uDeck quits.
    public func keep(in root: URL) {
        self.root = root
        fields = .load(in: root)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Drafts.shared.save() }
        }
    }

    subscript(key: String) -> FieldDrafts.Draft { fields[key] }

    func change(_ key: String, _ change: (inout FieldDrafts.Draft) -> Void) {
        fields.change(key, change)
        saveSoon()
    }

    func move(_ key: String, to other: String) {
        fields.move(key, to: other)
        saveSoon()
    }

    private func saveSoon() {
        guard let root else { return }
        saving?.cancel()
        saving = Task { [fields] in
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
            Self.disk.async { fields.save(in: root) }
        }
    }

    private func save() {
        guard let root, saving != nil else { return }
        saving?.cancel()
        Self.disk.sync { fields.save(in: root) }
    }
}
