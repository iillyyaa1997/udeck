import Foundation
import UDeckAgents

/// What a chat's model offered (Q275 «1», variant A of page 77's fifth): a new
/// chat that goes on from the summary it wrote, as its context fills. The
/// person decides, in a strip over the field.
public struct FreshOffer: Sendable, Equatable {
    public let summary: String
    /// In a line, why now; may be empty.
    public let why: String
    /// How many messages the person had sent when it was made.
    public let turns: Int
    /// Put aside by the person: shown no more.
    public var declined = false

    public static let longest = 16_000
    public static let longestWhy = 120
    /// The least turns between two offers.
    public static let every = 10
    /// How full the context is, in percent, before one is taken, unless the
    /// person chose otherwise (setting `fresh_at`).
    public static let from = 60

    /// The summary as rows of a badge's details: a text is 1,000 characters at
    /// most, and 24 of them are drawn — cut at a line's end or a word's.
    static func rows(_ text: String) -> [String] {
        var rows: [String] = []
        var rest = Substring(text)
        while rest.count > 950 {
            let head = rest.prefix(950)
            let tail = head.suffix(230)
            let end = tail.lastIndex(of: "\n") ?? tail.lastIndex(where: \.isWhitespace) ?? head.endIndex
            rows.append(String(rest[..<end]))
            rest = rest[end...].drop(while: \.isWhitespace)
        }
        return rest.isEmpty ? rows : rows + [String(rest)]
    }
}

extension AgentsApp {
    /// Whether the models may offer a new chat (setting `udeck_actions_fresh`,
    /// on until switched off).
    var freshEnabled: Bool { settings.bool("udeck_actions_fresh", true) }

    /// How full the context is before a model may.
    var freshFrom: Int { settings.int("fresh_at", FreshOffer.from) }

    /// How many messages the person sent in a chat.
    static func turns(_ conversation: Conversation) -> Int {
        conversation.current.items.reduce(0) { count, item in if case .user = item { count + 1 } else { count } }
    }

    /// `offer_fresh`, called by the model of `conversation`: shown over its
    /// field, or refused — too early, or too soon after the last.
    func offerFresh(_ arguments: JSONValue, of conversation: Conversation) -> UDeckMCP.Reply {
        func refused(_ words: String) -> UDeckMCP.Reply { UDeckMCP.Reply(words, isError: true) }
        guard freshEnabled else { return refused("offer_fresh is switched off in the settings of uDeck's Agents") }
        let summary = (arguments["summary"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty else { return refused("offer_fresh needs summary: what the new chat must know to go on") }
        guard summary.count <= FreshOffer.longest else {
            return refused("the summary is \(summary.count) characters: \(FreshOffer.longest) at most")
        }
        guard let percent = contextPercent(conversation) else { return refused("how full the context is, is not known yet") }
        guard percent >= freshFrom else { return refused("context \(percent)%: too early, from \(freshFrom)%") }
        let turns = Self.turns(conversation)
        if let last = conversation.freshOffer, turns - last.turns < FreshOffer.every {
            return refused("offered \(turns - last.turns) turns ago: not again before \(FreshOffer.every)")
        }
        let why = ModelStatus.line(arguments["why"]?.string ?? "", longest: FreshOffer.longestWhy)
        conversation.freshOffer = FreshOffer(summary: summary, why: why, turns: turns)
        log.say("«\(conversation.title)» offers a new chat at \(percent)%: a summary of \(summary.count) characters")
        render()
        return UDeckMCP.Reply("offered: the person decides")
    }

    /// How full a chat's context is, in percent.
    func contextPercent(_ conversation: Conversation) -> Int? {
        ContextCard.facts(conversation, self).map { Int($0.percent.rounded()) }
    }

    /// The reminder to offer a new chat, once the context is full enough: the
    /// model does not see how full it is. Once in `every` turns.
    func freshNudge(_ conversation: Conversation) -> String? {
        guard freshEnabled, conversation.current.state == .working, let percent = contextPercent(conversation),
              percent >= freshFrom else { return nil }
        let turns = Self.turns(conversation)
        if let last = [conversation.freshNudged, conversation.freshOffer?.turns].compactMap({ $0 }).max(),
           turns - last < FreshOffer.every { return nil }
        conversation.freshNudged = turns
        log.say("offer_fresh: «\(conversation.title)» reminded at \(percent)%")
        let tool = conversation.active == .claude ? "mcp__udeck__offer_fresh" : "offer_fresh сервера udeck"
        return "Напоминание uDeck, не слова человека: контекст этого чата заполнен на \(percent)%. "
            + "Когда закончишь текущий шаг и будет что передать, вызови \(tool) с итогом для нового чата. Решает человек."
    }
}

extension AgentsCard {
    /// The offer over the field: what the chat offers, the summary to read
    /// first, and the person's choice.
    static func freshRows(_ session: Conversation, _ app: AgentsApp) -> [JSONValue] {
        // Compacted since, the context has room again: nothing to offer.
        guard let offer = session.freshOffer, !offer.declined, !session.current.isEnded,
              let percent = app.contextPercent(session), percent >= app.freshFrom else { return [] }
        let words = offer.summary.split(whereSeparator: \.isWhitespace).count
        let length = app.t(russianCount(words, "слово", "слова", "слов"), words == 1 ? "1 word" : "\(words) words")
        let details = (offer.why.isEmpty ? [] : [offer.why]) + FreshOffer.rows(offer.summary)
        return [
            ["bar": ["id": "fresh", "items": [["badge": [
                "text": .string(app.t("✦ Контекст \(percent)%. Чат предлагает начать новый с итогом: ",
                                      "✦ Context \(percent)%. The chat offers a new one with a summary: ") + length),
                "shorter": [.string("✦ " + app.t("Новый с итогом: ", "New, with a summary: ") + length)],
                "tone": "info",
            ]]]]],
            ["bar": ["id": "fresh-do", "items": [
                ["button": ["id": "ctx:offer", "label": .string(app.t("Начать новый", "Start it"))]],
                ["badge": ["text": .string(app.t("Посмотреть итог", "Read the summary")), "tone": "info",
                           "details": .array(details.map { ["text": .string($0)] })]],
                ["button": ["id": "ctx:later", "label": .string(app.t("Не сейчас", "Not now"))]],
            ]]],
        ]
    }
}
