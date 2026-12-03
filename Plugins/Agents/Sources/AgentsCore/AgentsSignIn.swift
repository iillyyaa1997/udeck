import Foundation
import UDeckAgents

/// An account's sign-in, as `claude auth status --json` says it (Q254 «1»):
/// whether it is signed in, until when, and the address it is signed in as.
public struct SignIn: Equatable, Sendable {
    public var loggedIn: Bool
    public var expires: Date?
    public var email: String?

    /// Read from the status's JSON; nil for anything else.
    public static func read(_ text: String) -> SignIn? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"),
              let object = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [String: Any]
        else { return nil }
        let when = (object["loginExpiresAt"] as? String).flatMap(Self.date)
        return SignIn(loggedIn: object["loggedIn"] as? Bool ?? false, expires: when, email: object["email"] as? String)
    }

    static func date(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    /// Shown in the card from a day before it ends.
    public static let warnAhead: TimeInterval = 24 * 3600
    /// A notification an hour before.
    public static let notifyAhead: TimeInterval = 3600

    /// Whether it wants signing in again now: ended, or within a day of it.
    public func wanted(now: Date = Date()) -> Bool {
        guard loggedIn else { return true }
        guard let expires else { return false }
        return expires.timeIntervalSince(now) < Self.warnAhead
    }
}

/// A sign-in under way: the account, and what went wrong with the last one.
struct SigningIn: Equatable {
    var account: String
    var running: Bool
    var failed: String?
}

extension AgentsApp {
    /// The status of an account's sign-in, without the person's settings.
    static let authStatus = ["--setting-sources", "project", "auth", "status", "--json"]

    /// Asks every account for its sign-in: now, and every hour (Q254).
    public func watchSignIns() {
        guard signInLoop == nil else { return }
        signInLoop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshSignIns()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    func refreshSignIns(now: Date = Date()) async {
        for account in accounts {
            guard signingIn?.account != account.name || signingIn?.running != true else { continue }
            // Each folder of the account: one signed in longer carries it (Q255).
            for variant in account.variants {
                guard let status = await runClaude(Self.authStatus, under: variant, seconds: 30),
                      let read = SignIn.read(status.output) else { continue }
                let key = signInKey(variant)
                if signIns[key] != read {
                    log.say("sign-in \(account.name) (\(variant.folder(home: home).lastPathComponent)): "
                            + (read.loggedIn ? "until \(read.expires.map { "\($0)" } ?? "?")" : "signed out"))
                }
                signIns[key] = read
            }
            if let state = signInState(account) { noticeSignIn(account, state, now: now) }
        }
        moveFromEndingSignIns(now: now)
        render()
    }

    /// A chat attached to a `claude` that goes on (a keeper's): its folder is
    /// the one that runs from, as its keeper wrote — not the one that would be
    /// chosen now. Before the sign-ins are read, that is the account's own
    /// folder: once they came, the chat was «moved» to the folder it ran from
    /// already — started again, its background tasks lost (16 chats, 12-02).
    func takeFolder(_ session: ChatSession, of record: Keeper.Record) {
        session.folderUnknown = record.config == nil
        guard let config = record.config else { return }
        let account = accounts.first { $0.name == session.account.name } ?? session.account
        if let runsFrom = account.variants.first(where: { ($0.configDir?.path ?? "") == config }) {
            session.account = runsFrom
        }
    }

    /// A session running from a folder whose sign-in ends within the day,
    /// while another folder of its account holds longer: started again from
    /// that one, between turns — not cut off when the sign-in ends (Q255).
    func moveFromEndingSignIns(now: Date = Date()) {
        for conversation in conversations {
            guard let session = conversation.claude, !session.isEnded, !session.folderUnknown,
                  let own = signIns[signInKey(session.account)], own.wanted(now: now) else { continue }
            let runAs = runnable(session.account, now: now)
            guard runAs.configDir != session.account.configDir else { continue }
            log.say("claude \(session.sessionID ?? "-"): its folder's sign-in ends, it goes on from \(runAs.folder(home: home).lastPathComponent)")
            restartClaude(conversation, saying: "signin-folder:" + account(named: session.account.name))
        }
    }

    /// An account's name as the person knows it.
    func account(named name: String) -> String {
        accounts.first { $0.name == name }.map { AgentsCard.accountName($0, self) } ?? name
    }

    /// Where a folder's sign-in is kept here: by the folder.
    func signInKey(_ variant: ChatAccount) -> String { variant.folder(home: home).path }

    /// The account's sign-in: of its folders, the one signed in longest — or,
    /// none signed in, its own folder's.
    func signInState(_ account: ChatAccount) -> SignIn? {
        let states = account.variants.compactMap { signIns[signInKey($0)] }
        let signedIn = states.filter(\.loggedIn).max { ($0.expires ?? .distantFuture) < ($1.expires ?? .distantFuture) }
        return signedIn ?? states.first
    }

    /// The folder of `account` a session runs from (Q255): its own while its
    /// sign-in holds, else another of the account's that shares its sessions
    /// and is signed in longer.
    func runnable(_ account: ChatAccount, now: Date = Date()) -> ChatAccount {
        let full = accounts.first { $0.name == account.name } ?? account
        let variants = full.variants
        guard let own = variants.first else { return account }
        if let state = signIns[signInKey(own)], !state.wanted(now: now) { return own }
        let better = variants.dropFirst().filter { variant in
            guard let state = signIns[signInKey(variant)], state.loggedIn, !state.wanted(now: now) else { return false }
            return sharesSessions(variant, own)
        }.max { (signIns[signInKey($0)]?.expires ?? .distantPast) < (signIns[signInKey($1)]?.expires ?? .distantPast) }
        return better ?? own
    }

    /// Makes every other folder of an account a mirror of the main one,
    /// losing nothing (Q255): the plugin's process does it at its start —
    /// not a folder a session runs from now.
    public func mergeAccounts() {
        let main = home.appendingPathComponent(".claude", isDirectory: true)
        for account in accounts {
            for folder in account.alternates where AccountMerge.needed(folder, main: main) {
                let label = folder.lastPathComponent.replacingOccurrences(of: ".claude-", with: "")
                if conversations.contains(where: { $0.claude?.account.configDir == folder && !($0.claude?.isEnded ?? true) }) {
                    log.say("merge \(label) into \(account.name): a session runs from it, later")
                    continue
                }
                do {
                    let done = try AccountMerge.adopt(folder, main: main, label: label)
                    log.say("merge \(label) into \(account.name): \(done.copied) files copied into the shared sessions"
                            + " (\(done.beside) beside one of the same name); kept whole, renamed .before-merge-…: "
                            + (done.kept.isEmpty ? "-" : done.kept.joined(separator: ", ")) + "; the rest linked")
                } catch {
                    log.say("merge \(label) into \(account.name) failed: \(error)")
                }
            }
        }
    }

    /// An hour before an account's sign-in ends — or once it has — a
    /// notification with «Войти снова», once for each end.
    func noticeSignIn(_ account: ChatAccount, _ signIn: SignIn, now: Date) {
        let left = signIn.expires.map { $0.timeIntervalSince(now) } ?? 0
        guard !signIn.loggedIn || left < SignIn.notifyAhead else { return }
        let end = signIn.loggedIn ? signIn.expires : nil
        guard signInNotified[account.name] != .some(end) else { return }
        signInNotified[account.name] = .some(end)
        let name = AgentsCard.accountName(account, self)
        notifyApart(Self.signInNotice(account.name),
                    title: signIn.loggedIn ? t("Вход «\(name)» скоро кончится", "The sign-in of «\(name)» ends soon")
                                           : t("Вход «\(name)» кончился", "The sign-in of «\(name)» has ended"),
                    body: t("Нажми «Войти снова» и потом «Разрешить» в браузере — сессии этого аккаунта пойдут дальше",
                            "Press «Sign in again», then «Authorize» in the browser — the account's sessions go on"),
                    actions: [["id": .string("signin:" + account.name), "text": .string(t("Войти снова", "Sign in again"))]])
    }

    /// A notification's id for an account's sign-in: the same every time.
    static func signInNotice(_ account: String) -> UUID {
        var bytes = Array("udeck-signin-\(account)".utf8.prefix(16))
        while bytes.count < 16 { bytes.append(0) }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    /// «Войти снова»: `claude auth login` under the account, its address on
    /// the page already, the browser opened by the CLI; the person
    /// authorizes, the status is asked again.
    func signIn(_ name: String) {
        guard let full = accounts.first(where: { $0.name == name }), signingIn?.running != true else { return }
        // The account's own folder: the one whose sessions are the shared ones.
        let account = full.variants[0]
        signingIn = SigningIn(account: name, running: true, failed: nil)
        render()
        let email = signIns[signInKey(account)]?.email ?? signInState(full)?.email
        Task {
            // Without the person's settings: their hooks would run for a
            // sign-in too (SessionEnd, 12-01). The CLI listens on 127.0.0.1
            // for the browser's answer: «Разрешить» ends it, no code to paste.
            var arguments = ["--setting-sources", "project", "auth", "login"]
            if let email { arguments += ["--email", email] }
            log.say("sign-in \(name): login started")
            let done = await runClaude(arguments, under: account, seconds: 10 * 60)
            let succeeded = done?.status == 0
            if let status = await runClaude(Self.authStatus, under: account, seconds: 30),
               let read = SignIn.read(status.output) {
                signIns[signInKey(account)] = read
            }
            let renewed = succeeded && signIns[signInKey(account)]?.wanted() == false
            log.say("sign-in \(name): login \(succeeded ? "ended" : "failed"), \(renewed ? "renewed" : "still wanted")")
            if renewed {
                signingIn = nil
                unnotifyApart(Self.signInNotice(name))
            } else {
                let why = done.map { String($0.output.split(separator: "\n").last ?? "") } ?? ""
                signingIn = SigningIn(account: name, running: false,
                                      failed: why.isEmpty ? t("вход не завершился", "the sign-in did not finish") : why)
            }
            render()
        }
    }

    /// A short run of `claude` under `account`: its output, all of it, and
    /// how it ended — nil when it could not be run or did not end in time.
    func runClaude(_ arguments: [String], under account: ChatAccount, seconds: Double) async
        -> (output: String, status: Int32)? {
        let environment = account.environment(from: await environment())
        guard let (executable, prefix) = program("claude", setting: "UDECK_SETTING_CLAUDE", path: environment["PATH"] ?? "")
        else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agents-probe", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let process = try? AgentProcess(executable: executable, arguments: prefix + arguments,
                                              environment: environment, directory: folder) else { return nil }
        let output = await Self.within(.seconds(seconds)) {
            var lines: [String] = []
            for await piece in process.lines {
                if case .line(let line) = piece { lines.append(line) }
            }
            return lines.joined(separator: "\n")
        }
        guard let output else {
            _ = await process.terminate(grace: .seconds(1))
            return nil
        }
        return (output, await process.exit().status)
    }
}

extension AgentsCard {
    /// A bar for each account whose sign-in wants renewing, with «Войти
    /// снова» — or what the sign-in under way is waiting for.
    static func signInRows(_ app: AgentsApp, now: Date = Date()) -> [JSONValue] {
        app.accounts.compactMap { account -> JSONValue? in
            guard let signIn = app.signInState(account) else { return nil }
            let name = accountName(account, app)
            let mine = app.signingIn?.account == account.name ? app.signingIn : nil
            if mine?.running == true {
                return ["bar": ["id": .string("signin-" + account.name), "items": [
                    ["badge": ["text": .string(app.t("Вход «\(name)»: нажми «Разрешить» в браузере",
                                                     "Signing in «\(name)»: press «Authorize» in the browser")),
                               "tone": "wait", "busy": true]],
                ]]]
            }
            guard signIn.wanted(now: now) else { return nil }
            var text = signInWords(signIn, name: name, app, now: now)
            if let failed = mine?.failed { text += " · " + app.t("не вышло: ", "failed: ") + failed }
            return ["bar": ["id": .string("signin-" + account.name), "items": [
                ["badge": ["text": .string(text), "tone": signIn.loggedIn ? "wait" : "crit"]],
                ["spacer": true],
                ["button": ["id": .string("signin:" + account.name), "label": .string(app.t("Войти снова", "Sign in again"))]],
            ]]]
        }
    }

    /// «Вход «pers2» кончается завтра в 18:54», «… через 40 мин», «… кончился».
    static func signInWords(_ signIn: SignIn, name: String, _ app: AgentsApp, now: Date) -> String {
        guard signIn.loggedIn, let expires = signIn.expires, expires > now else {
            return app.t("Вход «\(name)» кончился", "The sign-in of «\(name)» has ended")
        }
        let left = expires.timeIntervalSince(now)
        if left < 3600 {
            return app.t("Вход «\(name)» кончается через \(max(1, Int(left / 60))) мин",
                         "The sign-in of «\(name)» ends in \(max(1, Int(left / 60))) min")
        }
        let calendar = Calendar.current
        let time = expires.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        let day = calendar.isDate(expires, inSameDayAs: now) ? app.t("сегодня", "today") : app.t("завтра", "tomorrow")
        return app.t("Вход «\(name)» кончается \(day) в \(time)", "The sign-in of «\(name)» ends \(day) at \(time)")
    }
}
