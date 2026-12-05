import Foundation
import UDeckAgents

/// The model calls the person (12-05). The operator was tired of notices that
/// said nothing: of 690 turns in a day, 149 were his; 322 were chats woken
/// every half hour only to start the limit watcher again, ~200 more bots'
/// checks, finished commands and other chats' messages — each said «Готово».
/// His words: «я бы хотел чтобы ллм, всегда когда решила что закончила, и
/// нужен человек, должна просигналить», then for a turn of his that ends with
/// no call: notified anyway, and «а еще лучше, если бы это отслеживать и
/// улучшать».
///
/// So a turn's end is said when the model calls (`call`, the notification with
/// its words, there and then); a turn the person began, or wrote in, that ends
/// with no call is said by the net — and the model is reminded once, at its
/// next step; a turn the CLI began by itself and nobody called at the end of
/// ends quietly, its chat marked as having something new. Asks and
/// permissions are said as before. Every turn's end is counted
/// (`calls.json`), by day and model.
public enum PersonCall {
    /// The longest a call's words may be.
    public static let longest = 200

    /// One line, trimmed, no longer than `longest`.
    public static func line(_ text: String) -> String {
        let one = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        return one.count > longest ? String(one.prefix(longest - 1)) + "…" : one
    }
}

/// How turns ended, by day and model: what the net and the reminder are
/// measured by.
public struct CallCounts: Codable, Equatable, Sendable {
    /// Turns the person began or wrote in; those the model called at the end
    /// of; those the net said.
    public var person = 0
    public var personCalled = 0
    public var net = 0
    /// Turns the CLI began by itself; those the model called at the end of;
    /// those that ended quietly.
    public var background = 0
    public var backgroundCalled = 0
    public var quiet = 0

    public init() {}
}

/// `~/.udeck/agents/calls.json`: the last 60 days.
public struct CallStats: Codable, Equatable, Sendable {
    public var days: [String: [String: CallCounts]] = [:]

    public init() {}

    static func file(home: URL) -> URL { home.appendingPathComponent(".udeck/agents/calls.json") }

    public static func load(home: URL) -> CallStats {
        guard let data = try? Data(contentsOf: file(home: home)),
              let stats = try? JSONDecoder().decode(CallStats.self, from: data) else { return CallStats() }
        return stats
    }

    func save(home: URL) {
        let url = Self.file(home: home)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(self) { try? data.write(to: url, options: .atomic) }
    }

    static func day(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format.string(from: date)
    }

    /// One turn's end counted, and days past 60 let go.
    public mutating func note(model: String, byThePerson: Bool, called: Bool, at date: Date) {
        let key = Self.day(date)
        var counts = days[key]?[model] ?? CallCounts()
        if byThePerson {
            counts.person += 1
            if called { counts.personCalled += 1 } else { counts.net += 1 }
        } else {
            counts.background += 1
            if called { counts.backgroundCalled += 1 } else { counts.quiet += 1 }
        }
        days[key, default: [:]][model] = counts
        let oldest = Self.day(date.addingTimeInterval(-60 * 86_400))
        days = days.filter { $0.key >= oldest }
    }
}

extension AgentsApp {
    /// Whether a turn's end is said only when the model calls the person
    /// (setting `call_to_notify`, on until switched off; off — every turn's
    /// end, as before 12-05).
    var callEnabled: Bool { settings.bool("call_to_notify", true) }

    /// `call`: the person called — the notification with the model's words,
    /// now; the turn's end is not said again.
    func callPerson(_ arguments: JSONValue, of conversation: Conversation, now: Date = Date()) -> UDeckMCP.Reply {
        guard callEnabled, conversation.current.calls else {
            return UDeckMCP.Reply("call is switched off in the settings of uDeck's Agents: every turn's end is said by itself", isError: true)
        }
        let text = PersonCall.line(arguments["text"]?.string ?? "")
        guard !text.isEmpty else {
            return UDeckMCP.Reply("call needs text: why the person is needed, in one line", isError: true)
        }
        conversation.calledThisTurn = true
        notify(conversation.id, title: t("Готово — ", "Done — ") + conversation.title, body: text, actions: [],
               reply: ["button": .string(t("Ответить", "Reply")), "placeholder": .string(t("Сообщение", "Message"))],
               sound: sound(of: conversation).notice("done"))
        log.say("call: «\(conversation.title)» called the person: «\(text)»")
        return UDeckMCP.Reply(t("Человек позван: уведомление ушло.", "The person is called: the notification is out."))
    }

    /// Whether a turn's end is said now, counted: with calls off, always; with
    /// them on, not when the model called in it (said then), by the net when
    /// the person began it or wrote in it — the model reminded next time —
    /// and not when the CLI began it by itself.
    func turnEndSaid(_ conversation: Conversation, byThePerson: Bool, now: Date = Date()) -> Bool {
        let called = conversation.calledThisTurn
        conversation.calledThisTurn = false
        // Off, or a chat whose model cannot call — started before it could:
        // every turn's end said, as before, and not counted — the counts are
        // of the new rule only.
        guard callEnabled, conversation.current.calls else { return true }
        let model = conversation.current.modelName ?? conversation.current.provider.rawValue
        callStats.note(model: model, byThePerson: byThePerson, called: called, at: now)
        callStats.save(home: home)
        let who = byThePerson ? "the person's" : "the CLI's own"
        if called {
            log.say("turn end of «\(conversation.title)» (\(model)), \(who): called")
            return false
        }
        if byThePerson {
            conversation.remindCall = true
            log.say("turn end of «\(conversation.title)» (\(model)), the person's: no call — said by the net, the model to be reminded")
            return true
        }
        log.say("turn end of «\(conversation.title)» (\(model)), the CLI's own: no call — quiet")
        return false
    }

    /// A chat started before `call` cannot call (its CLI has no such tool):
    /// started anew, the conversation going on, once it is idle — the
    /// operator, 12-05, asked when the notices would thin: «1». One at a time,
    /// two minutes after its turn ended, with nothing running in the
    /// background but the limit watcher — which goes with the old `claude`
    /// and is not wanted in uDeck. A chat with anything else running is left
    /// alone (12-04: «ты сломаешь долгие скрипты»), as is one that waits, is
    /// held back, or waits at a limit.
    func restartIdleForCalls(now: Date = Date()) {
        guard callEnabled, udeckMCPEnabled, keeperExecutable != nil, restartingForCalls == nil else { return }
        for conversation in conversations {
            guard case .claude(let session) = conversation.current, Self.restartsForCalls(session, conversation),
                  !restartedForCalls.contains(conversation.id), heldBack[conversation.id] == nil,
                  conversation.first.nameKey.map({ paused.entries[$0] == nil }) ?? true,
                  let since = stateSince[conversation.id], since.state == .ready,
                  now.timeIntervalSince(since.at) >= Self.idleBeforeCallRestart else { continue }
            restartingForCalls = conversation.id
            restartedForCalls.insert(conversation.id)
            log.say("call: «\(conversation.title)» started anew to get `call` — ready \(Int(now.timeIntervalSince(since.at))) s, "
                    + "background: \(session.backgroundTasks.map(\.description))")
            restartClaude(conversation, saying: t("Чат перезапущен: теперь он сам зовёт тебя, когда ты нужен",
                                                  "Started anew: it now calls you itself when you are needed")) { [weak self] in
                self?.restartingForCalls = nil
            }
            return
        }
    }

    /// How long a chat is ready before it is started anew for `call`.
    static let idleBeforeCallRestart: TimeInterval = 120

    /// Whether a Claude chat is one to start anew for `call`: it cannot call,
    /// it has a session, nothing waits in it or for it, and nothing runs in
    /// its background but the limit watcher.
    static func restartsForCalls(_ session: ChatSession, _ conversation: Conversation) -> Bool {
        !session.calls && !session.isEnded && session.state == .idle && session.sessionID != nil
            && conversation.current.waiting == 0 && session.asks.isEmpty
            && session.unsentMessages.isEmpty && session.waitingMessages.isEmpty
            && session.backgroundTasks.allSatisfy(isLimitWatcher)
    }

    /// The limit watcher's watch: as the claude-monitor hooks named it.
    static func isLimitWatcher(_ task: BackgroundTask) -> Bool {
        task.description == "claude limit watcher"
    }

    /// The reminder after the net said a turn's end: once, at the model's next
    /// step. Claude's tool by its full name, as its prompt has it.
    static func callReminderWords(_ provider: Provider) -> String {
        let tool = provider == .claude ? "mcp__udeck__call" : "call сервера udeck"
        return "Напоминание uDeck, не слова человека: прошлый ход начал человек, ты закончил его и не позвал — "
            + "uDeck уведомил сам. Когда закончишь и человек нужен, вызови \(tool) одной строкой, зачем он нужен."
    }
}
