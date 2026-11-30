import Foundation
import UDeckAgents

/// How the side rail orders the chats (Q246, picker4/6): by what they need —
/// waiting for the person, working, ready, long idle folded — or by project,
/// a section per group.
enum SideMode: String, Codable {
    case state, project

    static func file(home: URL) -> URL { home.appendingPathComponent(".udeck/agents/side.json") }

    static func load(home: URL) -> SideMode {
        guard let data = try? Data(contentsOf: file(home: home)),
              let kept = try? JSONDecoder().decode([String: SideMode].self, from: data) else { return .state }
        return kept["mode"] ?? .state
    }

    func save(home: URL) {
        guard let data = try? JSONEncoder().encode(["mode": self]) else { return }
        try? data.write(to: Self.file(home: home), options: .atomic)
    }
}

extension AgentsApp {
    /// A press on the side: a chat or a mode (＋ is `select`'s, in `press`).
    func pressSide(_ id: String) {
        let rest = String(id.dropFirst("side:".count))
        if rest.hasPrefix("mode:"), let mode = SideMode(rawValue: String(rest.dropFirst("mode:".count))) {
            sideMode = mode
            mode.save(home: home)
            render()
        } else if rest.hasPrefix("s:"), let uuid = UUID(uuidString: String(rest.dropFirst(2))) {
            show(uuid)
        }
    }
}

extension AgentsCard {
    /// The chats as a rail on the card's left (uDeck after 0.9.39, Q246
    /// variant 8): each a square with two letters of its name on its group's
    /// colour, its state on the corner; by state, its group's letter on the
    /// other corner. Widened, a list with each one's note, last line and what
    /// waits in it, answered there.
    static func side(_ app: AgentsApp, now: Date = Date()) -> JSONValue? {
        guard !app.conversations.isEmpty else { return nil }
        let codes = squareCodes(app)
        let sections: [JSONValue] = switch app.sideMode {
        case .state: stateSections(app, codes: codes, now: now)
        case .project: projectSections(app, codes: codes, now: now)
        }
        return [
            "sections": .array(sections),
            "modes": [["id": "side:mode:state", "label": .string(app.t("По состоянию", "By state"))],
                      ["id": "side:mode:project", "label": .string(app.t("По проектам", "By project"))]],
            "mode": .string("side:mode:" + app.sideMode.rawValue),
            "buttons": [["id": "side:new", "label": .string(app.t("Новый чат", "New chat")), "short": "＋"]],
            "search": .string(app.t("Найти чат", "Find a chat")),
        ]
    }

    /// Ready this long, a chat is folded under «Давно без дела»: since before
    /// today began.
    static func longIdle(_ since: Date, now: Date) -> Bool {
        since < Calendar.current.startOfDay(for: now)
    }

    static func stateSections(_ app: AgentsApp, codes: [UUID: String], now: Date) -> [JSONValue] {
        let since = { (conversation: Conversation) in app.stateSince[conversation.id]?.at ?? now }
        let by = Dictionary(grouping: app.conversations) { app.sessionState($0) }
        let waiting = (by[.waiting] ?? []).sorted { since($0) < since($1) }
        let working = by[.working] ?? []
        let ready = (by[.ready] ?? []).sorted { since($0) > since($1) }
        let fresh = ready.filter { !longIdle(since($0), now: now) }
        let old = ready.filter { longIdle(since($0), now: now) }
        var sections: [JSONValue] = []
        func add(_ title: String, short: String?, tone: String, folded: Bool = false, note: String? = nil,
                 _ members: [Conversation]) {
            guard !members.isEmpty else { return }
            var section: [String: JSONValue] = [
                "title": .string(title), "tone": .string(tone),
                "items": .array(members.map { sideItem($0, app, codes: codes, corner: true, now: now) }),
            ]
            if let short { section["short"] = .string(short) }
            if folded { section["folded"] = true }
            if let note { section["note"] = .string(note) }
            sections.append(.object(section))
        }
        add(app.t("Ждут тебя", "Waiting for you"), short: app.t("ЖДУТ", "WAIT"), tone: "wait", waiting)
        add(app.t("Работают", "Working"), short: app.t("РАБОТ.", "WORK"), tone: "run", working)
        add(app.t("Готовы", "Ready"), short: nil, tone: "idle", fresh)
        add(app.t("Давно без дела", "Idle for long"), short: nil, tone: "idle", folded: true,
            note: app.t("вчера и раньше", "yesterday and before"), old)
        return sections
    }

    static func projectSections(_ app: AgentsApp, codes: [UUID: String], now: Date) -> [JSONValue] {
        let order: [SessionState: Int] = [.waiting: 0, .working: 1, .ready: 2]
        return app.groupedConversations().map { key, _, members in
            let sorted = members.enumerated().sorted {
                let (a, b) = (order[app.sessionState($0.element)] ?? 3, order[app.sessionState($1.element)] ?? 3)
                return a != b ? a < b : $0.offset < $1.offset
            }.map(\.element)
            var section: [String: JSONValue] = [
                "items": .array(sorted.map { sideItem($0, app, codes: codes, corner: false, now: now) }),
            ]
            if let key {
                let name = app.groupName(key)
                section["title"] = .string(name)
                section["short"] = .string(SessionGroups.badge(name))
                section["color"] = .string(app.sessionGroups.color(key))
                if app.groupsPlusShown {
                    section["button"] = ["id": .string("grp:new:" + key), "label": .string(app.t("Новый чат в «\(name)»",
                                                                                               "New chat in «\(name)»")),
                                         "short": "＋"]
                }
            } else {
                section["title"] = .string(app.noGroupName)
            }
            return .object(section)
        }
    }

    /// One chat on the side.
    static func sideItem(_ conversation: Conversation, _ app: AgentsApp, codes: [UUID: String], corner: Bool,
                         now: Date) -> JSONValue {
        let state = app.sessionState(conversation)
        let since = app.stateSince[conversation.id]?.at ?? now
        var item: [String: JSONValue] = [
            "id": .string("side:s:" + conversation.id.uuidString),
            "text": .string(conversation.title),
            "mark": .string(state == .waiting ? "wait" : state == .working ? "run" : "idle"),
        ]
        if let code = codes[conversation.id] { item["code"] = .string(code) }
        if let key = app.group(of: conversation)?.key {
            let color = app.sessionGroups.color(key)
            item["color"] = .string(color)
            if corner {
                item["corner"] = .string(SessionGroups.badge(app.groupName(key)))
                item["cornerColor"] = .string(color)
            }
        } else {
            item["color"] = "gray"
        }
        switch state {
        case .waiting:
            let asks = conversation.current.waiting > 0
            item["note"] = .string(asks ? minutes(now.timeIntervalSince(since), app) : app.t("Новый ответ", "A new answer"))
            item["tone"] = "wait"
        case .working:
            item["note"] = .string(clock(now.timeIntervalSince(since)))
            item["tone"] = "run"
        case .ready:
            item["note"] = .string(ago(since, app))
        }
        let ask: JSONValue? = switch conversation.current {
        case .claude(let session): session.asks.first.map { askRow($0, app) }
        case .codex(let session): session.asks.first.map { codexAskRow($0, app) }
        }
        if let ask {
            item["ask"] = ask
            let title = ask["title"]?.string ?? ""
            let detail = ask["detail"]?.string ?? ""
            item["line"] = .string(clipped(detail.isEmpty ? title : title + ": " + detail, 160))
        } else if let line = lastLine(conversation) {
            item["line"] = .string(line)
        }
        if conversation.id == app.selection { item["selected"] = true }
        return .object(item)
    }

    /// The start of its last answer, on one line.
    static func lastLine(_ conversation: Conversation) -> String? {
        for item in conversation.current.items.reversed() {
            guard case .assistant(_, let text, _) = item else { continue }
            let line = text.split(whereSeparator: \.isNewline).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if let line { return clipped(String(line).trimmingCharacters(in: .whitespaces), 160) }
        }
        return nil
    }

    /// Two letters for each chat's square — of its name, as the operator
    /// chose (Q246: «чат двумя буквами»): its first two; two in one group
    /// that would say the same, the first letters of two of its words.
    static func squareCodes(_ app: AgentsApp) -> [UUID: String] {
        var codes: [UUID: String] = [:]
        let byGroup = Dictionary(grouping: app.conversations) { app.group(of: $0)?.key ?? "" }
        for members in byGroup.values {
            let first = Dictionary(grouping: members) { twoLetters($0.title) }
            for (code, same) in first {
                for conversation in same {
                    codes[conversation.id] = same.count > 1 ? (initials(conversation.title) ?? code) : code
                }
            }
        }
        return codes
    }

    nonisolated static func twoLetters(_ name: String) -> String {
        let letters = name.filter { $0.isLetter || $0.isNumber }
        guard let first = letters.first else { return "·" }
        return String(first).uppercased() + String(letters.dropFirst().prefix(1)).lowercased()
    }

    /// The first letters of its first two words: «PoP на thin-узлы» → «PН».
    nonisolated static func initials(_ name: String) -> String? {
        let words = name.split { !($0.isLetter || $0.isNumber) }.filter { !$0.isEmpty }
        guard words.count >= 2, let a = words[0].first, let b = words[1].first else { return nil }
        return String(a).uppercased() + String(b).uppercased()
    }
}
