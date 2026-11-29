#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// How a card's conversation looks (the release after 0.9.38): its feed and
/// its field. The operator chose (Q202, Q204, Q210): three looks — Читалка,
/// Мессенджер, Аккуратный терминал — and everything about them set in the
/// plugin, uDeck only drawing what it is asked. A card with no `look` is drawn
/// as before, by uDeck's own Look.
///
/// Every field may be left out; a value out of range is brought into it, one
/// uDeck cannot read is dropped — a look never breaks a card.
public struct CardLook: Codable, Equatable, Sendable {
    public enum Style: String, Codable, Sendable, CaseIterable {
        /// The answer as plain text with air between lines, the person's own
        /// messages as soft plates on the right.
        case reader
        /// Bubbles on both sides.
        case messenger
        /// Marks on the left — «›» for the person, «✻» for the answer — the
        /// way a terminal draws a conversation.
        case terminal
    }

    public var style: Style?
    /// Under the feed.
    public var background: LookColor?
    /// Under the field.
    public var field: LookColor?
    /// The person's own messages.
    public var mine: LookColor?
    /// Links, marks and the send button.
    public var accent: LookColor?
    /// The text's size in points, 9 to 28.
    public var size: Double?
    /// Line height as a multiple of the size, 1 to 2.5.
    public var spacing: Double?
    /// The longest line of an answer, in characters, 20 to 240.
    public var width: Int?

    public enum CodingKeys: String, CodingKey, CaseIterable {
        case style, background, field, mine, accent, size, spacing, width
    }

    public init(style: Style? = nil, background: LookColor? = nil, field: LookColor? = nil, mine: LookColor? = nil,
                accent: LookColor? = nil, size: Double? = nil, spacing: Double? = nil, width: Int? = nil)
    {
        self.style = style
        self.background = background
        self.field = field
        self.mine = mine
        self.accent = accent
        self.size = size.map { min(max($0, 9), 28) }
        self.spacing = spacing.map { min(max($0, 1), 2.5) }
        self.width = width.map { min(max($0, 20), 240) }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func color(_ key: CodingKeys) -> LookColor? {
            ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil).flatMap(LookColor.init)
        }
        self.init(style: (try? c.decodeIfPresent(String.self, forKey: .style)).flatMap { $0.flatMap(Style.init) },
                  background: color(.background), field: color(.field), mine: color(.mine), accent: color(.accent),
                  size: (try? c.decodeIfPresent(Double.self, forKey: .size)) ?? nil,
                  spacing: (try? c.decodeIfPresent(Double.self, forKey: .spacing)) ?? nil,
                  width: (try? c.decodeIfPresent(Int.self, forKey: .width)) ?? nil)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(style?.rawValue, forKey: .style)
        try c.encodeIfPresent(background?.text, forKey: .background)
        try c.encodeIfPresent(field?.text, forKey: .field)
        try c.encodeIfPresent(mine?.text, forKey: .mine)
        try c.encodeIfPresent(accent?.text, forKey: .accent)
        try c.encodeIfPresent(size, forKey: .size)
        try c.encodeIfPresent(spacing, forKey: .spacing)
        try c.encodeIfPresent(width, forKey: .width)
    }
}

/// A colour for the dark panel and the light one: `"#1d2027"` for both, or
/// `"#1d2027 #f5f6f8"` — dark, then light. The value of a `color` setting is
/// the same text, so a plugin hands it on as it is.
public struct LookColor: Equatable, Sendable {
    public struct RGB: Equatable, Sendable {
        public var red: Double
        public var green: Double
        public var blue: Double

        /// `#rrggbb`, or nil.
        public init?(_ text: Substring) {
            let hex = text.hasPrefix("#") ? text.dropFirst() : text
            guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
            red = Double((value >> 16) & 0xff) / 255
            green = Double((value >> 8) & 0xff) / 255
            blue = Double(value & 0xff) / 255
        }

        public init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        public var text: String {
            "#" + [red, green, blue].map { channel in
                let byte = String(min(max(Int((channel * 255).rounded()), 0), 255), radix: 16)
                return byte.count == 1 ? "0" + byte : byte
            }.joined()
        }

        /// How light it is to the eye, 0 to 1: what text on it should be.
        public var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
    }

    public var dark: RGB
    public var light: RGB

    public init(dark: RGB, light: RGB) {
        self.dark = dark
        self.light = light
    }

    /// `#rrggbb` or `#rrggbb #rrggbb`; nil for anything else, an empty text
    /// included.
    public init?(_ text: String) {
        let parts = text.split(whereSeparator: { $0 == " " || $0 == "," })
        guard (1...2).contains(parts.count), let dark = RGB(parts[0]),
              let light = parts.count == 2 ? RGB(parts[1]) : dark else { return nil }
        self.init(dark: dark, light: light)
    }

    public var text: String { dark == light ? dark.text : dark.text + " " + light.text }
}
