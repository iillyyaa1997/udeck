import Foundation
import UDeckAgents

/// How a chat looks (stage B, 11-29). The operator: three looks — Читалка,
/// Мессенджер, Аккуратный терминал — «и чтобы всё можно было настраивать»
/// (Q202), set here in Agents, uDeck only drawing what it is asked (Q204 «1»):
/// Settings → Agents → «Вид чата» for every chat, and the card's ◐ menu for
/// the one shown. uDeck draws a card's `look` (the release after 0.9.38).
struct ChatLooks: Codable, Equatable {
    /// A chat's own look, over the settings: its style and its background.
    struct Own: Codable, Equatable {
        var style: String?
        var background: String?
    }

    /// By the session's name key.
    var sessions: [String: Own] = [:]

    static func file(home: URL) -> URL { home.appendingPathComponent(".udeck/agents/looks.json") }

    static func load(home: URL) -> ChatLooks {
        guard let data = try? Data(contentsOf: file(home: home)),
              let looks = try? JSONDecoder().decode(ChatLooks.self, from: data) else { return ChatLooks() }
        return looks
    }

    func save(home: URL) {
        let file = Self.file(home: home)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: file, options: .atomic) }
    }

    /// The backgrounds to pick from: dark, then light — never black, never
    /// white (the mock-up, Q202).
    static let backgrounds: [(id: String, russian: String, english: String, colors: String)] = [
        ("graphite", "Графит", "Graphite", "#1d2027 #f5f6f8"),
        ("midnight", "Полночь", "Midnight", "#141b2b #eef2f9"),
        ("warm", "Тёплый", "Warm", "#221e19 #f7f2ea"),
        ("pine", "Хвоя", "Pine", "#18211d #eff5f1"),
        ("dusk", "Сумерки", "Dusk", "#221d2c #f4f0f8"),
    ]

    static let styles: [(id: String, russian: String, english: String)] = [
        ("reader", "Читалка", "Reader"),
        ("messenger", "Мессенджер", "Messenger"),
        ("terminal", "Терминал", "Terminal"),
    ]

    /// `#rrggbb #rrggbb` with each half taken `amount` of the way to white.
    static func lighter(_ pair: String, by amount: Double = 0.07) -> String? {
        let parts = pair.split(separator: " ").map(String.init)
        guard (1...2).contains(parts.count) else { return nil }
        let mixed = parts.compactMap { hex -> String? in
            let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
            guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
            let channels = [(value >> 16) & 0xff, (value >> 8) & 0xff, value & 0xff].map { Double($0) }
            let moved = channels.map { Int(($0 + (255 - $0) * amount).rounded()) }
            return String(format: "#%02x%02x%02x", moved[0], moved[1], moved[2])
        }
        guard mixed.count == parts.count else { return nil }
        // The light panel's field: lighter still, as the mock-up drew it.
        if mixed.count == 2, let light = lighter(parts[1], by: 0.6) { return mixed[0] + " " + light }
        return mixed.joined(separator: " ")
    }
}

extension AgentsApp {
    /// The look a card shows `conversation` in — or every chat, with none —
    /// for uDeck to draw; nil while nothing differs from uDeck's own Look.
    func look(for conversation: Conversation?) -> JSONValue? {
        let own = conversation?.first.nameKey.flatMap { chatLooks.sessions[$0] }
        var look: [String: JSONValue] = [:]
        let style = own?.style ?? settings.string("look_style", "reader")
        if ChatLooks.styles.contains(where: { $0.id == style }) { look["style"] = .string(style) }
        let preset = own?.background ?? settings.string("look_bg", "graphite")
        let background: String? = preset == "custom"
            ? nonEmpty(settings.string("look_bg_color", ""))
            : ChatLooks.backgrounds.first { $0.id == preset }?.colors
        if let background { look["background"] = .string(background) }
        switch settings.string("look_field", "lighter") {
        case "feed": if let background { look["field"] = .string(background) }
        case "custom": if let color = nonEmpty(settings.string("look_field_color", "")) { look["field"] = .string(color) }
        default: if let lighter = background.flatMap({ ChatLooks.lighter($0) }) { look["field"] = .string(lighter) }
        }
        if let mine = nonEmpty(settings.string("look_mine", "")) { look["mine"] = .string(mine) }
        if let accent = nonEmpty(settings.string("look_accent", "")) { look["accent"] = .string(accent) }
        let size = settings.int("look_size", 0)
        if size > 0 { look["size"] = .number(Double(size)) }
        if let spacing = Double(settings.string("look_spacing", "auto")) { look["spacing"] = .number(spacing) }
        let width = settings.int("look_width", 0)
        if width > 0 { look["width"] = .number(Double(width)) }
        return look.isEmpty ? nil : .object(look)
    }

    private func nonEmpty(_ text: String) -> String? { text.isEmpty ? nil : text }

    /// ◐ in the title line: this chat's look and background, over the
    /// settings', and the way to them.
    func lookButton(_ conversation: Conversation) -> JSONValue {
        let own = conversation.first.nameKey.flatMap { chatLooks.sessions[$0] }
        let lookGroup = t("Вид этого чата", "This chat's look")
        let backgroundGroup = t("Фон этого чата", "This chat's background")
        func marked(_ text: String, _ on: Bool) -> JSONValue { .string((on ? "✓ " : "") + text) }
        var options: [JSONValue] = [["id": "style:", "text": marked(t("Как везде", "As everywhere"), own?.style == nil),
                                     "group": .string(lookGroup)]]
        for style in ChatLooks.styles {
            options.append(["id": .string("style:" + style.id), "text": marked(t(style.russian, style.english), own?.style == style.id),
                            "group": .string(lookGroup)])
        }
        options.append(["id": "bg:", "text": marked(t("Как везде", "As everywhere"), own?.background == nil),
                        "group": .string(backgroundGroup)])
        for background in ChatLooks.backgrounds {
            options.append(["id": .string("bg:" + background.id),
                            "text": marked(t(background.russian, background.english), own?.background == background.id),
                            "group": .string(backgroundGroup)])
        }
        return ["button": ["id": "look", "label": "◐", "note": .string(t("Вид этого чата", "This chat's look")),
                           "options": .array(options)]]
    }

    /// `style:<id>` / `bg:<id>` from ◐; an empty id: as everywhere.
    func chooseLook(_ option: String) {
        guard let conversation = selected, let key = conversation.first.nameKey else { return }
        var own = chatLooks.sessions[key] ?? ChatLooks.Own()
        if option.hasPrefix("style:") {
            let id = String(option.dropFirst(6))
            own.style = id.isEmpty ? nil : id
        } else if option.hasPrefix("bg:") {
            let id = String(option.dropFirst(3))
            own.background = id.isEmpty ? nil : id
        } else {
            return
        }
        chatLooks.sessions[key] = own.style == nil && own.background == nil ? nil : own
        chatLooks.save(home: home)
    }
}

extension AgentsPreview {
    /// The «Вид чата» tab's sample: a short conversation in the look as set.
    static func look(_ app: AgentsApp) -> JSONValue {
        let feed: [JSONValue] = [
            ["id": "p1", "role": "user", "text": .string(app.t("Какой статус?", "What's the status?"))],
            ["id": "p2", "role": "tool", "name": "Bash", "text": "Bash git log --oneline -3"],
            ["id": "p3", "role": "assistant", "text": .string(app.t(
                "**Строка над полем** вышла в 0.9.24, подсказки — в 0.9.25: проверка в [лаборатории](https://github.com) прошла.\n\n| Что | Статус |\n|---|---|\n| Строка над полем | вышла |\n| Подсказки | вышли |\n\n```swift\nlet greeting = \"hello\"\n```",
                "**The line above the field** came in 0.9.24, suggestions in 0.9.25: the [lab](https://github.com) check passed.\n\n| What | Status |\n|---|---|\n| The line | out |\n| Suggestions | out |\n\n```swift\nlet greeting = \"hello\"\n```"))],
        ]
        var card: [String: JSONValue] = [
            "title": "Agents",
            "rows": .array([["feed": .array(feed)],
                            ["input": ["id": "sample", "placeholder": .string(app.t("Сообщение", "Message"))]]]),
        ]
        if let look = app.look(for: nil) { card["look"] = look }
        return .object(card)
    }
}
