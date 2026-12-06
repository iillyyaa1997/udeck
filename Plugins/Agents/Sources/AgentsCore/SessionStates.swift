import Foundation
import UDeckAgents

/// What a session needs, in three words (11-29, the operator: «хочу чтобы
/// было 3 числа, красиво и аккуратно, а если нажать, то получаешь больше
/// информации»): it works; it waits for the person — a question, a
/// permission, or an answer the person has not seen yet (Q239: «тут логичнее
/// "ждут тебя"»); or it is ready.
enum SessionState: String, CaseIterable {
    case waiting, working, ready
}

extension AgentsApp {
    func sessionState(_ conversation: Conversation) -> SessionState {
        if heldBack[conversation.id] != nil { return .ready }
        if conversation.current.waiting > 0 { return .waiting }
        switch conversation.current.state {
        case .working, .starting: return .working
        case .idle, .ended: return unseen.contains(conversation.id) ? .waiting : .ready
        }
    }

    /// Since when each session is in its state: noted before the cards are
    /// drawn, so that the menu says how long each one has waited.
    func noteStates(now: Date = Date()) {
        var next: [UUID: (state: SessionState, at: Date)] = [:]
        for conversation in conversations {
            let state = sessionState(conversation)
            if let was = stateSince[conversation.id], was.state == state {
                next[conversation.id] = was
            } else {
                next[conversation.id] = (state, now)
            }
        }
        stateSince = next
    }

    /// What a waiting session waits for: a question, a permission, a new answer.
    func waitsFor(_ conversation: Conversation) -> String {
        switch conversation.current {
        case .claude(let session) where !session.asks.isEmpty:
            return session.asks.first?.ask.questions?.isEmpty == false ? t("Вопрос", "A question") : t("Разрешение", "Permission")
        case .codex(let session) where !session.asks.isEmpty:
            return t("Разрешение", "Permission")
        default:
            return t("Новый ответ", "A new answer")
        }
    }
}

extension AgentsCard {
    /// The sessions as three numbers in one capsule — working, waiting for
    /// the person, ready — a zero faint; a click opens them by state, the
    /// waiting first, each with what it waits for and how long, one click
    /// from being shown. Nothing while there is one session: its dot by the
    /// title says it.
    /// Without `menu`, the numbers alone: the list on the left picks the
    /// chats (Q300 «1»).
    static func statesBadge(_ app: AgentsApp, now: Date = Date(), menu: Bool = true) -> JSONValue? {
        guard app.conversations.count > 1 else { return nil }
        let by = Dictionary(grouping: app.conversations) { app.sessionState($0) }
        let count = { (state: SessionState) in by[state]?.count ?? 0 }
        let working = count(.working), waiting = count(.waiting), ready = count(.ready)
        func part(_ number: Int, tone: String, icon: String? = nil, busy: Bool = false) -> JSONValue {
            var part: [String: JSONValue] = ["text": .string("\(number)"), "tone": .string(tone)]
            if let icon { part["icon"] = .string(icon) }
            if busy { part["busy"] = true }
            if number == 0 { part["quiet"] = true }
            return .object(part)
        }
        let said = app.t("Работают: \(working) · Ждут тебя: \(waiting) · Готовы: \(ready)",
                         "Working: \(working) · Waiting for you: \(waiting) · Ready: \(ready)")
        var badge: [String: JSONValue] = [
            "text": .string(said),
            // The colours of the dot by a session's name (Q269 «1»).
            "tone": .string(waiting > 0 ? "wait" : working > 0 ? "info" : "idle"),
            "parts": [part(working, tone: "info", busy: true), part(waiting, tone: "wait", icon: "wait"),
                      part(ready, tone: "ok", icon: "done")],
        ]
        if menu { badge["menu"] = statesMenu(app, by: by, now: now) }
        return ["badge": .object(badge)]
    }

    /// The sessions under «Ждут тебя», «Работают», «Готовы»: the longest
    /// waiting first, the working in their order, the ready newest first.
    static func statesMenu(_ app: AgentsApp, by: [SessionState: [Conversation]], now: Date) -> JSONValue {
        let since = { (conversation: Conversation) in app.stateSince[conversation.id]?.at ?? now }
        var options: [JSONValue] = []
        var groups: [JSONValue] = []
        for state in SessionState.allCases {
            var sessions = by[state] ?? []
            guard !sessions.isEmpty else { continue }
            switch state {
            case .waiting: sessions.sort { since($0) < since($1) }
            case .working: break
            case .ready: sessions.sort { since($0) > since($1) }
            }
            let name = switch state {
            case .waiting: app.t("Ждут тебя", "Waiting for you")
            case .working: app.t("Работают", "Working")
            case .ready: app.t("Готовы", "Ready")
            }
            groups.append(["name": .string(name), "count": true])
            for session in sessions {
                let note = switch state {
                case .waiting: app.waitsFor(session) + " · " + minutes(now.timeIntervalSince(since(session)), app)
                case .working: clock(now.timeIntervalSince(since(session)))
                case .ready: ago(since(session), app).capitalFirst
                }
                options.append(["id": .string("s:" + session.id.uuidString), "text": .string(session.title),
                                "group": .string(name), "note": .string(note), "tone": .string(tone(session, app))])
            }
        }
        var menu: [String: JSONValue] = ["id": "states", "text": "", "options": .array(options), "groups": .array(groups)]
        if let selection = app.selection { menu["selected"] = .string("s:" + selection.uuidString) }
        return .object(menu)
    }

    /// «3 мин», «меньше минуты».
    static func minutes(_ seconds: TimeInterval, _ app: AgentsApp) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return app.t("меньше минуты", "under a minute") }
        if minutes < 60 { return app.t("\(minutes) мин", "\(minutes) min") }
        return app.t("\(minutes / 60) ч \(minutes % 60) мин", "\(minutes / 60) h \(minutes % 60) min")
    }
}
