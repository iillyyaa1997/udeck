import Foundation
import Observation
import UDeckAgents

/// A message the person sent while the agent worked, not taken by it yet
/// (11-25). The feed shows it last, waiting, until the agent takes it — after
/// the step it is on, the same turn going on with it, as in the terminal; or,
/// with no step ahead, as the next turn — and it goes into the feed there.
public struct WaitingMessage: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let text: String
}

/// One line of a session's feed, as the chat draws it.
public enum FeedItem: Sendable, Equatable, Identifiable {
    case user(id: UUID, text: String)
    /// The model's words; `streaming` while they are still arriving.
    case assistant(id: UUID, text: String, streaming: Bool)
    /// A tool call, one line: its name and what it was given, then its result.
    case tool(id: String, name: String, summary: String, result: ToolOutcome?)
    /// Something said about the session rather than in it (resumed, stopped…).
    case note(id: UUID, text: String)
    /// A message another Claude session sent this one — not the person's
    /// (the operator, 11-30: «не понятные сообщения до сих пор от моего имени
    /// уходят»): who sent it, and what it says.
    case peer(id: UUID, from: String, text: String)

    public var id: String {
        switch self {
        case .user(let id, _), .assistant(let id, _, _), .note(let id, _), .peer(let id, _, _): id.uuidString
        case .tool(let id, _, _, _): "tool-" + id
        }
    }

    /// A user message's id, the key its files are kept by.
    public var uuid: UUID? {
        if case .user(let id, _) = self { id } else { nil }
    }
}

public struct ToolOutcome: Sendable, Equatable {
    public let isError: Bool
    /// The first lines of what the tool returned.
    public let preview: String
}

/// Something the agent waits on the user for: a permission, or questions.
public struct ChatAsk: Sendable, Equatable, Identifiable {
    public let requestID: String
    public let ask: ClaudePermissionAsk
    public var id: String { requestID }

    /// What the ask is about, in one line.
    public var summary: String { ToolSummary.of(name: ask.toolName, input: ask.input) }
}

/// A model the CLI offers: what to ask for, how to call it, and the effort
/// levels it takes (from `initialize`).
public struct ModelChoice: Sendable, Equatable {
    public let value: String
    public let name: String
    public let resolved: String?
    public let efforts: [String]

    public init(value: String, name: String, resolved: String? = nil, efforts: [String] = []) {
        self.value = value
        self.name = name
        self.resolved = resolved
        self.efforts = efforts
    }

    static func list(_ body: JSONValue) -> [ModelChoice] {
        (body["models"]?.array ?? []).compactMap { raw in
            guard let value = raw["value"]?.string else { return nil }
            return ModelChoice(value: value, name: raw["displayName"]?.string ?? value,
                               resolved: raw["resolvedModel"]?.string,
                               efforts: (raw["supportedEffortLevels"]?.array ?? []).compactMap(\.string))
        }
    }
}

/// The chat's view of one Claude Code session: the agent's lines turned into a
/// feed, its asks into cards, the user's input into messages — over any
/// AgentChannel, the process here or one the helper keeps.
@MainActor
@Observable
public final class ChatSession: Identifiable {
    public enum State: Sendable, Equatable {
        case starting
        case idle
        /// A turn is running.
        case working
        case ended(String)
    }

    public let id: UUID
    public let folder: URL
    /// Whose login the session runs on; a move starts it again on another.
    public internal(set) var account: ChatAccount
    /// Whether it is not known which of its account's folders its `claude`
    /// runs from: kept by a keeper that did not write it — not moved between
    /// folders then.
    @ObservationIgnored var folderUnknown = false
    public private(set) var state: State = .starting
    public private(set) var items: [FeedItem] = []
    public private(set) var asks: [ChatAsk] = []
    /// Claude Code's own id for the session, once it has said it.
    public private(set) var sessionID: String?
    public private(set) var model: String?
    /// The models the CLI offers, from `initialize`.
    public private(set) var models: [ModelChoice] = []
    /// Its commands and skills, from `initialize` (claude 2.1.332: 99 on the
    /// operator's account, each with a description, measured 11-27).
    public private(set) var commands: [AgentCommand] = []
    /// The model asked for here (a `value` of `models`), nil for the CLI's
    /// own choice.
    public internal(set) var chosenModel: String?
    /// Whether the session drives Chrome (`--chrome`): nil until it first
    /// starts, then the setting for new sessions decides (11-28).
    public internal(set) var chrome: Bool?
    /// The effort the session runs with, nil for the CLI's own; a change
    /// starts it again with `--effort`, continuing it.
    public internal(set) var effort: String?
    /// How full the context is, after the last turn.
    public private(set) var context: ClaudeContextUsage?
    /// The MCP servers' states by name, as the CLI last said them — at each
    /// turn's start, or when asked (`/mcp`, 11-28).
    public var mcpStates: [String: String] = [:]
    /// What `/mcp` shows, while it is open.
    public var mcp: McpPanel?
    /// The background tasks running now (`BackgroundTasks.swift`, 11-29).
    public internal(set) var backgroundTasks: [BackgroundTask] = []
    /// Every task started in this run, live or not: one moved to the
    /// background later is known by then.
    @ObservationIgnored var knownTasks: [String: BackgroundTask] = [:]
    /// What the turn waits for now — a command or an agent started in the
    /// foreground (`is_backgrounded` false) and not ended — by its id.
    @ObservationIgnored var foregroundTasks: [String: BackgroundTask] = [:]
    /// Those already asked to go to the background: asked once.
    @ObservationIgnored var backgroundAsked: Set<String> = []
    /// Whether a message written while the turn waits for a command puts the
    /// command in the background (setting `background_for_messages`).
    @ObservationIgnored public var backgroundsForMessages: () -> Bool = { true }
    /// Told when a step goes to the background for a message, for the log.
    @ObservationIgnored var onBackground: ((String) -> Void)?
    /// A task's last lines, when asked for (Вывод).
    public var taskOutputs: [String: String] = [:]
    /// Called when the live tasks change.
    @ObservationIgnored var onTasks: (() -> Void)?
    /// How the context goes: live, its line, what took the most, the cache,
    /// the compactions (`ContextTrack`).
    public internal(set) var contextTrack = ContextTrack()

    /// What the transcript says of the context, for a session continued:
    /// kept unless the session has told more since.
    public func restoreContext(_ track: ContextTrack) {
        // The card names the model before the CLI says it, at the first turn.
        if model == nil { model = track.model }
        guard contextTrack.isEmpty || contextTrack.points.isEmpty else { return }
        contextTrack = track
    }

    /// How full the context is now: after the last call, else as last asked.
    public var contextTokens: Int? { contextTrack.tokens ?? context?.tokens }
    /// When the running turn began, while one runs.
    public private(set) var turnStartedAt: Date?
    /// What it does now, while a turn runs.
    public private(set) var activity: AgentActivity? {
        didSet { if activity != oldValue { activitySince = Date() } }
    }
    /// Since when it does what it does: the step's own time.
    public private(set) var activitySince = Date()
    /// When the CLI last said anything at all. While the model thinks it
    /// says how many tokens about every second (measured 11-27), so a long
    /// silence outside a running tool is the CLI's, not the model's.
    public private(set) var lastHeard = Date()
    /// The tokens that came back this turn.
    public private(set) var tokens = TurnTokens()
    @ObservationIgnored private var retries = 0
    /// The person's messages sent while a turn ran that the CLI has not
    /// taken yet, oldest first. The CLI takes one after the step it is on and
    /// the same turn goes on with it, or, with no step ahead, as the next
    /// turn; its echo says when. Measured with claude 2.1.332 on 11-25: the
    /// echo right after the step's result, the answer heeding it, one result
    /// for both — and the next turn, after the result, when the answer was
    /// already being written.
    public private(set) var waitingMessages: [WaitingMessage] = []
    /// Whether the CLI is in a turn: from the echo of a message it took to
    /// the turn's result.
    public private(set) var inTurn = false
    public var title: String
    /// Where `title` came from: a weaker source does not replace it.
    public internal(set) var titleSource: NameSource

    /// Told of every new ask, and of every turn that finished (with its last
    /// words): for a notification when nobody is looking.
    @ObservationIgnored public var onAsk: ((ChatAsk) -> Void)?
    @ObservationIgnored public var onTurnFinished: ((String) -> Void)?
    /// A compaction was sent in this pause (11-29): not sent again until the
    /// person writes — stopped, it would come back with the very next turn's
    /// end, and Stop could not stop it (the operator: «не отменяется»).
    @ObservationIgnored public var compactedInThePause = false
    /// The turn under way is that compaction: a message of the person's does
    /// not wait for it — it is stopped, and the message goes at once. 12-04: a
    /// chat of 874k tokens compacted for half an hour, «1 пробуй» waiting
    /// behind it — the operator: «А еще у меня заела сессия».
    @ObservationIgnored public var compactingInThePause = false
    /// When the person last stopped it so: none is begun in a pause again for
    /// a while — each would be a call on the whole context, stopped again by
    /// the next message (the peer's reading, 12-04).
    @ObservationIgnored public var pauseCompactStopped: Date?
    /// Told when what identifies the session changes (Claude's id, the title),
    /// for whoever keeps it on disk.
    @ObservationIgnored public var onRecord: (() -> Void)?
    /// Told what the account's limits are: a window as the CLI reports it
    /// during a turn, and the whole picture after each (`get_usage`).
    @ObservationIgnored public var onRateLimit: ((ClaudeRateLimit) -> Void)?
    /// With the account it was asked of: the session may be on another by
    /// the time the answer comes.
    @ObservationIgnored public var onUsage: ((ClaudeUsage, ChatAccount) -> Void)?
    /// Told when a turn stopped at the account's limit, with when it resets
    /// if the CLI said: the message it stopped at is `lastSent`.
    @ObservationIgnored public var onLimit: ((Date?) -> Void)?
    /// A message as sent: as shown, as told, and its pictures.
    public typealias Sent = (text: String, payload: String?, images: [(mediaType: String, base64: String)])
    /// The last message sent, as shown and as told: what to send again
    /// where the session goes on after a limit.
    public private(set) var lastSent: Sent?
    /// A limit the CLI said it refused this turn over.
    @ObservationIgnored private var refused: ClaudeRateLimit?
    /// Whether the turn under way was begun by the CLI itself — for a
    /// background task's notice — not by a message of ours: stopped at a
    /// limit, nothing of the person's is sent again where it goes on (12-01).
    public private(set) var turnByCLI = false
    /// A message of ours went in during the turn under way — it began it, or
    /// waited and went in: the person had a hand in it (12-05, a turn's end
    /// said by the net when the model did not call).
    public private(set) var sentDuringTurn = false
    /// Its `claude` has uDeck's `call` (12-05): started with it, or kept by a
    /// keeper that says so. One started before cannot call — every turn's
    /// end is said for it, as before.
    public var calls = false
    /// A wait this long before the CLI calls again after a 429 is the
    /// account's limit, said or not: claude waits 6 h at a week's limit
    /// (21 600 000 ms, measured 12-01), seconds when it is only throttled.
    static let limitRetryMs = 10 * 60 * 1000.0

    /// Messages a stop cancelled before the agent took them — the person's
    /// Stop, or the account's limit: kept, oldest first, until they are sent
    /// again or put back into the field. Never dropped (the operator, 11-26:
    /// «Терять сообщения нельзя»).
    public private(set) var unsentMessages: [WaitingMessage] = []
    /// What each waiting or unsent message is told, with its pictures: sent
    /// again as it was.
    @ObservationIgnored private var outgoing: [UUID: (told: String, images: [(mediaType: String, base64: String)])] = [:]
    /// The files that went with each message, by its id: drawn with it.
    public private(set) var attachments: [UUID: [String]] = [:]
    /// Messages written while the session starts or starts again — a new
    /// effort, another login: they go once it is up. 11-27 one written while
    /// a new effort restarted the session went to the closed process and was
    /// lost, «not sent: the session has ended».
    public private(set) var startingMessages: [WaitingMessage] = []
    /// Why the running turn is being stopped, until its result comes.
    @ObservationIgnored private(set) var stopping: Stop?
    /// Messages that waited behind a turn stopped at the limit: sent after
    /// it where the session goes on, or unsent when it cannot go on now.
    @ObservationIgnored private var heldAtLimit: [WaitingMessage] = []
    enum Stop { case person, limit, now, together }

    /// Messages sent from here that the CLI has not repeated back yet, oldest
    /// first, with the waiting message each is, if it waits: an echo of one
    /// says the CLI took it; any other echo is the conversation read back
    /// after a restart.
    @ObservationIgnored private var unconfirmed: [(told: String, waiting: UUID?)] = []
    /// A built-in command answered in this turn: what it printed came, or the
    /// conversation was compacted by `/compact`. Its result counts no turns
    /// and the CLI repeats no `/command` back (claude 2.1.332, measured 11-27:
    /// `/cost`, `/compact`), so this is what ends its turn.
    @ObservationIgnored private var commandAnswered = false
    /// The conversation was compacted in this turn: the CLI then says the last
    /// command's output again (measured 11-27), not to be drawn twice.
    @ObservationIgnored private var compactedInTurn = false

    @ObservationIgnored private var connection: ClaudeCodeConnection?
    @ObservationIgnored private var reader: Task<Void, Never>?
    /// Which start the reader belongs to: a session started again (a new
    /// effort, another login) must not be ended by the old process exiting.
    @ObservationIgnored private var generation = 0
    /// The streaming answer's item, while one is arriving.
    @ObservationIgnored private var streamingIndex: Int?

    public init(id: UUID = UUID(), folder: URL, account: ChatAccount, title: String? = nil,
                titleSource: NameSource? = nil, resumeID: String? = nil, history: [FeedItem] = [])
    {
        self.id = id
        self.folder = folder
        self.account = account
        self.title = title ?? folder.lastPathComponent
        self.titleSource = titleSource ?? (title == nil ? .folder : .firstWords)
        self.sessionID = resumeID
        self.items = history
        if resumeID != nil, !history.isEmpty { items.append(.note(id: UUID(), text: "resumed")) }
    }

    /// Calls the session `text`, unless its name came from a stronger
    /// source; true when it changed.
    @discardableResult
    public func name(_ text: String, from source: NameSource) -> Bool {
        guard source >= titleSource, !text.isEmpty, text != title || source != titleSource else { return false }
        title = text
        titleSource = source
        onRecord?()
        return true
    }

    /// Starts the agent over `channel` and says hello to it — or, for an agent
    /// already running (`reattached`, after uDeck restarted and the helper kept
    /// it), only listens: the channel replays what the session said, and the
    /// feed, the asks still open and the turn under way are rebuilt from it.
    public func start(channel: any AgentChannel, reattached: Bool = false) async {
        generation += 1
        let mine = generation
        reader?.cancel()
        foregroundTasks.removeAll()
        backgroundAsked.removeAll()
        let connection = ClaudeCodeConnection(channel: channel)
        self.connection = connection
        await connection.start()
        let events = connection.events
        reader = Task { [weak self] in
            for await event in events {
                guard self?.generation == mine else { return }
                self?.receive(event)
            }
            if self?.generation == mine { self?.ended() }
        }
        if reattached {
            if state == .starting { state = .idle }
            // Asked again at once, even mid-turn: until a turn ended the card
            // had no context and no limits (12-06, after an install: «А почему
            // пропало лимиты и контекст?»).
            refreshContext()
            refreshUsage()
            sendWhatWaitedForTheStart()
            return
        }
        do {
            let answer = try await connection.request({ ClaudeOutbound.initialize(id: $0) }, timeout: .seconds(60))
            let offered = ModelChoice.list(answer.body)
            if !offered.isEmpty { models = offered }
            commands = AgentCommand.claude(answer.body)
            if state == .starting { state = .idle }
            refreshContext()
            sendWhatWaitedForTheStart()
        } catch {
            state = .ended("could not start: \(error)")
            unsentMessages += startingMessages
            startingMessages.removeAll()
        }
    }

    /// Says the session is starting again — a new effort, another login —
    /// and why, in the feed. The caller closes and starts it.
    /// The conversation read back from its transcript, put before what the
    /// session has said since: read off the main thread, as a transcript can
    /// be a hundred megabytes.
    /// Where what came before its history is, when there is more.
    public internal(set) var earlier: EarlierSource?

    func prependHistory(_ history: [FeedItem]) {
        guard !history.isEmpty else { return }
        items = history + [.note(id: UUID(), text: "resumed")] + items.filter {
            if case .note(_, "loading-history") = $0 { false } else { true }
        }
    }

    func beginRestart(_ note: String) {
        // The process about to be closed is no longer this session's: its
        // reader ending must not end the session started again after it.
        generation += 1
        state = .starting
        turnStartedAt = nil
        activity = nil
        inTurn = false
        commandAnswered = false
        compactedInTurn = false
        stopping = nil
        asks.removeAll()
        items.append(.note(id: UUID(), text: note))
    }

    /// Switches the model in the running session (`set_model`).
    public func switchModel(to value: String) {
        guard let connection, !isEnded else { return }
        Task {
            do {
                let answer = try await connection.request({ ClaudeOutbound.setModel(id: $0, value) }, timeout: .seconds(20))
                if answer.succeeded {
                    chosenModel = value
                    note("model:" + value)
                } else {
                    note("model-failed:" + value)
                }
            } catch {
                note("model-failed:" + value)
            }
        }
    }

    /// Asks how full the context is (`get_context_usage`).
    /// Asks what the account's limits are now (`get_usage`, which spends
    /// nothing).
    func refreshUsage() {
        guard let connection, !isEnded else { return }
        let asked = account
        Task {
            guard let answer = try? await connection.request({ ClaudeOutbound.usage(id: $0) }, timeout: .seconds(20)),
                  answer.succeeded else { return }
            onUsage?(ClaudeUsage(answer.body), asked)
        }
    }

    /// Whether what a failed turn said is the account's limit.
    nonisolated static func isLimit(_ text: String) -> Bool {
        let text = text.lowercased()
        return text.contains("limit") && (text.contains("reached") || text.contains("hit your") || text.contains("resets"))
    }

    /// When a limit resets, from what the CLI said: `…|<epoch seconds>`.
    nonisolated static func resetTime(_ text: String) -> Date? {
        guard let tail = text.split(separator: "|").last, let seconds = Double(tail), seconds > 1_000_000_000 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// A control request of `/mcp`'s, its answer's body; nil without one.
    func ask(_ build: @Sendable @escaping (String) -> JSONValue, timeout: Duration = .seconds(20)) async -> JSONValue? {
        guard let connection, !isEnded,
              let answer = try? await connection.request(build, timeout: timeout), answer.succeeded else { return nil }
        return answer.body
    }

    func refreshContext() {
        guard let connection, !isEnded else { return }
        Task {
            guard let answer = try? await connection.request({ ClaudeOutbound.contextUsage(id: $0) }, timeout: .seconds(20)),
                  answer.succeeded else { return }
            let usage = ClaudeContextUsage(answer.body)
            if usage.window > 0 {
                context = usage
                contextTrack.measured(usage.tokens, at: Date())
            }
        }
    }

    // MARK: - From the user

    /// Sends a message; while a turn runs it waits for the CLI to take it,
    /// after the step it is on, as in the terminal.
    /// `payload`, when given, is what the agent is told instead of what the
    /// feed shows — the conversation so far, when it has just been handed
    /// over.
    public func send(_ text: String, payload: String? = nil, images: [(mediaType: String, base64: String)] = [],
                     files: [String] = []) {
        send(text, payload: payload, images: images, files: files, again: false)
    }

    /// The message a turn stopped at, sent again where the session goes on —
    /// already in the feed, so not put there twice.
    public func sendAgain() {
        sendAgain(lastSent)
    }

    /// `message` sent again — the one a turn stopped at, taken before the
    /// session started again: what it sends as it starts (the note of its
    /// stopped tasks) is not it (12-01: the note went twice, the person's
    /// message not at all).
    public func sendAgain(_ message: Sent?) {
        guard let message else { return }
        send(message.text, payload: message.payload, images: message.images, files: [], again: true)
    }

    private func send(_ text: String, payload: String?, images: [(mediaType: String, base64: String)],
                      files: [String] = [], again: Bool) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !files.isEmpty, !isEnded else { return }
        let told = payload ?? text
        let id = UUID()
        compactedInThePause = false
        if !files.isEmpty { attachments[id] = files }
        // Starting, or starting again: it waits for the session to be up.
        if state == .starting || connection == nil {
            startingMessages.append(WaitingMessage(id: id, text: text))
            outgoing[id] = (told, images)
            return
        }
        guard let connection else { return }
        let waits = state == .working && !again
        if waits, compactingInThePause {
            // Not given to the CLI behind the compaction: stopped, it would
            // drop it with what is queued — it goes once the stop is done.
            waitingMessages.append(WaitingMessage(id: id, text: text))
            outgoing[id] = (told, images)
            pauseCompactStopped = Date()
            stop(.now)
            return
        }
        if waits {
            waitingMessages.append(WaitingMessage(id: id, text: text))
            outgoing[id] = (told, images)
        } else {
            if !again { items.append(.user(id: id, text: text)) }
            lastSent = (text, payload, images)
            turnByCLI = false
        }
        unconfirmed.append((told, waits ? id : nil))
        sentDuringTurn = true
        state = .working
        beginTurnClock()
        if titleSource < .firstWords, let words = ChatNames.firstWords(text) { name(words, from: .firstWords) }
        Task {
            do {
                try await connection.send(ClaudeOutbound.userMessage(told, images: images))
            } catch {
                self.notSent(id, text: text, told: told, images: images)
            }
        }
        if waits { freeTheTurn() }
    }

    /// A command or an agent the turn waits for, running this long while a
    /// message waits behind it, goes to the background: a quick step is left
    /// to end by itself, the message taken after it as ever.
    static var backgroundAfter: TimeInterval = 15

    /// A message waits behind a long step: the step goes to the background —
    /// it goes on, nothing is cut — and the CLI takes the message at once.
    /// The operator, 12-04, of a chat whose answer waited behind a long
    /// command: «лучше если бы это уходило в бекграунд», «обрывать я тоже не
    /// хочу». A step not that old yet is looked at again when it is.
    func freeTheTurn(now: Date = Date()) {
        guard state == .working, !waitingMessages.isEmpty, stopping == nil, let connection,
              backgroundsForMessages() else { return }
        let waitedFor = foregroundTasks.values.filter { !backgroundAsked.contains($0.id) }
        let due = waitedFor.filter { now.timeIntervalSince($0.startedAt) >= Self.backgroundAfter }
        for task in due.sorted(by: { $0.startedAt < $1.startedAt }) {
            backgroundAsked.insert(task.id)
            note("to-background:" + task.description)
            onBackground?(task.description)
            Task {
                _ = try? await connection.request({ ClaudeOutbound.backgroundTasks(id: $0, toolUseID: task.toolUseID) },
                                                  timeout: .seconds(20))
            }
        }
        let later = waitedFor.filter { now.timeIntervalSince($0.startedAt) < Self.backgroundAfter }
        guard let soonest = later.map({ $0.startedAt.addingTimeInterval(Self.backgroundAfter) }).min() else { return }
        let turn = generation
        Task {
            try? await Task.sleep(for: .seconds(max(0.2, soonest.timeIntervalSinceNow)))
            guard self.generation == turn else { return }
            self.freeTheTurn()
        }
    }

    /// A message the CLI could not be given: unsent, to be sent again — not
    /// shown as sent and lost — and the card not left saying «working».
    private func notSent(_ id: UUID, text: String, told: String, images: [(mediaType: String, base64: String)]) {
        if let at = unconfirmed.firstIndex(where: { $0.told == told }) { unconfirmed.remove(at: at) }
        items.removeAll { $0.id == id.uuidString }
        waitingMessages.removeAll { $0.id == id }
        unsentMessages.append(WaitingMessage(id: id, text: text))
        outgoing[id] = (told, images)
        if unconfirmed.isEmpty, !inTurn, state == .working {
            state = .idle
            turnStartedAt = nil
            activity = nil
        }
        note("not-sent")
    }

    /// The session is up: what was written while it started goes now.
    private func sendWhatWaitedForTheStart() {
        let held = startingMessages
        startingMessages.removeAll()
        resend(held)
    }

    /// Stops the running turn, and with it the messages waiting: they stay
    /// in the feed, unsent, for the person to send or put back into the field
    /// (the operator's «2» and «1», 11-26).
    public func interrupt() { stop(.person) }

    /// Told when the CLI takes no stop: it answers none in `stopAnswer`, or
    /// Stop is pressed again `stopAgainAfter` after it was asked and the turn
    /// still runs — the program hangs, and the plugin starts it again. 12-04:
    /// one hung in a compaction for 45 minutes, ■ pressed many times — the
    /// operator: «■ не работает».
    @ObservationIgnored public var onHung: (() -> Void)?
    static var stopAnswer: Duration = .seconds(30)
    static var stopAgainAfter: TimeInterval = 5
    @ObservationIgnored private var stopAsked: Date?

    private func stop(_ reason: Stop) {
        guard let connection, state == .working else { return }
        // Hung only when nothing at all has come from it since the stop was
        // asked: a busy Mac answers late, and starting it again would end its
        // background tasks (the peer's reading, 12-04).
        if stopping != nil {
            if let asked = stopAsked, Date().timeIntervalSince(asked) >= Self.stopAgainAfter, lastHeard < asked { onHung?() }
            return
        }
        stopping = reason
        stopAsked = Date()
        let asked = generation
        // Without `cancel_queued` the CLI runs what is queued right after the
        // stop (measured 11-26): the messages written while it waited at a
        // limit went to the same limit, and Stop seemed to do nothing.
        Task {
            do {
                _ = try await connection.request({ ClaudeOutbound.interrupt(id: $0, cancelQueued: true) }, timeout: Self.stopAnswer)
            } catch {
                // No answer, and the turn goes on: the program hangs.
                if generation == asked, stopping != nil, state == .working, let at = stopAsked, lastHeard < at { onHung?() }
            }
        }
    }

    /// Started again after it hung: what waited for it — never taken — is
    /// the person's to send again, not lost.
    func startsAgainHung() {
        unsentMessages += waitingMessages
        waitingMessages.removeAll()
        unconfirmed.removeAll()
        stopAsked = nil
        beginRestart("hung")
    }

    /// «Отправить сейчас» (the operator's «1», 11-27): the step the agent is
    /// on is stopped, and the messages waiting go at once, oldest first — the
    /// first a turn, the rest after its steps. `together` (11-29: «если
    /// сообщений несколько то чтобы можно было отправить сразу все»): all of
    /// them one message, read at once.
    public func sendNow(together: Bool = false) {
        guard !waitingMessages.isEmpty else { return }
        stop(together && waitingMessages.count > 1 ? .together : .now)
    }

    /// The unsent messages sent again, oldest first, as if typed now one
    /// after another: the first starts a turn, the rest wait for their step.
    public func sendUnsent() {
        let messages = unsentMessages
        unsentMessages.removeAll()
        resend(messages)
    }

    /// The messages as one, in their order, a blank line between them: what
    /// the CLI is told of each, their pictures and files all with it.
    private func resendTogether(_ messages: [WaitingMessage]) {
        var shown: [String] = []
        var told: [String] = []
        var images: [(mediaType: String, base64: String)] = []
        var files: [String] = []
        for message in messages {
            let sent = outgoing.removeValue(forKey: message.id)
            shown.append(message.text)
            told.append(sent?.told ?? message.text)
            images += sent?.images ?? []
            files += attachments.removeValue(forKey: message.id) ?? []
        }
        let text = shown.joined(separator: "\n\n")
        let payload = told.joined(separator: "\n\n")
        send(text, payload: payload == text ? nil : payload, images: images, files: files, again: false)
    }

    private func resend(_ messages: [WaitingMessage]) {
        for message in messages {
            let sent = outgoing.removeValue(forKey: message.id)
            let payload = sent.flatMap { $0.told == message.text ? nil : $0.told }
            send(message.text, payload: payload, images: sent?.images ?? [],
                 files: attachments.removeValue(forKey: message.id) ?? [], again: false)
        }
    }

    /// Where the session goes on after a limit: the message it stopped at
    /// again, then those that waited behind it, in order.
    public func sendAgainAfterLimit(_ stopped: Sent?) {
        sendAgain(stopped)
        let held = heldAtLimit
        heldAtLimit.removeAll()
        resend(held)
    }

    /// No account to go on under now: the messages that waited behind the
    /// stopped one are the person's to send.
    public func keepHeldAsUnsent() {
        unsentMessages += heldAtLimit
        heldAtLimit.removeAll()
    }

    /// The unsent messages, taken out — to be put back into the field.
    public func takeUnsent() -> [WaitingMessage] {
        let messages = unsentMessages
        unsentMessages.removeAll()
        for message in messages { outgoing[message.id] = nil }
        return messages
    }

    /// Unsent messages kept on disk, back after the plugin started again.
    public func restoreUnsent(_ texts: [String]) {
        unsentMessages += texts.map { WaitingMessage(id: UUID(), text: $0) }
    }

    public enum Answer: Sendable, Equatable {
        case allow
        /// Allow, and the rule the CLI proposed for next time.
        case allowAlways
        case deny
        /// AskUserQuestion: question text → chosen option labels.
        case choices([String: [String]])
    }

    public func answer(_ ask: ChatAsk, with answer: Answer) {
        guard let connection else { return }
        asks.removeAll { $0.requestID == ask.requestID }
        if activity == .asking, asks.isEmpty { activity = .tool(ask.ask.toolName) }
        let message: JSONValue
        switch answer {
        case .allow: message = ClaudeOutbound.allow(ask.requestID, input: ask.ask.input)
        case .allowAlways: message = ClaudeOutbound.allow(ask.requestID, input: ask.ask.input, rules: ask.ask.suggestions)
        case .deny: message = ClaudeOutbound.deny(ask.requestID, message: "The user declined.")
        case .choices(let chosen): message = ClaudeOutbound.answers(ask.requestID, to: ask.ask, chosen: chosen)
        }
        Task { try? await connection.send(message) }
    }

    /// Ends the session the way closing the terminal would: stdin closed, the
    /// CLI finishes and exits. It can be resumed later by its id.
    /// The running `claude`'s process id, for the tests.
    var processIdentifier: Int32? { connection?.processIdentifier }

    public func close(grace: Duration = .seconds(5)) async {
        guard let connection else { return }
        _ = await connection.close(grace: grace)
    }

    public var isEnded: Bool { if case .ended = state { true } else { false } }

    /// The session could not start at all (no `claude`, a folder gone).
    public func fail(_ reason: String) {
        state = .ended(reason)
        // Said in the feed too: a card's placeholder has no room for why.
        items.append(.note(id: UUID(), text: reason))
    }

    // MARK: - From the agent

    func receive(_ event: ClaudeInbound) {
        lastHeard = Date()
        switch event {
        case .sessionStarted(let info, _):
            let changed = sessionID != info.sessionID
            sessionID = info.sessionID
            model = info.model
            if !info.mcpServers.isEmpty { mcpStates = info.mcpServers }
            if changed { onRecord?() }
        case .partial(let event, _):
            turnUnderWay()
            follow(event)
            guard event.parentToolUseID == nil, case .text(let delta)? = event.delta else { return }
            appendStreaming(delta)
        case .assistant(let message, _):
            guard message.parentToolUseID == nil else { return }
            if message.localCommand != nil {
                if compactedInTurn { return }
                commandAnswered = true
            } else {
                turnUnderWay()
            }
            if let usage = message.usage, message.localCommand == nil, usage.prompt > 0 {
                contextTrack.call(usage, at: Date())
            }
            for block in message.blocks {
                switch block {
                case .text(let text):
                    finishStreaming(with: text)
                case .toolUse(let id, let name, let input):
                    finishStreaming(with: nil)
                    activity = .tool(name)
                    let summary = ToolSummary.of(name: name, input: input)
                    items.append(.tool(id: id, name: name, summary: summary, result: nil))
                    contextTrack.tool(id: "tool-" + id, label: summary.isEmpty ? name : name + " " + summary)
                case .thinking, .other:
                    continue
                }
            }
        case .userEcho(let text, _):
            // A skill's slash command comes back in the CLI's form —
            // `<command-message>…<command-name>/name</command-name>
            // <command-args>…` — not as typed: taken all the same, or the
            // session «worked» until the next restart (12-01: «Работает
            // 36:12» after «/planning-workflow если есть вопросы задавай»).
            let typed = SessionHistory.typedCommand(text)
            if let index = unconfirmed.firstIndex(where: { $0.told == text || $0.told == typed }) {
                taken(at: index)
            } else {
                // Not one of ours: the conversation read back from the journal,
                // or what the CLI itself put in — a background task's notice,
                // which was drawn as the person's message (the operator, 11-27:
                // «не понимаю почему они идут от меня, а я их не отправлял»).
                finishStreaming(with: nil)
                switch SessionHistory.spoken(text) {
                case .said(let words): items.append(.user(id: UUID(), text: words))
                case .peer(let from, let words): items.append(.peer(id: UUID(), from: from, text: words))
                case .compacted: items.append(.note(id: UUID(), text: "compacted"))
                case .machine:
                    if let task = Self.taskNotice(text) { items.append(.note(id: UUID(), text: "task:" + task)) }
                    if let report = Self.handBack(text) { items.append(.note(id: UUID(), text: "report:" + report)) }
                    if text.hasPrefix("<local-command-stdout>") { commandAnswered = true }
                }
                if state == .idle { turnByCLI = true }
                state = .working
                beginTurnClock()
            }
            inTurn = true
        case .toolResults(let results, let raw):
            // What the CLI put in place of a compacted conversation: kept, to
            // be read where the feed marks the compaction.
            if results.isEmpty, raw["isSynthetic"]?.bool == true,
               let text = raw["message"]?["content"]?.string ?? raw["message"]?["content"]?[0]?["text"]?.string,
               SessionHistory.spoken(text) == .compacted {
                contextTrack.summary(text)
            }
            if !results.isEmpty { turnUnderWay() }
            if !results.isEmpty, state == .working { activity = .requesting }
            for result in results {
                // A tool's result answers the ask about it, whoever answered.
                asks.removeAll { $0.ask.toolUseID == result.toolUseID }
                guard let index = items.lastIndex(where: { $0.id == "tool-" + result.toolUseID }),
                      case .tool(let id, let name, let summary, _) = items[index]
                else { continue }
                let preview = result.text.split(separator: "\n", omittingEmptySubsequences: false).prefix(6)
                    .joined(separator: "\n")
                items[index] = .tool(id: id, name: name, summary: summary,
                                     result: ToolOutcome(isError: result.isError, preview: String(preview.prefix(600))))
            }
        case .turnFinished(let result, _):
            finishStreaming(with: nil)
            // After a resume, or a background task's notice, the CLI reports a
            // result of zero turns before the real one (spec §10.20): it ends
            // nothing of the user's.
            let stopped = stopping
            // A built-in command's result: the command is taken, and answered.
            var answered = false
            if result.turns == 0, commandAnswered, let index = unconfirmed.firstIndex(where: { $0.told.hasPrefix("/") }) {
                taken(at: index)
                answered = true
            }
            commandAnswered = false
            guard stopped != nil || result.turns > 0 || answered || (!inTurn && unconfirmed.isEmpty) else { return }
            stopping = nil
            inTurn = false
            compactedInTurn = false
            foregroundTasks.removeAll()
            backgroundAsked.removeAll()
            // A stop cancelled what the CLI had not taken: unsent now.
            var now: [WaitingMessage] = []
            if stopped != nil {
                unconfirmed.removeAll()
                switch stopped {
                case .limit: heldAtLimit += waitingMessages
                case .now, .together: now = waitingMessages
                default: unsentMessages += waitingMessages
                }
                waitingMessages.removeAll()
            }
            // Stopped at the account's limit: not an error to read, but a
            // session to go on elsewhere, or later (`onLimit`).
            let limit = result.isError && (refused != nil || Self.isLimit(result.result))
            let resets = refused?.usage.resetsAt ?? Self.resetTime(result.result)
            refused = nil
            if result.isError, !result.result.isEmpty, !limit { note(result.result) }
            if stopped == .person, !limit { note("stopped") }
            // A message the CLI has not taken yet starts the next turn: the
            // session works on until it has.
            compactingInThePause = false
            if unconfirmed.isEmpty, !isEnded {
                state = .idle
                turnStartedAt = nil
                activity = nil
                contextTrack.turnEnded(at: Date(), costUSD: result.costUSD, durationMs: result.durationMs, apiMs: result.apiMs)
                refreshContext()
                refreshUsage()
                if limit {
                    sentDuringTurn = false
                    onLimit?(resets)
                } else if !now.isEmpty {
                    // Stopped to send them: they go now, a turn of their own —
                    // as one message when asked.
                    sentDuringTurn = false
                    if stopped == .together { resendTogether(now) } else { resend(now) }
                } else {
                    keepHeldAsUnsent()
                    onTurnFinished?(lastAnswer)
                    sentDuringTurn = false
                }
            }
        case .request(let request):
            if let permission = request.permission {
                let ask = ChatAsk(requestID: request.requestID, ask: permission)
                asks.append(ask)
                activity = .asking
                onAsk?(ask)
            }
        case .cancelled(let requestID, _):
            asks.removeAll { $0.requestID == requestID }
        case .rateLimit(let limit, _):
            onRateLimit?(limit)
            if limit.status == "rejected" {
                refused = limit
                // claude 2.1.332 does not end a turn at a limit: it waits for
                // the reset — hours, a week's — saying «retry» every 30 s, and
                // the card said «Working» all along (measured 11-26). Stopped
                // here, the turn goes on under another account, or later. So
                // does one the CLI began on its own for a background task's
                // notice, which it says the limit in before any echo (12-01:
                // three chats drawn ready for two hours, claude retrying in 6 h).
                turnUnderWay()
                stop(.limit)
            }
        case .system(let subtype, let raw) where subtype.hasPrefix("task_") || subtype == "background_tasks_changed":
            followTasks(subtype, raw)
        case .system("status", let raw) where state == .working:
            switch raw["status"]?.string {
            case "requesting": activity = .requesting
            case "compacting": activity = .compacting
            default: return
            }
        case .system("compact_boundary", let raw):
            // Said where it happened, and how full the context is now — not
            // after the next turn (the operator, 11-27: «79%» after /compact).
            compactedInTurn = true
            if raw["compact_metadata"]?["trigger"]?.string == "manual" { commandAnswered = true }
            contextTrack.compacted(at: Date(), from: raw["compact_metadata"]?["pre_tokens"]?.int)
            items.append(.note(id: UUID(), text: "compacted:\(contextTrack.compactions.count - 1)"))
            if state == .working { activity = .requesting }
            refreshContext()
        case .system("api_retry", let raw):
            // The call failed and the CLI tries again: said, not «working» —
            // in a turn it began on its own too.
            turnUnderWay()
            retries += 1
            let delayMs = raw["retry_delay_ms"]?.number
            let delay = delayMs.map { Date().addingTimeInterval($0 / 1000) }
            activity = .retrying(status: raw["error_status"]?.int, error: raw["error"]?.string ?? "",
                                 attempt: raw["attempt"]?.int ?? retries, next: delay)
            // Hours to wait after a 429 are the account's limit, said or not —
            // attached again in the middle of such a turn, only «retry» comes.
            if refused == nil, raw["error_status"]?.int == 429, let delayMs, delayMs >= Self.limitRetryMs {
                refused = ClaudeRateLimit(["status": "rejected",
                                           "resetsAt": .number(Date().addingTimeInterval(delayMs / 1000).timeIntervalSince1970)])
                stop(.limit)
            }
        case .system("thinking_tokens", let raw):
            // Thinking comes as empty deltas; its size comes here instead.
            tokens.thought(raw["estimated_tokens_delta"]?.int ?? 0)
        case .other("keeper", let raw) where raw["subtype"]?.string == "attached":
            // Attached again to a `claude` its keeper kept (11-29): whether a
            // turn is under way, and its models and commands, as `initialize`
            // answered them when it started.
            if let body = raw["init"] {
                let offered = ModelChoice.list(body)
                if !offered.isEmpty { models = offered }
                let listed = AgentCommand.claude(body)
                if !listed.isEmpty { commands = listed }
            }
            if raw["turn"]?.bool == true, state != .working {
                state = .working
                inTurn = true
                beginTurnClock()
            }
        case .response, .system, .other:
            return
        }
    }

    /// The keeper this session's `claude` runs under, if it does (11-29).
    @ObservationIgnored var kept: KeptChannel?

    /// Lets go of `claude` without ending it — Agents stops, and its keeper
    /// keeps it for the next one.
    public func detach() {
        generation += 1
        reader?.cancel()
        kept?.detach()
    }

    /// A background task's notice as the CLI puts it in: its summary, «"…"
    /// completed», without the tags; nil for anything else.
    nonisolated static func taskNotice(_ text: String) -> String? {
        // Bare, or after the notice the CLI puts before it.
        guard text.prefix(600).contains("<task-notification>") else { return nil }
        guard let open = text.range(of: "<summary>"),
              let close = text.range(of: "</summary>", range: open.upperBound..<text.endIndex) else { return "" }
        return String(text[open.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A helper's report as the CLI hands it to the model — «<agent-message …>
    /// [Subagent hand-back] … The report follows: …» — its first line, the
    /// person's to see as a note, not as words of theirs; nil for anything else.
    nonisolated static func handBack(_ text: String) -> String? {
        guard text.prefix(600).contains("[Subagent hand-back]") else { return nil }
        guard let follows = text.range(of: "The report follows:") else { return "" }
        let first = text[follows.upperBound...].split(separator: "\n")
            .map { $0.replacingOccurrences(of: "</agent-message>", with: "").trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        return String(first.prefix(160))
    }

    /// A message the CLI has taken: one that waited goes into the feed here,
    /// after the step it waited for, or at the start of its own turn.
    private func taken(at index: Int) {
        guard let id = unconfirmed.remove(at: index).waiting,
              let at = waitingMessages.firstIndex(where: { $0.id == id }) else { return }
        let message = waitingMessages.remove(at: at)
        items.append(.user(id: message.id, text: message.text))
        // One that starts a turn of its own is what a limit sends again.
        if let sent = outgoing.removeValue(forKey: id), !inTurn {
            lastSent = (message.text, sent.told == message.text ? nil : sent.told, sent.images)
        }
    }

    /// The model's last words in the feed.
    public var lastAnswer: String {
        for item in items.reversed() {
            if case .assistant(_, let text, _) = item { return text }
        }
        return ""
    }

    private func appendStreaming(_ delta: String) {
        if let index = streamingIndex, case .assistant(let id, let text, true) = items[index] {
            items[index] = .assistant(id: id, text: text + delta, streaming: true)
        } else {
            items.append(.assistant(id: UUID(), text: delta, streaming: true))
            streamingIndex = items.count - 1
        }
    }

    /// The streamed answer is complete: `text` is its whole, as the CLI sent
    /// it (nil when the stream ended without one, e.g. before a tool call).
    private func finishStreaming(with text: String?) {
        if let index = streamingIndex, case .assistant(let id, let streamed, _) = items[index] {
            items[index] = .assistant(id: id, text: text ?? streamed, streaming: false)
            streamingIndex = nil
        } else if let text, !text.isEmpty {
            items.append(.assistant(id: UUID(), text: text, streaming: false))
        }
    }

    func note(_ text: String) {
        items.append(.note(id: UUID(), text: text))
    }

    /// A turn starts its clock, its count of tokens and its activity once.
    /// A turn under way that this session did not see begin — Agents
    /// attached to a `claude` in the middle of one its keeper did not know
    /// of, one the CLI began on its own for a background task's notice —
    /// shown by what the CLI says in it: the session works (12-01: a chat
    /// drawn ready all through a long turn after Agents restarted).
    private func turnUnderWay() {
        guard state == .idle, !isEnded else { return }
        turnByCLI = true
        state = .working
        inTurn = true
        beginTurnClock()
    }

    private func beginTurnClock() {
        guard turnStartedAt == nil else { return }
        turnStartedAt = Date()
        lastHeard = Date()
        tokens = TurnTokens()
        retries = 0
        activity = .requesting
    }

    /// What a piece of the stream says the agent does, and how many tokens
    /// came: every agent's, a subagent's too, as the terminal counts them.
    private func follow(_ event: ClaudeStreamEvent) {
        switch event.delta {
        case .text(let text), .thinking(let text), .toolInput(let text): tokens.streamed(text)
        case nil: break
        }
        if let returned = event.outputTokens { tokens.call(returned) }
        guard event.parentToolUseID == nil, state == .working, event.type == "content_block_start" else { return }
        switch event.blockType {
        case "thinking", "redacted_thinking": activity = .thinking
        case "text": activity = .writing
        case "tool_use": activity = .preparing(event.blockName ?? "")
        default: break
        }
    }

    private func ended() {
        finishStreaming(with: nil)
        asks.removeAll()
        // Messages the CLI never took: in the feed, and said to be unsent.
        if !waitingMessages.isEmpty {
            items += waitingMessages.map { FeedItem.user(id: $0.id, text: $0.text) }
            waitingMessages.removeAll()
            note("not sent: the session has ended")
        }
        unconfirmed.removeAll()
        inTurn = false
        commandAnswered = false
        compactedInTurn = false
        if !isEnded { state = .ended("the session ended") }
    }
}

/// A tool call in one line: what it was given that a person would recognise.
public enum ToolSummary {
    public static func of(name: String, input: JSONValue) -> String {
        for key in ["command", "file_path", "path", "pattern", "url", "query", "description", "prompt"] {
            if let value = input[key]?.string, !value.isEmpty {
                return value.split(separator: "\n").first.map(String.init) ?? value
            }
        }
        if let questions = input["questions"]?.array, let first = questions.first?["question"]?.string {
            return first
        }
        return ""
    }
}
