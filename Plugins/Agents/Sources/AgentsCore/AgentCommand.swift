import Foundation
import UDeckAgents

/// A command or a skill an agent has: what the field's «/» suggests (uDeck
/// 0.9.25, the operator's «1» to questions 197–199, 11-27).
public struct AgentCommand: Sendable, Equatable {
    /// Without its «/» or «$».
    public var name: String
    public var description: String
    public var argumentHint: String?
    /// claude marks its own commands and the skills it comes with so.
    public var builtin: Bool
    /// A Codex skill's file, which goes with it in a message.
    public var path: String?

    public init(name: String, description: String, argumentHint: String? = nil, builtin: Bool = false,
                path: String? = nil)
    {
        self.name = name
        self.description = description
        self.argumentHint = argumentHint
        self.builtin = builtin
        self.path = path
    }

    /// claude's, from its answer to `initialize`: `commands`, each with
    /// `name`, `description`, `argumentHint` and `builtin`.
    static func claude(_ body: JSONValue) -> [AgentCommand] {
        (body["commands"]?.array ?? []).compactMap { raw in
            guard let name = raw["name"]?.string, !name.isEmpty else { return nil }
            let hint = raw["argumentHint"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            return AgentCommand(name: name, description: raw["description"]?.string ?? "", argumentHint: hint,
                                builtin: raw["builtin"]?.bool ?? false)
        }
    }

    /// Codex's, from `skills/list`: the folder's skills that are on.
    static func codex(_ list: JSONValue) -> [AgentCommand] {
        var seen = Set<String>()
        return (list["data"]?.array ?? []).flatMap { $0["skills"]?.array ?? [] }.compactMap { raw in
            guard let name = raw["name"]?.string, !name.isEmpty, raw["enabled"]?.bool != false,
                  seen.insert(name).inserted else { return nil }
            let about = raw["interface"]?["shortDescription"]?.string ?? raw["shortDescription"]?.string
                ?? raw["description"]?.string ?? ""
            return AgentCommand(name: name, description: about, path: raw["path"]?.string)
        }
    }
}

/// What the field suggests in a session, and what the card does itself with
/// what is typed there.
@MainActor
enum AgentsSuggest {
    /// claude's commands that do nothing in a card, or cost money: not
    /// suggested (the operator's «1» to question 199). Typed by hand they
    /// still go.
    static let hidden: Set<String> = [
        "color", "focus", "heapdump", "__remote-workflow", "workflow-launch-exec", "agents", "extra-usage",
        // $5–25 a run, and paid credits.
        "ultrareview", "usage-credits",
    ]

    /// What the card does itself — its menus do the same — so that the card
    /// and the agent do not part ways.
    static let byTheCard: Set<String> = ["model", "effort", "clear", "rename"]

    /// claude's own commands in Russian, by name. What it lists beyond these
    /// is a skill, its own description as it is.
    static let claudeCommands: [String: String] = [
        "model": "Сменить модель",
        "effort": "Сменить усилие",
        "clear": "Новый чат в этой папке, этот останется в списке",
        "rename": "Переименовать чат",
        "compact": "Сжать разговор, освободить контекст",
        "context": "Сколько занято контекста",
        "usage": "Расход и лимиты",
        "init": "Создать CLAUDE.md для проекта",
        "mcp": "MCP-серверы: переподключить, включить, выключить",
        "goal": "Работать, пока не выполнено условие",
        "fast": "Быстрый режим: вкл или выкл",
        "advisor": "Советоваться с более сильной моделью",
        "recap": "Итог сессии одной строкой",
        "debug": "Журнал отладки и разбор проблемы",
        "design": "Доступ агента к проектам Claude Design",
        "design-consent": "Дать доступ к проектам Claude Design",
        "design-revoke": "Забрать доступ к проектам Claude Design",
        "auto-mode-setup": "Настроить авто-режим под это окружение",
        "autocompact": "Когда сжимать разговор самому",
        "config": "Поменять настройку: ключ=значение",
        "output-style": "Стиль ответов: список или выбрать",
        "import": "Перенести настройки другого агента",
        "reload-plugins": "Подхватить изменения плагинов",
        "reload-skills": "Подхватить скилы, изменённые на диске",
        "security-review": "Проверка безопасности изменений в ветке",
        "insights": "Отчёт по твоим сессиям",
        "skill-doctor": "Какие скилы не используются и занимают контекст",
        "list-agents": "Другие агенты и сессии, которым можно написать",
        "team-onboarding": "Гайд для коллег по твоему опыту",
    ]

    /// Codex's commands — the card's, as the protocol has no text command.
    static let codexCommands: [(name: String, russian: String, english: String)] = [
        ("model", "Сменить модель", "Change the model"),
        ("effort", "Сменить усилие", "Change the effort"),
        ("compact", "Сжать разговор, освободить контекст", "Sum the thread up, freeing its context"),
        ("review", "Ревью того, что не закоммичено", "Review what is not committed"),
        ("new", "Новый чат в этой папке", "A new chat in this folder"),
        ("rename", "Переименовать чат", "Rename the chat"),
    ]

    /// The tabs: commands on «/» at the start — the CLI runs one only there —
    /// skills on «/» anywhere after a space (11-28: a skill named in the
    /// middle of a message), files on «@».
    static func tabs(_ app: AgentsApp) -> [JSONValue] {
        [["id": "commands", "title": .string(app.t("Команды", "Commands")), "trigger": "/", "start": true],
         ["id": "skills", "title": .string(app.t("Скилы", "Skills")), "trigger": "/"],
         ["id": "files", "title": .string(app.t("Файлы", "Files")), "trigger": "@", "search": true]]
    }

    /// The items of a session: its commands, then its skills.
    static func items(_ agent: Agent, _ app: AgentsApp) -> [JSONValue] {
        switch agent {
        case .claude(let session):
            var commands: [JSONValue] = []
            var skills: [JSONValue] = []
            for command in session.commands where !hidden.contains(command.name) {
                if let russian = claudeCommands[command.name] {
                    let about = app.russian ? russian : command.description
                    commands.append(item("c:" + command.name, tab: "commands", text: "/" + command.name,
                                         detail: about, hint: command.argumentHint,
                                         note: byTheCard.contains(command.name) ? app.t("Карточка", "Card") : nil))
                } else {
                    skills.append(item("s:" + command.name, tab: "skills", text: "/" + command.name,
                                       detail: firstSentence(command.description), hint: command.argumentHint))
                }
            }
            // Before claude has said its list: the card's own, at least.
            if session.commands.isEmpty {
                for name in ["model", "effort", "clear", "rename"] {
                    commands.append(item("c:" + name, tab: "commands", text: "/" + name,
                                         detail: app.russian ? claudeCommands[name] ?? "" : name, hint: nil,
                                         note: app.t("Карточка", "Card")))
                }
            }
            return commands + skills
        case .codex(let session):
            let commands = codexCommands.map { command in
                item("c:" + command.name, tab: "commands", text: "/" + command.name,
                     detail: app.t(command.russian, command.english), hint: nil, note: app.t("Карточка", "Card"))
            }
            let skills = session.skills.map { skill in
                item("s:" + skill.name, tab: "skills", text: "$" + skill.name, detail: firstSentence(skill.description),
                     hint: nil)
            }
            return commands + skills
        }
    }

    static func item(_ id: String, tab: String, text: String, detail: String, hint: String?, note: String? = nil) -> JSONValue {
        var item: [String: JSONValue] = ["id": .string(id), "tab": .string(tab), "text": .string(text)]
        let line = [detail, hint ?? ""].filter { !$0.isEmpty }.joined(separator: "  ")
        if !line.isEmpty { item["detail"] = .string(line) }
        if let note { item["note"] = .string(note) }
        return .object(item)
    }

    /// A skill's description is written for the model, often a paragraph:
    /// its first sentence, at most a line and a half.
    static func firstSentence(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        var end = flat.endIndex
        if let stop = flat.range(of: ". ") { end = stop.lowerBound }
        var sentence = String(flat[..<end])
        if sentence.count > 160 { sentence = String(sentence.prefix(159)) + "…" }
        return sentence
    }

    /// The id of what a message starts with, when it is a suggested command
    /// or skill: for the recent ones.
    static func used(_ text: String, _ agent: Agent) -> String? {
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        guard first.count > 1 else { return nil }
        let name = String(first.dropFirst())
        switch agent {
        case .claude(let session):
            guard first.hasPrefix("/"), let command = session.commands.first(where: { $0.name == name }) else { return nil }
            return (claudeCommands[command.name] != nil ? "c:" : "s:") + name
        case .codex(let session):
            if first.hasPrefix("/"), codexCommands.contains(where: { $0.name == name }) { return "c:" + name }
            if first.hasPrefix("$"), session.skills.contains(where: { $0.name == name }) { return "s:" + name }
            return nil
        }
    }
}
