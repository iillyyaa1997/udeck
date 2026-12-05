import Foundation
import UDeckAgents

/// The model's own line of what it does (Q253, its second step; the
/// operator's «1» for it first, Q262, and for variant A of page 77, Q263):
/// ✦ and its words in place of «Сейчас: выполняет Bash…» — in the list, the
/// peek and the card — until its turn ends.
public struct ModelStatus: Sendable, Equatable {
    /// One line, 60 characters at most; empty once the model took it back.
    public let text: String
    /// When it was said: it goes 30 minutes after, unless said again.
    public let at: Date
    /// The turn it was said in, by when it began: it goes when that turn ends.
    public let turn: Date

    /// The longest a line may be.
    public static let longest = 60
    /// How long a line lasts without being said again.
    public static let lasts: TimeInterval = 30 * 60
    /// The least time between two lines of one turn: more often, a call is
    /// swallowed without a word — a line changed at every step would flicker.
    public static let every: TimeInterval = 20
    /// How long a turn goes on with no line of the model's own before it is
    /// reminded to say one (Q265 «1»): once a turn.
    public static let remindAfter: TimeInterval = 60

    /// The model's words as one line: no line breaks, no Markdown's marks,
    /// no more than `longest` characters.
    public static func line(_ text: String, longest: Int = ModelStatus.longest) -> String {
        var words = text.components(separatedBy: .newlines).joined(separator: " ")
        for mark in ["**", "__", "`", "*", "~~"] { words = words.replacingOccurrences(of: mark, with: "") }
        words = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let first = words.first, "#>-+".contains(first) {
            words = String(words.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        guard words.count > longest else { return words }
        return String(words.prefix(longest - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

extension AgentsApp {
    /// Whether the models may say what they do (setting
    /// `udeck_actions_status`, on until switched off): off, their server
    /// lists no `status`.
    var statusEnabled: Bool { settings.bool("udeck_actions_status", true) }

    /// `status`, called by the model of `conversation`: its line kept with
    /// the turn it was said in.
    func setStatus(_ arguments: JSONValue, of conversation: Conversation, now: Date = Date()) -> UDeckMCP.Reply {
        guard statusEnabled else {
            return UDeckMCP.Reply("status is switched off in the settings of uDeck's Agents", isError: true)
        }
        guard let text = arguments["text"]?.string else {
            return UDeckMCP.Reply("status needs text: what you are doing, in a few words, or \"\" to take it back", isError: true)
        }
        let agent = conversation.current
        guard agent.state == .working, let turn = agent.turnStartedAt else {
            return UDeckMCP.Reply("status needs a turn under way", isError: true)
        }
        let line = ModelStatus.line(text)
        let done = line.isEmpty ? "taken back" : "shown until the turn ends"
        if let said = conversation.modelStatus, said.turn == turn, now.timeIntervalSince(said.at) < ModelStatus.every {
            return UDeckMCP.Reply(done)
        }
        conversation.modelStatus = ModelStatus(text: line, at: now, turn: turn)
        log.say("status of «\(conversation.title)»: «\(line)»")
        return UDeckMCP.Reply(done)
    }

    /// The reminder, as the model of `provider` is given it: Claude's tool by
    /// its full name, as its prompt has it.
    static func nudgeWords(_ provider: Provider) -> String {
        let tool = provider == .claude ? "mcp__udeck__status" : "status сервера udeck"
        return "Напоминание uDeck, не слова человека: ход идёт больше минуты, а у чата нет строки «чем занят». "
            + "Вызови \(tool) и в нескольких словах, по-человечески скажи, что делаешь."
    }

    /// Whether the model of `conversation` is to be reminded to say what it
    /// does (Q265 «1»): once in a turn that has gone on for a minute with no
    /// line of its own — its words then, nothing otherwise. Not said again in
    /// that turn, whether it heeds them or not.
    func nudge(_ conversation: Conversation, now: Date = Date()) -> UDeckMCP.Reply {
        // A turn of the person's ended with no call, said by the net (12-05):
        // once, at the model's next step.
        if conversation.remindCall, callEnabled {
            conversation.remindCall = false
            log.say("call: «\(conversation.title)» reminded it ended the person's turn without calling")
            return UDeckMCP.Reply(Self.callReminderWords(conversation.current.provider))
        }
        if let words = freshNudge(conversation) { return UDeckMCP.Reply(words) }
        guard statusEnabled else { return "" }
        let agent = conversation.current
        guard agent.state == .working, let turn = agent.turnStartedAt,
              now.timeIntervalSince(turn) >= ModelStatus.remindAfter,
              conversation.modelStatus?.turn != turn, conversation.nudgedTurn != turn else { return "" }
        conversation.nudgedTurn = turn
        log.say("status: «\(conversation.title)» reminded \(Int(now.timeIntervalSince(turn))) s into its turn")
        return UDeckMCP.Reply(Self.nudgeWords(agent.provider))
    }

    /// Codex runs no hook: Agents itself gives the reminder to a Codex chat's
    /// running turn (`CodexSession.remind`) — looked at with every render.
    func remindCodex(now: Date = Date()) {
        for conversation in conversations {
            guard case .codex(let session) = conversation.current, session.state == .working else { continue }
            let words = nudge(conversation, now: now)
            guard !words.text.isEmpty else { continue }
            Task { await session.remind(words.text) }
        }
    }

    /// The `--settings` a session's `claude` is given, besides the person's
    /// own, which it adds to: the plugin's own binary as a PostToolUse hook
    /// (`UDeckMCP.hookMain`) — the reminder to say what the model does.
    nonisolated static func claudeSettings(executable: URL, socket: String) -> String {
        func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let command = quoted(executable.path) + " hook --socket " + quoted(socket)
        let settings: JSONValue = ["hooks": ["PostToolUse": [
            ["matcher": "*", "hooks": [["type": "command", "command": .string(command), "timeout": 5]]],
        ]]]
        return (try? settings.encodedLine()) ?? "{}"
    }

    /// The model's line, while the turn it was said in goes on, for 30
    /// minutes since it was last said.
    func shownStatus(_ conversation: Conversation, now: Date = Date()) -> String? {
        guard statusEnabled, let said = conversation.modelStatus, !said.text.isEmpty else { return nil }
        let agent = conversation.current
        guard agent.state == .working, agent.turnStartedAt == said.turn,
              now.timeIntervalSince(said.at) < ModelStatus.lasts else { return nil }
        return said.text
    }
}

extension AgentsCard {
    /// Whether the model's line stands for `activity`: not over a question
    /// to the person, nor over a call tried again — those say more.
    static func statusStands(for activity: AgentActivity) -> Bool {
        switch activity {
        case .asking, .retrying: false
        default: true
        }
    }

    /// The step after the model's line, grey in variant A: the tool it runs
    /// or prepares — not one of uDeck's own server: Claude names those
    /// `mcp__udeck__…`, Codex by the tool alone, its server in the step's
    /// summary (`CodexSession.tool`).
    static func statusTail(_ activity: AgentActivity, steps: [FeedItem]) -> String? {
        let name: String
        switch activity {
        case .tool(let tool), .preparing(let tool): name = tool
        default: return nil
        }
        if name.hasPrefix("mcp__udeck__") { return nil }
        for item in steps.reversed() {
            guard case .tool(_, let step, let summary, let result) = item, result == nil, step == name else { continue }
            if summary == "udeck" { return nil }
            break
        }
        return name
    }

    /// «✦ собираю 0.9.40 · Bash»: the model's line and its step, when it said one.
    static func modelLine(_ conversation: Conversation, _ app: AgentsApp, now: Date = Date()) -> String? {
        guard let activity = conversation.current.activity, statusStands(for: activity),
              let said = app.shownStatus(conversation, now: now) else { return nil }
        return "✦ " + said + (statusTail(activity, steps: conversation.current.items).map { " · " + $0 } ?? "")
    }
}
