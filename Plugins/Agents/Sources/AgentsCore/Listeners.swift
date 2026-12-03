import Foundation
import UDeckAgents

/// Whose word began a chat's turns, by its transcript: the person's, or that of
/// what the chat itself watches — a bot's inbox, a build.
struct TurnTally: Equatable, Sendable {
    struct Watch: Equatable, Sendable {
        var turns = 0
        /// The tasks it was: one started again and again is a watch kept up.
        var runs: Set<String> = []
    }

    var watches: [String: Watch] = [:]
    var typed = 0
    /// The last of them to begin a turn.
    var latest: String?

    /// What the chat keeps listening to, as a bot's brain does, or nil: most of
    /// its turns are begun by its watches, and one of them it has started again
    /// and again. Of the operator's 20 chats (12-03) the two behind bots had
    /// started one 29 and 18 times; the rest, waiting for builds and tests, 5 at most.
    func listensTo(besides shared: Set<String> = []) -> String? {
        let own = watches.filter { !shared.contains($0.key) }
        let begun = own.values.reduce(0) { $0 + $1.turns }
        guard begun >= 20, begun >= 3 * typed, own.values.contains(where: { $0.runs.count >= 8 }) else { return nil }
        return latest.flatMap { own[$0] == nil ? nil : $0 } ?? own.max { ($0.value.turns, $1.key) < ($1.value.turns, $0.key) }?.key
    }

    /// Found by its marks alone, for forty megabytes of lines are not read for
    /// a count: a line the person's words are in, or a task's note.
    static func read(_ data: Data) -> TurnTally {
        var tally = TurnTally()
        var from = data.startIndex
        while let at = data.range(of: userMark, in: from..<data.endIndex) {
            from = at.upperBound
            let words = data[from...].prefix(400).prefix { $0 != 0x0A }
            if let note = words.range(of: noteMark) {
                let said = String(decoding: data[note.upperBound...].prefix(1500), as: UTF8.self)
                guard let what = said.firstMatch(of: /<summary>(?:Monitor event:|Background command) \\"(.+?)\\"/) else { continue }
                let name = String(what.1.prefix(80))
                tally.watches[name, default: Watch()].turns += 1
                if let id = said.firstMatch(of: /<task-id>([^<]+)<\/task-id>/) { tally.watches[name]?.runs.insert(String(id.1)) }
                tally.latest = name
            } else if !notThePerson.contains(where: { words.range(of: $0) != nil }) {
                tally.typed += 1
            }
        }
        return tally
    }

    static let newest = 40_000_000
    private static let userMark = Data(#""type":"user""#.utf8)
    private static let noteMark = Data("<task-notification>".utf8)
    /// After the mark of a line that is put in as the person's and is not.
    private static let notThePerson = ([#""tool_use_id""#, #""isMeta":true"#, "Another Claude session sent", "<cross-session-message",
                                        "This session is being continued", "<system-reminder>", "<local-command"]
        + AgentsApp.revivalLeads).map { Data($0.utf8) }
}

/// What is known of a chat that stands idle with nothing of its own running.
struct ListenerLook: Sendable {
    /// Since when it has been so.
    var quiet: Date?
    /// What it keeps listening to — once its transcript was read: nil, nothing.
    var listensTo: String??
    /// How often it was told to start it again since it last listened.
    var told = 0
}

/// The chats told to listen again that did not: the person had asked them to
/// stop. Kept so that each start of Agents does not ask anew.
struct Unlistening {
    static func file(home: URL) -> URL { home.appendingPathComponent(".udeck/agents/unlistening.json") }

    static func load(home: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: file(home: home)) else { return [] }
        return (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    static func save(_ sessions: Set<String>, home: URL) {
        if let data = try? JSONEncoder().encode(sessions.sorted()) { try? data.write(to: file(home: home), options: .atomic) }
    }
}

/// A chat that works by itself — behind a bot, a mailbox, a channel — and has
/// stopped listening is told to start again, and the feed says so. The
/// operator's two bots had been silent since 11-29 and 12-01, one after an API
/// error, one after a restart, and their chats stood «готов» (12-03); he chose
/// (Q283 «1») that uDeck starts them again by itself.
extension AgentsApp {
    var reviveListenersEnabled: Bool { settings.bool("revive_listeners", true) }

    /// How long a chat is left quiet first: what it runs may be on its way.
    static let listenerPatience: TimeInterval = 300
    /// How often one that failed to answer — an API error — is told again.
    static let listenerTries = 6

    /// Once a minute (`watchListeners`).
    func lookAfterListeners(now: Date = Date()) async {
        guard reviveListenersEnabled else { return }
        // What many chats run — a plugin's limit watcher — is none's own.
        let counts = liveTasks.sessions.values.flatMap { Set($0.map(\.description)) }.reduce(into: [:]) { $0[$1, default: 0] += 1 }
        let shared = Set(counts.filter { $0.value >= 3 }.keys)
        for conversation in conversations {
            guard let session = conversation.claude, let id = session.sessionID else { continue }
            if session.backgroundTasks.contains(where: { !shared.contains($0.description) }) {
                listeners[id] = nil
                if unlistening.remove(id) != nil { Unlistening.save(unlistening, home: home) }
                continue
            }
            guard session.state == .idle, session.asks.isEmpty, pausedUntil[conversation.id] == nil, !unlistening.contains(id) else {
                listeners[id]?.quiet = nil
                continue
            }
            var look = listeners[id] ?? ListenerLook()
            look.quiet = look.quiet ?? now
            listeners[id] = look
            guard let quiet = look.quiet, now.timeIntervalSince(quiet) >= Self.listenerPatience * Double(1 << min(look.told, 5)) else { continue }
            if look.listensTo == nil {
                let config = session.account.folder(home: home)
                let tally = await Task.detached(priority: .utility) { () -> TurnTally? in
                    guard let file = SessionHistory.transcript(ofSession: id, config: config),
                          let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return nil }
                    return TurnTally.read(data.suffix(TurnTally.newest))
                }.value
                look.listensTo = .some(tally?.listensTo(besides: shared))
                listeners[id]?.listensTo = look.listensTo
            }
            guard case .some(.some(let what)) = look.listensTo, session.state == .idle else { continue }
            // Told, it answered and started nothing: it is not to listen. An
            // answer that failed says nothing of that.
            if look.told > 0, !Self.failed(session) || look.told >= Self.listenerTries {
                unlistening.insert(id)
                Unlistening.save(unlistening, home: home)
                log.say("listener «\(conversation.title)»: told \(look.told) times, listens to nothing — left")
                continue
            }
            listeners[id] = ListenerLook(quiet: nil, listensTo: look.listensTo, told: look.told + 1)
            log.say("listener «\(conversation.title)» stopped listening to «\(what)»: told to start again")
            session.note("listener-revived:" + what)
            session.send(Self.listenAgain(what, russian: russian))
        }
    }

    /// Its last answer was an error's.
    private static func failed(_ session: ChatSession) -> Bool {
        for item in session.items.reversed() {
            switch item {
            case .assistant(_, let text, _): return text.hasPrefix("API Error")
            case .user: return true
            default: continue
            }
        }
        return false
    }

    nonisolated static func listenAgain(_ what: String, russian: Bool) -> String {
        russian
            ? revivalLeads[2] + " «\(what)»: твоя фоновая задача закончилась, а новой нет. Включи её снова так же, как раньше, "
                + "и продолжай. Если человек просил больше не слушать, ничего не включай и скажи об этом одной строкой."
            : revivalLeads[3] + " “\(what)”: your background task ended and there is no new one. Start it again as before and go on. "
                + "If the person asked you to stop listening, start nothing and say so in one line."
    }

    /// Looked at every minute, by the plugin — not by the tests' apps.
    public func watchListeners() {
        guard listenerLoop == nil else { return }
        listenerLoop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await self?.lookAfterListeners()
            }
        }
    }
}
