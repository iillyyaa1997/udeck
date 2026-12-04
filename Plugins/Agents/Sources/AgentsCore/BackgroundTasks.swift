import Foundation
import UDeckAgents

/// A session's background tasks (11-29) — the shells, monitors and agents
/// claude runs beside the conversation. The operator: «после обновления юдек,
/// все сессии перезапускаются, но при этом не подключают мониторы, шелы и
/// тд… сессия с принтером не видит то что я что-то пишу в тг чате», and
/// «вообще не видно нигде насчет бекграунд задач». Chosen (Q233 «1»): the
/// helper outlives uDeck's updates (uDeck's part); here, what runs is shown —
/// «◉ Фоновые: N» among the status badges, the list on a click, Вывод and
/// Остановить — and kept on disk, so that a session started again after the
/// helper or Agents went (a reboot, a crash, Agents' own update) is told what
/// stopped and starts again what it still needs.
///
/// What claude says of them (claude 2.1.332's schemas, read 11-29):
/// `task_started` {task_id, tool_use_id, description, is_backgrounded},
/// `task_updated` {patch: status, description, is_backgrounded},
/// `task_progress` {summary, last_tool_name}, `task_notification` {status:
/// completed | failed | stopped}, `background_tasks_changed` {tasks: every
/// live one}; `stop_task` {task_id} and `get_task_output` {task_id}.
public struct BackgroundTask: Sendable, Equatable, Codable {
    public let id: String
    public var kind: String
    public var description: String
    public var toolUseID: String?
    public var startedAt: Date
    public var summary: String?
}

extension ChatSession {
    /// One of claude's task events: the live tasks kept as they change.
    func followTasks(_ subtype: String, _ raw: JSONValue) {
        let id = raw["task_id"]?.string ?? ""
        followForeground(subtype, id, raw)
        var live = backgroundTasks
        switch subtype {
        case "task_started":
            let task = BackgroundTask(id: id, kind: raw["task_type"]?.string ?? raw["subagent_type"].map { _ in "local_agent" } ?? "",
                                      description: raw["description"]?.string ?? "", toolUseID: raw["tool_use_id"]?.string,
                                      startedAt: Date(), summary: nil)
            knownTasks[id] = task
            if raw["is_backgrounded"]?.bool != false, !live.contains(where: { $0.id == id }) { live.append(task) }
        case "task_updated":
            let patch = raw["patch"]
            if let status = patch?["status"]?.string, ["completed", "failed", "killed"].contains(status) {
                live.removeAll { $0.id == id }
            } else if patch?["is_backgrounded"]?.bool == true, !live.contains(where: { $0.id == id }), let known = knownTasks[id] {
                live.append(known)
            }
            if let description = patch?["description"]?.string, let index = live.firstIndex(where: { $0.id == id }) {
                live[index].description = description
            }
        case "task_progress":
            guard let index = live.firstIndex(where: { $0.id == id }) else { return }
            live[index].summary = raw["summary"]?.string ?? raw["last_tool_name"]?.string ?? live[index].summary
        case "task_notification":
            live.removeAll { $0.id == id }
        case "background_tasks_changed":
            // Every live task after the change: what is gone went, the rest kept
            // with what is known of them.
            live = (raw["tasks"]?.array ?? []).compactMap { entry in
                guard let taskID = entry["task_id"]?.string else { return nil }
                var task = live.first { $0.id == taskID } ?? knownTasks[taskID]
                    ?? BackgroundTask(id: taskID, kind: "", description: "", toolUseID: entry["tool_use_id"]?.string,
                                      startedAt: Date(), summary: nil)
                if let kind = entry["task_type"]?.string { task.kind = kind }
                if let description = entry["description"]?.string, !description.isEmpty { task.description = description }
                return task
            }
        default:
            return
        }
        guard live != backgroundTasks else { return }
        backgroundTasks = live
        onTasks?()
    }

    /// What the turn waits for: a task started in the foreground until it ends
    /// or goes to the background — and a message waiting may send it there.
    private func followForeground(_ subtype: String, _ id: String, _ raw: JSONValue) {
        switch subtype {
        case "task_started" where raw["is_backgrounded"]?.bool == false:
            foregroundTasks[id] = knownTasks[id]
                ?? BackgroundTask(id: id, kind: raw["task_type"]?.string ?? "", description: raw["description"]?.string ?? "",
                                  toolUseID: raw["tool_use_id"]?.string, startedAt: Date(), summary: nil)
            freeTheTurn()
        case "task_updated":
            let patch = raw["patch"]
            if patch?["is_backgrounded"]?.bool == true
                || ["completed", "failed", "killed"].contains(patch?["status"]?.string ?? "") {
                foregroundTasks[id] = nil
            }
        case "task_notification":
            foregroundTasks[id] = nil
        default:
            return
        }
    }

    /// The tool that started a task, by its call's id: what kind it is when
    /// claude does not say.
    func toolName(of toolUseID: String?) -> String? {
        guard let toolUseID else { return nil }
        for item in items.reversed() {
            if case .tool(let id, let name, _, _) = item, id == toolUseID { return name }
        }
        return nil
    }
}

/// The live tasks of every session, on disk (`~/.udeck/agents/live-tasks.json`):
/// what a session ran when Agents last saw it, by its claude session id.
struct LiveTasks {
    private(set) var sessions: [String: [BackgroundTask]] = [:]

    static func file(home: URL) -> URL { home.appendingPathComponent(".udeck/agents/live-tasks.json") }

    static func load(home: URL) -> LiveTasks {
        guard let data = try? Data(contentsOf: file(home: home)),
              let sessions = try? JSONDecoder().decode([String: [BackgroundTask]].self, from: data) else { return LiveTasks() }
        return LiveTasks(sessions: sessions)
    }

    mutating func set(_ tasks: [BackgroundTask], for session: String, home: URL) {
        let before = sessions[session]
        sessions[session] = tasks.isEmpty ? nil : tasks
        guard before != sessions[session] else { return }
        let file = Self.file(home: home)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        if let data = try? JSONEncoder().encode(sessions) { try? data.write(to: file, options: .atomic) }
    }
}

extension AgentsApp {
    /// Whether a session started again is told what of its tasks stopped
    /// (setting `revive_tasks`, on until switched off).
    var reviveTasksEnabled: Bool { settings.bool("revive_tasks", true) }

    /// Kept as they change — but not while Agents closes every session on its
    /// way out: what ends then is what is to come back.
    func recordTasks(_ session: ChatSession) {
        guard !shuttingDown, let id = session.sessionID else { return }
        liveTasks.set(session.backgroundTasks, for: id, home: home)
    }

    /// A session continued: the tasks it ran when it stopped, if any, said to
    /// it — it starts again those it still needs — and forgotten here.
    func reviveTasks(_ session: ChatSession, resume: String) {
        guard let tasks = liveTasks.sessions[resume], !tasks.isEmpty else { return }
        liveTasks.set([], for: resume, home: home)
        guard reviveTasksEnabled else { return }
        session.note("tasks-revived:\(tasks.count)")
        session.send(Self.revivalText(tasks, now: Date(), russian: russian))
    }

    /// How it begins, in Russian and in English: uDeck's words, not the person's.
    /// — and how a listener is told to listen again (`listenAgain`).
    nonisolated static let revivalLeads = ["Эту сессию перезапустили", "This session was started again",
                                           "uDeck: ты перестал слушать", "uDeck: you stopped listening to"]

    nonisolated static func revivalText(_ tasks: [BackgroundTask], now: Date, russian: Bool) -> String {
        let lines = tasks.map { task in
            let ran = AgentsCard.clock(now.timeIntervalSince(task.startedAt))
            let what = task.description.isEmpty ? task.id : task.description
            let kind = kindWord(task.kind, russian: russian)
            return "— " + what + " (" + (kind == "MCP" ? kind : kind.lowerFirst) + (russian ? ", шла " : ", ran ") + ran + ")"
        }
        return russian
            ? revivalLeads[0] + " — uDeck или Агенты обновились или перезапустились, — и её фоновые задачи остановились:\n"
                + lines.joined(separator: "\n")
                + "\nЗапусти заново те, что ещё нужны, и продолжай с того места, где остановился."
            : revivalLeads[1] + " — uDeck or Agents updated or restarted — and its background tasks stopped:\n"
                + lines.joined(separator: "\n")
                + "\nStart again those still needed, and go on where you stopped."
    }

    nonisolated static func kindWord(_ kind: String, russian: Bool) -> String {
        switch kind {
        case "local_bash", "shell": russian ? "Оболочка" : "Shell"
        case "monitor", "local_monitor": russian ? "Монитор" : "Monitor"
        case "local_agent", "remote_agent": russian ? "Агент" : "Agent"
        case "mcp_task": "MCP"
        case "": russian ? "Задача" : "Task"
        default: kind
        }
    }

    /// `task:stop:<id>`, `task:out:<id>`.
    func pressTask(_ id: String) {
        guard case .claude(let chat)? = selected?.current else { return }
        let rest = String(id.dropFirst(5))
        Task {
            if rest.hasPrefix("stop:") {
                let task = String(rest.dropFirst(5))
                _ = await chat.ask({ ClaudeOutbound.stopTask(id: $0, task: task) })
            } else if rest.hasPrefix("out:") {
                let task = String(rest.dropFirst(4))
                let answer = await chat.ask({ ClaudeOutbound.taskOutput(id: $0, task: task) })
                let text = answer.flatMap { $0["output"]?.string ?? $0["content"]?.string ?? $0["stdout"]?.string ?? $0["text"]?.string }
                chat.taskOutputs[task] = text.map { String($0.split(separator: "\n", omittingEmptySubsequences: false).suffix(15)
                    .joined(separator: "\n").suffix(3000)) } ?? t("Вывода нет", "No output")
            }
            render()
        }
    }
}

extension AgentsCard {
    /// «◉ Фоновые: N» among the status badges, the tasks on a click.
    static func tasksBadge(_ chat: ChatSession, _ app: AgentsApp, now: Date = Date()) -> JSONValue? {
        let tasks = chat.backgroundTasks
        guard !tasks.isEmpty else { return nil }
        var details: [JSONValue] = []
        for task in tasks {
            let kind = task.kind.isEmpty ? (chat.toolName(of: task.toolUseID) == "Monitor" ? "monitor" : "") : task.kind
            // What it is on a line of its own: beside the kind, the time and two
            // buttons it was cut to a letter (the operator, 11-29: «не понятно
            // что за фоновые»).
            details.append(["text": .string(task.description.isEmpty ? task.id : clipped(task.description, 160))])
            var items: [JSONValue] = [["tag": .string(AgentsApp.kindWord(kind, russian: app.russian))],
                                      ["badge": ["text": .string(clock(now.timeIntervalSince(task.startedAt))), "tone": "idle"]],
                                      ["spacer": true],
                                      ["button": ["id": .string("task:out:" + task.id), "label": .string(app.t("Вывод", "Output"))]],
                                      ["button": ["id": .string("task:stop:" + task.id), "label": .string(app.t("Остановить", "Stop"))]]]
            if let summary = task.summary, !summary.isEmpty { items.insert(["tag": .string(clipped(summary, 40))], at: 2) }
            details.append(["bar": ["id": .string("task-" + task.id), "items": .array(items)]])
            if let output = chat.taskOutputs[task.id] { details.append(["log": .array([.string(output)])]) }
        }
        return ["badge": ["text": .string(app.t("◉ Фоновые: \(tasks.count)", "◉ Background: \(tasks.count)")), "tone": "info",
                          "details": .array(details)]]
    }
}
