import Foundation
import Testing
@testable import AgentsCore

/// Folders signed in to one Anthropic account are one account (Q255 «3»),
/// made one without losing anything.
@Suite("One account, one record")
@MainActor
struct AccountMergeTests {
    /// `~/.claude` with a session; `.claude-pers2`, a mirror sharing it, and
    /// `.claude-pers`, a folder of its own — both signed in to account A.
    func home() throws -> URL {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appendingPathComponent("agents-merge-" + UUID().uuidString)
        let main = home.appendingPathComponent(".claude")
        try manager.createDirectory(at: main.appendingPathComponent("projects/-Users-me-work"), withIntermediateDirectories: true)
        try Data("main session".utf8).write(to: main.appendingPathComponent("projects/-Users-me-work/same.jsonl"))
        try Data("shared".utf8).write(to: main.appendingPathComponent("projects/-Users-me-work/both.jsonl"))
        try Data("{}".utf8).write(to: main.appendingPathComponent("settings.json"))
        try manager.createDirectory(at: main.appendingPathComponent("plugins"), withIntermediateDirectories: true)
        try Data("the person's".utf8).write(to: main.appendingPathComponent("plugins/installed.json"))
        let signedIn = #"{"oauthAccount": {"accountUuid": "acc-A", "organizationUuid": "org-A", "emailAddress": "a@x"}}"#
        let pers2 = home.appendingPathComponent(".claude-pers2")
        try manager.createDirectory(at: pers2, withIntermediateDirectories: true)
        try Data(signedIn.utf8).write(to: pers2.appendingPathComponent(".claude.json"))
        try manager.createSymbolicLink(at: pers2.appendingPathComponent("projects"), withDestinationURL: main.appendingPathComponent("projects"))
        let pers = home.appendingPathComponent(".claude-pers")
        try manager.createDirectory(at: pers.appendingPathComponent("projects/-private-tmp"), withIntermediateDirectories: true)
        try manager.createDirectory(at: pers.appendingPathComponent("projects/-Users-me-work"), withIntermediateDirectories: true)
        try Data(signedIn.utf8).write(to: pers.appendingPathComponent(".claude.json"))
        try Data("its own".utf8).write(to: pers.appendingPathComponent("projects/-private-tmp/own.jsonl"))
        try Data("shared".utf8).write(to: pers.appendingPathComponent("projects/-Users-me-work/both.jsonl"))
        try Data("other words".utf8).write(to: pers.appendingPathComponent("projects/-Users-me-work/same.jsonl"))
        try manager.createDirectory(at: pers.appendingPathComponent("plugins"), withIntermediateDirectories: true)
        try Data("its own cache".utf8).write(to: pers.appendingPathComponent("plugins/installed.json"))
        try manager.createDirectory(at: pers.appendingPathComponent("telemetry"), withIntermediateDirectories: true)
        return home
    }

    @Test("two folders of one account are one record — the one sharing the main sessions leads")
    func discovered() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let accounts = ChatAccount.discover(home: home)
        #expect(accounts.map(\.name) == ["main", "pers2"])
        #expect(accounts[1].configDir?.lastPathComponent == ".claude-pers2")
        #expect(accounts[1].alternates.map(\.lastPathComponent) == [".claude-pers"])
        #expect(accounts[1].variants.map { $0.configDir?.lastPathComponent } == [".claude-pers2", ".claude-pers"])
    }

    @Test("made a mirror losing nothing: copied in, the same name with other words kept beside, its own kept whole")
    func adopted() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let manager = FileManager.default
        let main = home.appendingPathComponent(".claude")
        let pers = home.appendingPathComponent(".claude-pers")
        #expect(AccountMerge.needed(pers, main: main))
        let done = try AccountMerge.adopt(pers, main: main, label: "pers")
        #expect(done.copied == 2 && done.beside == 1, "own.jsonl, and same.jsonl beside; both.jsonl is there already")
        func read(_ path: String) -> String? { try? String(contentsOf: main.appendingPathComponent(path), encoding: .utf8) }
        #expect(read("projects/-private-tmp/own.jsonl") == "its own")
        #expect(read("projects/-Users-me-work/same.jsonl") == "main session", "the main one untouched")
        #expect(read("projects/-Users-me-work/same.from-pers.jsonl") == "other words")
        #expect(read("projects/-Users-me-work/both.jsonl") == "shared")
        // Its own, kept whole; a link in its place; the rest linked.
        let kept = try #require(done.keptAt)
        #expect(kept.lastPathComponent.hasPrefix("projects.before-merge-"))
        #expect(try String(contentsOf: kept.appendingPathComponent("-private-tmp/own.jsonl"), encoding: .utf8) == "its own")
        #expect(try String(contentsOf: kept.appendingPathComponent("-Users-me-work/same.jsonl"), encoding: .utf8) == "other words")
        #expect(!AccountMerge.needed(pers, main: main))
        #expect(try manager.destinationOfSymbolicLink(atPath: pers.appendingPathComponent("projects").path)
                    == main.appendingPathComponent("projects").path)
        #expect(manager.fileExists(atPath: pers.appendingPathComponent("settings.json").path), "laid out as a mirror")
        #expect(try String(contentsOf: pers.appendingPathComponent("plugins/installed.json"), encoding: .utf8) == "the person's",
                "the person's plugins, not a cache of its own")
        let keptPlugins = try #require(try manager.contentsOfDirectory(atPath: pers.path).first { $0.hasPrefix("plugins.before-merge-") })
        #expect(try String(contentsOf: pers.appendingPathComponent(keptPlugins + "/installed.json"), encoding: .utf8) == "its own cache",
                "its own kept whole")
        #expect(done.kept == ["projects", "plugins"], "telemetry: the main folder has none — left as it is")
        #expect(manager.fileExists(atPath: pers.appendingPathComponent("telemetry").path))
        #expect(try String(contentsOf: pers.appendingPathComponent(".claude.json"), encoding: .utf8).contains("acc-A"),
                "its sign-in its own")
        // Done again: nothing more.
        let again = try AccountMerge.adopt(pers, main: main, label: "pers")
        #expect(again.copied == 0 && again.keptAt == nil)
    }

    @Test("a session runs from the account's folder whose sign-in holds; the account's sign-in is its longest")
    func runsFrom() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        try AccountMerge.adopt(home.appendingPathComponent(".claude-pers"), main: home.appendingPathComponent(".claude"),
                               label: "pers")
        let app = AgentsApp(home: home) { _ in }
        let account = try #require(app.accounts.first { $0.name == "pers2" })
        let now = Date()
        let pers2 = account.variants[0], pers = account.variants[1]
        app.signIns[app.signInKey(pers2)] = SignIn(loggedIn: true, expires: now.addingTimeInterval(30 * 3600), email: "a@x")
        app.signIns[app.signInKey(pers)] = SignIn(loggedIn: true, expires: now.addingTimeInterval(29 * 86400), email: "a@x")
        #expect(app.runnable(account, now: now).configDir == pers2.configDir, "its own while it holds")
        #expect(app.signInState(account)?.wanted(now: now) == false)

        app.signIns[app.signInKey(pers2)] = SignIn(loggedIn: true, expires: now.addingTimeInterval(3600), email: "a@x")
        #expect(app.runnable(account, now: now).configDir == pers.configDir, "the other, signed in longer, sharing its sessions")
        #expect(app.runnable(pers2, now: now).configDir == pers.configDir, "asked for by a folder: the account's")
        #expect(app.signInState(account)?.wanted(now: now) == false, "no «Войти снова» while one folder holds")

        app.signIns[app.signInKey(pers)] = SignIn(loggedIn: false, expires: nil, email: nil)
        #expect(app.runnable(account, now: now).configDir == pers2.configDir)
        #expect(app.signInState(account)?.wanted(now: now) == true)
    }
}
