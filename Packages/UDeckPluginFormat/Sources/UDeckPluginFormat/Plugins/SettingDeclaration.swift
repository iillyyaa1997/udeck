#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A value a plugin setting can hold.
///
/// Deliberately small. A plugin that needs richer configuration should read a
/// file of its own; the point of declared settings is that the host can render
/// a real settings screen for them without the plugin shipping any UI.
public enum SettingValue: Equatable, Sendable {
    case bool(Bool)
    case int(Int)
    case string(String)

    /// How the value reaches the plugin: as JSON, in an environment variable.
    /// JSON rather than a bare string so that a plugin can tell `false` from
    /// `"false"` and `12` from `"12"` without guessing.
    public var jsonLiteral: String {
        switch self {
        case .bool(let value): value ? "true" : "false"
        case .int(let value): String(value)
        case .string(let value):
            String(data: (try? JSONEncoder().encode(value)) ?? Data("\"\"".utf8), encoding: .utf8) ?? "\"\""
        }
    }

    public var typeName: String {
        switch self {
        case .bool: "bool"
        case .int: "int"
        case .string: "string"
        }
    }
}

extension SettingValue: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) { self = .bool(value); return }
        if let value = try? container.decode(Int.self) { self = .int(value); return }
        if let value = try? container.decode(String.self) { self = .string(value); return }
        throw DecodingError.dataCorrupted(
            .init(codingPath: decoder.codingPath,
                  debugDescription: "a setting value must be a boolean, an integer or a string")
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        }
    }
}

/// A setting a resident plugin fills itself (the release after 0.9.55): one
/// short text for each thing it found — an account's letter — that Settings
/// shows as a line each, under `section` in the group `group`: the thing's
/// `text` and a field `label`led, at most `max` characters, `placeholder`
/// while empty. Printed as `{"list": {…}}` whenever its things change; an
/// older uDeck leaves the line alone. What the person writes is kept as the
/// plugin's setting `<key>.<id>` and told it in `settings` events — one is
/// sent as the list comes. Lenient: an item with no `id` or `text` is left
/// out, and past `itemsKept` the rest.
public struct SettingList: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var id: String
        public var text: String
        public var placeholder: String?

        enum CodingKeys: String, CodingKey, CaseIterable { case id, text, placeholder }

        public init(id: String, text: String, placeholder: String? = nil) {
            self.id = id
            self.text = text
            self.placeholder = placeholder
        }
    }

    public var key: String
    public var label: String
    public var section: String?
    public var group: String?
    public var help: String?
    public var max: Int?
    public var items: [Item]

    public static let itemsKept = 50
    /// The longest a text is when `max` says none, and the most it may say.
    public static let longest = 200

    enum CodingKeys: String, CodingKey, CaseIterable { case key, label, section, group, help, max, items }

    public init(key: String, label: String, section: String? = nil, group: String? = nil, help: String? = nil,
                max: Int? = nil, items: [Item])
    {
        self.key = key
        self.label = label
        self.section = section
        self.group = group
        self.help = help
        self.max = max.map { Swift.min(Swift.max($0, 1), Self.longest) }
        var seen = Set<String>()
        self.items = Array(items.filter { !$0.id.isEmpty && !$0.text.isEmpty && seen.insert($0.id).inserted }.prefix(Self.itemsKept))
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        struct Loose: Decodable { var id: String?; var text: String?; var placeholder: String? }
        let loose = (try? c.decodeIfPresent([Loose].self, forKey: .items)) ?? nil
        self.init(
            key: try c.decode(String.self, forKey: .key),
            label: try c.decode(String.self, forKey: .label),
            section: try c.decodeIfPresent(String.self, forKey: .section),
            group: try c.decodeIfPresent(String.self, forKey: .group),
            help: try c.decodeIfPresent(String.self, forKey: .help),
            max: (try? c.decodeIfPresent(Int.self, forKey: .max)) ?? nil,
            items: (loose ?? []).compactMap { item in
                guard let id = item.id, let text = item.text else { return nil }
                return Item(id: id, text: text, placeholder: item.placeholder)
            }
        )
    }

    /// Why it cannot be shown, if it cannot: its key is a setting's key.
    public var problem: String? {
        if !SettingDeclaration.isKey(key) { return "key must be lowercase letters, digits and underscores" }
        if Blank.isBlank(label) { return "label must not be blank" }
        return nil
    }

    /// The setting an item's text is kept as.
    public func settingKey(_ item: Item) -> String { key + "." + item.id }

    /// What is written, cut to what it may be.
    public func fitted(_ text: String) -> String { String(text.prefix(max ?? Self.longest)) }
}

/// One choice in an `enum` setting.
public struct SettingOption: Codable, Equatable, Sendable {
    public var value: String
    public var label: String

    enum CodingKeys: String, CodingKey, CaseIterable { case value, label }

    public init(value: String, label: String) {
        self.value = value
        self.label = label
    }
}

/// A group of a plugin's settings, shown as a tab of its own in Settings
/// (uDeck 0.9.32). With `preview`, the plugin — a resident one, running — is
/// asked for a card that shows what the group's settings do, and uDeck draws
/// it beside them as they change (`ResidentEvent.preview`).
public struct SettingGroup: Codable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var preview: Bool?

    /// The most groups a plugin has: tabs past these would not fit.
    public static let limit = 8

    enum CodingKeys: String, CodingKey, CaseIterable { case id, label, preview }

    public init(id: String, label: String, preview: Bool? = nil) {
        self.id = id
        self.label = label
        self.preview = preview
    }

    /// Whether uDeck asks the plugin for a card for this group.
    public var hasPreview: Bool { preview == true }

    /// Why this group cannot be shown, if it cannot.
    public var problem: String? {
        if !SettingDeclaration.isKey(id) { return "id must be lowercase letters, digits and underscores" }
        if Blank.isBlank(label) { return "label must not be blank" }
        return nil
    }
}

/// A setting a plugin declares so the host can render it.
public struct SettingDeclaration: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case bool
        case int
        case string
        case enumeration = "enum"
        /// A colour for the dark panel and the light one, as a `CardLook`
        /// takes it: `"#1d2027 #f5f6f8"`, or `""` for none (the release
        /// after 0.9.38).
        case color
    }

    public var key: String
    public var type: Kind
    public var label: String
    public var help: String?
    public var defaultValue: SettingValue
    public var minimum: Int?
    public var maximum: Int?
    public var options: [SettingOption]?
    /// The group the setting is shown in — one the manifest's
    /// `settingGroups` declares (uDeck 0.9.32); none, the first, unnamed one.
    public var group: String?
    /// A heading the setting starts under within its group, said once for the
    /// settings that follow it (0.9.32).
    public var section: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case key, type, label, help
        case defaultValue = "default"
        case minimum = "min"
        case maximum = "max"
        case options
        case group, section
    }

    public init(
        key: String,
        type: Kind,
        label: String,
        help: String? = nil,
        defaultValue: SettingValue,
        minimum: Int? = nil,
        maximum: Int? = nil,
        options: [SettingOption]? = nil,
        group: String? = nil,
        section: String? = nil
    ) {
        self.key = key
        self.type = type
        self.label = label
        self.help = help
        self.defaultValue = defaultValue
        self.minimum = minimum
        self.maximum = maximum
        self.options = options
        self.group = group
        self.section = section
    }

    /// Why this declaration cannot be rendered, if it cannot.
    public var problem: String? {
        if !Self.isKey(key) {
            return "key must be lowercase letters, digits and underscores"
        }
        if Blank.isBlank(label) {
            return "label must not be blank"
        }
        switch (type, defaultValue) {
        case (.bool, .bool), (.int, .int), (.string, .string):
            break
        case (.color, .string(let value)):
            if !value.isEmpty, LookColor(value) == nil {
                return "the default \"\(value)\" is not a colour: \"#rrggbb\", \"#rrggbb #rrggbb\" (dark, light) or \"\""
            }
        case (.enumeration, .string(let value)):
            guard let options, !options.isEmpty else {
                return "an enum setting must list its options"
            }
            guard options.contains(where: { $0.value == value }) else {
                return "the default \"\(value)\" is not one of the declared options"
            }
        default:
            return "declared type is \(type.rawValue) but the default is a \(defaultValue.typeName)"
        }
        if let minimum, let maximum, minimum > maximum {
            return "min (\(minimum)) is greater than max (\(maximum))"
        }
        if case .int(let value) = defaultValue {
            if let minimum, value < minimum { return "the default \(value) is below min \(minimum)" }
            if let maximum, value > maximum { return "the default \(value) is above max \(maximum)" }
        }
        return nil
    }

    /// `^[a-z0-9][a-z0-9_]*$`, byte by byte: a lowercase ASCII letter or a
    /// digit, then any number of those and `_`. The key becomes an environment
    /// variable's name, so nothing outside ASCII — and no line break at the
    /// end, which a regular expression's `$` might let through — belongs in it.
    static func isKey(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard let first = bytes.first, ASCII.isLowercaseLetterOrDigit(first) else { return false }
        return bytes.dropFirst().allSatisfy { ASCII.isLowercaseLetterOrDigit($0) || $0 == UInt8(ascii: "_") }
    }

    /// How wide an `int` setting's range is allowed to be when the manifest
    /// gives only one end of it.
    public static let defaultIntegerSpan = 1000

    /// A range that is always legal, whatever the manifest declared.
    ///
    /// The bounds are a plugin author's, so they cannot be assumed to be
    /// ordered or even both present. A `min` with no `max` used to produce a
    /// reversed range, and a reversed range is a fatal error in SwiftUI's
    /// `Stepper` rather than an empty one — a valid manifest could crash the
    /// settings screen.
    public var editingRange: ClosedRange<Int> {
        let lower = minimum ?? 0
        // Saturating, not wrapping and not trapping. A declared minimum of
        // `Int.max` with no maximum is a legal manifest — nothing rejects it —
        // and adding the span to it overflowed, which is a trap in Swift and
        // took the settings window with it the moment the plugin was expanded.
        let upper: Int
        if let maximum {
            upper = maximum
        } else {
            let (sum, overflowed) = lower.addingReportingOverflow(Self.defaultIntegerSpan)
            upper = overflowed ? Int.max : sum
        }
        return lower ... max(lower, upper)
    }

    /// Brings a stored value back into the declared range, or falls back to the
    /// default when it cannot. Used when loading a settings file that a previous
    /// version of the plugin wrote against different bounds.
    public func coerce(_ value: SettingValue) -> SettingValue {
        switch (type, value) {
        case (.bool, .bool):
            return value
        case (.int, .int(let raw)):
            var clamped = raw
            if let minimum { clamped = max(clamped, minimum) }
            if let maximum { clamped = min(clamped, maximum) }
            return .int(clamped)
        case (.string, .string):
            return value
        case (.color, .string(let raw)):
            return raw.isEmpty || LookColor(raw) != nil ? value : defaultValue
        case (.enumeration, .string(let raw)):
            guard let options, options.contains(where: { $0.value == raw }) else { return defaultValue }
            return value
        default:
            return defaultValue
        }
    }
}
