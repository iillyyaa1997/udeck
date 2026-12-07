import Foundation
import UDeckAgents

/// The Agents plugin: its conversations, and the card it shows uDeck for them.
///
/// uDeck draws the card; this decides what is on it (`AgentsCard`) and turns
/// what the person does on the card — events — into what the agents do. A
/// conversation is answered by Claude, by Codex, or by both in turn.
@MainActor
public final class AgentsApp {
    public private(set) var conversations: [Conversation] = []
    /// One place uDeck shows the card in — its cell on the board, a tab, a
    /// window, a mini window — its size there, and what it shows.
    public struct Place {
        public var size = (columns: 6, rows: 4)
        public var selection: UUID?
        public var showingHistory = false
        /// Where uDeck says it is: `card`, `tab`, `window` or `mini`.
        public var kind = "card"
        /// The session whose ✕ was pressed here: the card asks first.
        public var confirmingClose: UUID?
        /// While the person reads its feed above the newest entries: the
        /// session, and the index of the first entry sent (uDeck 0.9.37).
        /// `end`, the first not sent after what is read, when there are such.
        public var feedFrom: (session: UUID, start: Int, end: Int?)?
        /// Its uDeck draws a feed with newer entries held back, too (the
        /// release after 0.9.42): it says which entry it drew last.
        public var feedWindows = false
        /// Its uDeck draws tiles — `group` and `note` rows — as it said in
        /// `hello` (0.9.52): the limits' list is tiles.
        public var drawsTiles = false
        /// Its uDeck draws the context's window — a figure, a heading, slim
        /// actions, facts as tiles, a chart to a limit (the release after
        /// 0.9.54), as it said in `hello`.
        public var drawsContextWindow = false
        /// Its uDeck heads the parts of a picker's panel — `menu.section` in
        /// the `fields` of its `hello` (0.9.53).
        public var drawsSections = false
        /// Its uDeck draws pinned sections and chats and a section a part of
        /// another on the side — `side.sections.parent` in its `fields`
        /// (0.9.54).
        public var drawsSideParts = false
        /// Its uDeck draws a badge as rings — every account's limits —
        /// `bar.badge.rings` in its `fields` (task 40).
        public var drawsRings = false
    }
    /// Every place, by uDeck's name for it (`view`): "" until uDeck names
    /// one, and for good on a uDeck older than places.
    public internal(set) var places: [String: Place] = ["": Place()] {
        // Shown somewhere: its answer is seen.
        didSet { for place in places.values { if let id = place.selection { unseen.remove(id) } } }
    }
    /// The place an event came from, or the card is drawn for, now.
    public internal(set) var here = ""
    /// Commands and skills used lately, newest first, by provider: the
    /// field's suggestions show them first (uDeck 0.9.25).
    public internal(set) var recentCommands: [String: [String]] = [:]
    /// The files found for the last «@» query, by place.
    public internal(set) var foundFiles: [String: (query: String, files: [String])] = [:]
    public private(set) var russian = false
    /// Settings as the last `settings` event said them (uDeck 0.9.32).
    var settingsTold: JSONValue?
    /// Every session's live background tasks, as last seen (11-29).
    lazy var liveTasks = LiveTasks.load(home: home)
    /// Chats idle with nothing of their own running (`lookAfterListeners`), by
    /// session, and those that are not to listen any more.
    var listeners: [String: ListenerLook] = [:]
    lazy var unlistening = Unlistening.load(home: home)
    /// How turns ended — called, by the net, quiet — by day and model (12-05).
    lazy var callStats = CallStats.load(home: home)
    /// The chat being started anew to get `call`, while it is (12-05): one at a time.
    var restartingForCalls: UUID?
    /// The chats started anew for `call` by this Agents: never twice — one
    /// that came back still unable to call stays as it is.
    var restartedForCalls: Set<UUID> = []
    var listenerLoop: Task<Void, Never>?
    /// The `agents` binary, to start keepers with (`Keeper`); none — tests,
    /// a build without it — runs each `claude` as this process's own child.
    public var keeperExecutable: URL?
    /// Where uDeck's MCP servers ask this Agents (Q253).
    var mcpListener: UDeckMCPListener?
    /// Every account's sign-in as last asked, by account (Q254).
    var signIns: [String: SignIn] = [:]
    /// The sign-in under way, or the last one that failed.
    var signingIn: SigningIn?
    var signInLoop: Task<Void, Never>?
    /// The end each account's sign-in was last told for in a notification.
    var signInNotified: [String: Date?] = [:]
    /// Whether `claude` runs under a keeper (setting `keep_sessions`, on until
    /// switched off).
    var keepSessionsEnabled: Bool { keeperExecutable != nil && settings.bool("keep_sessions", true) }
    /// The sessions' groups as kept (`SessionGroups`), what each session's
    /// calls touched, and the group of a new session that has no id yet.
    lazy var sessionGroups = SessionGroups.load(home: home)
    /// Chats' own looks over the settings' (`ChatLooks`).
    lazy var chatLooks = ChatLooks.load(home: home)
    var groupTallies: [UUID: GroupTally] = [:]
    var groupPending: [UUID: (key: String, name: String, by: SessionGroups.By)] = [:]
    /// Sessions whose turn ended while no place showed them: their answer
    /// not seen yet — they wait for the person (11-29, Q239).
    var unseen: Set<UUID> = []
    /// How the side rail orders the chats (uDeck after 0.9.39): kept in
    /// `~/.udeck/agents/side.json`.
    lazy var sideMode: SideMode = SideMode.load(home: home)
    /// The state each session is in, and since when (`SessionStates`).
    var stateSince: [UUID: (state: SessionState, at: Date)] = [:]
    let placeFinder = PlaceFinder()
    /// Closing every session on the way out: their tasks ending then are not
    /// forgotten.
    var shuttingDown = false

    /// The plugin's settings: as it started with them, and as changed since.
    public var settings: AgentsSettings {
        var settings = AgentsSettings(environment: ProcessInfo.processInfo.environment)
        settings.update(settingsTold)
        return settings
    }

    /// The conversation shown here.
    public var selection: UUID? {
        get { places[here]?.selection }
        set { places[here, default: Place()].selection = newValue }
    }
    public var size: (columns: Int, rows: Int) { places[here]?.size ?? (6, 4) }
    public private(set) var showingHistory: Bool {
        get { places[here]?.showingHistory ?? false }
        set { places[here, default: Place()].showingHistory = newValue }
    }
    public private(set) var history: [SavedSession] = []
    /// Conversations opened from history only to be read, because their
    /// transcript was written to a moment ago — by when it was last written.
    public private(set) var heldBack: [UUID: Date] = [:]
    /// How recent a write to a saved session means it is open somewhere else.
    static let liveWindow: TimeInterval = 10 * 60
    public let accounts: [ChatAccount]
    public private(set) var account: ChatAccount
    /// What each account's limits were last seen to be, by its name.
    public internal(set) var limits: [String: AccountLimits] = [:]
    /// Whether «Авто» picks the account for a new session and moves a session
    /// whose account ran out of its limit: on, until one is chosen by hand.
    public internal(set) var autoAccount = true
    /// When each account's limits were last asked for by a probe, and the
    /// probes running.
    var probedAt: [String: Date] = [:]
    var probing: Set<String> = []
    /// Codex's limits as last read, for the limits badge's list (12-04), and
    /// when they were asked for.
    var codexLimits: CodexRateLimits?
    /// The letters' list as last said to uDeck (`LimitRings.list`).
    var lastLettersList: String?
    var codexLimitsAt: Date?
    var codexProbing = false
    var probeLoop: Task<Void, Never>?
    /// The Mac kept awake while an agent works, and the look for a sleep.
    public let keepAwake: KeepAwake
    var sleepLoop: Task<Void, Never>?
    /// The session whose ✕ was pressed here: the card asks before it closes.
    public internal(set) var confirmingClose: UUID? {
        get { places[here]?.confirmingClose }
        set { places[here, default: Place()].confirmingClose = newValue }
    }
    /// The names of sessions this plugin keeps, and how many times a name
    /// was asked of a model for each in this run.
    var names: ChatNames
    /// Messages a Stop left unsent, kept on disk by session.
    var unsent: UnsentStore
    /// The chats waiting at a limit, kept for a start of this plugin.
    var paused: PausedStore
    /// What of the session's panel stands beside it under the field (11-28).
    var pins: PanelPins
    /// The model and effort new chats start with (Q287 «1»).
    var newChats: NewChatDefaults
    /// What it decided as it started and stopped (`AgentsLog`).
    lazy var log = AgentsLog(home: home)
    /// The open conversations as last written (`keepOpen`), and whether the
    /// last run's are back (`restoreOpen`).
    var openLines: [String] = []
    var openRestored = false
    /// The `effortLevel` of an account's settings, read at most every 30 s.
    var settingsEffort: [String: (level: String?, at: Date)] = [:]
    var namingTries: [String: Int] = [:]
    /// A new chat carrying another's summary («Новый с итогом»): named again
    /// by it after its first turn (Q247).
    var carriedForNaming: [UUID: String] = [:]
    /// The chats being named this moment: one at a time each.
    var namingNow: Set<String> = []
    /// The conversations started in this run — new, not continued: they are
    /// born now, for the first hour of naming (Q252).
    var startedHere: Set<UUID> = []
    /// «Предложить имя» (Q247): the chat, and Haiku's three names once they
    /// came — nil while it thinks.
    var nameChoices: (id: UUID, names: [String]?)?
    /// The history's sessions being named, one at a time.
    var historyNaming: Task<Void, Never>?
    /// What the transcripts in the history said, by path, until they change.
    var historyGlances: SessionHistory.Glances = [:]
    /// Sessions waiting for a limit to reset, to go on then.
    var waitingForLimit: [UUID: Task<Void, Never>] = [:]
    /// When a session stopped at a limit goes on by itself: said above its field.
    var pausedUntil: [UUID: Date] = [:]
    /// The models each provider offered when a session of it last started,
    /// kept for the model menu of a conversation that has not used it yet.
    public private(set) var knownModels: [Provider: [ModelChoice]] = [:]
    /// Codex threads the CLI saved, for the session menu.
    public private(set) var codexHistory: [CodexSaved] = []

    /// Where lines for uDeck go (stdout).
    let emit: (String) -> Void
    let home: URL
    private var shellEnvironment: [String: String]?
    /// The card last written for each place.
    private var lastCards: [String: String] = [:]
    /// When the saved sessions were last read: the session menu lists them,
    /// and a menu cannot say it is about to open.
    private var historyRead = Date.distantPast
    /// Conversations whose Claude session starts again once its running turn
    /// has finished — a new effort or login chosen mid-turn — and the note.
    var restartAfterTurn: [UUID: String] = [:]

    public init(home: URL, emit: @escaping (String) -> Void, keepAwake: KeepAwake? = nil) {
        self.home = home
        self.emit = emit
        self.keepAwake = keepAwake ?? KeepAwake()
        accounts = ChatAccount.discover(home: home)
        account = accounts[0]
        names = ChatNames.load(home: home)
        unsent = UnsentStore.load(home: home)
        paused = PausedStore.load(home: home)
        pins = PanelPins.load(home: home)
        newChats = NewChatDefaults.load(home: home)
        recentCommands = RecentCommands.load(home: home)
        knownModels[.claude] = Self.claudeAliases
    }

    /// What the menu offers for Claude before any session said what it has:
    /// the aliases `claude --model` takes.
    static let claudeAliases = [ModelChoice(value: "opus", name: "Opus"), ModelChoice(value: "sonnet", name: "Sonnet"),
                                ModelChoice(value: "haiku", name: "Haiku")]

    // MARK: - Events from uDeck

    public func handle(_ line: String) async {
        guard let event = JSONValue.line(Substring(line)), let kind = event["event"]?.string else { return }
        if let view = event["view"]?.string, !view.isEmpty {
            if places[view] == nil {
                guard kind != "closed" else { return }
                // The first place uDeck names is the one drawn until then.
                if let unnamed = places.removeValue(forKey: "") {
                    places[view] = unnamed
                    lastCards[""] = nil
                } else {
                    places[view] = Place()
                }
            }
            here = view
        }
        switch kind {
        case "hello", "size":
            if let columns = event["size"]?["columns"]?.int, let rows = event["size"]?["rows"]?.int {
                places[here, default: Place()].size = (columns, rows)
            }
            if let place = event["place"]?.string { places[here, default: Place()].kind = place }
            if let language = event["language"]?.string { russian = language.hasPrefix("ru") }
            if kind == "hello" {
                // uDeck took this plugin back after it started again, or saw
                // the place for the first time: the card is written again.
                lastCards[here] = nil
                lastLettersList = nil
                watchLimits()
                watchSleep()
                refreshHistory()
                if knownModels[.codex] == nil || codexHistory.isEmpty { Task { await learnCodex() } }
                log.say("hello \(here.isEmpty ? "-" : here): keep \(event["keep"]?.string.map { String($0.prefix(160)) } ?? "none")")
                places[here, default: Place()].drawsTiles = Set((event["rows"]?.array ?? []).compactMap(\.string)).isSuperset(of: ["group", "note"])
                places[here, default: Place()].drawsContextWindow = Set((event["rows"]?.array ?? []).compactMap(\.string)).isSuperset(of: ["figure", "heading", "actions", "facts", "note"])
                    && (event["fields"]?.array ?? []).contains { $0.string == "spark.limit" }
                places[here, default: Place()].drawsSections = (event["fields"]?.array ?? []).contains { $0.string == "menu.section" }
                places[here, default: Place()].drawsSideParts = (event["fields"]?.array ?? []).contains { $0.string == "side.sections.parent" }
                places[here, default: Place()].drawsRings = (event["fields"]?.array ?? []).contains { $0.string == "bar.badge.rings" }
                if let keep = event["keep"]?.string { restore(keep) }
                // Every place says hello with what it keeps; then the rest of
                // what was open comes back.
                if !openRestored {
                    Task { [weak self] in
                        try? await Task.sleep(for: .seconds(1.5))
                        self?.restoreOpen()
                    }
                }
            }
        case "closed":
            closed(here, to: event["to"]?.string)
        case "select":
            select(event["id"]?.string ?? "")
        case "press":
            press(event["id"]?.string ?? "")
        case "suggest":
            suggested(tab: event["id"]?.string ?? "", query: event["text"]?.string ?? "")
        case "link":
            FileOpener.open(event["text"]?.string ?? "", keys: Set((event["keys"]?.array ?? []).compactMap(\.string)),
                            editor: settings.string("editor", "system"))
        case "settings":
            // Changed in Settings while Agents runs (uDeck 0.9.32).
            settingsTold = event["settings"]
            updateKeepAwake()
        case "feed":
            // Scrolled away from the newest, to the top, or back (uDeck 0.9.37).
            feedScrolled(at: event["at"]?.string ?? "", first: event["id"]?.string, last: event["last"]?.string)
            return
        case "drop":
            // A session dragged onto a group's heading in the menu (uDeck 0.9.37).
            if event["menu"]?.string == "session" {
                dropped(option: event["option"]?.string ?? "", onto: event["id"]?.string ?? "")
            }
        case "move":
            // A group heading dragged onto another (uDeck after 0.9.38).
            if event["menu"]?.string == "session" {
                movedGroup(event["id"]?.string ?? "", before: event["to"]?.string ?? "")
            }
        case "preview":
            // Settings shows a group of them with what it does beside it.
            if let group = event["id"]?.string, let card = AgentsPreview.card(group, self) {
                send(["preview": ["group": .string(group), "card": card]])
            }
            return
        case "submit":
            let text = event["text"]?.string ?? ""
            let files = (event["files"]?.array ?? []).compactMap(\.string)
            if let agent = selected?.current, let used = AgentsSuggest.used(text, agent) {
                remember(used, for: agent.provider)
            }
            if files.isEmpty, renameFromTheField(text) { break }
            if files.isEmpty, groupCommandFromTheField(text) { break }
            if files.isEmpty, await commandFromTheField(text) { break }
            // Sent from the field: what was put back into it is the person's now.
            selected?.fill = nil
            // Sent while far above the newest: back to them, where it goes.
            if places[here]?.feedFrom?.end != nil { feedScrolled(at: "bottom", first: nil) }
            selected?.send(text, files: files)
        case "folder":
            let id = event["id"]?.string ?? ""
            if id.hasPrefix("new"), let path = event["path"]?.string {
                // `new:<provider>@<place>`: the session opens where ＋ was pressed.
                let parts = id.dropFirst(4).split(separator: "@", maxSplits: 1).map(String.init)
                if parts.count == 2, places[parts[1]] != nil { here = parts[1] }
                let provider = Provider(rawValue: parts.first ?? "") ?? .claude
                await newConversation(in: URL(fileURLWithPath: path, isDirectory: true), provider: provider)
            }
        case "notification":
            if let id = event["id"]?.string, let uuid = UUID(uuidString: id) {
                // A button of the notification: the answer it names, as on
                // the card — nothing, for a question answered meanwhile.
                if let action = event["action"]?.string {
                    press(action)
                    break
                }
                // A reply written in it: the question's answer, or a message.
                if let text = event["text"]?.string {
                    reply(text, to: uuid)
                    break
                }
                // Shown in a place of its own: that place comes forward.
                let feed = conversations.first { $0.id == uuid }?.feed.count ?? -1
                if let other = place(showing: uuid) {
                    log.say("notification \(id): shown in its place \(other), \(feed) feed entries")
                    send(["show": ["view": .string(other)]])
                } else {
                    log.say("notification \(id): shown here (\(here.isEmpty ? "the card" : here)), \(feed) feed entries")
                    take(uuid)
                }
            }
        case "choose":
            choose(menu: event["menu"]?.string ?? "", option: event["option"]?.string ?? "")
        default:
            return
        }
        render()
    }

    var selected: Conversation? { conversations.first { $0.id == selection } }

    /// A reply written in a notification of `id`: the answer to its open
    /// question, or else a message — taken by the agent as it works.
    private func reply(_ text: String, to id: UUID) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let conversation = conversations.first(where: { $0.id == id }),
              heldBack[id] == nil else { return }
        if let session = conversation.claude, conversation.active == .claude,
           let ask = session.asks.first(where: { $0.ask.questions?.first != nil }),
           let question = ask.ask.questions?.first {
            session.answer(ask, with: .choices([question.question: [text]]))
            unnotify(id)
            return
        }
        conversation.send(text)
    }

    // MARK: - Places

    /// The place other than here that shows `id`.
    public func place(showing id: UUID) -> String? {
        places.keys.sorted().first { $0 != here && places[$0]?.selection == id }
    }

    /// Shows the conversation `id` here — or, shown in another place
    /// already, brings that place forward: one conversation, one place.
    func show(_ id: UUID) {
        if let other = place(showing: id) {
            send(["show": ["view": .string(other)]])
            return
        }
        selection = id
        showingHistory = false
    }

    /// Shows `id` here, and another place that showed it something else.
    private func take(_ id: UUID) {
        selection = id
        showingHistory = false
        for name in places.keys.sorted() where name != here && places[name]?.selection == id {
            let next = unshown()
            places[name]?.selection = next
        }
    }

    /// The newest conversation no place shows.
    /// Takes the conversation off the list: a place that showed it shows
    /// another one not shown elsewhere, or none.
    func forget(_ id: UUID) {
        if let key = conversations.first(where: { $0.id == id })?.first.nameKey { setPaused(key, nil) }
        conversations.removeAll { $0.id == id }
        heldBack[id] = nil
        groupTallies[id] = nil
        groupPending[id] = nil
        unseen.remove(id)
        stateSince[id] = nil
        restartAfterTurn[id] = nil
        waitingForLimit.removeValue(forKey: id)?.cancel()
        pausedUntil[id] = nil
        for name in places.keys.sorted() where places[name]?.selection == id {
            places[name]?.selection = nil
            let next = unshown()
            places[name]?.selection = next
        }
    }

    private func unshown() -> UUID? {
        let shown = Set(places.values.compactMap(\.selection))
        return conversations.last { !shown.contains($0.id) }?.id
    }

    /// uDeck closed the place `view`; with `to`, what it showed goes there.
    private func closed(_ view: String, to: String?) {
        guard let gone = places.removeValue(forKey: view) else { return }
        lastCards[view] = nil
        if places.isEmpty { places[""] = Place() }
        guard let to, places[to] != nil else {
            here = places.keys.sorted().first ?? ""
            return
        }
        here = to
        if let selection = gone.selection, conversations.contains(where: { $0.id == selection }) {
            take(selection)
        }
    }

    /// What a place showed before, by what uDeck kept of it (`keep`): the
    /// conversation, while it is open; otherwise its Claude session or its
    /// Codex thread, continued — after uDeck or this plugin started again.
    func restore(_ keep: String) {
        guard let kept = Kept(keep) else {
            log.say("restore: a keep that is not one: \(keep.prefix(120))")
            return
        }
        let found = conversations.first { kept.id != nil && $0.id == kept.id }
            ?? conversations.first { kept.claude != nil && $0.claude?.sessionID == kept.claude }
            ?? conversations.first { kept.codex != nil && $0.codex?.threadID == kept.codex }
        if let found {
            log.say("restore \(kept.claude ?? kept.codex ?? "?"): open already")
            take(found.id)
            return
        }
        if let sessionID = kept.claude {
            let login = accounts.first { $0.name == kept.account } ?? account
            guard let saved = SessionHistory.saved(sessionID, config: login.folder(home: home)) else {
                log.say("restore claude \(sessionID): no transcript under \(login.name)")
                return
            }
            log.say("restore claude \(sessionID) under \(login.name)")
            // Its own, a moment ago: no other program has it open. With the
            // model and the effort it ran with here.
            open(saved, account: login, holdIfRecent: false, model: kept.model, effort: kept.effort, chrome: kept.chrome)
        } else if let threadID = kept.codex {
            let folder = URL(fileURLWithPath: kept.folder ?? home.path, isDirectory: true)
            let session = CodexSession(folder: folder, title: kept.title, threadID: threadID)
            adopt(.codex(session))
            Task {
                await startCodex(session)
                render()
            }
        } else if kept.new == true {
            restoreNew(kept)
        }
    }

    private func select(_ id: String) {
        if id == "new" || id.hasPrefix("new:") {
            // Named, as ＋'s menu names it; else the provider whose model new
            // chats start with (Q287 «1»).
            let provider = id.hasPrefix("new:") ? String(id.dropFirst(4)) : (newChats.provider ?? .claude).rawValue
            send(["pick": ["id": .string("new:" + provider + (here.isEmpty ? "" : "@" + here)),
                           "prompt": .string(t("Папка для новой сессии", "Choose the folder to work in"))]])
        } else if id == "history" {
            showingHistory.toggle()
            if showingHistory { refreshHistory() }
        } else if id.hasPrefix("s:"), let uuid = UUID(uuidString: String(id.dropFirst(2))) {
            show(uuid)
        } else if id.hasPrefix("ch:") {
            let threadID = String(id.dropFirst(3))
            if let open = conversations.first(where: { $0.codex?.threadID == threadID }) {
                show(open.id)
            } else if let saved = codexHistory.first(where: { $0.id == threadID }) {
                let folder = URL(fileURLWithPath: saved.cwd ?? home.path, isDirectory: true)
                let session = CodexSession(folder: folder, title: name(of: saved), titleSource: saved.source,
                                           threadID: saved.id)
                adopt(.codex(session))
                Task {
                    await startCodex(session)
                    render()
                }
            }
        } else if id.hasPrefix("h:") {
            let sessionID = String(id.dropFirst(2))
            if let saved = history.first(where: { $0.sessionID == sessionID }) { open(saved) }
        } else if id.hasPrefix("acct:"), let chosen = accounts.first(where: { $0.name == String(id.dropFirst(5)) }) {
            account = chosen
        }
    }

    /// An option of a menu on the card: the session menu, the new-session
    /// button, or the field's account, model and effort.
    private func choose(menu: String, option: String) {
        switch menu {
        case "session", "new", "states":
            select(option)
        case "mcp-sort", "mcp-show":
            chooseMcp(menu: menu, option: option)
        case "look":
            chooseLook(option)
        case "account":
            if option == "auto" {
                autoAccount = true
                return
            }
            guard let chosen = accounts.first(where: { $0.name == option }) else { return }
            autoAccount = false
            account = chosen
            if let conversation = selected, let session = conversation.claude, conversation.active == .claude,
               session.account != chosen {
                session.account = chosen
                restartClaude(conversation, saying: "account:" + chosen.name)
            }
        case "model":
            if let conversation = selected { chooseModel(option, in: conversation) }
        case "effort":
            if let conversation = selected { chooseEffort(option, in: conversation) }
        case "new-model", "new-effort":
            // What new chats start with (Q287 «1»): «auto» — as the CLI has it.
            let value = option == "auto" || option.isEmpty ? nil : option
            if menu == "new-model" { newChats.model = value } else { newChats.effort = value }
            newChats.save(home: home)
            log.say("new chats start with \(newChats.model ?? "the CLI's model") at \(newChats.effort ?? "the CLI's effort")")
        case "chrome":
            // On or off: the session continues with Chrome, or without it.
            guard let conversation = selected, let session = conversation.claude, conversation.active == .claude else { return }
            let on = option == "on"
            guard session.chrome != on else { return }
            session.chrome = on
            let note = on ? "chrome:on" : "chrome:off"
            if session.sessionID == nil, !session.isEnded, session.state != .working, heldBack[conversation.id] == nil {
                // Nothing said yet, nothing to continue: started again as it is.
                session.beginRestart(note)
                Task {
                    await session.close()
                    await startClaude(session, resume: nil)
                    render()
                }
            } else {
                restartClaude(conversation, saying: note)
            }
            keepOpen()
        case "me":
            if option.hasPrefix("m:") { choose(menu: "model", option: String(option.dropFirst(2))) }
            if option.hasPrefix("e:") { choose(menu: "effort", option: String(option.dropFirst(2))) }
        default:
            return
        }
    }

    /// `provider:value` — the active provider's model changes; another's
    /// takes the conversation over.
    private func chooseModel(_ option: String, in conversation: Conversation) {
        let parts = option.split(separator: ":", maxSplits: 1).map(String.init)
        let provider = parts.count == 2 ? Provider(rawValue: parts[0]) ?? conversation.active : conversation.active
        let value = parts.count == 2 ? parts[1] : option
        if provider == conversation.active {
            switch conversation.current {
            case .claude(let session): session.switchModel(to: value)
            case .codex(let session):
                session.chosenModel = value
                session.note("model-next:" + value)
            }
            return
        }
        guard conversation.current.waiting == 0, conversation.current.state != .working else {
            conversation.current.note("switch-busy")
            return
        }
        Task { await switchProvider(conversation, to: provider, model: value) }
    }

    private func chooseEffort(_ level: String, in conversation: Conversation) {
        switch conversation.current {
        case .claude(let session):
            guard session.effort != level else { return }
            session.effort = level
            restartClaude(conversation, saying: "effort:" + level)
        case .codex(let session):
            guard session.effort != level else { return }
            session.effort = level
            session.note("effort-next:" + level)
        }
    }

    private func press(_ id: String) {
        defer { withdrawAnswered() }
        if id == "stop" {
            log.say("stop pressed: \(selected?.title ?? "none")")
            selected?.current.interrupt()
            return
        }
        if id.hasPrefix("pin:") { pins.toggle(String(id.dropFirst(4)), home: home); return }
        if id.hasPrefix("ctx:") { pressContext(id); return }
        if id.hasPrefix("mcp:") { pressMcp(id); return }
        if id.hasPrefix("task:") { pressTask(id); return }
        if id.hasPrefix("grp:") { pressGroup(id); return }
        // ＋ on the side: a new chat — Claude's, or Codex's when new chats
        // start with a model of Codex — its folder chosen next.
        if id == "side:new" { select("new"); return }
        if id == "side:history" { select("history"); render(); return }
        if id.hasPrefix("side:") { pressSide(id); return }
        if id.hasPrefix("signin:") { signIn(String(id.dropFirst("signin:".count))); return }
        if id == "unsent:send" { selected?.sendUnsent(); return }
        if id == "waiting:now" { log.say("send now pressed: \(selected?.title ?? "none")"); selected?.current.sendNow(); return }
        if id == "waiting:all" { selected?.current.sendNow(together: true); return }
        if id == "unsent:field" { selected?.putUnsentIntoField(); return }
        if pressClose(id) { return }
        if id == "new" { select("new"); return }
        if id.hasPrefix("here:") || id.hasPrefix("drop:"), let uuid = UUID(uuidString: String(id.dropFirst(5))),
           heldBack[uuid] != nil, let conversation = conversations.first(where: { $0.id == uuid }) {
            heldBack[uuid] = nil
            if id.hasPrefix("here:"), let session = conversation.claude {
                Task { await startClaude(session, resume: session.sessionID) }
            } else if id.hasPrefix("drop:") {
                forget(uuid)
            }
            return
        }
        let parts = id.split(separator: ":", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else { return }
        let request = parts[1]
        for conversation in conversations {
            if let session = conversation.claude, let ask = session.asks.first(where: { $0.requestID == request }) {
                switch parts[0] {
                case "allow": session.answer(ask, with: .allow)
                case "always": session.answer(ask, with: .allowAlways)
                case "deny": session.answer(ask, with: .deny)
                case "opt":
                    guard parts.count == 3, let index = Int(parts[2]), let question = ask.ask.questions?.first,
                          question.options.indices.contains(index) else { return }
                    session.answer(ask, with: .choices([question.question: [question.options[index].label]]))
                default: return
                }
                return
            }
            if let session = conversation.codex, let ask = session.asks.first(where: { $0.requestID == request }) {
                switch parts[0] {
                case "allow": session.answer(ask, with: "accept")
                case "always": session.answer(ask, with: "acceptForSession")
                case "deny": session.answer(ask, with: "decline")
                default: return
                }
                return
            }
        }
    }

    // MARK: - Conversations

    /// A new chat in `folder`: with the model and effort new chats start with
    /// (Q287 «1») — or, going on from another («Новый с итогом»), with the
    /// ones chosen in that one, `carrying`, where it chose them.
    public func newConversation(in folder: URL, provider: Provider = .claude, message: String? = nil,
                                group: (key: String, name: String, by: SessionGroups.By)? = nil,
                                carrying: (model: String?, effort: String?)? = nil) async {
        let model = carrying?.model ?? newChats.model(for: provider)
        // Its effort as its model takes it: max is brought down to the
        // highest level a model offers, for Codex's too.
        let offered = (knownModels[provider] ?? []).first { $0.value == (model ?? "default") }?.efforts
            ?? (knownModels[provider] ?? []).first?.efforts ?? []
        let effort = carrying?.effort ?? NewChatDefaults.level(newChats.effort, offered: offered, provider: provider)
        switch provider {
        case .claude:
            let session = ChatSession(folder: folder, account: autoAccount ? (autoPick()?.account ?? account) : account)
            session.chosenModel = model
            session.effort = effort
            let conversation = adopt(.claude(session))
            startedHere.insert(conversation.id)
            if let group { groupPending[conversation.id] = group }
            await startClaude(session, resume: nil)
            if let message, !message.isEmpty { conversation.send(message) }
        case .codex:
            let session = CodexSession(folder: folder)
            session.chosenModel = model
            session.effort = effort
            let conversation = adopt(.codex(session))
            startedHere.insert(conversation.id)
            await startCodex(session)
            if let message, !message.isEmpty { conversation.send(message) }
        }
    }

    /// Kept for the tests and the lab: a new Claude conversation.
    public func newSession(in folder: URL, message: String? = nil) async {
        await newConversation(in: folder, provider: .claude, message: message)
    }

    /// A saved session, continued here. One its transcript was written to a
    /// moment ago may be open in another program, and is held back to be
    /// read first — unless it is this plugin's own (`restore`).
    private func open(_ saved: SavedSession, account: ChatAccount? = nil, holdIfRecent: Bool = true,
                      model: String? = nil, effort: String? = nil, chrome: Bool? = nil) {
        if let open = conversations.first(where: { $0.claude?.sessionID == saved.sessionID && !($0.claude?.isEnded ?? true) }) {
            show(open.id)
            return
        }
        let folder = URL(fileURLWithPath: saved.cwd ?? home.path, isDirectory: true)
        let (title, source) = saved.named
        let session = ChatSession(folder: folder, account: account ?? historyAccount(for: saved), title: title,
                                  titleSource: source, resumeID: saved.sessionID)
        session.chosenModel = model
        session.effort = effort
        session.chrome = chrome
        session.note("loading-history")
        let conversation = adopt(.claude(session))
        showingHistory = false
        // Read off the main thread, and only the transcript's tail: a long
        // session's is a hundred megabytes, and reading it whole here froze
        // the card for seconds after «continue» (0.9.5).
        let file = saved.file
        Task {
            let page = await Task.detached(priority: .userInitiated) { SessionHistory.page(of: file, bytes: 3_000_000) }.value
            session.prependHistory(page.items)
            session.earlier = page.start > 0 ? .file(file, before: page.start) : nil
            render()
        }
        let written = (try? saved.file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            ?? saved.modified
        if holdIfRecent, Date().timeIntervalSince(written) < Self.liveWindow {
            log.say("open claude \(saved.sessionID): held back, written \(Int(Date().timeIntervalSince(written))) s ago")
            heldBack[conversation.id] = written
            return
        }
        Task { await startClaude(session, resume: saved.sessionID) }
    }

    @discardableResult
    func adopt(_ agent: Agent, id: UUID = UUID()) -> Conversation {
        let conversation = Conversation(agent, id: id)
        if let key = agent.nameKey { conversation.draft = names.entries[key]?.draft ?? key }
        watch(agent, in: conversation)
        conversations.append(conversation)
        selection = conversation.id
        applyKnownName(conversation)
        // Left unsent when it was open before: back, to be sent or edited.
        if let key = agent.nameKey, let kept = unsent.entries[key], agent.unsentMessages.isEmpty {
            agent.restoreUnsent(kept.texts)
        }
        // Waiting at a limit when this plugin stopped: waiting again, coming
        // back as it starts. Opened later from the history — it may have gone
        // on elsewhere meanwhile — what it stopped at is the person's to send.
        if let key = agent.nameKey, let entry = paused.entries[key], case .claude(let session) = agent {
            if openRestored {
                if let stopped = entry.stopped { session.restoreUnsent([stopped]) }
                setPaused(key, nil)
            } else {
                waitAgain(conversation, session, entry)
            }
        }
        return conversation
    }

    /// The open conversations' unsent messages, on disk when they change.
    func keepUnsent() {
        var store = unsent
        for conversation in conversations {
            guard let key = conversation.first.nameKey else { continue }
            store.set(key, conversation.unsentMessages.map(\.text))
        }
        guard store != unsent else { return }
        unsent = store
        store.save(home: home)
    }

    /// Notifications for an agent's asks and finished turns, and the restart
    /// a Claude session waits for until its turn is done. Each can be
    /// answered where it shows: an ask by its buttons — a question's options,
    /// or a field for an answer of one's own — and a finished turn by a
    /// message written in it.
    private func watch(_ agent: Agent, in conversation: Conversation) {
        let id = conversation.id
        // Each with the chat's own sound, its ending the notice's (Q256 «1»).
        func asked(_ body: String, actions: [JSONValue], reply: JSONValue? = nil) {
            notify(id, title: t("Ждёт ответа — ", "Waiting for you — ") + conversation.title, body: body,
                   actions: actions, reply: reply, sound: sound(of: conversation).notice("waiting"))
        }
        func finished(_ words: String, byThePerson: Bool) {
            // Said when the model called the person — then, not now — or, with
            // calls switched off, always; a turn of the person's it did not
            // call at the end of, by the net (12-05).
            if turnEndSaid(conversation, byThePerson: byThePerson) {
                notify(id, title: t("Готово — ", "Done — ") + conversation.title, body: words, actions: [],
                       reply: ["button": .string(t("Ответить", "Reply")), "placeholder": .string(t("Сообщение", "Message"))],
                       sound: sound(of: conversation).notice("done"))
            }
            if !places.values.contains(where: { $0.selection == id }) { unseen.insert(id) }
            if let note = restartAfterTurn.removeValue(forKey: id) { restartClaude(conversation, saying: note) }
            nameAfterTurn(conversation)
        }
        func action(_ id: String, _ text: String) -> JSONValue { ["id": .string(id), "text": .string(text)] }
        switch agent {
        case .claude(let session):
            session.onAsk = { [weak self] ask in
                guard let self else { return }
                if let question = ask.ask.questions?.first {
                    asked(question.question,
                          actions: question.options.prefix(2).enumerated().map { index, option in
                              action("opt:\(ask.requestID):\(index)", option.label)
                          },
                          reply: ["button": .string(t("Свой ответ…", "Own answer…")), "placeholder": .string(t("Ответ", "Answer"))])
                    return
                }
                var actions = [action("allow:" + ask.requestID, t("Разрешить", "Allow"))]
                if ask.ask.offersAlways { actions.append(action("always:" + ask.requestID, t("Разрешать в сессии", "Allow in session"))) }
                actions.append(action("deny:" + ask.requestID, t("Отклонить", "Deny")))
                asked(t("Хочет запустить: ", "Wants to run: ") + ask.summary, actions: actions)
            }
            session.onTurnFinished = { [weak self, weak session] words in
                finished(words, byThePerson: session.map { !$0.turnByCLI || $0.sentDuringTurn } ?? true)
                self?.compactInThePause(conversation)
            }
            session.onRateLimit = { [weak self, weak session] limit in
                guard let self, let session else { return }
                limits[session.account.name, default: AccountLimits()].note(limit, at: Date())
            }
            session.onUsage = { [weak self] usage, account in
                guard let self else { return }
                limits[account.name, default: AccountLimits()].note(usage, at: Date())
                render()
            }
            session.onLimit = { [weak self, weak session] resets in
                guard let self, let session else { return }
                reachedTheLimit(conversation, session, resets: resets)
            }
            session.onHung = { [weak self] in self?.restartHung(conversation) }
            session.backgroundsForMessages = { [weak self] in self?.settings.bool("background_for_messages", true) ?? true }
            session.onBackground = { [weak self, weak session] what in
                self?.log.say("claude \(session?.sessionID ?? "-"): «\(what)» to the background, a message waits behind it")
            }
        case .codex(let session):
            session.onAsk = { [weak self] ask in
                guard let self else { return }
                var actions = [action("allow:" + ask.requestID, t("Разрешить", "Allow"))]
                if ask.ask.offersSession { actions.append(action("always:" + ask.requestID, t("Разрешать в сессии", "Allow in session"))) }
                actions.append(action("deny:" + ask.requestID, t("Отклонить", "Deny")))
                asked(AgentsCard.codexAskTitle(ask, self) + ": " + AgentsCard.codexAskDetail(ask, self), actions: actions)
            }
            session.onTurnFinished = { [weak self, weak session] words in
                // A Codex turn is begun by a message of the person's only.
                finished(words, byThePerson: true)
                guard let self, let session else { return }
                Task {
                    let saved = await session.savedThreads()
                    if !saved.isEmpty { self.codexHistory = saved; self.render() }
                }
            }
        }
    }

    /// The conversation goes on with `provider`, its own session started (or
    /// continued) in the same folder, with `model`.
    private func switchProvider(_ conversation: Conversation, to provider: Provider, model: String) async {
        let name = (knownModels[provider] ?? []).first { $0.value == model }?.name ?? model
        switch provider {
        case .claude:
            if let session = conversation.claude {
                session.chosenModel = model
                conversation.switchTo(.claude, agent: nil, model: name)
                if session.isEnded || session.state == .starting, let id = session.sessionID {
                    await startClaude(session, resume: id)
                } else {
                    session.switchModel(to: model)
                }
            } else {
                let session = ChatSession(folder: conversation.folder, account: account)
                session.chosenModel = model
                let agent = Agent.claude(session)
                watch(agent, in: conversation)
                conversation.switchTo(.claude, agent: agent, model: name)
                await startClaude(session, resume: nil)
            }
        case .codex:
            if let session = conversation.codex {
                session.chosenModel = model
                conversation.switchTo(.codex, agent: nil, model: name)
                if session.isEnded, session.threadID != nil { await startCodex(session) }
            } else {
                let session = CodexSession(folder: conversation.folder)
                session.chosenModel = model
                let agent = Agent.codex(session)
                watch(agent, in: conversation)
                conversation.switchTo(.codex, agent: agent, model: name)
                await startCodex(session)
            }
        }
        render()
    }

    /// Conversations whose «waiting for you» notification may still show.
    private var notifiedWaiting: Set<UUID> = []

    func notify(_ id: UUID, title: String, body: String, actions: [JSONValue] = [], reply: JSONValue? = nil,
                sound: JSONValue? = nil) {
        var notice: [String: JSONValue] = ["id": .string(id.uuidString), "title": .string(title),
                                           "body": .string(String(body.prefix(240)))]
        if !actions.isEmpty { notice["actions"] = .array(actions) }
        if let reply { notice["reply"] = reply }
        if let sound { notice["sound"] = sound }
        // Where the chat is shown now (Q257 «1»): uDeck plays its sound only
        // when the person is not looking at it there. uDeck's own names — ""
        // is no place, a uDeck older than places.
        let views = places.keys.sorted().filter { !$0.isEmpty && places[$0]?.selection == id }
        if !views.isEmpty { notice["views"] = .array(views.map { .string($0) }) }
        if actions.isEmpty { notifiedWaiting.remove(id) } else { notifiedWaiting.insert(id) }
        send(["notify": .object(notice)])
    }

    /// A notification of no conversation — an account's sign-in: its
    /// buttons come back as `press`, and nothing withdraws it but `unnotifyApart`.
    func notifyApart(_ id: UUID, title: String, body: String, actions: [JSONValue]) {
        var notice: [String: JSONValue] = ["id": .string(id.uuidString), "title": .string(title),
                                           "body": .string(String(body.prefix(240)))]
        if !actions.isEmpty { notice["actions"] = .array(actions) }
        send(["notify": .object(notice)])
    }

    func unnotifyApart(_ id: UUID) {
        send(["unnotify": ["id": .string(id.uuidString)]])
    }

    /// The notification of `id` is not wanted any more.
    private func unnotify(_ id: UUID) {
        notifiedWaiting.remove(id)
        send(["unnotify": ["id": .string(id.uuidString)]])
    }

    /// A conversation answered on the card, or in its notification, waits
    /// for nothing now: its «waiting for you» leaves Notification Centre, and
    /// its buttons with it.
    private func withdrawAnswered() {
        for id in notifiedWaiting {
            guard let conversation = conversations.first(where: { $0.id == id }) else {
                unnotify(id)
                continue
            }
            if conversation.current.waiting == 0 { unnotify(id) }
        }
    }

    func environment() async -> [String: String] {
        if let shellEnvironment { return shellEnvironment }
        let shell = getpwuid(getuid()).flatMap { $0.pointee.pw_shell.map { String(cString: $0) } } ?? "/bin/zsh"
        let captured = (try? await ShellEnvironment.capture(shell: shell, home: home.path, user: NSUserName()))
            ?? ProcessInfo.processInfo.environment
        shellEnvironment = captured
        return captured
    }

    /// The program to run for `name`: the path in the plugin's settings (the
    /// lab points it at a stand-in; a `.py` runs with python3), or the one
    /// the shell finds.
    func program(_ name: String, setting: String, path: String) -> (URL, [String])? {
        if let override = Self.setting(ProcessInfo.processInfo.environment[setting]), !override.isEmpty {
            let url = URL(fileURLWithPath: override)
            return url.pathExtension == "py" ? (URL(fileURLWithPath: "/usr/bin/python3"), [override]) : (url, [])
        }
        return ShellEnvironment.resolve(name, path: path).map { ($0, []) }
    }

    func startClaude(_ session: ChatSession, resume: String?) async {
        // From the folder of its account whose sign-in holds (Q255).
        let runAs = runnable(session.account)
        if runAs.configDir != session.account.configDir {
            log.say("claude \(resume ?? "new"): runs from \(runAs.folder(home: home).lastPathComponent), its account's sign-in there holds")
            session.account = runAs
        }
        let environment = session.account.environment(from: await environment())
        guard let (executable, prefix) = program("claude", setting: "UDECK_SETTING_CLAUDE", path: environment["PATH"] ?? "") else {
            session.fail(t("claude не найден в PATH вашей оболочки", "claude was not found in your shell's PATH"))
            return
        }
        // No permission mode of the plugin's own: the person's settings decide
        // (theirs is `auto`), as in the terminal — a forced `default` asked
        // about every operation.
        var arguments = prefix + ClaudeOutbound.arguments(model: session.chosenModel, resume: resume)
        if let effort = session.effort { arguments += ["--effort", effort] }
        // Chrome, as the session drives it — or, the first time, as the
        // setting for new sessions says (11-28).
        if session.chrome == nil { session.chrome = settings.bool("chrome_new", false) }
        if session.chrome == true { arguments.append("--chrome") }
        // uDeck's own MCP server: the model knows where it runs and can look
        // at its chat and the others (Q253) — the plugin's own binary, when
        // it runs as the plugin.
        if udeckMCPEnabled, let executable = keeperExecutable {
            arguments += ["--mcp-config", Self.mcpConfig(executable: executable, socket: Self.mcpSocket(home: home),
                                                         status: statusEnabled, fresh: freshEnabled, call: callEnabled)]
            arguments += Self.claudeAllowed(status: statusEnabled, fresh: freshEnabled, call: callEnabled)
            // Reminded, in a long turn, to say what it does (Q265 «1»), and of
            // a new chat once the context is nearly full (Q275 «1»).
            if statusEnabled || freshEnabled || callEnabled {
                arguments += ["--settings", Self.claudeSettings(executable: executable, socket: Self.mcpSocket(home: home))]
            }
        }
        // Its background tasks kept as they change (11-29).
        session.onTasks = { [weak self, weak session] in
            if let self, let session { self.recordTasks(session) }
        }
        // Kept running by a keeper through Agents' own restart: attached
        // again, nothing started, nothing to tell it (11-29).
        if let resume, let record = Keeper.live(sessionID: resume, home: home) {
            if keepSessionsEnabled, let channel = try? await KeptChannel.connect(path: Keeper.socket(Keeper.folder(home: home), record.id),
                                                                                 claudePid: record.claudePid) {
                log.say("claude \(resume): attached to its keeper \(record.pid)")
                session.kept = channel
                // Given `call` when it started, or not: as its keeper says.
                session.calls = record.calls == true
                takeFolder(session, of: record)
                restoreContextTrack(session, resume: resume)
                await session.start(channel: channel, reattached: true)
                return
            }
            // Not to be reached, or not to be used: ended, before a second
            // `claude` writes the same session.
            log.say("claude \(resume): its keeper \(record.pid) stopped")
            Keeper.stop(record)
            try? await Task.sleep(for: .seconds(1))
        }
        // Started now: with `call`, or not, as its arguments say.
        session.calls = Keeper.calls(arguments)
        // One left by a run of this plugin that died: not a second writer.
        if let resume {
            let stopped = await Orphans.stop(resuming: resume)
            if !stopped.isEmpty { log.say("orphans of \(resume) stopped: \(stopped)") }
            restoreContextTrack(session, resume: resume)
        }
        // Started here: from the folder chosen above.
        session.folderUnknown = false
        // Continued, told what of its background tasks stopped (11-29).
        if let resume { reviveTasks(session, resume: resume) }
        if keepSessionsEnabled, let keeperExecutable {
            do {
                let channel = try await Keeper.start(keeper: keeperExecutable, claude: executable, arguments: arguments,
                                                     environment: environment, directory: session.folder, home: home)
                session.kept = channel
                await session.start(channel: channel)
                if !session.models.isEmpty { knownModels[.claude] = session.models.filter { $0.value != "default" } }
                return
            } catch {
                log.say("claude without a keeper: \(error)")
            }
        }
        do {
            let process = try AgentProcess(executable: executable, arguments: arguments, environment: environment,
                                           directory: session.folder)
            session.kept = nil
            await session.start(channel: process)
            if !session.models.isEmpty { knownModels[.claude] = session.models.filter { $0.value != "default" } }
        } catch {
            session.fail("\(error)")
        }
    }

    /// The context's line, turns and cache, from what the transcript says.
    private func restoreContextTrack(_ session: ChatSession, resume: String) {
        let config = session.account.configDir ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
        Task { [weak session] in
            let track = await Task.detached(priority: .utility) { () -> ContextTrack? in
                SessionHistory.transcript(ofSession: resume, config: config).map { ContextTrack.rebuilt(from: $0) }
            }.value
            if let track, let session { session.restoreContext(track); self.render() }
        }
    }

    private func startCodex(_ session: CodexSession) async {
        let environment = await environment()
        guard let (executable, prefix) = program("codex", setting: "UDECK_SETTING_CODEX", path: environment["PATH"] ?? "") else {
            session.fail(t("codex не найден в PATH вашей оболочки", "codex was not found in your shell's PATH"))
            return
        }
        // uDeck's own MCP server, as Claude's sessions have it (Q253): given
        // per thread, with the chat's id; the words about uDeck at the start,
        // or once at a resume — a thread begun in the terminal gets them too.
        var config: JSONValue?
        if udeckMCPEnabled, let keeperExecutable, let chat = conversations.first(where: { $0.codex === session })?.id {
            config = Self.codexMCPConfig(executable: keeperExecutable, socket: Self.mcpSocket(home: home), chat: chat,
                                         status: statusEnabled, fresh: freshEnabled, call: callEnabled)
        }
        session.calls = config != nil && callEnabled
        await session.start(executable: executable, arguments: prefix + ["app-server"], environment: environment,
                            config: config, instructions: config == nil ? nil : codexWords(for: session))
        if session.toldInstructions, let key = Agent.codex(session).nameKey {
            names.told(key)
            names.save(home: home)
        }
        if !session.models.isEmpty { knownModels[.codex] = session.models }
    }

    /// uDeck's words for a Codex thread: at its start; at a resume, unless
    /// its model has been given them already — they stay in its history.
    func codexWords(for session: CodexSession) -> String? {
        guard let threadID = session.threadID else {
            return UDeckMCP.codexInstructions(status: statusEnabled, fresh: freshEnabled, call: callEnabled)
        }
        return names.entries[ChatNames.key(.codex, threadID)]?.told == true ? nil
            : UDeckMCP.codexInstructions(status: statusEnabled, fresh: freshEnabled, call: callEnabled)
    }

    /// The models Codex offers, for the menu of a conversation that has not
    /// used it yet, and the threads it saved: one short run of
    /// `codex app-server`, no thread of its own.
    private func learnCodex() async {
        let environment = await environment()
        guard let (executable, prefix) = program("codex", setting: "UDECK_SETTING_CODEX", path: environment["PATH"] ?? ""),
              let connection = try? CodexConnection(executable: executable, arguments: prefix + ["app-server"],
                                                    environment: environment, directory: home)
        else { return }
        await connection.start()
        defer { Task { _ = await connection.close(grace: .seconds(2)) } }
        guard (try? await connection.handshake(client: "udeck-agents", version: "0.1.0")) != nil,
              let list = try? await connection.request("model/list", [:], timeout: .seconds(20)) else { return }
        let models = CodexSession.models(list)
        if !models.isEmpty, knownModels[.codex] == nil { knownModels[.codex] = models }
        if let threads = try? await connection.request("thread/list", ["limit": 10], timeout: .seconds(20)) {
            codexHistory = CodexSaved.list(threads)
        }
        render()
    }

    /// The chat's program took no stop (`ChatSession.onHung`): started again
    /// from its transcript, where it was, what waited for it put back to be
    /// sent, and said in the feed.
    func restartHung(_ conversation: Conversation) {
        guard let session = conversation.claude, session.sessionID != nil, !session.isEnded,
              heldBack[conversation.id] == nil else { return }
        log.say("claude \(session.sessionID ?? ""): took no stop — started again")
        session.startsAgainHung()
        Task {
            await session.close()
            await startClaude(session, resume: session.sessionID)
            render()
        }
    }

    /// The Claude session starts again — a new effort or login — continuing
    /// where it was; after the running turn, if one runs.
    func restartClaude(_ conversation: Conversation, saying note: String, then: (() -> Void)? = nil) {
        guard let session = conversation.claude, heldBack[conversation.id] == nil, session.sessionID != nil,
              !session.isEnded else { return }
        if session.state == .working {
            restartAfterTurn[conversation.id] = note
            return
        }
        session.beginRestart(note)
        Task {
            await session.close()
            await startClaude(session, resume: session.sessionID)
            then?()
            render()
        }
    }

    func refreshHistory() {
        // Sessions scripts ran are left out: more are looked at, to list twelve.
        history = SessionHistory.recent(config: ChatAccount(name: "main", configDir: nil).folder(home: home), limit: 12,
                                        keep: listsInHistory, looked: 60, glances: &historyGlances)
        nameHistory()
        historyRead = Date()
    }

    // MARK: - The card

    /// Writes each place's card if it changed since the last one written:
    /// the place's name, and what it shows (`keep`, `name`) for uDeck to keep
    /// with it and to carry to a place of its own.
    /// Every session closed, as the plugin stops: each `claude` and `codex`
    /// given its end of input and a moment, then stopped — none left behind.
    public func closeAll(grace: Duration = .seconds(1.5)) async {
        log.say("stopping: closing \(conversations.count) conversation(s)")
        shuttingDown = true
        // All at once: uDeck's helper gives the plugin a few seconds. A
        // `claude` under a keeper goes on, for the next Agents (11-29).
        let closing = conversations.flatMap { $0.agents.values }.compactMap { agent -> Task<Void, Never>? in
            // One with no session yet is no one's to attach to.
            if case .claude(let session) = agent, session.kept != nil, session.sessionID != nil {
                session.detach()
                return nil
            }
            return Task { await agent.close(grace: grace) }
        }
        for task in closing { await task.value }
    }

    public func render() {
        if Date().timeIntervalSince(historyRead) > 30 { refreshHistory() }
        endPausesGoneOn()
        keepUnsent()
        keepDrafts()
        keepOpen()
        updateKeepAwake()
        noteStates()
        remindCodex()
        // The accounts' letters, a list Settings shows (task 40): said again
        // whenever the accounts change, and after each hello; an older uDeck
        // leaves the line alone.
        if let list = try? LimitRings.list(self).encodedLine(), list != lastLettersList {
            lastLettersList = list
            emit(list)
        }
        let current = here
        defer { here = current }
        for name in places.keys.sorted() {
            here = name
            var message: [String: JSONValue] = ["card": AgentsCard.card(for: self)]
            if !name.isEmpty { message["view"] = .string(name) }
            if let conversation = selected {
                message["keep"] = .string(Kept.of(conversation))
                message["name"] = .string(String(conversation.title.prefix(120)))
            }
            guard let line = try? JSONValue.object(message).encodedLine(), line != lastCards[name] else { continue }
            lastCards[name] = line
            emit(line)
        }
    }

    private func send(_ value: JSONValue) {
        if let line = try? value.encodedLine() { emit(line) }
    }

    func t(_ russian: String, _ english: String) -> String { self.russian ? russian : english }

    /// A string setting as uDeck passes it: JSON, so an empty one arrives as
    /// `""`, not as nothing. Bare text (an older uDeck, a hand-run) is taken
    /// as it is.
    nonisolated static func setting(_ raw: String?) -> String? {
        guard let raw else { return nil }
        if let decoded = try? JSONDecoder().decode(String.self, from: Data(raw.utf8)) { return decoded }
        return raw
    }
}

// MARK: - The field's suggestions

extension AgentsApp {
    /// «@» typed, or the files' tab searched: the folder's files for the
    /// query, into this place's card.
    func suggested(tab: String, query: String) {
        guard tab == "files", let conversation = selected else { return }
        let place = here
        let folder = conversation.folder
        Task {
            let files = await FileSearch.shared.find(query, in: folder)
            foundFiles[place] = (query, files)
            render()
        }
    }

    /// A command or a skill sent: first among the recent ones.
    func remember(_ id: String, for provider: Provider) {
        var list = recentCommands[provider.rawValue] ?? []
        list.removeAll { $0 == id }
        list.insert(id, at: 0)
        recentCommands[provider.rawValue] = Array(list.prefix(10))
        RecentCommands.save(recentCommands, home: home)
    }

    /// What the card does itself with a command typed: `/model`, `/effort`,
    /// `/clear` — `/new` and Codex's `/compact` and `/review` too. True when
    /// the text was one of them.
    func commandFromTheField(_ text: String) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/"), let conversation = selected else { return false }
        let words = trimmed.split(maxSplits: 1, whereSeparator: { $0.isWhitespace }).map(String.init)
        let command = String(words[0].dropFirst()).lowercased()
        let argument = words.count > 1 ? words[1].trimmingCharacters(in: .whitespaces) : ""
        let agent = conversation.current
        switch command {
        case "mcp" where argument.isEmpty:
            // The list in the card (11-28): the CLI here says one line only.
            guard case .claude(let chat) = agent else { return false }
            await openMcp(chat)
            return true
        case "model":
            guard !argument.isEmpty else { agent.note("model-how"); return true }
            let wanted = argument.lowercased()
            let models = agent.models
            guard let model = models.first(where: { $0.value.lowercased() == wanted || $0.name.lowercased() == wanted })
                ?? models.first(where: { $0.value.lowercased().hasPrefix(wanted) || $0.name.lowercased().hasPrefix(wanted) })
            else {
                agent.note("model-unknown:" + argument)
                return true
            }
            choose(menu: "model", option: agent.provider.rawValue + ":" + model.value)
            return true
        case "effort":
            let levels = AgentsCard.effortLevels(agent)
            guard !argument.isEmpty, let level = levels.first(where: { $0 == argument.lowercased() }) else {
                agent.note("effort-how")
                return true
            }
            choose(menu: "effort", option: level)
            return true
        case "clear", "new":
            await newConversation(in: conversation.folder, provider: conversation.active)
            return true
        case "compact":
            guard case .codex(let session) = agent else { return false }
            session.compact()
            return true
        case "review":
            guard case .codex(let session) = agent else { return false }
            session.review()
            return true
        default:
            return false
        }
    }
}

/// The recent commands, kept across restarts: `~/.udeck/agents/recent.json`.
enum RecentCommands {
    static func file(_ home: URL) -> URL {
        home.appendingPathComponent(".udeck/agents/recent.json")
    }

    static func load(home: URL) -> [String: [String]] {
        guard let data = try? Data(contentsOf: file(home)),
              let kept = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return kept
    }

    static func save(_ recent: [String: [String]], home: URL) {
        let url = file(home)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(recent).write(to: url, options: .atomic)
    }
}
