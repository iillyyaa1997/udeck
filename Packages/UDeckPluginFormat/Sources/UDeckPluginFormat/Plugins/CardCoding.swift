#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A coding key that can be any string, so a row's single key can be read
/// without knowing it in advance.
struct AnyCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil

    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
    init(_ value: String) { self.stringValue = value }
}

extension KeyValueRow: Codable {
    /// `["label", "value"]`, optionally with a third element naming a state:
    /// `["label", "value", "warn"]`.
    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let label = try container.decode(String.self)
        let value = try container.decode(String.self)
        var state: CardState?
        if !container.isAtEnd {
            let raw = try container.decode(String.self)
            guard let parsed = CardState(rawValue: raw) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: container.codingPath,
                          debugDescription: "\"\(raw)\" is not a card state; expected one of \(CardState.allCases.map(\.rawValue).joined(separator: ", "))")
                )
            }
            state = parsed
        }
        self.init(label: label, value: value, state: state)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(label)
        try container.encode(value)
        if let state { try container.encode(state.rawValue) }
    }
}

extension SparkRow: Codable {
    enum CodingKeys: String, CodingKey, CaseIterable { case values, caption, style, top, limit, forecast }

    /// Either a bare array of numbers, or an object with `values` and an
    /// optional `caption`. Both forms are part of the contract; the bare array
    /// exists because a spark usually has nothing to say beyond its numbers.
    public init(from decoder: any Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            var values: [Double] = []
            while !unkeyed.isAtEnd { values.append(try unkeyed.decode(Double.self)) }
            self.init(values: values)
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            values: try c.decode([Double].self, forKey: .values),
            caption: try c.decodeIfPresent(String.self, forKey: .caption),
            // Lenient, the newer ones: a chart is drawn whatever they say.
            style: (try? c.decodeIfPresent(String.self, forKey: .style)) ?? nil,
            top: (try? c.decodeIfPresent(Double.self, forKey: .top)) ?? nil,
            limit: (try? c.decodeIfPresent(SparkMark.self, forKey: .limit)) ?? nil,
            forecast: (try? c.decodeIfPresent(SparkMark.self, forKey: .forecast)) ?? nil
        )
    }

    public func encode(to encoder: any Encoder) throws {
        if caption == nil, style == nil, top == nil, limit == nil, forecast == nil {
            var container = encoder.unkeyedContainer()
            for value in values { try container.encode(value) }
            return
        }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(values, forKey: .values)
        try c.encodeIfPresent(caption, forKey: .caption)
        try c.encodeIfPresent(style, forKey: .style)
        try c.encodeIfPresent(top, forKey: .top)
        try c.encodeIfPresent(limit, forKey: .limit)
        try c.encodeIfPresent(forecast, forKey: .forecast)
    }
}

extension CardRow {
    /// The row types a card may use: the one key each row object has. Every
    /// one is dated in the release registry (`ContractFeatures`).
    public enum Kind: String, Sendable, CaseIterable {
        case text, kv, meter, list, spark, table, log, canvas, chips, feed, ask, input, bar, group, note, figure, heading, actions, facts
    }
}

extension CardRow: Codable {
    /// Every row is an object with exactly one key naming its type.
    ///
    /// Exactly one, not "at least one": a row carrying both `kv` and `meter` is
    /// an author mistake with no correct interpretation, and guessing at it
    /// would hide the mistake until it produced a wrong card.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: AnyCodingKey.self)
        let keys = container.allKeys
        guard keys.count == 1, let key = keys.first else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath,
                      debugDescription: keys.isEmpty
                        ? "a row must name its type, e.g. {\"text\": \"…\"}"
                        : "a row must have exactly one key, found \(keys.count): \(keys.map(\.stringValue).sorted().joined(separator: ", "))")
            )
        }

        switch Kind(rawValue: key.stringValue) {
        case .text?: self = .text(try container.decode(String.self, forKey: key))
        case .kv?: self = .keyValue(try container.decode(KeyValueRow.self, forKey: key))
        case .meter?: self = .meter(try container.decode(MeterRow.self, forKey: key))
        case .list?: self = .list(try container.decode([ListItem].self, forKey: key))
        case .spark?: self = .spark(try container.decode(SparkRow.self, forKey: key))
        case .table?: self = .table(try container.decode(CardTable.self, forKey: key))
        case .log?: self = .log(try container.decode([String].self, forKey: key))
        case .canvas?: self = .canvas(try container.decode(CanvasRow.self, forKey: key))
        case .chips?: self = .chips(try container.decode([ChipItem].self, forKey: key))
        case .feed?: self = .feed(try container.decode([FeedEntry].self, forKey: key))
        case .ask?: self = .ask(try container.decode(AskRow.self, forKey: key))
        case .input?: self = .input(try container.decode(InputRow.self, forKey: key))
        case .bar?: self = .bar(try container.decode(BarRow.self, forKey: key))
        case .group?: self = .group(try container.decode(CardGroup.self, forKey: key))
        case .note?: self = .note(try container.decode(CardNote.self, forKey: key))
        case .figure?: self = .figure(try container.decode(CardFigure.self, forKey: key))
        case .heading?: self = .heading(try container.decode(String.self, forKey: key))
        case .actions?: self = .actions(try container.decode(CardActions.self, forKey: key))
        case .facts?: self = .facts(try container.decode(CardFacts.self, forKey: key))
        case nil: self = .unsupported(kind: key.stringValue)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: AnyCodingKey.self)
        switch self {
        case .text(let value): try container.encode(value, forKey: AnyCodingKey("text"))
        case .keyValue(let value): try container.encode(value, forKey: AnyCodingKey("kv"))
        case .meter(let value): try container.encode(value, forKey: AnyCodingKey("meter"))
        case .list(let value): try container.encode(value, forKey: AnyCodingKey("list"))
        case .spark(let value): try container.encode(value, forKey: AnyCodingKey("spark"))
        case .table(let value): try container.encode(value, forKey: AnyCodingKey("table"))
        case .log(let value): try container.encode(value, forKey: AnyCodingKey("log"))
        case .canvas(let value): try container.encode(value, forKey: AnyCodingKey("canvas"))
        case .chips(let value): try container.encode(value, forKey: AnyCodingKey("chips"))
        case .feed(let value): try container.encode(value, forKey: AnyCodingKey("feed"))
        case .ask(let value): try container.encode(value, forKey: AnyCodingKey("ask"))
        case .input(let value): try container.encode(value, forKey: AnyCodingKey("input"))
        case .bar(let value): try container.encode(value, forKey: AnyCodingKey("bar"))
        case .group(let value): try container.encode(value, forKey: AnyCodingKey("group"))
        case .note(let value): try container.encode(value, forKey: AnyCodingKey("note"))
        case .figure(let value): try container.encode(value, forKey: AnyCodingKey("figure"))
        case .heading(let value): try container.encode(value, forKey: AnyCodingKey("heading"))
        case .actions(let value): try container.encode(value, forKey: AnyCodingKey("actions"))
        case .facts(let value): try container.encode(value, forKey: AnyCodingKey("facts"))
        case .unsupported(let kind):
            // Round-tripping an unsupported row would fabricate a body this
            // build never understood. Encode the marker instead, honestly.
            try container.encode("row type \"\(kind)\" is not supported by this version",
                                 forKey: AnyCodingKey("text"))
        }
    }
}

extension Card: Codable {
    enum CodingKeys: String, CodingKey, CaseIterable { case state, title, chip, rows, actions, ttl, attention, look, side }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            state: try c.decodeIfPresent(CardState.self, forKey: .state) ?? .ok,
            title: try c.decodeIfPresent(String.self, forKey: .title),
            chip: try c.decodeIfPresent(String.self, forKey: .chip),
            rows: try c.decodeIfPresent([CardRow].self, forKey: .rows) ?? [],
            actions: try c.decodeIfPresent([CardAction].self, forKey: .actions) ?? [],
            ttl: try c.decodeIfPresent(TimeInterval.self, forKey: .ttl),
            // Lenient: a card is drawn whatever its attention says.
            attention: (try? c.decodeIfPresent(CardAttention.self, forKey: .attention)) ?? nil,
            // Lenient too: a look never breaks a card.
            look: (try? c.decodeIfPresent(CardLook.self, forKey: .look)) ?? nil,
            // And a side: one uDeck cannot read is no side, the card drawn.
            side: (try? c.decodeIfPresent(CardSide.self, forKey: .side)) ?? nil
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(state, forKey: .state)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encodeIfPresent(chip, forKey: .chip)
        try c.encode(rows, forKey: .rows)
        if !actions.isEmpty { try c.encode(actions, forKey: .actions) }
        try c.encodeIfPresent(ttl, forKey: .ttl)
        try c.encodeIfPresent(attention, forKey: .attention)
        try c.encodeIfPresent(look, forKey: .look)
        try c.encodeIfPresent(side, forKey: .side)
    }
}
