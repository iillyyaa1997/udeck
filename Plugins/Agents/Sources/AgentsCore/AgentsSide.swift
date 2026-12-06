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
    /// Whether the title line keeps the counter and the chat menu (setting
    /// `head_states`, on by default, Q251).
    var headStatesShown: Bool { settings.bool("head_states", true) }

    /// Whether the card here has the chats' list on its left: tall enough for
    /// the side, a chat to show, and a uDeck that draws it — said by the side's
    /// newer fields in `hello` (0.9.54). Then the chats are picked there alone.
    var sideDrawn: Bool {
        size.rows > 2 && !conversations.isEmpty && places[here]?.drawsSideParts == true
    }

    /// A press on the side: a chat or a mode (＋ is `select`'s, in `press`).
    func pressSide(_ id: String) {
        let rest = String(id.dropFirst("side:".count))
        if rest.hasPrefix("mode:"), let mode = SideMode(rawValue: String(rest.dropFirst("mode:".count))) {
            sideMode = mode
            mode.save(home: home)
            render()
        } else if rest.hasPrefix("s:"), let uuid = UUID(uuidString: String(rest.dropFirst(2))) {
            show(uuid)
        } else if rest == "next" {
            showNextWaiting()
        } else if rest.hasPrefix("rename:"), let uuid = UUID(uuidString: String(rest.dropFirst("rename:".count))) {
            suggestNames(uuid)
        } else if rest.hasPrefix("name:") {
            pickName(String(rest.dropFirst("name:".count)))
        }
    }

    /// ⌥↓: the next chat waiting for the person — the longest waiting
    /// first, round again after the last.
    func showNextWaiting(now: Date = Date()) {
        let since = { (conversation: Conversation) in self.stateSince[conversation.id]?.at ?? now }
        let waiting = conversations.filter { sessionState($0) == .waiting }.sorted { since($0) < since($1) }
        guard !waiting.isEmpty else { return }
        if let current = selection, let index = waiting.firstIndex(where: { $0.id == current }) {
            show(waiting[(index + 1) % waiting.count].id)
        } else {
            show(waiting[0].id)
        }
    }

    /// «Предложить имя» (Q247): Haiku's three names for what the chat is
    /// about now, offered over the field; the one chosen is the person's.
    func suggestNames(_ id: UUID) {
        guard let conversation = conversations.first(where: { $0.id == id }) else { return }
        nameChoices = (id, nil)
        render()
        let agent = conversation.first
        let summary = conversation.claude?.contextTrack.compactions.last?.summary ?? ""
        let now = Self.nowExcerpt(summary, agent.items)
        let excerpt = "Folder: " + conversation.folder.lastPathComponent + "\n\n"
            + (now.isEmpty ? (Self.excerpt(agent.items) ?? conversation.title) : now)
        let account = conversation.claude?.account ?? autoPick()?.account ?? self.account
        Task {
            let answer = await nameByClaude(excerpt, account: account, instructions: Self.suggestInstructions,
                                            asksAgain: false)
            guard nameChoices?.id == id else { return }
            let names = Self.suggested(answer ?? "")
            log.say("names suggested for \(id.uuidString): \(names.count)")
            nameChoices = names.isEmpty ? nil : (id, names)
            render()
        }
    }

    static let suggestInstructions = namingInstructions.replacingOccurrences(of: soundRules + "\n", with: "").replacingOccurrences(
        of: nameOnly,
        with: "Give three different names for it, one per line, the best first: no quotes, no numbers, no full stop. "
            + "Nothing else.")

    /// Up to three names, one per line, without numbering.
    nonisolated static func suggested(_ answer: String) -> [String] {
        var names: [String] = []
        for line in answer.split(whereSeparator: \.isNewline) {
            let bare = line.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #"^(\d+[.)]|[-•*])\s*"#, with: "", options: .regularExpression)
            guard let name = ChatNames.cleaned(bare), !names.contains(name) else { continue }
            names.append(name)
            if names.count == 3 { break }
        }
        return names
    }

    /// A name chosen of the three — the person's from now on — or none.
    func pickName(_ choice: String) {
        let parts = choice.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[0]), let offered = nameChoices, offered.id == id else {
            nameChoices = nil
            render()
            return
        }
        nameChoices = nil
        if let index = Int(parts[1]), let names = offered.names, names.indices.contains(index),
           let conversation = conversations.first(where: { $0.id == id }) {
            let agent = conversation.first
            agent.name(names[index], from: .person)
            if let key = agent.nameKey {
                self.names.name(key, names[index], byPerson: true)
                self.names.save(home: home)
            }
            if case .codex(let session) = agent { Task { await session.setName(names[index]) } }
        }
        render()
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
            "buttons": .array(sideButtons(app)),
            "search": .string(app.t("Найти чат", "Find a chat")),
            "next": "side:next",
            // ▦: all of them on a board by state (variant 9).
            "board": .string(app.t("Все чаты", "All chats")),
        ]
    }

    /// ＋ — and, with the chat menu out of the title line, the history it
    /// held.
    static func sideButtons(_ app: AgentsApp) -> [JSONValue] {
        var buttons: [JSONValue] = [["id": "side:new", "label": .string(app.t("Новый чат", "New chat")), "short": "＋"]]
        if !app.headStatesShown {
            buttons.append(["id": "side:history", "label": .string(app.t("История", "History")), "short": "◷"])
        }
        return buttons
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
        add(app.t("Ждут тебя", "Waiting for you"), short: app.t("ЖДУТ", "WAIT"), tone: "wait",
            note: app.t("⌥↓ следующий", "⌥↓ the next"), waiting)
        add(app.t("Работают", "Working"), short: app.t("РАБОТ.", "WORK"), tone: "run", working)
        add(app.t("Готовы", "Ready"), short: nil, tone: "idle", fresh)
        add(app.t("Давно без дела", "Idle for long"), short: nil, tone: "idle", folded: true,
            note: app.t("вчера и раньше", "yesterday and before"), old)
        return sections
    }

    /// By project (Q288 «1», Q289 «1»): the pinned groups first, each
    /// group's parts right after it, a group with parts shown though none of
    /// its own chats is open; in each, the pinned chats first, then the ones
    /// waiting, working, ready. A uDeck that draws no parts gets them as
    /// groups named «uDeck › Agents», and no pins.
    static func projectSections(_ app: AgentsApp, codes: [UUID: String], now: Date) -> [JSONValue] {
        let order: [SessionState: Int] = [.waiting: 0, .working: 1, .ready: 2]
        let draws = app.places[app.here]?.drawsSideParts == true
        let groups = app.sessionGroups.groups
        let pinnedChats = app.sessionGroups.pinnedChats ?? []
        var keys: [String?] = []
        var members: [String?: [Conversation]] = [:]
        for (key, _, list) in app.groupedConversations() {
            keys.append(key)
            members[key] = list
        }
        for case let key? in keys {
            guard let parent = groups[key]?.parent, groups[parent] != nil, !keys.contains(parent) else { continue }
            keys.insert(parent, at: keys.firstIndex(of: key) ?? keys.endIndex)
            members[parent] = []
        }
        let tops = keys.filter { !app.isPart($0) }
        let pinnedTops = tops.filter { $0.map { groups[$0]?.pinned == true } ?? false }
        var shown: [(key: String?, parent: String?)] = []
        for top in pinnedTops + tops.filter({ !pinnedTops.contains($0) }) {
            shown.append((top, nil))
            guard let top else { continue }
            for part in keys where part.flatMap({ groups[$0]?.parent }) == top { shown.append((part, top)) }
        }
        return shown.map { key, parent in
            let sorted = (members[key] ?? []).enumerated().sorted {
                let pins = ($0.element.first.nameKey.flatMap { pinnedChats.firstIndex(of: $0) } ?? Int.max,
                            $1.element.first.nameKey.flatMap { pinnedChats.firstIndex(of: $0) } ?? Int.max)
                if pins.0 != pins.1 { return pins.0 < pins.1 }
                let (a, b) = (order[app.sessionState($0.element)] ?? 3, order[app.sessionState($1.element)] ?? 3)
                return a != b ? a < b : $0.offset < $1.offset
            }.map(\.element)
            var section: [String: JSONValue] = [
                "items": .array(sorted.map { conversation in
                    var item = sideItem(conversation, app, codes: codes, corner: false, now: now)
                    if draws, case .object(var fields) = item {
                        let pinned = conversation.first.nameKey.map(pinnedChats.contains) == true
                        if pinned { fields["pinned"] = true }
                        var actions = fields["actions"]?.array ?? []
                        actions.insert(["id": .string((pinned ? "grp:unpinchat:" : "grp:pinchat:") + conversation.id.uuidString),
                                        "text": .string(pinned ? app.t("Открепить", "Unpin") : app.t("Закрепить наверху", "Pin on top"))],
                                       at: 0)
                        fields["actions"] = .array(actions)
                        item = .object(fields)
                    }
                    return item
                }),
            ]
            if let key {
                let name = app.groupName(key)
                if draws {
                    section["title"] = .string(name)
                    if let parent { section["parent"] = .string(app.groupName(parent)) }
                    if groups[key]?.pinned == true, parent == nil { section["pinned"] = true }
                    section["actions"] = .array(app.sideGroupActions(key))
                } else {
                    section["title"] = .string(app.groupPath(key))
                }
                if parent == nil { section["short"] = .string(SessionGroups.badge(name)) }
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
        if let now = doingNow(conversation, app) { item["line"] = .string(now) }
        if conversation.id == app.selection { item["selected"] = true }
        item["actions"] = [
            ["id": .string("side:rename:" + conversation.id.uuidString), "text": .string(app.t("Предложить имя", "Suggest a name"))],
            ["id": .string("close:" + conversation.id.uuidString), "text": .string(app.t("Закрыть", "Close")), "tone": "crit"],
        ]
        return .object(item)
    }

    /// What a working chat does this moment (Q247 «сейчас»): «Сейчас:
    /// выполняет Bash: swift test» — or the model's own line, when it said
    /// one (`status`): «✦ собираю 0.9.40 · Bash».
    static func doingNow(_ conversation: Conversation, _ app: AgentsApp) -> String? {
        let agent = conversation.current
        guard agent.state == .working, let activity = agent.activity else { return nil }
        if let line = modelLine(conversation, app) { return clipped(line, 160) }
        var said = doing(activity, app)
        if case .tool = activity {
            for item in agent.items.reversed() {
                guard case .tool(_, _, let summary, let result) = item else { continue }
                if result == nil, !summary.isEmpty { said += ": " + summary }
                break
            }
        }
        let first = said.prefix(1).lowercased() + said.dropFirst()
        return clipped(app.t("Сейчас: ", "Now: ") + first, 160)
    }

    /// Haiku's three names for a chat, over the field (Q247), or a line that
    /// it is thinking of them.
    static func nameAsk(_ app: AgentsApp) -> JSONValue? {
        guard let offered = app.nameChoices,
              let conversation = app.conversations.first(where: { $0.id == offered.id }) else { return nil }
        let id = offered.id.uuidString
        guard let names = offered.names else {
            return ["id": .string("name-" + id),
                    "title": .string(app.t("Подбираю имя для «\(conversation.title)»…", "Thinking of a name for «\(conversation.title)»…")),
                    "buttons": [["id": .string("side:name:" + id + ":keep"), "label": .string(app.t("Отмена", "Cancel"))]]]
        }
        var buttons: [JSONValue] = names.enumerated().map { index, name in
            ["id": .string("side:name:\(id):\(index)"), "label": .string(name), "primary": .bool(index == 0)]
        }
        buttons.append(["id": .string("side:name:" + id + ":keep"), "label": .string(app.t("Оставить как есть", "Keep it"))])
        return ["id": .string("name-" + id),
                "title": .string(app.t("Имя для «\(conversation.title)»", "A name for «\(conversation.title)»")),
                "buttons": .array(buttons)]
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
    /// chose (Q246: «чат двумя буквами»): Haiku's, given with the name, or
    /// its first two; two in one group that would say the same, the first
    /// letters of two of its words.
    static func squareCodes(_ app: AgentsApp) -> [UUID: String] {
        var codes: [UUID: String] = [:]
        let byGroup = Dictionary(grouping: app.conversations) { app.group(of: $0)?.key ?? "" }
        let kept = { (conversation: Conversation) in
            conversation.first.nameKey.flatMap { app.names.entries[$0]?.code }
        }
        for members in byGroup.values {
            // Haiku's, chosen with the name (Q246); else the first two.
            let first = Dictionary(grouping: members) { kept($0) ?? twoLetters($0.title) }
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
