#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A rail on a card's left (the release after 0.9.39; the operator's variant
/// 8, Q246): the things the card holds — a plugin's chats — as squares in
/// sections, drawn from the title line down to the field. uDeck draws it 42
/// points wide; the person drags its edge to widen it into a list — names
/// first, then each one's last line and the buttons of what waits — and uDeck
/// keeps the width per window. What it shows is the plugin's; how wide it is
/// and what is found in its search field are uDeck's.
///
/// A click on a square or a row is `press` with the item's `id`; a button, a
/// mode, a section's button and an ask's buttons are `press` with theirs, as
/// everywhere on a card.
///
/// Lenient like `look`: a field uDeck cannot read is dropped, an item with no
/// `id` or `text` is left out — a side never breaks a card.
public struct CardSide: Codable, Equatable, Sendable {
    /// The sections, top down: by state, «Ждут тебя», «Работают», «Готовы»;
    /// by project, one per group.
    public var sections: [SideSection]
    /// Ways to order them — «По состоянию», «По проектам» — drawn as a switch
    /// over the widened list; `mode` is the one in use.
    public var modes: [SideButton]?
    public var mode: String?
    /// At the bottom: ＋ for a new chat. The narrow rail draws `short`.
    public var buttons: [SideButton]?
    /// The search field's placeholder in the widened list; none: no field.
    /// uDeck filters the items by their `text` itself.
    public var search: String?
    /// What ⌥↓ presses while the card is in front: the next one waiting.
    public var next: String?
    /// The title of a board of them all — «Все чаты» — that ▦ at the rail's
    /// bottom opens over the card: a column a section, each item a card with
    /// its line and the buttons of its ask (variant 9). None: no board.
    public var board: String?

    public enum CodingKeys: String, CodingKey, CaseIterable { case sections, modes, mode, buttons, search, next, board }

    public init(sections: [SideSection], modes: [SideButton]? = nil, mode: String? = nil,
                buttons: [SideButton]? = nil, search: String? = nil, next: String? = nil, board: String? = nil)
    {
        self.sections = sections
        self.modes = modes
        self.mode = mode
        self.buttons = buttons
        self.search = search
        self.next = next
        self.board = board
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let sections = ((try? c.decodeIfPresent([JSONValueSkippable<SideSection>].self, forKey: .sections)) ?? nil)?
            .compactMap(\.value) ?? []
        func buttons(_ key: CodingKeys) -> [SideButton]? {
            ((try? c.decodeIfPresent([JSONValueSkippable<SideButton>].self, forKey: key)) ?? nil)?.compactMap(\.value)
        }
        self.init(sections: sections, modes: buttons(.modes),
                  mode: (try? c.decodeIfPresent(String.self, forKey: .mode)) ?? nil,
                  buttons: buttons(.buttons),
                  search: (try? c.decodeIfPresent(String.self, forKey: .search)) ?? nil,
                  next: (try? c.decodeIfPresent(String.self, forKey: .next)) ?? nil,
                  board: (try? c.decodeIfPresent(String.self, forKey: .board)) ?? nil)
    }

    /// Every item, top down.
    public var items: [SideItem] { sections.flatMap(\.items) }
}

/// One section of a side: a heading and its items.
public struct SideSection: Codable, Equatable, Sendable {
    /// Its heading in the widened list: «Ждут тебя», «Warren».
    public var title: String
    /// What the narrow rail says over its squares — «ЖДУТ», «РАБОТ.» — or,
    /// by project, the group's letter; none: a thin line between sections.
    public var short: String?
    /// The colour of `short` drawn as a letter on a plate (a group's), and
    /// of the heading's mark.
    public var color: MenuColor?
    /// The heading's tone: waiting, working, idle.
    public var tone: CardTone?
    /// Beside the heading, dim: «⌥↓ следующий», «вчера и раньше».
    public var note: String?
    /// Folded at first — «Давно без дела» — under «＋N» in the narrow rail and
    /// «▸ title · N» in the list; a click unfolds it, uDeck's own.
    public var folded: Bool?
    /// A button beside the heading in the widened list — ＋ a chat in this
    /// group.
    public var button: SideButton?
    public var items: [SideItem]
    /// Pinned by the person (the release after 0.9.53; Q288 «1»): a pin
    /// before its title; the plugin puts the pinned first, and uDeck heads
    /// them «Закреплённые» with a line after them.
    public var pinned: Bool?
    /// The title of the section it is a part of (the release after 0.9.53;
    /// Q289 «1»): drawn right after that one's own items, indented, under a
    /// smaller heading, its items counted in that one's. One level: a part of
    /// a part, or of a section not there, is drawn as a section of its own.
    public var parent: String?
    /// Its heading's right-click menu (the release after 0.9.53), each
    /// `press` with its `id`: «Закрепить», «Вложить в…».
    public var actions: [MenuAction]?

    public enum CodingKeys: String, CodingKey, CaseIterable {
        case title, short, color, tone, note, folded, button, items, pinned, parent, actions
    }

    public init(title: String, short: String? = nil, color: MenuColor? = nil, tone: CardTone? = nil,
                note: String? = nil, folded: Bool? = nil, button: SideButton? = nil, items: [SideItem],
                pinned: Bool? = nil, parent: String? = nil, actions: [MenuAction]? = nil)
    {
        self.title = title
        self.short = short
        self.color = color
        self.tone = tone
        self.note = note
        self.folded = folded
        self.button = button
        self.items = items
        self.pinned = pinned
        self.parent = parent
        self.actions = actions
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func string(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
        self.init(title: string(.title) ?? "",
                  short: string(.short),
                  color: string(.color).flatMap(MenuColor.init),
                  tone: string(.tone).flatMap(CardTone.init),
                  note: string(.note),
                  folded: (try? c.decodeIfPresent(Bool.self, forKey: .folded)) ?? nil,
                  button: (try? c.decodeIfPresent(SideButton.self, forKey: .button)) ?? nil,
                  items: ((try? c.decodeIfPresent([JSONValueSkippable<SideItem>].self, forKey: .items)) ?? nil)?
                      .compactMap(\.value) ?? [],
                  pinned: (try? c.decodeIfPresent(Bool.self, forKey: .pinned)) ?? nil,
                  parent: string(.parent),
                  actions: ((try? c.decodeIfPresent([JSONValueSkippable<MenuAction>].self, forKey: .actions)) ?? nil)?
                      .compactMap(\.value))
    }
}

/// One thing on a side — a chat.
public struct SideItem: Codable, Equatable, Sendable {
    /// What a click on it sends as `press`.
    public var id: String
    /// Its whole name: the row's text in the list, the square's hover.
    public var text: String
    /// What the square says: two letters of the name. None: its first two.
    public var code: String?
    /// The square's colour — its group's.
    public var color: MenuColor?
    /// A small letter in the square's corner — its group's, when the
    /// sections are not the groups — on `cornerColor`.
    public var corner: String?
    public var cornerColor: MenuColor?
    /// Its state, on the square's corner: working ✻, waiting (an orange
    /// dot), idle (a grey one); another tone, a dot of that tone.
    public var mark: CardTone?
    /// On the right of its row: «3 мин», «4:12», «Новый ответ».
    public var note: String?
    /// The note's tone.
    public var tone: CardTone?
    /// Under its name in the widest list: its last line.
    public var line: String?
    /// What waits for the person in it: a permission or a question, drawn
    /// when the square is hovered and, its buttons only, under the row in
    /// the widest list — answered there without opening it.
    public var ask: AskRow?
    /// The one shown now: outlined.
    public var selected: Bool?
    /// Its right-click menu, each `press` with its `id`, as a menu option's.
    public var actions: [MenuAction]?
    /// Pinned by the person (the release after 0.9.53; Q288 «1»): a pin
    /// before its name; the plugin puts the pinned first in their section.
    public var pinned: Bool?

    public enum CodingKeys: String, CodingKey, CaseIterable {
        case id, text, code, color, corner, cornerColor, mark, note, tone, line, ask, selected, actions, pinned
    }

    public init(id: String, text: String, code: String? = nil, color: MenuColor? = nil, corner: String? = nil,
                cornerColor: MenuColor? = nil, mark: CardTone? = nil, note: String? = nil, tone: CardTone? = nil,
                line: String? = nil, ask: AskRow? = nil, selected: Bool? = nil, actions: [MenuAction]? = nil,
                pinned: Bool? = nil)
    {
        self.id = id
        self.text = text
        self.code = code
        self.color = color
        self.corner = corner
        self.cornerColor = cornerColor
        self.mark = mark
        self.note = note
        self.tone = tone
        self.line = line
        self.ask = ask
        self.selected = selected
        self.actions = actions
        self.pinned = pinned
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func string(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
        guard let id = string(.id), !id.isEmpty, let text = string(.text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "an item needs id and text"))
        }
        self.init(id: id, text: text, code: string(.code), color: string(.color).flatMap(MenuColor.init),
                  corner: string(.corner), cornerColor: string(.cornerColor).flatMap(MenuColor.init),
                  mark: string(.mark).flatMap(CardTone.init), note: string(.note),
                  tone: string(.tone).flatMap(CardTone.init), line: string(.line),
                  ask: (try? c.decodeIfPresent(AskRow.self, forKey: .ask)) ?? nil,
                  selected: (try? c.decodeIfPresent(Bool.self, forKey: .selected)) ?? nil,
                  actions: ((try? c.decodeIfPresent([JSONValueSkippable<MenuAction>].self, forKey: .actions)) ?? nil)?
                      .compactMap(\.value),
                  pinned: (try? c.decodeIfPresent(Bool.self, forKey: .pinned)) ?? nil)
    }

    /// What its square says: `code`, or the first two letters of its name.
    public var square: String {
        if let code, !code.isEmpty { return String(code.prefix(2)) }
        let letters = text.filter { $0.isLetter || $0.isNumber }
        guard let first = letters.first else { return "·" }
        return String(first).uppercased() + String(letters.dropFirst().prefix(1)).lowercased()
    }
}

/// A button on a side: `label` in the list, `short` — a glyph, «＋» — on
/// the narrow rail.
public struct SideButton: Codable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var short: String?

    public enum CodingKeys: String, CodingKey, CaseIterable { case id, label, short }

    public init(id: String, label: String, short: String? = nil) {
        self.id = id
        self.label = label
        self.short = short
    }
}
