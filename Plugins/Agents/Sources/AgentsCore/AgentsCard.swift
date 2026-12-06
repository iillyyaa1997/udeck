import Foundation
import UDeckAgents

/// What the Agents card shows, by its size. Pure: the app's state in, the
/// card's JSON out.
///
/// The card opens with a bar uDeck draws as the window's title line: the
/// session's name with a dot of its state, a menu of the other sessions and
/// the saved ones, and ＋. Under it a row of badges — what the session is
/// doing, how full its context is, its folder — then the conversation, its
/// open questions, and the field, with the login, the model and the effort
/// beside Send.
@MainActor
enum AgentsCard {
    static func card(for app: AgentsApp) -> JSONValue {
        let waiting = app.conversations.filter { $0.current.waiting > 0 }.count
        var rows: [JSONValue] = [header(app)]
        if app.size.rows <= 2 {
            rows += tiny(app)
        } else {
            // An account whose sign-in ends soon, with «Войти снова» (Q254).
            rows += signInRows(app)
            rows += body(app)
        }
        var card: [String: JSONValue] = ["title": "Agents", "state": .string(waiting > 0 ? "warn" : "ok"),
                                         "rows": .array(rows)]
        if let attention = attention(app) { card["attention"] = attention }
        // How the chat looks (stage B, 11-29): uDeck after 0.9.38 draws it.
        if let look = app.look(for: app.selected) { card["look"] = look }
        // The chats as a rail on the left (Q246, variant 8): uDeck after 0.9.39 draws it.
        if app.size.rows > 2, let side = side(app) { card["side"] = side }
        return .object(card)
    }

    /// What waits for the person across every session (`attention`): how
    /// many questions and permissions, and the first one of the session that
    /// has waited longest, named after it — uDeck shows it first when the panel is
    /// peeked at, and its buttons come back as `press`, which answers it
    /// wherever the session is shown.
    static func attention(_ app: AgentsApp) -> JSONValue? {
        let count = app.conversations.reduce(0) { $0 + $1.current.waiting }
        guard count > 0 else { return nil }
        var attention: [String: JSONValue] = ["count": .number(Double(count))]
        let since = { (conversation: Conversation) in app.stateSince[conversation.id]?.at ?? .distantFuture }
        if let conversation = app.conversations.filter({ $0.current.waiting > 0 }).min(by: { since($0) < since($1) }) {
            let row: JSONValue? = switch conversation.current {
            case .claude(let session): session.asks.first.map { askRow($0, app) }
            case .codex(let session): session.asks.first.map { codexAskRow($0, app) }
            }
            if let row, let id = row["id"]?.string, let buttons = row["buttons"] {
                let head = app.t("Ждёт тебя — ", "Waiting for you — ") + conversation.title
                if let detail = row["detail"]?.string, !detail.isEmpty {
                    // A permission: what it wants to run, drawn as a command.
                    attention["ask"] = ["id": .string(id), "title": .string(head),
                                        "detail": .string(clipped((row["title"]?.string ?? "") + ": " + detail, 200)),
                                        "buttons": buttons]
                } else {
                    // A question: its words as words, in full, under the
                    // session's name — not squeezed into one grey line of
                    // code (the operator, 11-30: «выглядит очень плохо»).
                    attention["ask"] = ["id": .string(id),
                                        "title": .string(head + "\n" + clipped(row["title"]?.string ?? "", 600)),
                                        "buttons": buttons]
                }
            }
        }
        return .object(attention)
    }

    static func narrow(_ app: AgentsApp) -> Bool { app.size.columns <= 4 }

    /// Low enough that a line of badges and the menus by the field would
    /// leave the conversation no room — a mini window above the other
    /// windows: what the session is doing goes into the title line, and the
    /// field is a field.
    static func compact(_ app: AgentsApp) -> Bool { app.size.rows == 3 }

    // MARK: - The title line

    static func header(_ app: AgentsApp) -> JSONValue {
        let session = app.selected
        var items: [JSONValue] = []
        var title: [String: JSONValue] = ["text": .string(session?.title ?? "Agents")]
        if let session { title["tone"] = .string(tone(session, app)) }
        items.append(["title": .object(title)])
        // The counter and the chat menu, unless the person keeps them to the
        // rail only (setting `head_states`, Q251: «лучше сделать настройкой»).
        let states = app.headStatesShown
        // With the list on the left, chats are picked there alone and the
        // menu is about this chat (Q300 «1», page 82-mockups/22 variant 1).
        if states { items.append(["menu": app.sideDrawn ? chatMenu(app) : sessionMenu(app)]) }
        if let session {
            // How it goes is the dot by its name (Q269 «1»): no badge of it here.
            if !compact(app) {
                items.append(["tag": .string(session.active.name)])
            } else if let held = heldBadge(session, app) {
                items.append(["badge": held])
            }
        }
        // Every session by state, three numbers (11-29) — «ещё 7» said how
        // many, not what they need.
        if states, let badge = statesBadge(app, menu: !app.sideDrawn) { items.append(badge) }
        items.append(["spacer": true])
        if let session, !narrow(app) { items.append(app.lookButton(session)) }
        items.append(["button": [
            "id": "new", "icon": "plus", "note": .string(app.t("Потом выбор папки", "Then the folder")),
            "options": .array(Provider.allCases.map { provider in
                ["id": .string("new:" + provider.rawValue), "text": .string(provider.name),
                 "group": .string(app.t("Новая сессия", "New session"))]
            }),
        ]])
        if session != nil {
            items.append(["button": ["id": "close", "label": "✕",
                                     "note": .string(app.t("Закрыть эту сессию — она останется в истории",
                                                           "Close this session — it stays in the history"))]])
        }
        return ["bar": ["id": "head", "items": .array(items)]]
    }

    /// The sessions open here, then the saved ones to continue.
    static func sessionMenu(_ app: AgentsApp) -> JSONValue {
        let option: (Conversation) -> [String: JSONValue] = { session in
            ["id": .string("s:" + session.id.uuidString), "text": .string(session.title),
             "group": .string(app.t("Открытые", "Open")),
             "note": .string(session.folder.lastPathComponent + " · " + placeNote(session, app)
                 + ((session.claude?.backgroundTasks.count ?? 0) > 0 ? " · ◉ \(session.claude?.backgroundTasks.count ?? 0)" : "")),
             "tone": .string(tone(session, app)),
             // uDeck 0.9.14 draws it; an older one draws the option alone.
             "button": ["id": .string("close:" + session.id.uuidString), "label": "✕"]]
        }
        // In their groups (11-28), headed as uDeck 0.9.37 draws them; while
        // none is in a group, under «Открытые» as before.
        let grouped = app.groupedMenu(option: option)
        var options: [JSONValue] = grouped?.options ?? app.conversations.map { .object(option($0)) }
        options += historyOptions(app)
        var menu: [String: JSONValue] = ["id": "session", "text": "", "options": .array(options)]
        if let grouped { menu["groups"] = .array(grouped.groups) }
        if let selection = app.selection { menu["selected"] = .string("s:" + selection.uuidString) }
        return .object(menu)
    }

    /// The saved chats to continue, Claude's and Codex's, but the ones open.
    static func historyOptions(_ app: AgentsApp) -> [JSONValue] {
        let open = Set(app.conversations.compactMap { $0.claude?.sessionID })
        var options: [JSONValue] = app.history.filter { !open.contains($0.sessionID) }.map { saved in
            ["id": .string("h:" + saved.sessionID), "text": .string(app.name(of: saved)),
             "group": .string(app.t("История Claude — продолжить", "Claude history — continue")),
             "note": .string(savedNote(saved.folderName, saved.modified, app))]
        }
        let openThreads = Set(app.conversations.compactMap { $0.codex?.threadID })
        options += app.codexHistory.filter { !openThreads.contains($0.id) }.map { saved in
            ["id": .string("ch:" + saved.id), "text": .string(app.name(of: saved)),
             "group": .string(app.t("История Codex — продолжить", "Codex history — continue")),
             "note": .string(savedNote(saved.folderName, saved.updated, app))]
        }
        return options
    }

    /// The menu by the name while the list on the left picks the chats (Q300
    /// «1»): what is done to this chat — renamed, named by Haiku, pinned,
    /// begun anew with a summary, closed — the groups to move it to, and the
    /// saved chats to continue.
    static func chatMenu(_ app: AgentsApp) -> JSONValue {
        guard let session = app.selected else { return sessionMenu(app) }
        let id = session.id.uuidString
        let mine = app.t("Этот чат", "This chat")
        var options: [JSONValue] = [
            ["id": .string("chat:rename:" + id), "text": .string(app.t("Переименовать…", "Rename…")), "group": .string(mine)],
            ["id": .string("side:rename:" + id), "text": .string(app.t("Предложить имя", "Suggest a name")), "group": .string(mine)],
        ]
        if let key = session.first.nameKey {
            let pinned = app.sessionGroups.pinnedChats?.contains(key) == true
            options.append(["id": .string((pinned ? "grp:unpinchat:" : "grp:pinchat:") + id),
                            "text": .string(pinned ? app.t("Открепить", "Unpin") : app.t("Закрепить наверху", "Pin on top")),
                            "group": .string(mine)])
        }
        options.append(["id": "ctx:fresh", "text": .string(app.t("Новый с итогом", "New, with a summary")), "group": .string(mine)])
        options.append(["id": .string("close:" + id), "text": .string(app.t("Закрыть чат", "Close the chat")), "group": .string(mine)])
        options += app.moveActions(session, from: app.group(of: session)?.key, movable: app.movableGroups())
        options += historyOptions(app)
        return ["id": "session", "text": "", "options": .array(options)]
    }

    // MARK: - The body

    /// The question before a session closes, here: for the one shown, or one
    /// whose ✕ was pressed in the menu.
    static func closeAsk(_ app: AgentsApp) -> JSONValue? {
        guard let id = app.confirmingClose, let closing = app.conversations.first(where: { $0.id == id }) else { return nil }
        return app.closeAskRow(closing)
    }

    static func tiny(_ app: AgentsApp) -> [JSONValue] {
        guard !app.conversations.isEmpty else { return [["text": .string(app.t("Сессий нет", "No sessions"))]] }
        return [["list": .array(app.conversations.map { session in
            ["text": .string(session.title), "note": .string(stateWord(session, app).capitalFirst), "icon": .string(icon(session))]
        })]]
    }

    static func body(_ app: AgentsApp) -> [JSONValue] {
        guard let session = app.selected else {
            guard !app.conversations.isEmpty else {
                return [["text": .string(app.t(
                    "Сессий нет. Новая — ＋ справа вверху, продолжить сохранённую — в меню рядом с названием",
                    "No sessions. Start one with ＋ at the top right, or continue a saved one from the menu by the name"))]]
            }
            // Each session where it is: choosing one shows it — here, or
            // in the place it has of its own.
            let everywhere = app.conversations.allSatisfy { app.place(showing: $0.id) != nil }
            return (closeAsk(app).map { [["ask": $0]] } ?? []) + [
                ["text": .string(everywhere
                    ? app.t("Все сессии открыты в других местах. Выберите, чтобы показать",
                            "Every session is shown in another place. Choose one to bring it forward")
                    : app.t("Выберите сессию", "Choose a session"))],
                ["chips": .array(app.conversations.map { session in
                    ["id": .string("s:" + session.id.uuidString),
                     "text": .string(String(session.title.prefix(40)) + " · " + placeNote(session, app))]
                })],
            ]
        }
        var rows: [JSONValue] = compact(app) ? [] : [status(session, app)] + contextRows(session, app) + app.keepAwakeRows()
        // The card is sent whole on every change, five times a second while
        // words stream in, and uDeck lays all of it out: the newest entries
        // only — more while the person reads above them (`feedStart`) — and
        // no entry longer than a screenful.
        let feed = session.feed
        let sent = app.feedRange(session, count: feed.count)
        let start = sent.lowerBound
        var entries = feed[sent].map {
            feedEntry($0.item, app, label: $0.label, files: $0.item.uuid.flatMap { session.files(of: $0) },
                      folder: session.folder, track: session.claude?.contextTrack,
                      window: session.claude?.context?.window)
        }
        // How many come before, for uDeck to ask for on a scroll to the top (0.9.37).
        let before = app.feedBefore(start, count: feed.count)
        let more = app.feedHasMore(session)
        if before > 0 || more, case .object(var first)? = entries.first {
            if before > 0 { first["before"] = .number(Double(before)) }
            // Not yet read: how many, nobody knows.
            if more { first["more"] = true }
            entries[0] = .object(first)
        }
        // Newer ones held back, below what is read (the uDeck after 0.9.42).
        if sent.upperBound < feed.count, case .object(var last)? = entries.last {
            last["after"] = .number(Double(feed.count - sent.upperBound))
            entries[entries.count - 1] = .object(last)
        }
        rows.append(["feed": .array(entries)])
        let held = app.heldBack[session.id] != nil
        if held { rows.append(["ask": heldRow(session, app)]) }
        if let closing = closeAsk(app) { rows.append(["ask": closing]) }
        if let naming = nameAsk(app) { rows.append(["ask": naming]) }
        if let unsent = unsentRow(session, app) { rows.append(["bar": unsent]) }
        if let waiting = waitingRow(session, app) { rows.append(["bar": waiting]) }
        if !held { rows += freshRows(session, app) }
        switch session.current {
        case .claude(let agent): for ask in agent.asks { rows.append(["ask": askRow(ask, app)]) }
        case .codex(let agent): for ask in agent.asks { rows.append(["ask": codexAskRow(ask, app)]) }
        }
        if !held, let live = liveRow(session, app) { rows.append(["bar": live]) }
        if case .claude(let chat) = session.current, let panel = chat.mcp { rows += mcpRows(session, chat, panel, app) }
        rows.append(["input": input(session, app, held: held, sent: Self.sent(feed.map(\.item)))])
        return rows
    }

    /// Above the field while a turn runs, as the terminal's «✻ Crafting…
    /// (18m 43s · ↓ 87.2k tokens)»: what the agent does, the turn's time and
    /// the tokens that came; a call tried again says why and when (the
    /// operator's «1», 11-26).
    /// After this long without a word from the agent — outside a running
    /// tool, which says nothing until it ends — the line says so.
    static let silenceShown: TimeInterval = 30

    /// The line above the field while the agent works (the operator's «1»,
    /// 11-27): what it does and for how long this step, how long it has said
    /// nothing when that is long, the whole turn's time and its tokens — in
    /// forms that get shorter for a narrow card, the step always kept. uDeck
    /// turns a ✻ before it (`busy`), so that a step of minutes is seen alive.
    static func liveRow(_ session: Conversation, _ app: AgentsApp, now: Date = Date()) -> JSONValue? {
        let agent = session.current
        // Stopped at a limit until it resets: said where the work is said.
        if agent.state == .idle, let wake = app.pausedUntil[session.id] {
            let text = app.t("Пауза: лимит, продолжит сам в ", "Paused at a limit: goes on by itself at ") + time(wake, app, now: now)
            return ["id": "live", "items": [["badge": ["text": .string(text), "tone": "warn", "icon": "wait"]]]]
        }
        // Waiting for the person: the question says it, with its buttons (Q269 «1»).
        guard agent.state == .working, agent.waiting == 0, let activity = agent.activity else { return nil }
        let elapsed = agent.turnStartedAt.map { clock(now.timeIntervalSince($0)) }
        var forms: [[String]]
        let tone: String
        var busy = true
        switch activity {
        case .retrying(let status, let error, let attempt, let next):
            let reason = "↻ " + retryReason(status: status, error: error, app)
            let tryNumber = app.t("попытка \(attempt)", "attempt \(attempt)")
            var again: String?
            if let next {
                let wait = max(0, Int(next.timeIntervalSince(now).rounded()))
                again = app.t("снова через ", "again in ") + (wait >= 120 ? clock(TimeInterval(wait)) : app.t("\(wait) с", "\(wait)s"))
            }
            forms = [[reason, tryNumber, again, elapsed].compactMap { $0 },
                     [reason, again].compactMap { $0 },
                     [reason]]
            tone = "warn"
            busy = false
        default:
            let stepTime = clock(now.timeIntervalSince(agent.activitySince))
            // The model's own line, when it said one (`status`): in place of
            // what Agents makes of the step, the step's tool after it.
            let said = modelLine(session, app, now: now)
            let step = (said ?? doing(activity, app)) + " " + stepTime
            let silent = now.timeIntervalSince(agent.lastHeard)
            let quietIsTheTool: Bool = switch activity {
            // Compacting says nothing until it is done: a long one (104 s,
            // the operator's, 11-27) is no silence to worry about.
            case .tool, .asking, .compacting: true
            default: false
            }
            let silence = !quietIsTheTool && silent >= silenceShown ? app.t("тишина ", "silent ") + clock(silent) : nil
            let total = elapsed.map { app.t("всего ", "in all ") + $0 }
            let tokens = agent.tokens.total > 0 ? agent.tokens : nil
            forms = [[step, silence, total, tokens.map { tokenCount($0, app) }].compactMap { $0 },
                     [step, silence, total, tokens.map { tokenCount($0, app, short: true) }].compactMap { $0 },
                     [step, silence, tokens.map { tokenCount($0, app, short: true) }].compactMap { $0 },
                     [step, silence].compactMap { $0 },
                     // The narrowest, cut at its end by uDeck: what matters
                     // most first — the silence, else the step's time — so
                     // that a long tool's name is what is cut (lab 45989126124:
                     // «Отправляет запрос 0:36 · ти…»).
                     [silence.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? stepTime, said ?? doing(activity, app)]]
            // Blue as the dot by the name while it works (Q269 «1»).
            tone = silence == nil ? "info" : "warn"
            if case .asking = activity { busy = false }
        }
        var texts: [String] = []
        for form in forms.map({ $0.joined(separator: " · ") }) where !texts.contains(form) { texts.append(form) }
        var badge: [String: JSONValue] = ["text": .string(texts[0]), "tone": .string(tone)]
        if busy { badge["busy"] = true }
        if texts.count > 1 { badge["shorter"] = .array(texts.dropFirst().map { .string($0) }) }
        return ["id": "live", "items": [["badge": .object(badge)]]]
    }

    static func doing(_ activity: AgentActivity, _ app: AgentsApp) -> String {
        switch activity {
        case .requesting: app.t("Отправляет запрос", "Asking the model")
        case .thinking: app.t("Думает", "Thinking")
        case .writing: app.t("Пишет ответ", "Writing")
        case .preparing(let tool): app.t("Готовит \(tool)", "Preparing \(tool)")
        case .tool(let tool): app.t("Выполняет \(tool)", "Running \(tool)")
        case .asking: app.t("Ждёт твоего ответа", "Waiting for you")
        case .compacting: app.t("Сжимает разговор", "Compacting")
        case .retrying: app.t("Повторяет запрос", "Trying again")
        }
    }

    /// Why a call is tried again, in words.
    static func retryReason(status: Int?, error: String, _ app: AgentsApp) -> String {
        let code = status.map { " (\($0))" } ?? ""
        switch status {
        case 529?: return app.t("Сервер перегружен", "The server is overloaded") + code
        case 429?: return app.t("Лимит запросов", "Too many requests") + code
        case let value? where value >= 500: return app.t("Ошибка сервера", "A server error") + code
        case let value? where value >= 400: return app.t("Запрос отклонён", "The request was refused") + code
        default:
            if error.lowercased().contains("overload") { return app.t("Сервер перегружен", "The server is overloaded") }
            if error.isEmpty || error.lowercased().contains("connect") || error.lowercased().contains("network") {
                return app.t("Нет связи с сервером", "No connection to the server")
            }
            return clipped(error, 120)
        }
    }

    /// «↓ ~1,4 тыс. токенов» — the tilde while part of it is an estimate.
    /// «↓ ~30,7 тыс. токенов», and short, «↓ ~30,7 тыс.».
    static func tokenCount(_ tokens: TurnTokens, _ app: AgentsApp, short: Bool = false) -> String {
        let about = tokens.estimated ? "~" : ""
        let total = tokens.total
        guard total >= 1000 else {
            return "↓ " + about + (short ? "\(total)" : app.t("\(total) токенов", "\(total) tokens"))
        }
        let thousands = (Double(total) / 1000 * 10).rounded() / 10
        let number = thousands >= 100 ? String(Int(thousands.rounded())) : String(format: "%.1f", thousands)
        let russian = number.replacingOccurrences(of: ".", with: ",") + (short ? " тыс." : " тыс. токенов")
        return "↓ " + about + app.t(russian, number + (short ? "k" : "k tokens"))
    }

    /// Under the feed while messages wait for the step the agent is on: how
    /// many, and «Отправить сейчас» — the step stopped, they go at once (the
    /// operator, 11-27: a message queued, and nothing to send it with).
    static func waitingRow(_ session: Conversation, _ app: AgentsApp) -> JSONValue? {
        let agent = session.current
        let count = agent.waitingMessages.count
        guard count > 0, agent.state == .working else { return nil }
        let said = app.t(russianCount(count, "сообщение ждёт", "сообщения ждут", "сообщений ждут"),
                         count == 1 ? "1 message waits" : "\(count) messages wait")
        // Several: all of them at once, one message (11-29).
        let button: JSONValue = count > 1
            ? ["button": ["id": "waiting:all", "label": .string(app.t("Отправить все сразу", "Send them all now")),
                          "note": .string(app.t("Остановить шаг и отправить все одним сообщением",
                                                "Stop the step and send them all as one message"))]]
            : ["button": ["id": "waiting:now", "label": .string(app.t("Отправить сейчас", "Send now"))]]
        return ["id": "waiting", "items": [
            ["badge": ["text": .string(said), "tone": "info"]],
            ["spacer": true],
            button,
        ]]
    }

    /// Under the feed while a Stop left messages unsent: how many, and the
    /// two ways on — all sent, oldest first, or their text into the field
    /// (the operator's «1», 11-26).
    static func unsentRow(_ session: Conversation, _ app: AgentsApp) -> JSONValue? {
        let count = session.unsentMessages.count
        guard count > 0, !session.current.isEnded else { return nil }
        let said = app.t(russianCount(count, "сообщение не отправлено", "сообщения не отправлены", "сообщений не отправлено"),
                         count == 1 ? "1 message not sent" : "\(count) messages not sent")
        return ["id": "unsent", "items": [
            ["badge": ["text": .string(said), "tone": "wait"]],
            ["spacer": true],
            ["button": ["id": "unsent:send", "label": .string(app.t("Отправить все", "Send all"))]],
            ["button": ["id": "unsent:field", "label": .string(app.t("В поле", "Into the field"))]],
        ]]
    }

    /// The context's strip, or its details in a line, under the card's line.
    static func contextRows(_ session: Conversation, _ app: AgentsApp) -> [JSONValue] {
        guard let facts = ContextCard.facts(session, app) else { return [] }
        return ContextCard.rows(facts, app.settings.context, app)
    }

    /// What the session is doing, how full its context is, and where it works.
    static func status(_ session: Conversation, _ app: AgentsApp) -> JSONValue {
        // No «Работает 3:10» or «Ждёт тебя» first (Q269 «1»): the dot by the
        // name says how it goes, the line above the field what it does and
        // for how long — the time said once. Only a view of a session run
        // elsewhere is said here, which no dot tells.
        var items: [JSONValue] = heldBadge(session, app).map { [["badge": $0]] } ?? []
        // As the operator built it (11-28), each part a setting.
        if let facts = ContextCard.facts(session, app), let badge = ContextCard.badge(facts, app.settings.context, app) {
            items.append(["badge": badge])
        }
        // What is left of the chat's account's limits (12-04, the operator's «1»).
        if case .claude(let chat) = session.current, let limits = limitsBadge(chat, app) { items.append(["badge": limits]) }
        if let cup = app.keepAwakeBadge() { items.append(["badge": cup]) }
        // A server down: said, and a click opens `/mcp`'s list (11-28).
        if case .claude(let chat) = session.current, let alert = mcpAlert(chat, app) { items.append(alert) }
        // What runs in the background, and the list of it on a click (11-29).
        if case .claude(let chat) = session.current, let tasks = tasksBadge(chat, app) { items.append(tasks) }
        if case .codex(let codex) = session.current, let limits = codex.rateLimits, let badge = codexLimits(limits, app) {
            items.append(["badge": badge])
        }
        if !narrow(app) {
            items.append(["badge": ["text": .string(session.folder.lastPathComponent), "icon": "folder"]])
        }
        return ["bar": ["id": "status", "items": .array(items)]]
    }

    /// How much of the chat's account is used (12-04, the operator: «мне не
    /// нравится что я не вижу сколько у меня лимитов осталось», «1» on the
    /// page of places; 12-05: «мне нравится чтобы показывало сколько
    /// потратилось» — used, as the context's badge says it): «Лимит 17%»
    /// beside the context — the fuller of the 5 hours and the week — blue,
    /// yellow from 60%, red from 85%; a click shows every account's two
    /// windows, when the week resets, and how long it lasts at the pace of the
    /// last hour. Nothing until a limit is known.
    static func limitsBadge(_ chat: ChatSession, _ app: AgentsApp, now: Date = Date()) -> JSONValue? {
        guard app.settings.bool("limits_badge", true), let limits = app.limits[chat.account.name],
              leftOf(limits, now: now) != nil else { return nil }
        // The fuller window as it was said, not 1 − left: 0.3 stays 0.3.
        let used = limits.isLimited(at: now) ? 1
            : limits.windows(now: now).filter { $0.name != "limit" }.map(\.used).max() ?? 0
        let text: String
        if limits.isLimited(at: now), let until = limits.limitedUntil {
            text = app.t("Лимит до ", "Limit until ") + time(until, app, now: now)
        } else {
            text = app.t("Лимит ", "Limit ") + percent(used)
        }
        return ["text": .string(text), "tone": .string(usedTone(used)),
                "fill": .number(used), "shorter": [.string(percent(used))],
                "details": .array(limitsDetails(chat, app, now: now))]
    }

    /// A share used, as it is coloured: blue, yellow from 60%, red from 85%.
    static func usedTone(_ used: Double) -> String { used >= 0.85 ? "crit" : used >= 0.6 ? "warn" : "info" }

    /// What is left of an account, the fuller window counting; 0 at its limit,
    /// nil while nothing of it is known.
    static func leftOf(_ limits: AccountLimits, now: Date) -> Double? {
        let windows = limits.windows(now: now).filter { $0.name != "limit" }
        guard !windows.isEmpty || limits.isLimited(at: now) else { return nil }
        if limits.isLimited(at: now) { return 0 }
        return max(0, 1 - (windows.map(\.used).max() ?? 0))
    }

    /// The badge's list, as drawn on the page of variants (12-04, «1»): each
    /// account a heading — the chat's first, «этот чат» beside it — then its
    /// 5 hours and week used, each on a line of its own with the figure on
    /// the right, and one line of when the week resets and, for the chat's,
    /// whether it lasts; a thin line between accounts; Codex last; an account
    /// nothing is known of is left out.
    static func limitsDetails(_ chat: ChatSession, _ app: AgentsApp, now: Date) -> [JSONValue] {
        if app.places[app.here]?.drawsTiles == true { return limitsTiles(chat, app, now: now) }
        var groups: [[JSONValue]] = []
        let accounts = app.accounts.filter { $0.name == chat.account.name } + app.accounts.filter { $0.name != chat.account.name }
        for account in accounts {
            guard let limits = app.limits[account.name], leftOf(limits, now: now) != nil else { continue }
            let mine = account.name == chat.account.name
            var heading: [JSONValue] = [["title": ["text": .string(accountName(account, app))]]]
            if mine { heading.append(["tag": .string(app.t("этот чат", "this chat"))]) }
            var rows: [JSONValue] = [["bar": ["id": .string("limits-" + account.name), "items": .array(heading)]]]
            var week: AccountPicker.Window?
            for window in limits.windows(now: now) where window.name != "limit" {
                rows.append(limitMeter(window.isWeekly ? app.t("Неделя", "Week") : app.t("5 часов", "5 hours"), used: window.used))
                if window.isWeekly { week = window }
            }
            var said: [String] = []
            if limits.isLimited(at: now), let until = limits.limitedUntil {
                said.append(app.t("Упёрлась в лимит до ", "At its limit until ") + time(until, app, now: now))
            } else if let resets = week?.resetsAt, resets > now {
                said.append(app.t("Неделя сбросится ", "The week resets ") + when(resets, app, now: now))
            }
            if mine, !limits.isLimited(at: now), let rate = limits.weekPerHour(now: now), rate > 0.001, let used = week?.used {
                let lasts = now.addingTimeInterval((1 - used) / rate * 3600)
                said.append(week?.resetsAt.map { lasts >= $0 } == true ? app.t("при нынешней скорости хватит до сброса", "at this pace it lasts until then")
                    : app.t("при нынешней скорости хватит на ", "at this pace it lasts ") + ContextCard.until(lasts, app))
            }
            if !said.isEmpty { rows.append(["text": .string(said.joined(separator: " · "))]) }
            groups.append(rows)
        }
        if let codex = app.conversations.lazy.compactMap({ $0.codex?.rateLimits }).first ?? app.codexLimits, codex.primary != nil || codex.secondary != nil {
            let plan = codex.planType.map { " · " + $0.capitalFirst } ?? ""
            var rows: [JSONValue] = [["bar": ["id": "limits-codex", "items": [["title": ["text": .string("Codex" + plan)]]]]]]
            var weekResets: Date?
            for window in [codex.primary, codex.secondary].compactMap({ $0 }) {
                let used = (window.usage.resetsAt.map { $0 <= now } ?? false) ? 0 : window.usage.used
                let label = window.minutes == 7 * 24 * 60 ? app.t("Неделя", "Week")
                    : window.minutes == 300 ? app.t("5 часов", "5 hours") : windowName(window.minutes, app).capitalFirst
                rows.append(limitMeter(label, used: used))
                if window.minutes == 7 * 24 * 60 { weekResets = window.usage.resetsAt }
            }
            if let resets = weekResets, resets > now {
                rows.append(["text": .string(app.t("Неделя сбросится ", "The week resets ") + when(resets, app, now: now))])
            }
            groups.append(rows)
        }
        guard !groups.isEmpty else { return [["text": .string(app.t("Лимиты пока не известны", "Limits not known yet"))]] }
        // A thin line over each heading but the first.
        return groups.enumerated().flatMap { index, rows -> [JSONValue] in
            guard index > 0, var first = rows.first?["bar"]?.object else { return rows }
            first["divider"] = true
            return [["bar": .object(first)]] + rows.dropFirst()
        }
    }

    /// One window used, on a line: «5 часов ▬▬ 30%» (12-05: used, not left).
    /// The badge's list as tiles, for a uDeck that draws them (12-05, the
    /// operator's «1» of the page of tiles): an account a tile — the chat's
    /// first, tinted, «· этот чат» by its name — with ✳ for Claude, ◎ for
    /// Codex, when it resets at the right, its 5 hours and week used on a line
    /// each; a window used up pink and said under it, «Исчерпана — до Вс
    /// 23:59»; for the chat's, a word on its pace only when the week ends
    /// before it resets. An account nothing is known of is left out. Capitals
    /// as everywhere (Q240 «1»: what stands alone with a capital, small only
    /// after «·»): «с маленьких букв» was read as small letters, and he had
    /// asked for capitals (12-06: «я же просил с большой»).
    static func limitsTiles(_ chat: ChatSession, _ app: AgentsApp, now: Date) -> [JSONValue] {
        var tiles: [JSONValue] = []
        let accounts = app.accounts.filter { $0.name == chat.account.name } + app.accounts.filter { $0.name != chat.account.name }
        for account in accounts {
            guard let limits = app.limits[account.name], leftOf(limits, now: now) != nil else { continue }
            let mine = account.name == chat.account.name
            let limited = limits.isLimited(at: now)
            let windows = limits.windows(now: now).filter { $0.name != "limit" }
            let week = windows.first(where: \.isWeekly)
            // At its limit with no window said to be full: the fullest is the one.
            let fullest = limited && !windows.contains { $0.used >= 0.999 } ? windows.max { $0.used < $1.used }?.name : nil
            var head: [JSONValue] = [["mark": ["text": "✳", "tone": "wait"]],
                                     ["title": ["text": .string(accountName(account, app))]]]
            if mine { head.append(["note": ["text": .string(app.t("· этот чат", "· this chat")), "tone": "info"]]) }
            head.append(["spacer": true])
            if let resets = limited ? limits.limitedUntil : week?.resetsAt, resets > now {
                head.append(["note": ["text": .string(app.t("Сброс ", "Resets ") + time(resets, app, now: now))]])
            }
            var rows: [JSONValue] = [["bar": ["id": .string("limits-" + account.name), "items": .array(head)]]]
            for window in windows {
                let spent = window.used >= 0.999 || window.name == fullest
                rows.append(tileMeter(window.isWeekly ? app.t("Неделя", "Week") : app.t("5 часов", "5 hours"), used: window.used, spent: spent))
                if spent {
                    rows.append(spentNote(weekly: window.isWeekly, until: (limited ? limits.limitedUntil : nil) ?? window.resetsAt, app, now: now))
                }
            }
            if mine, !limited, let week, let resets = week.resetsAt, let rate = limits.weekPerHour(now: now), rate > 0.001 {
                let lasts = now.addingTimeInterval((1 - week.used) / rate * 3600)
                if lasts < resets {
                    rows.append(["note": ["text": .string(app.t("Так неделя кончится через ", "At this pace the week ends in ")
                                                          + ContextCard.until(lasts, app) + app.t(" — раньше сброса", " — before it resets")),
                                          "tone": "warn", "dot": true]])
                }
            }
            var group: [String: JSONValue] = ["rows": .array(rows)]
            if mine { group["accent"] = true }
            tiles.append(["group": .object(group)])
        }
        if let codex = app.conversations.lazy.compactMap({ $0.codex?.rateLimits }).first ?? app.codexLimits, codex.primary != nil || codex.secondary != nil {
            let windows = [codex.primary, codex.secondary].compactMap { $0 }
            let weekResets = windows.first { $0.minutes == 7 * 24 * 60 }?.usage.resetsAt
            var head: [JSONValue] = [["mark": ["text": "◎", "tone": "info"]], ["title": ["text": "Codex"]]]
            if let plan = codex.planType, !plan.isEmpty { head.append(["note": ["text": .string(plan.capitalFirst)]]) }
            head.append(["spacer": true])
            if let resets = weekResets, resets > now {
                head.append(["note": ["text": .string(app.t("Сброс ", "Resets ") + time(resets, app, now: now))]])
            }
            var rows: [JSONValue] = [["bar": ["id": "limits-codex", "items": .array(head)]]]
            for window in windows {
                let used = (window.usage.resetsAt.map { $0 <= now } ?? false) ? 0 : window.usage.used
                let weekly = window.minutes == 7 * 24 * 60
                let label = weekly ? app.t("Неделя", "Week") : window.minutes == 300 ? app.t("5 часов", "5 hours")
                    : windowName(window.minutes, app).capitalFirst
                rows.append(tileMeter(label, used: used, spent: used >= 0.999))
                if used >= 0.999 { rows.append(spentNote(weekly: weekly, until: window.usage.resetsAt, app, now: now)) }
            }
            tiles.append(["group": ["rows": .array(rows)]])
        }
        return tiles.isEmpty ? [["note": ["text": .string(app.t("Лимиты пока не известны", "Limits not known yet"))]]] : tiles
    }

    /// A window's line on a tile: used, green — yellow from 60%, red from
    /// 85% — or spent, which uDeck draws as an empty pink track.
    static func tileMeter(_ label: String, used: Double, spent: Bool) -> JSONValue {
        let used = spent ? 1 : max(0, min(1, used))
        return ["meter": ["value": .number(used), "label": .string(label), "caption": .string(percent(used)), "inline": true,
                          "state": .string(spent || used >= 0.85 ? "crit" : used >= 0.6 ? "warn" : "ok")]]
    }

    /// What a window used up says under it: «Исчерпана — до Вс 23:59».
    static func spentNote(weekly: Bool, until: Date?, _ app: AgentsApp, now: Date) -> JSONValue {
        var text = weekly ? app.t("Исчерпана", "Used up") : app.t("Исчерпаны", "Used up")
        if let until, until > now { text += " — " + app.t("до ", "until ") + time(until, app, now: now) }
        return ["note": ["text": .string(text), "tone": "crit"]]
    }

    static func limitMeter(_ label: String, used: Double) -> JSONValue {
        let used = max(0, min(1, used))
        return ["meter": ["value": .number(used), "label": .string(label), "caption": .string(percent(used)), "inline": true,
                          "state": .string(used >= 0.85 ? "crit" : used >= 0.6 ? "warn" : "ok")]]
    }

    /// A share of the week an hour, as a person reads it: «0.4», «3».
    static func paceShare(_ rate: Double, _ app: AgentsApp) -> String {
        let percent = rate * 100
        guard percent < 1 else { return "\(Int(percent.rounded()))" }
        let tenth = String(format: "%.1f", percent)
        return app.t(tenth.replacingOccurrences(of: ".", with: ","), tenth)
    }

    /// Codex's own limits for the account it runs on, as the Claude accounts'
    /// are said in their menu: «5 ч 34% · неделя 12%», tinted as they fill.
    static func codexLimits(_ limits: CodexRateLimits, _ app: AgentsApp) -> JSONValue? {
        let windows = [limits.primary, limits.secondary].compactMap { $0 }
        guard !windows.isEmpty else { return nil }
        let text = windows.map { window in
            windowName(window.minutes, app) + " " + "\(Int((window.usage.used * 100).rounded()))%"
        }.joined(separator: " · ").capitalFirst
        let fullest = windows.map(\.usage.used).max() ?? 0
        let tone = fullest >= 0.9 ? "crit" : fullest >= 0.75 ? "warn" : "info"
        return ["text": .string(text), "tone": .string(tone), "icon": "account"]
    }

    static func windowName(_ minutes: Int?, _ app: AgentsApp) -> String {
        guard let minutes else { return app.t("лимит", "limit") }
        if minutes == 7 * 24 * 60 { return app.t("неделя", "week") }
        if minutes % (24 * 60) == 0 { return app.t("\(minutes / (24 * 60)) д", "\(minutes / (24 * 60))d") }
        if minutes % 60 == 0 { return app.t("\(minutes / 60) ч", "\(minutes / 60)h") }
        return app.t("\(minutes) мин", "\(minutes)m")
    }

    /// A session shown here but run in another place: said among the badges.
    static func heldBadge(_ session: Conversation, _ app: AgentsApp) -> JSONValue? {
        guard app.heldBack[session.id] != nil else { return nil }
        return ["text": .string(app.t("Только просмотр", "View only")), "tone": "warn", "icon": "info"]
    }

    /// The field, with the login, the model and the effort beside Send —
    /// the model and the effort in one menu on a narrow card. The model menu
    /// lists the other provider's models too: one of them takes the
    /// conversation over.
    /// What the person sent in a chat, newest first, for ↑ in its field (the
    /// uDeck after 0.9.42): whole, 30 at most and 20,000 characters in all —
    /// the card is sent five times a second — but always the last.
    nonisolated static func sent(_ feed: [FeedItem]) -> [String] {
        var sent: [String] = []
        var length = 0
        for case .user(_, let text) in feed.reversed() where !text.isEmpty && text != sent.last {
            length += text.count
            guard sent.isEmpty || (length <= 20_000 && sent.count < 30) else { break }
            sent.append(text)
        }
        return sent
    }

    static func input(_ session: Conversation, _ app: AgentsApp, held: Bool, sent: [String] = []) -> JSONValue {
        let agent = session.current
        let placeholder = held ? app.t("Только просмотр — сессия идёт в другом месте", "View only — it runs elsewhere")
            : agent.isEnded ? stateWord(session, app)
            : agent.state == .working ? (narrow(app) ? app.t("По ходу", "Mid-turn")
                : app.t("Работает · сообщение войдёт после текущего шага", "Working · a message goes in after the current step"))
            : narrow(app) ? app.t("Сообщение", "Message")
            : app.t("Сообщение · Return отправляет, Shift+Return — новая строка",
                    "Message · Return sends, Shift+Return starts a new line")
        var input: [String: JSONValue] = [
            "id": "message",
            "placeholder": .string(placeholder),
            "enabled": .bool(!agent.isEnded && !held),
        ]
        // What is typed is this chat's own (uDeck 0.9.45).
        input["draft"] = .string(session.draft)
        if agent.state == .working { input["stop"] = "stop" }
        // Files go with a message: pictures as pictures, the rest by path (uDeck 0.9.17).
        if !held, !agent.isEnded { input["files"] = true }
        // ↑ in the empty field brings back what was sent (uDeck after 0.9.42).
        if !held, !agent.isEnded, !sent.isEmpty { input["history"] = .array(sent.map { .string($0) }) }
        // Unsent messages put back to be edited: in the field until sent from it (uDeck 0.9.19).
        if let fill = session.fill { input["fill"] = ["id": .string(fill.id), "text": .string(fill.text)] }
        // Commands, skills and files on «/» and «@» (uDeck 0.9.25).
        if !held, !agent.isEnded {
            var suggest: [String: JSONValue] = ["tabs": .array(AgentsSuggest.tabs(app)),
                                                "items": .array(AgentsSuggest.items(agent, app))]
            let recent = app.recentCommands[agent.provider.rawValue] ?? []
            if !recent.isEmpty { suggest["recent"] = .array(recent.map { .string($0) }) }
            if let found = app.foundFiles[app.here] {
                suggest["found"] = ["tab": "files", "query": .string(found.query),
                                    "items": .array(found.files.enumerated().map { index, path in
                                        ["id": .string("f:\(index):" + path), "tab": "files", "text": .string("@" + path),
                                         "title": .string((path as NSString).lastPathComponent),
                                         "detail": .string((path as NSString).deletingLastPathComponent)]
                                    })]
            }
            input["suggest"] = .object(suggest)
        }
        guard !held, !agent.isEnded, !compact(app) else { return .object(input) }
        input["pickers"] = .array(sessionPickers(agent, session, app))
        return .object(input)
    }

    /// Under the field (11-28, the operator's «1»): one picker for the
    /// session — its model and effort in words, what is on as marks —
    /// opening a panel of its settings, each row pinnable; and beside it,
    /// those pinned, as pickers of their own. Every new setting is a row of
    /// the panel, not another picker.
    static func sessionPickers(_ agent: Agent, _ session: Conversation, _ app: AgentsApp) -> [JSONValue] {
        var menus: [String: [String: JSONValue]] = [:]
        var order: [String] = []
        if case .claude(let claude) = agent, app.accounts.count > 1, case .object(let account) = accountMenu(claude, app) {
            menus["account"] = account
            order.append("account")
        }
        let modelNote = agent.provider == .claude
            ? app.t("Модель Claude — сразу, в этой же сессии. Модель Codex — разговор перейдёт к нему",
                    "A Claude model right away, in this session. A Codex model — the conversation moves to it")
            : app.t("Модель Codex — со следующего сообщения. Модель Claude — разговор перейдёт к нему",
                    "A Codex model from the next message. A Claude model — the conversation moves to it")
        var model: [String: JSONValue] = [
            "id": "model", "icon": "model", "text": .string(agent.modelName ?? app.t("Модель", "Model")),
            "note": .string(modelNote), "options": .array(modelOptions(session, app, prefix: "")),
        ]
        if let current = agent.currentModel.map({ agent.provider.rawValue + ":" + $0.value }) { model["selected"] = .string(current) }
        menus["model"] = model
        order.append("model")
        var effort: [String: JSONValue] = [
            "id": "effort", "icon": "effort",
            "text": .string(app.effortShown(agent).map { effortName($0, app) } ?? app.t("Усилие", "Effort")),
            "note": .string(agent.provider == .claude
                ? app.t("Со следующего сообщения: сессия продолжится с ним", "From the next message: the session continues with it")
                : app.t("Со следующего сообщения", "From the next message")),
            "options": .array(effortLevels(agent).map { ["id": .string($0), "text": .string(effortName($0, app))] }),
        ]
        if let level = app.effortShown(agent) { effort["selected"] = .string(level) }
        menus["effort"] = effort
        order.append("effort")

        // In the panel a row is named by what it is; its value is the chosen option.
        let names = ["account": app.t("Учётка", "Account"), "model": app.t("Модель", "Model"), "effort": app.t("Усилие", "Effort")]
        var panel: [JSONValue] = order.compactMap { id in
            guard var row = menus[id] else { return nil }
            row["text"] = .string(names[id] ?? id)
            row["pin"] = .bool(app.pins.contains(id))
            return .object(row)
        }
        var marks: [JSONValue] = []
        if case .claude(let claude) = agent {
            panel.append([
                "id": "chrome", "icon": "browser", "text": .string(app.t("Браузер Chrome", "Chrome browser")), "style": "switch",
                "options": [["id": "on", "text": .string(app.t("Вкл", "On"))], ["id": "off", "text": .string(app.t("Выкл", "Off"))]],
                "selected": .string(claude.chrome == true ? "on" : "off"),
                "note": .string(app.t("Сессия продолжится с ним или без него", "The session continues with it or without it")),
            ])
            if claude.chrome == true { marks.append("browser") }
        }

        // What new chats start with, under the chat's own (Q287 «1»): a part
        // of its own under a heading where uDeck draws one, else named so.
        let sections = app.places[app.here]?.drawsSections == true
        if sections, case .object(var first)? = panel.first {
            first["section"] = .string(app.t("Этот чат", "This chat"))
            panel[0] = .object(first)
        }
        panel += newChatRows(session, app, sections: sections)

        let narrowCard = narrow(app)
        var pickers: [JSONValue] = narrowCard ? [] : order.filter(app.pins.contains).compactMap { menus[$0].map(JSONValue.object) }
        let summary = narrowCard ? shortModel(agent)
            : (agent.modelName ?? app.t("Модель", "Model")) + " · " + (app.effortShown(agent).map { effortName($0, app).lowerFirst } ?? app.t("усилие", "effort"))
        var chip: [String: JSONValue] = [
            "id": "panel", "text": .string(summary), "panel": .array(panel), "settings": "",
            "note": .string(app.t("Модель — сразу; усилие и Chrome — сессия продолжится с ними",
                                  "The model at once; the effort and Chrome — the session continues with them")),
        ]
        if !marks.isEmpty { chip["marks"] = .array(marks) }
        pickers.append(.object(chip))
        return pickers
    }


    /// The model and the effort new chats start with (Q287 «1»): «Как в
    /// Claude Code» — what it has now, said — then every model of Claude and
    /// of Codex, and every level an effort can be, «Максимум» too.
    static func newChatRows(_ session: Conversation, _ app: AgentsApp, sections: Bool) -> [JSONValue] {
        let defaults = app.newChats
        let auto = app.t("Как в Claude Code", "As in Claude Code")
        func models(_ provider: Provider) -> [ModelChoice] {
            session.agents[provider]?.models.nonEmpty ?? app.knownModels[provider] ?? []
        }
        // The CLI's own default, named by the model it is now.
        let claude = models(.claude)
        let now = claude.first { $0.value == "default" }?.resolved
            .flatMap { resolved in claude.first { $0.value != "default" && $0.resolved == resolved }?.name }
        var modelOptions: [JSONValue] = [["id": "auto", "text": .string(auto),
                                          "note": .string(now.map { app.t("сейчас ", "now ") + $0 } ?? "")]]
        for provider in Provider.allCases {
            modelOptions += models(provider).filter { $0.value != "default" }.map {
                ["id": .string(provider.rawValue + ":" + $0.value), "text": .string($0.name), "group": .string(provider.name)]
            }
        }
        // One chosen that is no longer listed is still shown as chosen.
        if let chosen = defaults.model, !modelOptions.contains(where: { $0["id"]?.string == chosen }) {
            modelOptions.append(["id": .string(chosen), "text": .string(String(chosen.split(separator: ":").last ?? ""))])
        }
        let rank = { (level: String) in NewChatDefaults.levels.firstIndex(of: level) ?? NewChatDefaults.levels.count }
        var levels = Set(Provider.allCases.flatMap { models($0).flatMap(\.efforts) })
        if levels.isEmpty { levels = ["low", "medium", "high", "xhigh", "max"] }
        if let chosen = defaults.effort { levels.insert(chosen) }
        let cliEffort = app.cliEffort(app.autoAccount ? (app.autoPick()?.account ?? app.account) : app.account,
                                      model: claude.first { $0.value == "default" }?.resolved)
        let effortOptions: [JSONValue] = [["id": "auto", "text": .string(auto),
                                           "note": .string(cliEffort.map { app.t("сейчас ", "now ") + effortName($0, app).lowerFirst } ?? "")]]
            + levels.sorted { rank($0) < rank($1) }.map { ["id": .string($0), "text": .string(effortName($0, app))] }
        var model: [String: JSONValue] = [
            "id": "new-model", "icon": "model",
            "text": .string(sections ? app.t("Модель", "Model") : app.t("Модель новых чатов", "Model of new chats")),
            "options": .array(modelOptions), "selected": .string(defaults.model ?? "auto"),
            "note": .string(app.t("С ней начнётся каждый новый чат; в самом чате она меняется как обычно",
                                  "Every new chat starts with it; in the chat itself it changes as ever")),
        ]
        if sections { model["section"] = .string(app.t("Новые чаты", "New chats")) }
        let effort: [String: JSONValue] = [
            "id": "new-effort", "icon": "effort",
            "text": .string(sections ? app.t("Усилие", "Effort") : app.t("Усилие новых чатов", "Effort of new chats")),
            "options": .array(effortOptions), "selected": .string(defaults.effort ?? "auto"),
            "note": .string(app.t("С ним начнётся каждый новый чат; модель, которой его нет, возьмёт ближайшее ниже",
                                  "Every new chat starts with it; a model without it takes the nearest below")),
        ]
        return [.object(model), .object(effort)]
    }

    /// The active provider's models, then the other's, under its name with
    /// what choosing one means.
    static func modelOptions(_ session: Conversation, _ app: AgentsApp, prefix: String) -> [JSONValue] {
        let active = session.active
        var out: [JSONValue] = []
        for provider in [active] + Provider.allCases.filter({ $0 != active }) {
            let models = session.agents[provider]?.models.nonEmpty ?? app.knownModels[provider] ?? []
            let group = provider == active ? provider.name
                : provider.name + app.t(" — разговор перейдёт к нему", " — the conversation moves to it")
            out += models.map { ["id": .string(prefix + provider.rawValue + ":" + $0.value), "text": .string($0.name),
                                 "group": .string(group)] }
        }
        return out
    }

    // MARK: - Words

    /// The model's family alone, for a narrow card: «Opus», «GPT-6-Astra».
    static func shortModel(_ agent: Agent) -> String {
        let name = agent.modelName ?? ""
        if agent.provider == .codex { return name }
        return name.split(separator: " ").first.map(String.init) ?? name
    }

    /// `claude-opus-5-5` → «Opus 5.5»; anything else as it is.
    nonisolated static func prettyModel(_ id: String) -> String {
        let parts = id.split(separator: "[").first.map(String.init)?.split(separator: "-").map(String.init) ?? []
        guard parts.count >= 3, parts[0] == "claude" else { return id }
        let numbers = parts.dropFirst(2).prefix { Int($0) != nil }
        return parts[1].capitalized + (numbers.isEmpty ? "" : " " + numbers.joined(separator: "."))
    }

    static func effortLevels(_ agent: Agent) -> [String] {
        let offered = agent.currentModel?.efforts ?? agent.models.first?.efforts ?? []
        return offered.isEmpty ? ["low", "medium", "high", "xhigh", "max"] : offered
    }

    static func effortName(_ level: String, _ app: AgentsApp) -> String {
        switch level {
        case "none": app.t("Без размышлений", "No reasoning")
        case "minimal": app.t("Минимальное", "Minimal")
        case "low": app.t("Низкое", "Low")
        case "medium": app.t("Среднее", "Medium")
        case "high": app.t("Высокое", "High")
        case "xhigh": app.t("Очень высокое", "Very high")
        case "max": app.t("Максимум", "Max")
        case "ultra": app.t("Ультра", "Ultra")
        default: level
        }
    }

    /// The account menu by the field: «Авто» and why it picks what it picks,
    /// then each account with its limits — picking one moves the session.
    static func accountMenu(_ session: ChatSession, _ app: AgentsApp) -> JSONValue {
        let now = Date()
        let group = app.t("Учётка", "Account")
        var options: [JSONValue] = [["id": "auto", "text": .string(app.t("Авто", "Auto")), "group": .string(group),
                                     "note": .string(autoReason(app, now: now))]]
        for account in app.accounts {
            var option: [String: JSONValue] = ["id": .string(account.name), "text": .string(accountName(account, app)),
                                               "group": .string(group), "note": .string(limitsText(account, app, now: now))]
            let limits = app.limits[account.name]
            if limits?.isLimited(at: now) == true || (limits?.fiveHour?.used ?? 0) >= 0.9 || (limits?.week?.used ?? 0) >= 0.9 {
                option["tone"] = "warn"
            }
            options.append(.object(option))
        }
        let text = app.autoAccount ? app.t("Авто · ", "Auto · ") + accountName(session.account, app)
            : accountName(session.account, app)
        return ["id": "account", "text": .string(text), "icon": "account",
                "selected": .string(app.autoAccount ? "auto" : session.account.name),
                "note": .string(app.t("Выбор учётки здесь переносит эту сессию на неё сразу. «Авто» выбирает для новых сессий и переносит сессию, когда у учётки кончился лимит",
                                      "Choosing an account here moves this session to it now. Auto picks for new sessions and moves a session when its account runs out")),
                "options": .array(options)]
    }

    /// Why «Авто» picks what it would pick now.
    static func autoReason(_ app: AgentsApp, now: Date) -> String {
        guard let (account, pick) = app.autoPick(now: now) else {
            return app.t("Сейчас все учётки упёрлись в лимит", "Every account is at its limit now")
        }
        let name = accountName(account, app)
        let why: String = switch pick.reason {
        case .mostHeadroom:
            app.t("больше всего запаса", "the most left")
        case .burnsSoonest:
            app.t("её неделя сгорит раньше", "its week expires first")
        case .fewestSessions:
            app.t("меньше всего сессий", "the fewest sessions")
        case .onlyTheMainLeft:
            app.t("других не осталось", "nothing else is left")
        }
        return app.t("Сейчас ", "Now ") + name + ": " + why + (pick.estimated && app.limits.isEmpty ? app.t(" (оценка)", " (a guess)") : "")
    }

    /// An account's limits in a line, used, as the badge says them (12-05):
    /// «5 ч 92% · неделя 71% · сброс в 18:40».
    static func limitsText(_ account: ChatAccount, _ app: AgentsApp, now: Date) -> String {
        guard let limits = app.limits[account.name] else { return app.t("Лимиты ещё не известны", "Limits not known yet") }
        var parts: [String] = []
        let windows = limits.windows(now: now)
        if let five = windows.first(where: { $0.name == "5h" }) { parts.append(app.t("5 ч ", "5 h ") + percent(five.used)) }
        if let week = windows.first(where: { $0.name == "week" }) { parts.append(app.t("неделя ", "week ") + percent(week.used)) }
        if limits.isLimited(at: now), let until = limits.limitedUntil {
            parts.append(app.t("лимит до ", "limit until ") + time(until, app, now: now))
        } else if let five = limits.fiveHour, five.used >= 0.8, let resets = five.resetsAt {
            parts.append(app.t("сброс ", "resets ") + when(resets, app, now: now))
        }
        return parts.isEmpty ? app.t("Лимиты ещё не известны", "Limits not known yet") : parts.joined(separator: " · ").capitalFirst
    }

    static func percent(_ fraction: Double) -> String { "\(Int((max(0, min(1, fraction)) * 100).rounded()))%" }

    /// «в 18:40» today, «пт 18:40» another day.
    static func when(_ date: Date, _ app: AgentsApp, now: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? app.t("в ", "at ") + time(date, app, now: now)
            : time(date, app, now: now)
    }

    static func time(_ date: Date, _ app: AgentsApp, now: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: app.russian ? "ru_RU" : "en_US")
        format.dateFormat = Calendar.current.isDate(date, inSameDayAs: now) ? "HH:mm" : "EE HH:mm"
        return format.string(from: date)
    }

    static func accountName(_ account: ChatAccount, _ app: AgentsApp) -> String {
        account.configDir == nil ? app.t("Основная", "Main") : account.name
    }

    nonisolated static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600, minutes = total % 3600 / 60, rest = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    nonisolated static func russianCount(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        let word = switch count % 10 {
        case 1 where count % 100 != 11: one
        case 2...4 where !(12...14).contains(count % 100): few
        default: many
        }
        return "\(count) \(word)"
    }

    nonisolated static func questions(_ count: Int) -> String {
        switch count % 10 {
        case 1 where count % 100 != 11: "вопрос"
        case 2...4 where !(12...14).contains(count % 100): "вопроса"
        default: "вопросов"
        }
    }

    /// A saved session's folder and when it was last written to.
    static func savedNote(_ folder: String?, _ date: Date, _ app: AgentsApp) -> String {
        folder.map { $0 + " · " + ago(date, app) } ?? ago(date, app).capitalFirst
    }

    static func ago(_ date: Date, _ app: AgentsApp) -> String {
        let minutes = max(0, Int(Date().timeIntervalSince(date) / 60))
        if minutes < 1 { return app.t("только что", "just now") }
        if minutes < 60 { return app.t("\(minutes) мин назад", "\(minutes) min ago") }
        if minutes < 24 * 60 { return app.t("\(minutes / 60) ч назад", "\(minutes / 60) h ago") }
        return app.t("\(minutes / (24 * 60)) дн назад", "\(minutes / (24 * 60)) d ago")
    }

    /// A saved session written to a moment ago is open somewhere else (a
    /// terminal, another window): resuming it here would make two writers of
    /// one conversation. It opens to be read, and continues here only when
    /// asked to.
    static func heldRow(_ session: Conversation, _ app: AgentsApp) -> JSONValue {
        let minutes = app.heldBack[session.id].map { max(0, Int(Date().timeIntervalSince($0) / 60)) } ?? 0
        let when = minutes == 0 ? app.t("только что", "just now") : app.t("\(minutes) мин назад", "\(minutes) min ago")
        return ["id": .string("held-" + session.id.uuidString),
                "title": .string(app.t("Эта сессия сейчас идёт в другом месте", "This session is running elsewhere")),
                "detail": .string(app.t("Последняя запись — \(when). Продолжить здесь значит писать в неё вдвоём",
                                        "Last written \(when). Continuing here means two writers in one conversation")),
                "buttons": [
                    ["id": .string("here:" + session.id.uuidString), "label": .string(app.t("Продолжить здесь", "Continue here"))],
                    ["id": .string("drop:" + session.id.uuidString), "label": .string(app.t("Закрыть", "Close")), "primary": true],
                ]]
    }

    nonisolated static let longest = 4_000

    nonisolated static func clipped(_ text: String, _ limit: Int = longest) -> String {
        text.count <= limit ? text : String(text.prefix(limit)) + "…"
    }

    static func feedEntry(_ item: FeedItem, _ app: AgentsApp, label: String? = nil, files: [String]? = nil,
                          folder: URL? = nil, track: ContextTrack? = nil, window: Int? = nil) -> JSONValue {
        switch item {
        case .user(let id, let text):
            var entry: [String: JSONValue] = ["id": .string(id.uuidString), "role": "user", "text": .string(clipped(text))]
            // Drawn above the message, opened by a click (uDeck 0.9.23).
            if let files, !files.isEmpty { entry["files"] = .array(files.map { .string($0) }) }
            if label == Conversation.waitingLabel {
                entry["label"] = .string(app.t("Войдёт после текущего шага", "Goes in after the current step"))
            } else if label == Conversation.unsentLabel {
                entry["label"] = .string(app.t("Не отправлено", "Not sent"))
            } else if label == Conversation.startingLabel {
                entry["label"] = .string(app.t("Уйдёт, когда сессия запустится", "Goes once the session is up"))
            }
            return .object(entry)
        case .assistant(let id, let text, let streaming):
            // A finished answer's paths to files are links (uDeck 0.9.27).
            let shown = !streaming && folder != nil ? PathLinks.link(clipped(text), folder: folder!) : clipped(text)
            var entry: [String: JSONValue] = ["id": .string(id.uuidString), "role": "assistant", "text": .string(shown),
                                              "streaming": .bool(streaming)]
            if let label { entry["label"] = .string(label) }
            // The pages it speaks of, as cards under it (the uDeck after 0.9.41).
            if !streaming, let folder {
                let pages = PathLinks.pages(shown, folder: folder)
                if !pages.isEmpty { entry["pages"] = .array(pages.map { .string($0) }) }
            }
            return .object(entry)
        case .tool(let id, let name, let summary, let result):
            var entry: [String: JSONValue] = ["id": .string("tool-" + id), "role": "tool", "name": .string(name),
                                              "text": .string(clipped(summary.isEmpty ? name : name + "  " + summary, 300))]
            if let result {
                entry["detail"] = .string(clipped(result.preview, 1_200))
                if result.isError { entry["error"] = true }
            } else {
                entry["streaming"] = true
            }
            return .object(entry)
        case .peer(let id, let from, let text):
            // Another session's message: a line of its own, its words on a
            // click — not drawn as the person's.
            return ["id": .string(id.uuidString), "role": "tool", "name": "✉",
                    "text": .string(app.t("✉ Сообщение от сессии «\(from)»", "✉ A message from the session «\(from)»")),
                    "detail": .string(clipped(text, 4_000))]
        case .note(let id, let text):
            // A compaction marked as the operator chose (11-28): how full the
            // context was and is, and what the CLI left in its place — folded,
            // like a tool's output.
            if text.hasPrefix("compacted:"), app.settings.context.mark, let track,
               let index = Int(text.dropFirst("compacted:".count)), track.compactions.indices.contains(index) {
                let compaction = track.compactions[index]
                var said = ""
                if let window, window > 0, let from = compaction.fromTokens {
                    said = "\(ContextCard.pct(from, window))% → " + (compaction.toTokens.map { "\(ContextCard.pct($0, window))%" } ?? "…")
                }
                var entry: [String: JSONValue] = ["id": .string(id.uuidString), "role": "tool",
                                                  "name": .string(app.t("Контекст сжат", "Context compacted")),
                                                  "text": .string(app.t("Контекст сжат", "Context compacted") + (said.isEmpty ? "" : "  " + said))]
                if let summary = compaction.summary { entry["detail"] = .string(clipped(summary, 12_000)) }
                return .object(entry)
            }
            return ["id": .string(id.uuidString), "role": "note", "text": .string(noteText(text, app))]
        }
    }

    /// The notes the session keeps by name, in the card's language.
    static func noteText(_ text: String, _ app: AgentsApp) -> String {
        let session = app.selected
        func model(_ value: String) -> String {
            for provider in Provider.allCases {
                if let name = (session?.agents[provider]?.models ?? app.knownModels[provider] ?? []).first(where: { $0.value == value })?.name {
                    return name
                }
            }
            return value
        }
        if text.hasPrefix("handoff:") {
            let parts = text.dropFirst(8).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if parts.count == 5, let provider = Provider(rawValue: parts[0]) {
                let tokens = (Int(parts[4]) ?? 0)
                let amount = tokens >= 1000 ? app.t("около \(tokens / 1000) тыс. токенов", "about \(tokens / 1000)k tokens")
                    : app.t("около \(tokens) токенов", "about \(tokens) tokens")
                return app.t("Дальше отвечает ", "From here ") + provider.name + app.t("", " answers") + " · " + parts[1] + " — "
                    + app.t("ему передан разговор: \(russianCount(Int(parts[2]) ?? 0, "сообщение", "сообщения", "сообщений")), "
                            + "\(russianCount(Int(parts[3]) ?? 0, "действие", "действия", "действий")), ",
                            "handed the conversation: \(parts[2]) messages, \(parts[3]) actions, ") + amount
            }
        }
        if text.hasPrefix("model-next:") {
            return app.t("Модель: ", "Model: ") + model(String(text.dropFirst(11))) + app.t(" — со следующего сообщения", " — from the next message")
        }
        if text.hasPrefix("effort-next:") {
            return app.t("Усилие: ", "Effort: ") + effortName(String(text.dropFirst(12)), app).lowerFirst + app.t(" — со следующего сообщения", " — from the next message")
        }
        if text == "switch-busy" {
            return app.t("Сменить провайдера можно, когда ход закончится и вопросов нет",
                         "The provider can change once the turn is over and nothing waits")
        }
        if text == "resumed" { return app.t("Продолжено из истории", "Resumed from history") }
        if text == "stopped" { return app.t("Остановлено", "Stopped") }
        if text == "hung" {
            return app.t("Программа чата не отвечала на «Стоп» — запустил её заново, разговор цел. Что ждало, — внизу, в «не отправлено»",
                         "The chat's program took no Stop — started again, the conversation whole. What waited is below, not sent")
        }
        if text.hasPrefix("to-background:") {
            let what = String(text.dropFirst(14))
            return app.t("«\(what.isEmpty ? "Команда" : what)» ушла в фон и работает дальше — твоё сообщение передано сразу",
                         "“\(what.isEmpty ? "The command" : what)” went to the background and goes on — your message went in at once")
        }
        if text == "not-sent" {
            return app.t("Сообщение не дошло до агента — оно внизу, в «не отправлено»",
                         "The message did not reach the agent — it is below, not sent")
        }
        if text == "not sent: the session has ended" {
            return app.t("Не отправлено: сессия завершилась", "Not sent: the session has ended")
        }
        if text.hasPrefix("renamed:") { return app.t("Сессия называется «", "The session is called “") + text.dropFirst(8) + app.t("»", "”") }
        if text == "rename-how" {
            return app.t("Чтобы переименовать, напиши /rename и новое имя", "To rename it, write /rename and the new name")
        }
        if text.hasPrefix("group-in:") { return app.t("Сессия в группе «", "The session is in the group “") + text.dropFirst(9) + app.t("»", "”") }
        if text == "group-out" { return app.t("Сессия больше не в группе", "The session is in no group now") }
        if text.hasPrefix("group-renamed:") { return app.t("Группа называется «", "The group is called “") + text.dropFirst(14) + app.t("»", "”") }
        if text == "group-rename-how" {
            return app.t("Чтобы переименовать группу, напиши /rename-group Старое имя -> Новое имя",
                         "To rename a group, write /rename-group Old name -> New name")
        }
        if text == "loading-history" { return app.t("Читаю историю…", "Reading the history…") }
        if text == "compact" { return app.t("Сжимаю разговор…", "Compacting the thread…") }
        if text.hasPrefix("tasks-revived:") {
            let count = Int(text.dropFirst(14)) ?? 0
            return app.t("Сессию перезапустили, её фоновые задачи остановились (\(count)) — прошу вернуть нужные",
                         "The session was started again and its background tasks stopped (\(count)) — asking it to start the needed ones")
        }
        if text.hasPrefix("listener-revived:") {
            return app.t("Чат перестал слушать «", "The chat stopped listening to “") + text.dropFirst(17)
                + app.t("» — uDeck включает его снова", "” — uDeck starts it again")
        }
        if text.hasPrefix("task:") {
            let summary = String(text.dropFirst(5))
            return summary.isEmpty ? app.t("Фоновая задача закончилась", "A background task ended")
                : app.t("Фоновая задача: ", "Background task: ") + summary
        }
        if text == "compact-failed" { return app.t("Не удалось сжать разговор", "Could not compact the thread") }
        if text == "review-failed" { return app.t("Не удалось начать ревью", "Could not start the review") }
        if text == "model-how" {
            return app.t("Чтобы сменить модель, напиши /model и её имя — или выбери в меню модели",
                         "To change the model, write /model and its name — or pick it in the model menu")
        }
        if text.hasPrefix("model-unknown:") {
            return app.t("Нет такой модели: ", "No such model: ") + text.dropFirst(14)
        }
        if text == "effort-how" {
            return app.t("Чтобы сменить усилие, напиши /effort и уровень — или выбери в меню усилия",
                         "To change the effort, write /effort and a level — or pick it in the effort menu")
        }
        if text == "compacted" || text.hasPrefix("compacted:") { return app.t("Здесь контекст был сжат", "The context was compacted here") }
        if text.hasPrefix("pause-compact:") {
            let percent = text.dropFirst("pause-compact:".count)
            return app.t("Контекст заполнен на \(percent)% — сжимаю сейчас, в паузе, а не посреди работы",
                         "The context is \(percent)% full — compacting now, in the pause, not mid-turn")
        }
        if text.hasPrefix("carried:") {
            let tokens = ContextCard.tokens(Int(text.dropFirst("carried:".count)) ?? 0)
            return app.t("Новый разговор: итог прошлого (~\(tokens) токенов) уйдёт вместе с первым сообщением",
                         "A new chat: the last one's summary (~\(tokens) tokens) goes with the first message")
        }
        if text.hasPrefix("model:") { return app.t("Модель: ", "Model: ") + model(String(text.dropFirst(6))) }
        if text.hasPrefix("model-failed:") {
            return app.t("Не удалось сменить модель на ", "Could not switch the model to ") + model(String(text.dropFirst(13)))
        }
        if text.hasPrefix("effort:") {
            return app.t("Усилие: ", "Effort: ") + effortName(String(text.dropFirst(7)), app).lowerFirst
                + app.t(" — сессия продолжена с ним", " — the session continues with it")
        }
        if text.hasPrefix("limit-move:") || text.hasPrefix("limit-wait:") || text.hasPrefix("limit-stop:") {
            let parts = text.split(separator: ":", maxSplits: 1).last.map { $0.split(separator: "|").map(String.init) } ?? []
            func named(_ name: String) -> String {
                app.accounts.first { $0.name == name }.map { accountName($0, app) } ?? name
            }
            // «Лимит основной учётки», «на основную учётку»; a named one as it is.
            func whose(_ name: String) -> String {
                app.accounts.first { $0.name == name }?.configDir == nil && app.russian ? "основной учётки" : named(name)
            }
            func onto(_ name: String) -> String {
                app.accounts.first { $0.name == name }?.configDir == nil && app.russian ? "основную учётку" : named(name)
            }
            let epoch = parts.last.flatMap(Double.init).map { Date(timeIntervalSince1970: $0) } ?? Date()
            let at = time(epoch, app, now: Date())
            if text.hasPrefix("limit-move:"), parts.count == 3 {
                return app.t("Лимит \(whose(parts[0])) кончился, сброс в \(at) — сессия продолжилась на \(onto(parts[1]))",
                             "\(named(parts[0])) ran out of its limit, resets at \(at) — the session went on under \(named(parts[1]))")
            }
            if text.hasPrefix("limit-wait:"), parts.count == 2 {
                return app.t("Лимит кончился у всех учёток. Ближайший сброс — у \(whose(parts[0])) в \(at), тогда продолжу сам",
                             "Every account is at its limit. The first to reset is \(named(parts[0])) at \(at); it goes on then")
            }
            if parts.count == 2 {
                return app.t("Лимит \(whose(parts[0])) кончился, сброс в \(at) — тогда продолжу сам",
                             "\(named(parts[0])) ran out of its limit, resets at \(at); it goes on then")
            }
        }
        if text == "chrome:on" { return app.t("Сессия продолжается с браузером Chrome", "The session continues with Chrome") }
        if text == "chrome:off" { return app.t("Сессия продолжается без браузера", "The session continues without the browser") }
        if text.hasPrefix("signin-folder:") {
            let name = String(text.dropFirst("signin-folder:".count))
            return app.t("Вход «\(name)» в этой папке кончается — сессия продолжается со свежим входом того же аккаунта",
                         "The sign-in of «\(name)» here ends — the session goes on with the same account's newer one")
        }
        if text.hasPrefix("account:") {
            let name = String(text.dropFirst(8))
            let account = app.accounts.first { $0.name == name }
            return app.t("Сессия переехала на учётку ", "The session moved to the login ")
                + (account.map { accountName($0, app) } ?? name)
        }
        return clipped(text, 600)
    }

    static func askRow(_ ask: ChatAsk, _ app: AgentsApp) -> JSONValue {
        if let question = ask.ask.questions?.first {
            return ["id": .string(ask.requestID), "title": .string(question.question),
                    "buttons": .array(question.options.enumerated().map { index, option in
                        ["id": .string("opt:\(ask.requestID):\(index)"), "label": .string(option.label)]
                    })]
        }
        let short = narrow(app)
        var buttons: [JSONValue] = [["id": .string("allow:" + ask.requestID), "label": .string(app.t("Разрешить", "Allow")),
                                     "primary": true]]
        if ask.ask.offersAlways {
            buttons.append(["id": .string("always:" + ask.requestID),
                            "label": .string(short ? app.t("Всегда", "Always") : app.t("Разрешать всегда", "Always allow"))])
        }
        buttons.append(["id": .string("deny:" + ask.requestID), "label": .string(app.t("Отклонить", "Deny"))])
        return ["id": .string(ask.requestID),
                "title": .string(app.t("Хочет использовать ", "Wants to use ") + ask.ask.displayName),
                "detail": .string(ask.summary), "buttons": .array(buttons)]
    }

    static func codexAskRow(_ ask: CodexAsk, _ app: AgentsApp) -> JSONValue {
        let short = narrow(app)
        var buttons: [JSONValue] = [["id": .string("allow:" + ask.requestID), "label": .string(app.t("Разрешить", "Allow")),
                                     "primary": true]]
        if ask.ask.offersSession {
            buttons.append(["id": .string("always:" + ask.requestID),
                            "label": .string(short ? app.t("В сессии", "Session") : app.t("Разрешать в этой сессии", "Allow this session"))])
        }
        buttons.append(["id": .string("deny:" + ask.requestID), "label": .string(app.t("Отклонить", "Deny"))])
        return ["id": .string(ask.requestID), "title": .string(codexAskTitle(ask, app)), "detail": .string(codexAskDetail(ask, app)),
                "buttons": .array(buttons)]
    }

    /// What it asks about: the command, the tool's question — or, for more
    /// permissions, which, in the person's language, and why.
    static func codexAskDetail(_ ask: CodexAsk, _ app: AgentsApp) -> String {
        guard case .permissions(let network, let write, let read) = ask.ask.kind else { return ask.summary }
        var parts: [String] = []
        if network { parts.append(app.t("сеть", "the network")) }
        if !write.isEmpty { parts.append(app.t("запись: ", "writing: ") + write.joined(separator: ", ")) }
        if !read.isEmpty { parts.append(app.t("чтение: ", "reading: ") + read.joined(separator: ", ")) }
        let what = parts.isEmpty ? app.t("больше прав", "more permissions") : parts.joined(separator: "; ")
        return what + (ask.ask.reason.map { " — " + $0 } ?? "")
    }

    /// «Хочет выполнить Shell»; for an MCP tool its tool and server —
    /// «Хочет вызвать here сервера probe»; for more permissions «Просит права».
    static func codexAskTitle(_ ask: CodexAsk, _ app: AgentsApp) -> String {
        if case .permissions = ask.ask.kind { return app.t("Просит больше прав", "Asks for more permissions") }
        guard case .mcpTool(let server, let tool, _) = ask.ask.kind else {
            return app.t("Хочет выполнить ", "Wants to run ") + ask.title
        }
        guard let tool else { return app.t("Хочет вызвать инструмент сервера ", "Wants to call a tool of ") + server }
        return app.t("Хочет вызвать \(tool) сервера \(server)", "Wants to call \(tool) of \(server)")
    }

    /// What a session is doing, and where it is shown when that is another
    /// place than this one: «в окне · работает».
    static func placeNote(_ session: Conversation, _ app: AgentsApp) -> String {
        let state = stateWord(session, app)
        guard let other = app.place(showing: session.id), let kind = app.places[other]?.kind else { return state }
        let place = switch kind {
        case "tab": app.t("во вкладке", "in a tab")
        case "window": app.t("в окне", "in a window")
        case "mini": app.t("в мини-окне", "in a mini window")
        default: app.t("на доске", "on the board")
        }
        return place + " · " + state
    }

    static func stateWord(_ session: Conversation, _ app: AgentsApp) -> String {
        if app.heldBack[session.id] != nil { return app.t("просмотр", "view only") }
        // The words of the counter's menu (11-29): a new answer not seen waits too.
        if app.sessionState(session) == .waiting { return app.t("ждёт тебя", "waiting for you") }
        switch session.current.state {
        case .starting: return app.t("запускается", "starting")
        case .working: return app.t("работает", "working")
        case .idle: return app.t("готово", "ready")
        case .ended: return app.t("завершена", "ended")
        }
    }

    /// The dot by a session's name, in the card's title and its menu (Q269
    /// «1»): blue while it works, orange while it waits for the person,
    /// green when it is done; grey when it has ended, or waits for a limit
    /// to reset — nothing goes on, and it is not done either.
    static func tone(_ session: Conversation, _ app: AgentsApp) -> String {
        if app.heldBack[session.id] != nil { return "warn" }
        if app.sessionState(session) == .waiting { return "wait" }
        switch session.current.state {
        case .working, .starting: return "info"
        case .idle: return app.pausedUntil[session.id] != nil ? "idle" : "ok"
        case .ended: return "idle"
        }
    }

    static func icon(_ session: Conversation) -> String {
        if session.current.waiting > 0 { return "wait" }
        switch session.current.state {
        case .working, .starting: return "run"
        case .idle: return "idle"
        case .ended: return "done"
        }
    }
}

extension Array {
    /// Nil when empty: `models.nonEmpty ?? fallback`.
    var nonEmpty: [Element]? { isEmpty ? nil : self }
}

extension String {
    /// «Готово» standing alone — a chip, a button, a state, a value (the
    /// operator's rule, 11-29, Q240 «1»).
    var capitalFirst: String { prefix(1).uppercased() + dropFirst() }
    /// What continues a line after «·» or «:»: «Opus 5.5 · высокое».
    var lowerFirst: String { prefix(1).lowercased() + dropFirst() }
}
