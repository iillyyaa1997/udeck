#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// The tones a bar's title dot or badge may take. Closed on purpose, like the
/// list icons: an open-ended colour would let one plugin look like another app.
public enum CardTone: String, Codable, Sendable, CaseIterable {
    /// Working now.
    case run
    /// Waiting on the person.
    case wait
    /// Nothing happening.
    case idle
    case ok, warn, crit
    /// Neutral information.
    case info
}

/// The icons a bar may draw. Closed, like `CardIcon`.
public enum BarIcon: String, Codable, Sendable, CaseIterable {
    case plus, history, folder, model, effort, account, gear
    case run, wait, done, idle, info
    /// A web browser the agent drives (uDeck 0.9.35).
    case browser
}

/// A small button at the end of a menu's option (uDeck 0.9.14): a click
/// sends `press` with its `id` — not a `choose` of the option — and the menu
/// stays open, so that several can be pressed in a row: closing sessions from
/// the list of them.
public struct MenuOptionButton: Codable, Equatable, Sendable {
    public var id: String
    /// A word or a sign: `✕`.
    public var label: String
    /// What it does, shown when the pointer rests on it (uDeck 0.9.37).
    public var note: String?

    enum CodingKeys: String, CodingKey, CaseIterable { case id, label, note }

    public init(id: String, label: String, note: String? = nil) {
        self.id = id
        self.label = label
        self.note = note
    }
}

/// Something to do with an option of a menu or with a group of them, from
/// its right-click menu (uDeck 0.9.37): it sends `press` with its `id`, and
/// the menu closes. Actions with the same `group` go together, in order, into
/// a submenu it names: «Перенести в…».
public struct MenuAction: Codable, Equatable, Sendable {
    public var id: String
    public var text: String
    /// The submenu it is in.
    public var group: String?
    /// `crit` for one that undoes something: drawn red.
    public var tone: CardTone?

    enum CodingKeys: String, CodingKey, CaseIterable { case id, text, group, tone }

    public init(id: String, text: String, group: String? = nil, tone: CardTone? = nil) {
        self.id = id
        self.text = text
        self.group = group
        self.tone = tone
    }
}

/// The heading of a menu's options that share a `group` (uDeck 0.9.37): a
/// badge in a colour, how many options it heads, a quiet mark, a button at
/// its end and a right-click menu. A group with no heading of its own is
/// drawn as before: its name alone.
public struct MenuGroup: Codable, Equatable, Sendable {
    /// The options' `group` it heads.
    public var name: String
    /// A letter or two in a rounded square of `color`.
    public var badge: String?
    public var color: MenuColor?
    /// Whether the number of its options follows the name: «Warren · 3».
    public var count: Bool?
    /// A quiet word after them: «✦ Haiku».
    public var mark: String?
    /// What the mark means, said when the pointer rests on it (the release
    /// after 0.9.39; the operator, 11-30: «не понятно что это значит хайку,
    /// когда навожусь, не появляется всплывашка»).
    public var markNote: String?
    /// A plain sign at the heading's end: `＋`. A click sends `press` with
    /// its id and closes the menu.
    public var button: MenuOptionButton?
    /// Its right-click menu.
    public var actions: [MenuAction]?
    /// An option of the menu may be dragged onto it — its heading or one of
    /// its options — and dropped: uDeck sends `drop` with the option and
    /// this group's name; the menu stays open.
    public var drop: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable { case name, badge, color, count, mark, markNote, button, actions, drop }

    public init(name: String, badge: String? = nil, color: MenuColor? = nil, count: Bool? = nil, mark: String? = nil,
                markNote: String? = nil, button: MenuOptionButton? = nil, actions: [MenuAction]? = nil, drop: Bool? = nil)
    {
        self.name = name
        self.badge = badge
        self.color = color
        self.count = count
        self.mark = mark
        self.markNote = markNote
        self.button = button
        self.actions = actions
        self.drop = drop
    }

    /// A colour, button or action that is not one is left out, not the
    /// heading with it.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decode(String.self, forKey: .name),
                  badge: try c.decodeIfPresent(String.self, forKey: .badge),
                  color: try? c.decodeIfPresent(MenuColor.self, forKey: .color),
                  count: try c.decodeIfPresent(Bool.self, forKey: .count),
                  mark: try c.decodeIfPresent(String.self, forKey: .mark),
                  markNote: try c.decodeIfPresent(String.self, forKey: .markNote),
                  button: try? c.decodeIfPresent(MenuOptionButton.self, forKey: .button),
                  actions: MenuAction.lenient(c, .actions),
                  drop: try c.decodeIfPresent(Bool.self, forKey: .drop))
    }
}

extension MenuAction {
    /// The actions under `key` that are ones: a broken one is left out.
    static func lenient<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, _ key: Key) -> [MenuAction]? {
        guard let raw = try? container.decodeIfPresent([JSONValueSkippable<MenuAction>].self, forKey: key) else { return nil }
        return raw.compactMap(\.value)
    }
}

/// An element of a list decoded on its own: one that is not a `T` is nil.
struct JSONValueSkippable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: any Decoder) throws { value = try? T(from: decoder) }
}

/// The colours of a group's badge (uDeck 0.9.37).
public enum MenuColor: String, Codable, Sendable, CaseIterable {
    case blue, green, orange, red, purple, pink, teal, brown, gray
}

/// One choice of a menu.
public struct MenuOption: Codable, Equatable, Sendable {
    public var id: String
    public var text: String
    /// Options with the same `group` are drawn together under it, in order.
    public var group: String?
    /// A second, quieter line.
    public var note: String?
    public var tone: CardTone?
    /// A button at its end (uDeck 0.9.14).
    public var button: MenuOptionButton?
    /// Its right-click menu (uDeck 0.9.37).
    public var actions: [MenuAction]?

    enum CodingKeys: String, CodingKey, CaseIterable { case id, text, group, note, tone, button, actions }

    public init(id: String, text: String, group: String? = nil, note: String? = nil, tone: CardTone? = nil,
                button: MenuOptionButton? = nil, actions: [MenuAction]? = nil)
    {
        self.id = id
        self.text = text
        self.group = group
        self.note = note
        self.tone = tone
        self.button = button
        self.actions = actions
    }

    /// A button or an action that is not one is left out, not the option
    /// with it.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), text: try c.decode(String.self, forKey: .text),
                  group: try c.decodeIfPresent(String.self, forKey: .group),
                  note: try c.decodeIfPresent(String.self, forKey: .note),
                  tone: try c.decodeIfPresent(CardTone.self, forKey: .tone),
                  button: try? c.decodeIfPresent(MenuOptionButton.self, forKey: .button),
                  actions: MenuAction.lenient(c, .actions))
    }
}

/// A button that shows `text` and opens `options`. Choosing one sends the
/// plugin a `choose` event with the row's `id`, the menu's `id` and the
/// option's `id` (resident plugins only).
public struct CardMenu: Codable, Equatable, Sendable {
    public var id: String
    public var text: String
    public var icon: BarIcon?
    public var options: [MenuOption]
    /// The option drawn with a check.
    public var selected: String?
    /// One line under the options: what choosing does.
    public var note: String?
    /// A field's picker whose click opens a panel of settings rather than a
    /// list (uDeck 0.9.35): each row a menu of its own — its options opening
    /// under it, as `levels` or as a `switch` — choosing in one sending
    /// `choose` with the row's id as the menu's. One level: a row's own
    /// `panel` is not drawn.
    public var panel: [CardMenu]?
    /// How a row of a panel is drawn (uDeck 0.9.35).
    public var style: MenuStyle?
    /// A row of a panel that can be pinned beside the panel's picker as a
    /// picker of its own: whether it is (uDeck 0.9.35). A click on the pin
    /// sends `press` with `pin:<the row's id>`; the plugin then lists the
    /// menu among the field's pickers, or no longer does.
    public var pin: Bool?
    /// Small icons after the picker's text: what is on (uDeck 0.9.35).
    public var marks: [BarIcon]?
    /// A link at the panel's foot to the plugin's own settings, in uDeck's
    /// Settings: the id of the group of settings to show, empty for the
    /// first (uDeck 0.9.35).
    public var settings: String?
    /// Headings of its options' groups (uDeck 0.9.37): a badge, a count, a
    /// mark, a button and a right-click menu each.
    public var groups: [MenuGroup]?
    /// A row of a panel that begins a part of it (0.9.53):
    /// its heading, said once above it, with a line over it when rows come
    /// before — «Этот чат», «Новые чаты» (Q287 «1»: the new chats' model and
    /// effort under the chat's own).
    public var section: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, text, icon, options, selected, note, panel, style, pin, marks, settings, groups, section
    }

    public init(id: String, text: String, icon: BarIcon? = nil, options: [MenuOption], selected: String? = nil,
                note: String? = nil, panel: [CardMenu]? = nil, style: MenuStyle? = nil, pin: Bool? = nil,
                marks: [BarIcon]? = nil, settings: String? = nil, groups: [MenuGroup]? = nil, section: String? = nil)
    {
        self.id = id
        self.text = text
        self.icon = icon
        self.options = options
        self.selected = selected
        self.note = note
        self.panel = panel
        self.style = style
        self.pin = pin
        self.marks = marks
        self.settings = settings
        self.groups = groups
        self.section = section
    }

    /// A picker with a panel need not list options of its own.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        icon = try container.decodeIfPresent(BarIcon.self, forKey: .icon)
        panel = try container.decodeIfPresent([CardMenu].self, forKey: .panel)
        options = try panel == nil ? container.decode([MenuOption].self, forKey: .options)
            : container.decodeIfPresent([MenuOption].self, forKey: .options) ?? []
        selected = try container.decodeIfPresent(String.self, forKey: .selected)
        note = try container.decodeIfPresent(String.self, forKey: .note)
        style = try container.decodeIfPresent(MenuStyle.self, forKey: .style)
        pin = try container.decodeIfPresent(Bool.self, forKey: .pin)
        marks = try container.decodeIfPresent([BarIcon].self, forKey: .marks)
        settings = try container.decodeIfPresent(String.self, forKey: .settings)
        groups = (try? container.decodeIfPresent([JSONValueSkippable<MenuGroup>].self, forKey: .groups))?
            .compactMap(\.value)
        section = try container.decodeIfPresent(String.self, forKey: .section)
    }
}

/// How a row of a picker's panel is drawn (uDeck 0.9.35).
public enum MenuStyle: String, Codable, Sendable, CaseIterable {
    /// Its options side by side, one chosen: an effort's levels.
    case levels
    /// Two options, the first meaning on: a switch; a click chooses the other.
    case `switch`
}

/// The bar's name for what it is about, with a dot of its tone.
public struct BarTitle: Codable, Equatable, Sendable {
    public var text: String
    public var tone: CardTone?

    enum CodingKeys: String, CodingKey, CaseIterable { case text, tone }

    public init(text: String, tone: CardTone? = nil) {
        self.text = text
        self.tone = tone
    }
}

/// A small tinted pill: a state, a count, a figure. With `fill` (0…1) it
/// fills from the left like a battery.
public struct BarBadge: Codable, Equatable, Sendable {
    public var text: String
    public var tone: CardTone?
    public var icon: BarIcon?
    public var fill: Double?
    /// Something is going on (0.9.24): uDeck turns a ✻ before the text, so
    /// that it is seen to be alive while the text stands still — a step that
    /// takes minutes (the operator, 11-27: «не понимаю … она точно работает
    /// или нет»).
    public var busy: Bool?
    /// Shorter forms of `text`, longest first (0.9.24): where the text does
    /// not fit, uDeck shows the longest that does, and cuts the last one
    /// short if even it does not — rather than the end of the text going
    /// past the card's edge.
    public var shorter: [String]?
    /// Rows a click on the badge shows, beside it (0.9.32): what a short
    /// badge stands for, said in full — any rows a card has, buttons in them
    /// sending their events as on the card. A badge inside them shows none.
    public var details: [CardRow]?
    /// Drawn as one capsule of parts, each tinted by its own tone, in place
    /// of the text (the release after 0.9.38): three numbers side by side —
    /// working, waiting, ready (the operator, 11-29: «3 числа, красиво и
    /// аккуратно»). Up to four are kept; the text is what an older uDeck
    /// shows, and what is said aloud.
    public var parts: [BadgePart]?
    /// A menu a click on the badge opens (the release after 0.9.38) — as a
    /// bar's `menu` opens, choosing sending `choose` with its id: what the
    /// short badge stands for, one click from each of its things. With it,
    /// `details` are not shown.
    public var menu: CardMenu?
    /// Drawn as rings in one capsule, in place of the text (the release after
    /// 0.9.55, `bar.badge.rings` in `hello`'s `fields`): one a thing — an
    /// account — its two shares as an outer and an inner ring around its
    /// letter, the `selected` one outlined and breathing, its `note` after
    /// them in the badge's tone. Up to eight are kept; the text is what an
    /// older uDeck shows, and what is said aloud.
    public var rings: [BadgeRing]?

    public static let partsKept = 4
    public static let ringsKept = 8

    enum CodingKeys: String, CodingKey, CaseIterable { case text, tone, icon, fill, busy, shorter, details, parts, menu, rings }

    public init(text: String, tone: CardTone? = nil, icon: BarIcon? = nil, fill: Double? = nil,
                busy: Bool? = nil, shorter: [String]? = nil, details: [CardRow]? = nil,
                parts: [BadgePart]? = nil, menu: CardMenu? = nil, rings: [BadgeRing]? = nil)
    {
        self.text = text
        self.tone = tone
        self.icon = icon
        self.fill = fill.map { min(max($0, 0), 1) }
        self.busy = busy
        self.shorter = shorter
        self.details = details.flatMap { $0.isEmpty ? nil : $0 }
        self.parts = parts.flatMap { $0.isEmpty ? nil : Array($0.prefix(Self.partsKept)) }
        self.menu = menu
        self.rings = rings.flatMap { $0.isEmpty ? nil : Array($0.prefix(Self.ringsKept)) }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            text: try c.decode(String.self, forKey: .text),
            tone: try c.decodeIfPresent(CardTone.self, forKey: .tone),
            icon: try c.decodeIfPresent(BarIcon.self, forKey: .icon),
            fill: try c.decodeIfPresent(Double.self, forKey: .fill),
            busy: try c.decodeIfPresent(Bool.self, forKey: .busy),
            shorter: try c.decodeIfPresent([String].self, forKey: .shorter),
            details: try c.decodeIfPresent([CardRow].self, forKey: .details),
            parts: try c.decodeIfPresent([BadgePart].self, forKey: .parts),
            menu: try c.decodeIfPresent(CardMenu.self, forKey: .menu),
            // Lenient: rings that do not read cost the rings, not the badge.
            rings: (try? c.decodeIfPresent([BadgeRing].self, forKey: .rings)) ?? nil
        )
    }

    /// The forms to show, longest first: the text, then its shorter ones.
    public var forms: [String] { [text] + (shorter ?? []).filter { !$0.isEmpty } }
}

/// One ring of a badge drawn as rings (the release after 0.9.55): an
/// account's week as the `outer` ring and its 5 hours as the `inner`, each
/// filled to its share in its tone — none, an empty grey ring: not known —
/// around `text`, one or two characters; `help` said on hover, the full name;
/// `selected` outlined in blue and breathing softly — the chat's own — and
/// its `note` after the rings, «71%» or «до 04:10».
public struct BadgeRing: Codable, Equatable, Sendable {
    public var text: String
    public var help: String?
    public var outer: Double?
    public var outerTone: CardTone?
    public var inner: Double?
    public var innerTone: CardTone?
    public var selected: Bool?
    public var note: String?

    enum CodingKeys: String, CodingKey, CaseIterable { case text, help, outer, outerTone, inner, innerTone, selected, note }

    public init(text: String, help: String? = nil, outer: Double? = nil, outerTone: CardTone? = nil, inner: Double? = nil,
                innerTone: CardTone? = nil, selected: Bool? = nil, note: String? = nil)
    {
        self.text = String(text.prefix(2))
        self.help = help
        self.outer = outer.map { min(max($0, 0), 1) }
        self.outerTone = outerTone
        self.inner = inner.map { min(max($0, 0), 1) }
        self.innerTone = innerTone
        self.selected = selected
        self.note = note
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            text: try c.decode(String.self, forKey: .text),
            help: try c.decodeIfPresent(String.self, forKey: .help),
            outer: (try? c.decodeIfPresent(Double.self, forKey: .outer)) ?? nil,
            // A tone this build does not know is no tone.
            outerTone: (try? c.decodeIfPresent(CardTone.self, forKey: .outerTone)) ?? nil,
            inner: (try? c.decodeIfPresent(Double.self, forKey: .inner)) ?? nil,
            innerTone: (try? c.decodeIfPresent(CardTone.self, forKey: .innerTone)) ?? nil,
            selected: try c.decodeIfPresent(Bool.self, forKey: .selected),
            note: try c.decodeIfPresent(String.self, forKey: .note)
        )
    }
}

/// One part of a badge drawn as a capsule of parts: a number with its sign,
/// tinted by its tone; `quiet` — a zero — drawn faint, so that the three
/// stay where they are and none is read as there.
public struct BadgePart: Codable, Equatable, Sendable {
    public var text: String
    public var tone: CardTone?
    public var icon: BarIcon?
    /// Something is going on: a ✻ turns before the text, as a busy badge's.
    public var busy: Bool?
    public var quiet: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable { case text, tone, icon, busy, quiet }

    public init(text: String, tone: CardTone? = nil, icon: BarIcon? = nil, busy: Bool? = nil, quiet: Bool? = nil) {
        self.text = text
        self.tone = tone
        self.icon = icon
        self.busy = busy
        self.quiet = quiet
    }
}

/// A small button: an icon, a label or both. Pressing it sends a `press`
/// event with its `id`; with `options` it opens them as a menu instead, and
/// choosing sends `choose`.
public struct BarButton: Codable, Equatable, Sendable {
    public var id: String
    public var icon: BarIcon?
    public var label: String?
    public var options: [MenuOption]?
    public var note: String?

    enum CodingKeys: String, CodingKey, CaseIterable { case id, icon, label, options, note }

    public init(id: String, icon: BarIcon? = nil, label: String? = nil, options: [MenuOption]? = nil,
                note: String? = nil)
    {
        self.id = id
        self.icon = icon
        self.label = label
        self.options = options
        self.note = note
    }
}

/// One thing on a bar, left to right; what follows a `spacer` sits at the
/// right edge.
public enum BarItem: Equatable, Sendable {
    case title(BarTitle)
    case tag(String)
    case badge(BarBadge)
    case menu(CardMenu)
    case button(BarButton)
    case spacer
    /// A sign in a small tinted square (0.9.52): what kind
    /// of thing the line is about — `✳`, `◎`.
    case mark(BarTitle)
    /// Small text, dimmed or in its tone (0.9.52): «· этот
    /// чат» beside a title, «сброс пт 04:00» at the right.
    case note(BarTitle)
    /// An item this build does not understand: skipped when drawn.
    case unsupported(kind: String)

    public enum Kind: String, Sendable, CaseIterable { case title, tag, badge, menu, button, spacer, mark, note }
}

extension BarItem: Codable {
    /// Every item is an object with exactly one key naming it, like a row.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: AnyCodingKey.self)
        guard container.allKeys.count == 1, let key = container.allKeys.first else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "a bar item must have exactly one key naming it, e.g. {\"tag\": \"…\"}"))
        }
        switch Kind(rawValue: key.stringValue) {
        case .title?: self = .title(try container.decode(BarTitle.self, forKey: key))
        case .tag?: self = .tag(try container.decode(String.self, forKey: key))
        case .badge?: self = .badge(try container.decode(BarBadge.self, forKey: key))
        case .menu?: self = .menu(try container.decode(CardMenu.self, forKey: key))
        case .button?: self = .button(try container.decode(BarButton.self, forKey: key))
        case .spacer?: self = .spacer
        case .mark?: self = .mark(try container.decode(BarTitle.self, forKey: key))
        case .note?: self = .note(try container.decode(BarTitle.self, forKey: key))
        case nil: self = .unsupported(kind: key.stringValue)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: AnyCodingKey.self)
        switch self {
        case .title(let value): try container.encode(value, forKey: AnyCodingKey("title"))
        case .tag(let value): try container.encode(value, forKey: AnyCodingKey("tag"))
        case .badge(let value): try container.encode(value, forKey: AnyCodingKey("badge"))
        case .menu(let value): try container.encode(value, forKey: AnyCodingKey("menu"))
        case .button(let value): try container.encode(value, forKey: AnyCodingKey("button"))
        case .spacer: try container.encode(true, forKey: AnyCodingKey("spacer"))
        case .mark(let value): try container.encode(value, forKey: AnyCodingKey("mark"))
        case .note(let value): try container.encode(value, forKey: AnyCodingKey("note"))
        case .unsupported(let kind): try container.encode(true, forKey: AnyCodingKey(kind))
        }
    }
}

/// A line of small things across the card: a title with menus and buttons, or
/// a row of badges (resident plugins only).
public struct BarRow: Codable, Equatable, Sendable {
    public var id: String
    public var items: [BarItem]
    /// A thin line over it, from what comes before (0.9.47): one of
    /// several like groups — an account's heading in a list of accounts.
    public var divider: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable { case id, items, divider }

    public init(id: String, items: [BarItem], divider: Bool? = nil) {
        self.id = id
        self.items = items
        self.divider = divider
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), items: try c.decode([BarItem].self, forKey: .items),
                  divider: try? c.decodeIfPresent(Bool.self, forKey: .divider))
    }
}
