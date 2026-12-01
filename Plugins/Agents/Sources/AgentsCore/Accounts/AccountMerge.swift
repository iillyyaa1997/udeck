import Foundation

/// A folder signed in to an account another folder already is, made a mirror
/// of the main one, losing nothing (Q255 «3»: «так как это его обязанность»,
/// «нельзя ничего потерять»): its own sessions copied into the main folder's —
/// one of the same name and other content kept beside it under a name of its
/// own — its `projects` kept whole, renamed, with a link to the main folder's
/// in its place; the rest as `AccountMirror` lays a mirror out, which leaves
/// every real file and folder where it is.
public enum AccountMerge {
    public struct Done: Equatable, Sendable {
        /// Files copied into the main folder's sessions.
        public var copied: Int
        /// Of them, kept beside a file of the same name and other content.
        public var beside: Int
        /// Where the folder's own `projects` was kept, renamed.
        public var keptAt: URL?
        /// Every entry of its own kept whole, renamed, a link in its place:
        /// its `projects`, its plugins, its caches (12-01: a folder that kept
        /// its own `plugins` would run sessions without the person's).
        public var kept: [String] = []
    }

    /// Whether `folder` needs it: its sessions are not the main folder's.
    public static func needed(_ folder: URL, main: URL) -> Bool {
        !ChatAccount.shares(folder, main.appendingPathComponent("projects", isDirectory: true))
    }

    @discardableResult
    public static func adopt(_ folder: URL, main: URL, label: String, now: Date = Date()) throws -> Done {
        let manager = FileManager.default
        let projects = folder.appendingPathComponent("projects", isDirectory: true)
        let mainProjects = main.appendingPathComponent("projects", isDirectory: true)
        var done = Done(copied: 0, beside: 0, keptAt: nil)
        let stamp = ISO8601DateFormatter.string(from: now, timeZone: .current,
                                                formatOptions: [.withYear, .withMonth, .withDay, .withTime])
            .replacingOccurrences(of: ":", with: "")
        let type = (try? manager.attributesOfItem(atPath: projects.path))?[.type] as? FileAttributeType
        if type == .typeDirectory {
            try manager.createDirectory(at: mainProjects, withIntermediateDirectories: true)
            let root = projects.resolvingSymlinksInPath().path
            for file in try files(under: projects) where file.path.hasPrefix(root + "/") {
                let relative = String(file.path.dropFirst(root.count + 1))
                var target = mainProjects.appendingPathComponent(relative)
                try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if manager.fileExists(atPath: target.path) {
                    // Already there, the same: nothing to copy.
                    if manager.contentsEqual(atPath: file.path, andPath: target.path) { continue }
                    target = beside(target, label: label)
                    done.beside += 1
                }
                try manager.copyItem(at: file, to: target)
                done.copied += 1
            }
            let kept = folder.appendingPathComponent("projects.before-merge-" + stamp, isDirectory: true)
            try manager.moveItem(at: projects, to: kept)
            try manager.createSymbolicLink(at: projects, withDestinationURL: mainProjects)
            done.keptAt = kept
            done.kept.append("projects")
        }
        // Every other real entry the main folder has too — not its sign-in —
        // kept whole under a name of its own, a link in its place: laid out
        // as the operator's mirror is, nothing of it gone.
        let entries = (try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in entries.sorted() where !AccountMirror.ownEntries.contains(name) && !name.contains(".before-merge-") {
            let entry = folder.appendingPathComponent(name)
            let kind = (try? manager.attributesOfItem(atPath: entry.path))?[.type] as? FileAttributeType
            guard kind != .typeSymbolicLink, manager.fileExists(atPath: main.appendingPathComponent(name).path) else { continue }
            try manager.moveItem(at: entry, to: folder.appendingPathComponent(name + ".before-merge-" + stamp))
            try manager.createSymbolicLink(at: entry, withDestinationURL: main.appendingPathComponent(name))
            done.kept.append(name)
        }
        try AccountMirror.reconcile(main: main, mirror: folder)
        return done
    }

    /// Every regular file under `folder`, by path.
    static func files(under folder: URL) throws -> [URL] {
        let manager = FileManager.default
        guard let walk = manager.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        var found: [URL] = []
        for case let file as URL in walk where (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            found.append(file.resolvingSymlinksInPath())
        }
        return found.sorted { $0.path < $1.path }
    }

    /// «<name>.from-<label>.<ext>», then «… 2», «… 3» while taken.
    static func beside(_ target: URL, label: String) -> URL {
        let manager = FileManager.default
        let ext = target.pathExtension
        let base = target.deletingPathExtension().lastPathComponent + ".from-" + label
        var number = 1
        while true {
            let name = (number == 1 ? base : base + " \(number)") + (ext.isEmpty ? "" : "." + ext)
            let candidate = target.deletingLastPathComponent().appendingPathComponent(name)
            if !manager.fileExists(atPath: candidate.path) { return candidate }
            number += 1
        }
    }
}
