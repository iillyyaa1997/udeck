import Foundation
import Observation
import UDeckAgents

/// Who answers in a conversation.
public enum Provider: String, Sendable, CaseIterable {
    case claude, codex

    public var name: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        }
    }
}

/// One agent's session, whichever provider runs it: what the card and the
/// conversation need of it, read the same way for both.
@MainActor
public enum Agent {
    case claude(ChatSession)
    case codex(CodexSession)

    public var provider: Provider {
        switch self {
        case .claude: .claude
        case .codex: .codex
        }
    }

    public var title: String {
        switch self {
        case .claude(let session): session.title
        case .codex(let session): session.title
        }
    }

    public var titleSource: NameSource {
        switch self {
        case .claude(let session): session.titleSource
        case .codex(let session): session.titleSource
        }
    }

    /// Calls the session `text`, unless its name came from a stronger source.
    @discardableResult
    public func name(_ text: String, from source: NameSource) -> Bool {
        switch self {
        case .claude(let session): session.name(text, from: source)
        case .codex(let session): session.name(text, from: source)
        }
    }

    /// The session's key among the names this plugin keeps: its Claude
    /// session id or its Codex thread, once it has one.
    public var nameKey: String? {
        switch self {
        case .claude(let session): session.sessionID.map { ChatNames.key(.claude, $0) }
        case .codex(let session): session.threadID.map { ChatNames.key(.codex, $0) }
        }
    }

    public var items: [FeedItem] {
        switch self {
        case .claude(let session): session.items
        case .codex(let session): session.items
        }
    }

    public var state: ChatSession.State {
        switch self {
        case .claude(let session): session.state
        case .codex(let session): session.state
        }
    }

    public var isEnded: Bool { if case .ended = state { true } else { false } }

    public var waiting: Int {
        switch self {
        case .claude(let session): session.asks.count
        case .codex(let session): session.asks.count
        }
    }

    /// Messages sent while it worked that it has not taken yet.
    public var waitingMessages: [WaitingMessage] {
        switch self {
        case .claude(let session): session.waitingMessages
        case .codex(let session): session.waitingMessages
        }
    }

    /// Messages a stop cancelled before the agent took them.
    public var unsentMessages: [WaitingMessage] {
        switch self {
        case .claude(let session): session.unsentMessages
        case .codex(let session): session.unsentMessages
        }
    }

    /// The step stopped, the waiting messages sent at once — `together`, as
    /// one message (Codex starts its next turn with all of them anyway).
    public func sendNow(together: Bool = false) {
        switch self {
        case .claude(let session): session.sendNow(together: together)
        case .codex(let session): session.sendNow()
        }
    }

    /// The unsent messages sent again, oldest first.
    public func sendUnsent() {
        switch self {
        case .claude(let session): session.sendUnsent()
        case .codex(let session): session.sendUnsent()
        }
    }

    /// The unsent messages, taken out.
    public func takeUnsent() -> [WaitingMessage] {
        switch self {
        case .claude(let session): session.takeUnsent()
        case .codex(let session): session.takeUnsent()
        }
    }

    public func restoreUnsent(_ texts: [String]) {
        switch self {
        case .claude(let session): session.restoreUnsent(texts)
        case .codex(let session): session.restoreUnsent(texts)
        }
    }

    /// What it does now, while a turn runs.
    public var activity: AgentActivity? {
        switch self {
        case .claude(let session): session.activity
        case .codex(let session): session.activity
        }
    }

    /// The tokens that came back this turn.
    public var tokens: TurnTokens {
        switch self {
        case .claude(let session): session.tokens
        case .codex(let session): session.tokens
        }
    }

    public var turnStartedAt: Date? {
        switch self {
        case .claude(let session): session.turnStartedAt
        case .codex(let session): session.turnStartedAt
        }
    }

    /// Since when it does what it does now.
    public var activitySince: Date {
        switch self {
        case .claude(let session): session.activitySince
        case .codex(let session): session.activitySince
        }
    }

    /// When it last said anything.
    public var lastHeard: Date {
        switch self {
        case .claude(let session): session.lastHeard
        case .codex(let session): session.lastHeard
        }
    }

    public var models: [ModelChoice] {
        switch self {
        case .claude(let session): session.models.filter { $0.value != "default" }
        case .codex(let session): session.models
        }
    }

    public var effort: String? {
        switch self {
        case .claude(let session): session.effort
        case .codex(let session): session.effort
        }
    }

    public var contextPercent: Double? {
        switch self {
        case .claude(let session): session.context.map { max(0, min(100, $0.percent)) }
        case .codex(let session): session.contextPercent
        }
    }

    /// The model the session runs with, among those it offers.
    public var currentModel: ModelChoice? {
        switch self {
        case .claude(let session):
            let models = self.models
            if let chosen = session.chosenModel { return models.first { $0.value == chosen } }
            guard let model = session.model else { return nil }
            return models.first { $0.resolved == model || model.hasPrefix($0.resolved ?? "\u{0}") }
        case .codex(let session):
            let wanted = session.chosenModel ?? session.model
            return session.models.first { $0.value == wanted || $0.resolved == wanted }
        }
    }

    /// Whether its model can call the person (uDeck's `call`, 12-05).
    public var calls: Bool {
        switch self {
        case .claude(let session): session.calls
        case .codex(let session): session.calls
        }
    }

    /// The model's name, even when it is not among those offered.
    public var modelName: String? {
        if let current = currentModel { return current.name }
        switch self {
        case .claude(let session): return session.chosenModel ?? session.model.map(AgentsCard.prettyModel)
        case .codex(let session): return session.chosenModel ?? session.model
        }
    }

    public var lastAnswer: String {
        switch self {
        case .claude(let session): session.lastAnswer
        case .codex(let session): session.lastAnswer
        }
    }

    public var folder: URL {
        switch self {
        case .claude(let session): session.folder
        case .codex(let session): session.folder
        }
    }

    /// Sends a message: `shown` into the feed, `text` to the agent.
    public func send(_ shown: String, text: String? = nil, files: SentFiles = SentFiles(paths: [])) {
        let paths = (files.pictures + files.others).map(\.path)
        switch self {
        case .claude(let session): session.send(shown, payload: text, images: files.claudeImages(), files: paths)
        case .codex(let session): session.send(shown, text: text, pictures: files.pictures.map(\.path), files: paths)
        }
    }

    /// The files that went with the message `id`.
    public func files(of id: UUID) -> [String]? {
        switch self {
        case .claude(let session): session.attachments[id]
        case .codex(let session): session.attachments[id]
        }
    }

    public func interrupt() {
        switch self {
        case .claude(let session): session.interrupt()
        case .codex(let session): session.interrupt()
        }
    }

    public func close(grace: Duration = .seconds(5)) async {
        switch self {
        case .claude(let session): await session.close(grace: grace)
        case .codex(let session): await session.close(grace: grace)
        }
    }

    func note(_ text: String) {
        switch self {
        case .claude(let session): session.note(text)
        case .codex(let session): session.note(text)
        }
    }
}

/// What the card shows as one session: one feed over the agents that have
/// answered in it — Claude, Codex, or both in turn. Each provider keeps its
/// own native session, continued by its own id; switching hands the new one
/// what was said and done since it last took part, with the next message,
/// so a switch costs no turn of its own.
@MainActor
@Observable
public final class Conversation: Identifiable {
    public struct Handoff: Sendable, Equatable {
        public let to: Provider
        public let model: String
        public let messages: Int
        public let actions: Int
        public let tokens: Int
    }

    /// A stretch of the feed one provider answered, from `start` in its own
    /// items, up to `end` when another took over.
    struct Segment {
        let provider: Provider
        let start: Int
        var end: Int?
        let handoff: Handoff?
        let noteID = UUID()
    }

    public let id: UUID
    /// Whose what is typed into the field is (`InputRow.draft`): the chat's for
    /// as long as there is one — as it gets a session id, changes it, or is
    /// continued after a restart or from the history.
    @ObservationIgnored var draft: String
    public let folder: URL
    public private(set) var agents: [Provider: Agent] = [:]
    public private(set) var active: Provider
    private(set) var segments: [Segment]
    /// What the provider is handed with its next message, after a switch.
    @ObservationIgnored private var preamble: [Provider: String] = [:]
    /// What its model last said it does (`status`), with the turn it said it
    /// in: shown while that turn goes on (`AgentsApp.shownStatus`).
    public internal(set) var modelStatus: ModelStatus?
    /// The turn its model was last reminded to say what it does in: once a
    /// turn (`AgentsApp.nudge`).
    public internal(set) var nudgedTurn: Date?
    /// Its model called the person in the turn under way (`call`, 12-05):
    /// the turn's end is said then, not again at the end.
    public internal(set) var calledThisTurn = false
    /// A turn of the person's ended with no call, said by the net: the model
    /// is reminded once, at its next step (`nudge`).
    public internal(set) var remindCall = false
    /// The new chat its model offered last (`offer_fresh`), and how many
    /// messages had been sent when it was last reminded that it may.
    public internal(set) var freshOffer: FreshOffer?
    public internal(set) var freshNudged: Int?
    /// What came before the feed in memory, as far as the person scrolled up.
    var earlier = EarlierFeed()

    public init(_ agent: Agent, id: UUID = UUID()) {
        self.id = id
        draft = id.uuidString
        folder = agent.folder
        active = agent.provider
        segments = [Segment(provider: agent.provider, start: 0, end: nil, handoff: nil)]
        agents[agent.provider] = agent
    }

    public var current: Agent { agents[active]! }
    public var title: String { agents[segments[0].provider]?.title ?? current.title }
    /// The agent the conversation began with: its name is the conversation's.
    public var first: Agent { agents[segments[0].provider] ?? current }
    public var providers: Set<Provider> { Set(agents.keys) }

    public var claude: ChatSession? { if case .claude(let session)? = agents[.claude] { session } else { nil } }
    public var codex: CodexSession? { if case .codex(let session)? = agents[.codex] { session } else { nil } }

    /// The feed: each stretch's items, a note where one provider handed over
    /// to another, and — once more than one has answered — who said what.
    public var feed: [(item: FeedItem, label: String?)] {
        let several = agents.count > 1
        var out: [(FeedItem, String?)] = earlier.items.map { ($0, nil) }
        for segment in segments {
            if let handoff = segment.handoff {
                out.append((.note(id: segment.noteID, text: Self.noteText(handoff)), nil))
            }
            guard let items = agents[segment.provider]?.items else { continue }
            let end = min(segment.end ?? items.count, items.count)
            guard segment.start < end else { continue }
            for item in items[segment.start..<end] {
                switch item {
                case .assistant where several: out.append((item, segment.provider.name))
                default: out.append((item, nil))
                }
            }
        }
        // Last, the messages the agent has not taken yet: each goes up into
        // the feed where it takes them.
        for message in current.waitingMessages {
            out.append((.user(id: message.id, text: message.text), Self.waitingLabel))
        }
        if let claude, current.provider == .claude {
            for message in claude.startingMessages {
                out.append((.user(id: message.id, text: message.text), Self.startingLabel))
            }
        }
        // Then those a stop left unsent, until they are sent or put into the field.
        for message in unsentMessages {
            out.append((.user(id: message.id, text: message.text), Self.unsentLabel))
        }
        return out
    }

    /// Where the next page of what came before is; nil at the chat's beginning.
    var earlierNext: EarlierSource? {
        if earlier.begun { return earlier.next }
        return switch first {
        case .claude(let session): session.earlier
        case .codex(let session): session.earlier
        }
    }

    /// The label of a message the agent has not taken yet, for the card to
    /// put in words.
    static let waitingLabel = "\u{0}waiting"
    /// The label of a message a stop left unsent.
    static let unsentLabel = "\u{0}unsent"
    /// The label of a message waiting for the session to start.
    static let startingLabel = "\u{0}starting"

    /// The files that went with the message `id`, whichever agent has it.
    public func files(of id: UUID) -> [String]? {
        for agent in agents.values { if let files = agent.files(of: id) { return files } }
        return nil
    }

    /// Every provider's unsent messages, oldest provider first.
    public var unsentMessages: [WaitingMessage] {
        providersInOrder.flatMap { agents[$0]?.unsentMessages ?? [] }
    }

    /// The providers in the order they first answered here.
    private var providersInOrder: [Provider] {
        segments.reduce(into: [Provider]()) { if !$0.contains($1.provider) { $0.append($1.provider) } }
    }

    /// Text put back into the field, once, until the person sends from it
    /// (uDeck's `fill`, 0.9.19).
    public internal(set) var fill: (id: String, text: String)?

    /// «Отправить все»: the unsent messages go, oldest first, as if typed
    /// now one after another — the current provider's with their pictures;
    /// another's, after a switch, as text to the current one.
    public func sendUnsent() {
        for provider in providersInOrder where provider != active {
            for message in agents[provider]?.takeUnsent() ?? [] { send(message.text) }
        }
        current.sendUnsent()
    }

    /// «В поле»: the unsent messages' text into the field, one per line, for
    /// the person to edit and send as one.
    public func putUnsentIntoField() {
        let texts = providersInOrder.flatMap { (agents[$0]?.takeUnsent() ?? []).map(\.text) }
        guard !texts.isEmpty else { return }
        // A fill goes after what the field holds: only what is new this time.
        fill = ("unsent-" + UUID().uuidString, texts.joined(separator: "\n"))
    }

    /// `text` goes to the agent with the next message, before it — a new
    /// conversation carrying another's summary (the operator's «Новый
    /// разговор с итогом», 11-28).
    public func carry(_ text: String) {
        preamble[active] = text
    }

    /// What was said and done in the conversation, for another to carry —
    /// a new conversation of the same assistant, so not «another assistant».
    public var recap: String {
        Self.gap(since: nil, in: segments, agents: agents,
                 header: "[What was said and done in it — read it and continue from it:]").text
    }

    /// The handoff note's text, for the card to put in words.
    static func noteText(_ handoff: Handoff) -> String {
        "handoff:\(handoff.to.rawValue)|\(handoff.model)|\(handoff.messages)|\(handoff.actions)|\(handoff.tokens)"
    }

    /// `provider` answers from now on: `agent` when it has none here yet.
    /// What was said and done since it last took part is handed to it with
    /// the next message.
    public func switchTo(_ provider: Provider, agent: Agent?, model: String) {
        guard provider != active else { return }
        if let agent, agents[provider] == nil { agents[provider] = agent }
        guard let target = agents[provider] else { return }
        segments[segments.count - 1].end = current.items.count
        let gap = Self.gap(since: lastIndex(of: provider), in: segments, agents: agents)
        preamble[provider] = gap.text
        segments.append(Segment(provider: provider, start: target.items.count, end: nil,
                                handoff: Handoff(to: provider, model: model, messages: gap.messages,
                                                 actions: gap.actions, tokens: gap.text.count / 4)))
        active = provider
    }

    private func lastIndex(of provider: Provider) -> Int? {
        segments.lastIndex { $0.provider == provider }
    }

    /// The person's next message, with what the provider was handed.
    /// A message, and the files that go with it (`SentFiles`).
    public func send(_ text: String, files paths: [String] = []) {
        let files = SentFiles(paths: paths)
        // The files are drawn with the message (uDeck 0.9.23), not named in it.
        let (_, told) = files.message(text)
        let shown = text
        let handed = preamble.removeValue(forKey: active)
        current.send(shown, text: handed.map { $0 + "\n\n" + told } ?? (told == shown ? nil : told), files: files)
    }

    /// What happened in the segments after `since` — the provider's last
    /// stretch, or all of them for one new here — as text for it to read:
    /// the person's words, the answers, the operations in one line each.
    static func gap(since: Int?, in segments: [Segment], agents: [Provider: Agent], limit: Int = 16_000,
                    header: String = "[This conversation was carried on with another assistant. What was said and done "
                        + "since you last took part — read it and continue from it:]")
        -> (text: String, messages: Int, actions: Int)
    {
        var lines: [String] = []
        var messages = 0, actions = 0
        for segment in segments[((since ?? -1) + 1)...] {
            guard let items = agents[segment.provider]?.items else { continue }
            let end = min(segment.end ?? items.count, items.count)
            guard segment.start < end else { continue }
            for item in items[segment.start..<end] {
                switch item {
                case .user(_, let text):
                    messages += 1
                    lines.append("Person: " + text)
                case .assistant(_, let text, _):
                    messages += 1
                    lines.append(segment.provider.name + ": " + text)
                case .tool(_, let name, let summary, let result):
                    actions += 1
                    lines.append("(\(segment.provider.name) ran \(name)\(summary.isEmpty ? "" : " " + summary)"
                                 + "\(result?.isError == true ? " — it failed" : ""))")
                case .peer(_, let from, let text):
                    messages += 1
                    lines.append("Session «\(from)»: " + text)
                case .note:
                    continue
                }
            }
        }
        var body = lines.joined(separator: "\n")
        if body.count > limit {
            // Cut where a line starts, not in the middle of a command (11-30:
            // «…=,lstart=,command= | grep»).
            var tail = Substring(body.suffix(limit))
            if let newline = tail.firstIndex(of: "\n") { tail = tail[tail.index(after: newline)...] }
            body = "…\n" + tail
        }
        let text = header + "\n" + body + "\n[End of what happened meanwhile.]"
        return (text, messages, actions)
    }
}
