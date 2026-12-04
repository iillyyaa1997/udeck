import Foundation
import UDeckAgents

/// The accounts a Claude session runs on: what their limits are, which one
/// «Авто» picks, and a session going on elsewhere — or later — when its
/// account ran out (spec §10.7, §10.18; the operator's «4»: automatic, no
/// clicks).
extension AgentsApp {
    /// How «Авто» picks: the plugin's setting.
    var accountMode: AccountMode {
        AccountMode.fromSetting(settings.values["account_mode"]?.string)
    }

    /// The accounts as the picker weighs them, now.
    func pickerAccounts(now: Date = Date()) -> [AccountPicker.Account] {
        accounts.enumerated().map { index, account in
            let live = conversations.filter { conversation in
                guard let claude = conversation.claude else { return false }
                return claude.account == account && !claude.isEnded
            }.count
            return AccountPicker.Account(name: account.name, isMain: account.configDir == nil, kind: .subscription,
                                         signedIn: true, windows: limits[account.name]?.windows(now: now) ?? [],
                                         liveSessions: live, order: index)
        }
    }

    /// The account «Авто» would pick now, and why — leaving out `excluded`
    /// and, for a session going on elsewhere, any account its sessions are
    /// not shared with.
    func autoPick(excluding excluded: Set<String> = [], sharingWith source: ChatAccount? = nil,
                  now: Date = Date(), forecasting: Bool = true) -> (account: ChatAccount, pick: AccountPicker.Pick)? {
        let candidates = pickerAccounts(now: now).filter { candidate in
            guard !excluded.contains(candidate.name) else { return false }
            guard let source, let account = accounts.first(where: { $0.name == candidate.name }) else { return true }
            return sharesSessions(source, account)
        }
        guard let pick = AccountPicker.pick(candidates, mode: accountMode.picker, now: now, forecasting: forecasting),
              let account = accounts.first(where: { $0.name == pick.account }) else { return nil }
        return (account, pick)
    }

    /// The account a session from the history goes on under. The history is
    /// read from the main account's transcripts: with «Авто», the account it
    /// would pick among those that share them — 11-26 a session continued
    /// from the history went on under the main account, a week's limit spent,
    /// and waited for its reset; by hand, the one chosen.
    func historyAccount(for saved: SavedSession, now: Date = Date()) -> ChatAccount {
        guard autoAccount, let main = accounts.first(where: { $0.configDir == nil }),
              let picked = autoPick(sharingWith: main, now: now)?.account else { return account }
        return picked
    }

    /// Whether a session of `a` goes on under `b`: their sessions are the same
    /// folder (`projects`), as with a mirrored account (`AccountMirror`).
    func sharesSessions(_ a: ChatAccount, _ b: ChatAccount) -> Bool {
        guard a != b else { return true }
        func projects(_ account: ChatAccount) -> String {
            account.folder(home: home).appendingPathComponent("projects", isDirectory: true)
                .resolvingSymlinksInPath().standardizedFileURL.path
        }
        return projects(a) == projects(b)
    }

    /// A turn of `session` stopped at its account's limit. With «Авто» on it
    /// goes on under the account with the most left whose sessions it shares,
    /// sending again the message it stopped at and those that waited behind
    /// it; with none — or with an account chosen by hand — it waits
    /// (`waitForAnAccount`), and the ones behind it are the person's to send
    /// (unsent).
    func reachedTheLimit(_ conversation: Conversation, _ session: ChatSession, resets: Date?) {
        let now = Date()
        let from = session.account
        // The message the turn stopped at, taken now: starting again, the
        // session sends a note of its stopped tasks first (12-01). None when
        // the CLI began the turn itself, for a background task's notice: the
        // person's last message was answered long before (12-01).
        let stopped = session.turnByCLI ? nil : session.lastSent
        let until = resets ?? limits[from.name]?.fiveHour?.resetsAt ?? now.addingTimeInterval(3600)
        limits[from.name, default: AccountLimits()].limitedUntil = until
        if autoAccount, let target = accountAfterLimit(from: from, until: until, leavingOut: true, now: now) {
            // A pause of before is over: it goes on now.
            endPause(conversation)
            session.account = target
            restartClaude(conversation, saying: "limit-move:\(from.name)|\(target.name)|\(Int(until.timeIntervalSince1970))") {
                session.sendAgainAfterLimit(stopped)
            }
            refreshOtherLimits()
            return
        }
        // Nothing to go to now: on again as soon as an account has room.
        session.keepHeldAsUnsent()
        let wake = wakeAfterLimit(from: from, until: until, now: now)
        session.note((autoAccount ? "limit-wait:" : "limit-stop:") + "\(from.name)|\(Int(wake.timeIntervalSince1970))")
        // Paused, said with uDeck's own sound for it (Q264 «1»), where the
        // chat is shown: a turn stopped at a limit is no «Готово» —
        // `ChatSession` says only `onLimit` for it. None when it goes on
        // under another account (above).
        notify(conversation.id, title: t("Пауза — ", "Paused — ") + conversation.title,
               body: t("Ждёт сброса лимита до ", "Waits for the limit to reset at ") + AgentsCard.time(wake, self, now: now)
                   + t(" — тогда продолжит сам", " — it goes on then"),
               sound: "pause")
        waitForAnAccount(conversation, session, stopped: stopped, from: from, until: until)
    }

    /// The account a chat stopped at `from`'s limit goes on under now, if
    /// any: with «Авто» one its sessions are shared with that has room, even
    /// one the pace spends before its reset — a chat standing still spends
    /// nothing; by hand, its own once its limit reset. `leavingOut` `from`,
    /// the moment it stopped there.
    func accountAfterLimit(from: ChatAccount, until: Date, leavingOut: Bool = false, now: Date = Date()) -> ChatAccount? {
        guard autoAccount else { return now >= until ? from : nil }
        return autoPick(excluding: leavingOut ? [from.name] : [], sharingWith: from, now: now, forecasting: false)?.account
    }

    /// When a chat stopped at `from`'s limit may go on: when that one resets,
    /// or with «Авто» sooner — when another account its sessions are shared
    /// with has room again, the last reset of what that one has spent. 12-04:
    /// one stopped at 21:17 said Monday 00:00, its own account's reset, and
    /// waited the whole day; the other account had room again in the night.
    func wakeAfterLimit(from: ChatAccount, until: Date, now: Date) -> Date {
        var wake = until
        if autoAccount {
            for account in accounts where account != from && sharesSessions(from, account) {
                let spent = (limits[account.name]?.windows(now: now) ?? []).filter { $0.used >= 0.999 }
                if spent.isEmpty {
                    wake = now
                } else if spent.allSatisfy({ $0.resetsAt != nil }), let resets = spent.compactMap(\.resetsAt).max() {
                    wake = min(wake, resets)
                }
            }
        }
        return max(wake, now)
    }

    /// How often a chat waiting at a limit looks again whether an account can
    /// take it: what is known of the accounts' limits changes as they are
    /// asked and other chats' turns say it. And how long after a reset it
    /// waits for the reset to be one.
    static var lookAgain: TimeInterval = 300
    static var afterReset: TimeInterval = 30

    /// `session`, stopped at `from`'s limit, waits until an account can take
    /// it — `accountAfterLimit`, looked at again at `wakeAfterLimit` and every
    /// `lookAgain` — and goes on there with the message it `stopped` at. Kept
    /// on disk (`PausedStore`): this plugin started again, it waits again.
    func waitForAnAccount(_ conversation: Conversation, _ session: ChatSession, stopped: ChatSession.Sent?,
                          from: ChatAccount, until: Date) {
        let id = conversation.id
        waitingForLimit[id]?.cancel()
        pausedUntil[id] = wakeAfterLimit(from: from, until: until, now: Date())
        if let key = conversation.first.nameKey {
            setPaused(key, PausedStore.Entry(account: from.name, until: until, stopped: stopped?.text,
                                             told: stopped?.payload, at: Date()))
        }
        waitingForLimit[id] = Task { [weak self] in
            while !Task.isCancelled {
                guard let wake = self?.pausedUntil[id] else { return }
                let nap = min(max(1, wake.timeIntervalSinceNow + Self.afterReset), Self.lookAgain)
                try? await Task.sleep(for: .seconds(nap))
                // The plugin stopping: the pause stays on disk for the next.
                // Ended meanwhile — written in, gone on elsewhere — nothing of it is left to do.
                guard !Task.isCancelled, let self, !shuttingDown, pausedUntil[id] != nil,
                      conversations.contains(where: { $0.id == id }) else { return }
                switch session.state {
                case .starting: continue
                case .idle: break
                // A message of the person's, or the CLI's own turn: the pause
                // is over — stopped at the limit again, it waits again.
                case .working, .ended:
                    endPause(conversation, cancelling: false)
                    return
                }
                if let target = accountAfterLimit(from: from, until: until) {
                    endPause(conversation, cancelling: false)
                    if target != session.account {
                        session.account = target
                        restartClaude(conversation, saying: "account:" + target.name) { session.sendAgain(stopped) }
                    } else {
                        limits[target.name]?.limitedUntil = nil
                        session.sendAgain(stopped)
                    }
                    render()
                    return
                }
                let next = wakeAfterLimit(from: from, until: until, now: Date())
                if next != wake {
                    pausedUntil[id] = next
                    render()
                }
            }
        }
    }

    /// The pause of `conversation` is over: it went on, or was written in —
    /// its wait stopped, unless it is the wait itself that ends it.
    func endPause(_ conversation: Conversation, cancelling: Bool = true) {
        let wait = waitingForLimit.removeValue(forKey: conversation.id)
        if cancelling { wait?.cancel() }
        pausedUntil[conversation.id] = nil
        if let key = conversation.first.nameKey { setPaused(key, nil) }
    }

    /// A chat waiting at a limit that began a turn — the person wrote in it,
    /// or the CLI began one for a task's notice — waits no more: stopped at
    /// a limit again, it waits again. 12-04: one went on under another
    /// account when the person wrote, and still said «Пауза: лимит,
    /// продолжит сам в Пн 00:00» — the operator: «А почему сейчас?»
    func endPausesGoneOn() {
        for conversation in conversations where pausedUntil[conversation.id] != nil {
            if case .working = conversation.current.state { endPause(conversation) }
        }
    }

    /// A chat that waited at a limit when this plugin stopped waits again —
    /// its own account taken for spent until it resets, as it was.
    func waitAgain(_ conversation: Conversation, _ session: ChatSession, _ entry: PausedStore.Entry) {
        let from = accounts.first { $0.name == entry.account } ?? session.account
        if entry.until > Date(), (limits[from.name]?.limitedUntil ?? .distantPast) < entry.until {
            limits[from.name, default: AccountLimits()].limitedUntil = entry.until
        }
        let stopped = entry.stopped.map { (text: $0, payload: entry.told, images: [(mediaType: String, base64: String)]()) }
        log.say("waits at the limit again: \(conversation.title), \(from.name) until \(entry.until)")
        waitForAnAccount(conversation, session, stopped: stopped, from: from, until: entry.until)
    }

    func setPaused(_ key: String, _ entry: PausedStore.Entry?) {
        var store = paused
        store.set(key, entry)
        guard store != paused else { return }
        paused = store
        store.save(home: home)
    }

    // MARK: - Probes

    /// Starts asking accounts without a session for their limits: now, and
    /// every quarter of an hour.
    func watchLimits() {
        // Another account to know of: a second Claude one, or Codex (12-04).
        guard probeLoop == nil,
              accounts.count > 1 || FileManager.default.fileExists(atPath: home.appendingPathComponent(".codex/auth.json").path)
        else { return }
        probeLoop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshOtherLimits(force: false)
                try? await Task.sleep(for: .seconds(15 * 60))
            }
        }
    }

    /// Asks every account no session runs on for its limits, unless it was
    /// asked lately.
    func refreshOtherLimits(force: Bool = true) {
        Task { await refreshOtherLimits(force: force) }
    }

    func refreshOtherLimits(force: Bool) async {
        let now = Date()
        for account in accounts {
            let live = conversations.compactMap(\.claude).filter { $0.account.name == account.name && !$0.isEnded }
            if let session = live.first(where: { $0.state == .idle }) ?? live.first {
                // A session runs on it: asked of the session, which costs nothing
                // — its limits were known only after a turn of its, and after an
                // Agents restart a chat quiet for hours left them unknown (12-04:
                // «pers2 · Пока не известно»).
                let seen = limits[account.name]?.seenAt
                if force || seen == nil || now.timeIntervalSince(seen ?? now) >= 10 * 60 { session.refreshUsage() }
                continue
            }
            guard !probing.contains(account.name) else { continue }
            if !force, let at = probedAt[account.name], now.timeIntervalSince(at) < 10 * 60 { continue }
            probing.insert(account.name)
            probedAt[account.name] = now
            if let usage = await probe(account) {
                limits[account.name, default: AccountLimits()].note(usage, at: Date())
                render()
            }
            probing.remove(account.name)
        }
        await refreshCodexLimits(force: force)
    }

    /// Codex's limits for the badge's list (12-04, the operator: «А где
    /// кодекс?»): what a Codex chat was told last, else asked of a short
    /// `codex app-server` — a handshake and `account/rateLimits/read`, no
    /// thread, nothing spent (measured 12-04: the 5 hours, the week, the
    /// plan) — at most every ten minutes, for someone signed in to Codex here.
    func refreshCodexLimits(force: Bool) async {
        let now = Date()
        if let told = conversations.lazy.compactMap({ $0.codex?.rateLimits }).first {
            codexLimits = told
            codexLimitsAt = now
            return
        }
        guard !codexProbing, FileManager.default.fileExists(atPath: home.appendingPathComponent(".codex/auth.json").path)
        else { return }
        if !force, let at = codexLimitsAt, now.timeIntervalSince(at) < 10 * 60 { return }
        codexProbing = true
        defer { codexProbing = false }
        codexLimitsAt = now
        let environment = await environment()
        guard let (executable, prefix) = program("codex", setting: "UDECK_SETTING_CODEX", path: environment["PATH"] ?? ""),
              let connection = try? CodexConnection(executable: executable, arguments: prefix + ["app-server"],
                                                    environment: environment, directory: FileManager.default.temporaryDirectory)
        else { return }
        await connection.start()
        defer { Task { _ = await connection.close(grace: .seconds(2)) } }
        guard (try? await connection.handshake(client: "udeck-agents", version: "0.1.0")) != nil,
              let answer = try? await connection.request("account/rateLimits/read", [:], timeout: .seconds(15)) else { return }
        codexLimits = CodexRateLimits(answer["rateLimits"] ?? .null)
        render()
    }

    /// An account's limits, asked of a short run of `claude` under it:
    /// `initialize` and `get_usage`, no message, nothing spent. Without the
    /// user's settings — their hooks would run for it — and without a
    /// transcript, in a folder of its own.
    func probe(_ account: ChatAccount) async -> ClaudeUsage? {
        // From the folder of its that is signed in: its own may be signed out
        // while another holds (12-04: pers2 asked from .claude-pers2, signed out).
        let environment = runnable(account).environment(from: await environment())
        guard let (executable, prefix) = program("claude", setting: "UDECK_SETTING_CLAUDE", path: environment["PATH"] ?? "")
        else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agents-probe", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let arguments = prefix + ClaudeOutbound.arguments() + ["--setting-sources", "project", "--no-session-persistence"]
        guard let process = try? AgentProcess(executable: executable, arguments: arguments, environment: environment,
                                              directory: folder) else { return nil }
        let connection = ClaudeCodeConnection(channel: process)
        await connection.start()
        defer { Task { _ = await connection.close(grace: .seconds(2)) } }
        guard (try? await connection.request({ ClaudeOutbound.initialize(id: $0) }, timeout: .seconds(30))) != nil,
              let answer = try? await connection.request({ ClaudeOutbound.usage(id: $0) }, timeout: .seconds(20)),
              answer.succeeded
        else { return nil }
        return ClaudeUsage(answer.body)
    }
}
