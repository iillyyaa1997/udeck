import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// Agents renews the accounts' sign-ins (Q254 «1»): it asks each one when its
/// sign-in ends, says so in the card a day before with «Войти снова», sends a
/// notification an hour before, and signs in again under the account.
@Suite("Sign-ins", .serialized)
@MainActor
struct AgentsSignInTests {
    final class Said {
        var lines: [String] = []
        var cards: [JSONValue] { lines.compactMap { JSONValue.line(Substring($0))?["card"] } }
        var notices: [JSONValue] { lines.compactMap { JSONValue.line(Substring($0))?["notify"] } }
    }

    @Test("the status as claude 2.1.332 prints it: signed in, until when, as whom; wanted from a day before")
    func reads() throws {
        let status = """
            {
              "loggedIn": true,
              "authMethod": "claude.ai",
              "loginExpiresAt": "2026-12-02T17:54:00.718Z",
              "email": "me@icloud.com"
            }
            """
        let signIn = try #require(SignIn.read(status))
        #expect(signIn.loggedIn && signIn.email == "me@icloud.com")
        let end = try #require(signIn.expires)
        #expect(abs(end.timeIntervalSince1970 - 1796234040.718) < 0.01)
        #expect(!signIn.wanted(now: end.addingTimeInterval(-25 * 3600)))
        #expect(signIn.wanted(now: end.addingTimeInterval(-23 * 3600)))
        #expect(SignIn(loggedIn: false, expires: nil, email: nil).wanted())
        #expect(!SignIn(loggedIn: true, expires: nil, email: nil).wanted(), "no end said: nothing to renew")
        #expect(SignIn.read("not json") == nil)
    }

    @Test("an account is a folder signed in at least once — a .claude.json alone is not one")
    func discovered() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-discover-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        for (name, json) in [("pers", #"{"firstStartTime": "2026-11-27"}"#), ("pers2", #"{"oauthAccount": {"emailAddress": "x"}}"#)] {
            let folder = home.appendingPathComponent(".claude-" + name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(json.utf8).write(to: folder.appendingPathComponent(".claude.json"))
        }
        #expect(ChatAccount.discover(home: home).map(\.name) == ["main", "pers2"])
    }

    @Test("its words: today or tomorrow at its time, minutes in its last hour, ended")
    func words() {
        let app = AgentsApp(home: FileManager.default.temporaryDirectory) { _ in }
        let now = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        func said(_ seconds: TimeInterval, loggedIn: Bool = true) -> String {
            AgentsCard.signInWords(SignIn(loggedIn: loggedIn, expires: now.addingTimeInterval(seconds), email: nil),
                                   name: "pers2", app, now: now)
        }
        #expect(said(2 * 3600).hasPrefix("The sign-in of «pers2» ends today at "))
        #expect(said(20 * 3600).hasPrefix("The sign-in of «pers2» ends tomorrow at "))
        #expect(said(40 * 60) == "The sign-in of «pers2» ends in 40 min")
        #expect(said(-60) == "The sign-in of «pers2» has ended")
        #expect(said(3600 * 5, loggedIn: false) == "The sign-in of «pers2» has ended")
    }

    @Test("a sign-in ending within the hour: in the card with «Войти снова», a notification once; pressed, signed in again as itself")
    func renews() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-signin-" + UUID().uuidString)
        let second = home.appendingPathComponent(".claude-second", isDirectory: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        try Data(#"{"oauthAccount": {}}"#.utf8).write(to: second.appendingPathComponent(".claude.json"))
        try Data().write(to: second.appendingPathComponent("fake-claude-log"))
        let soon = ISO8601DateFormatter().string(from: Date().addingTimeInterval(40 * 60))
        try Data(#"{"loginExpiresAt": "\#(soon)", "email": "second@example.com"}"#.utf8)
            .write(to: second.appendingPathComponent("fake-auth.json"))
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        #expect(app.accounts.map(\.name).contains("second"))

        await app.refreshSignIns()
        let account = try #require(app.accounts.first { $0.name == "second" })
        #expect(app.signInState(account)?.wanted() == true)
        app.render()
        func bar() -> JSONValue? {
            said.cards.last?["rows"]?.array?.compactMap { $0["bar"] }.first { $0["id"]?.string == "signin-second" }
        }
        let shown = try #require(bar(), "the card says it")
        #expect(shown["items"]?[0]?["badge"]?["text"]?.string?.hasPrefix("Вход «second» кончается через ") == true)
        #expect(shown["items"]?.array?.contains { $0["button"]?["id"]?.string == "signin:second" } == true)
        let notices = said.notices.filter { $0["id"]?.string == AgentsApp.signInNotice("second").uuidString }
        #expect(notices.count == 1, "a notification an hour before")
        #expect(notices.first?["actions"]?[0]?["id"]?.string == "signin:second")
        await app.refreshSignIns()
        #expect(said.notices.filter { $0["id"]?.string == AgentsApp.signInNotice("second").uuidString }.count == 1,
                "once for each end")

        // Pressed: claude auth login under the account, its address on the page.
        await app.handle(#"{"event":"press","id":"signin:second"}"#)
        try await until("signed in again", timeout: .seconds(20)) { app.signingIn == nil && app.signInState(account)?.wanted() == false }
        let log = try String(contentsOf: second.appendingPathComponent("fake-claude-log"), encoding: .utf8)
        #expect(log.contains(#"["--setting-sources", "project", "auth", "login", "--email", "second@example.com"]"#),
                "without the person's hooks, its address on the page")
        app.render()
        #expect(bar() == nil, "renewed: nothing to say")
        #expect(said.lines.contains { JSONValue.line(Substring($0))?["unnotify"]?["id"]?.string == AgentsApp.signInNotice("second").uuidString })
    }

    @Test("a login that fails says so beside «Войти снова»")
    func fails() async throws {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-signin-" + UUID().uuidString)
        let second = home.appendingPathComponent(".claude-second", isDirectory: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        try Data(#"{"oauthAccount": {}}"#.utf8).write(to: second.appendingPathComponent(".claude.json"))
        try Data(#"{"loggedIn": false}"#.utf8).write(to: second.appendingPathComponent("fake-auth.json"))
        try Data().write(to: second.appendingPathComponent("fake-login-fails"))
        defer { try? FileManager.default.removeItem(at: home) }
        let said = Said()
        let app = AgentsApp(home: home) { said.lines.append($0) }
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        await app.refreshSignIns()
        await app.handle(#"{"event":"press","id":"signin:second"}"#)
        try await until("it failed", timeout: .seconds(20)) { app.signingIn?.running == false }
        app.render()
        let bar = said.cards.last?["rows"]?.array?.compactMap { $0["bar"] }.first { $0["id"]?.string == "signin-second" }
        let text = bar?["items"]?[0]?["badge"]?["text"]?.string ?? ""
        #expect(text.hasPrefix("Вход «second» кончился · не вышло: Login failed"), "\(text)")
        #expect(bar?["items"]?.array?.contains { $0["button"]?["id"]?.string == "signin:second" } == true, "tried again from there")
    }
}
