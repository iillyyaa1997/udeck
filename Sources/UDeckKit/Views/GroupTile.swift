import SwiftUI
import UDeckCore

/// A `group` row: its rows on a tile of their own — a faint ground and
/// rounded corners; tinted blue when it is the place's own (`accent`). One of
/// several like things: an account and its limits (12-05, the operator's
/// «1» of the page of tiles).
struct GroupTile: View {
    let group: CardGroup
    let theme: DeckTheme
    let draw: ([CardRow]) -> AnyView

    var body: some View {
        draw(group.rows)
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 13).fill(ground))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(edge, lineWidth: 1))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(group.accent == true ? "row.group.accent" : "row.group")
    }

    private var ground: AnyShapeStyle {
        guard group.accent == true else { return AnyShapeStyle(theme.text.opacity(0.03)) }
        return AnyShapeStyle(LinearGradient(colors: [Self.blue.opacity(0.12), Self.blue.opacity(0.04)],
                                            startPoint: .top, endPoint: .bottom))
    }

    private var edge: Color { group.accent == true ? Self.blue.opacity(0.35) : theme.text.opacity(0.06) }

    static let blue = Color(red: 0x2F / 255, green: 0x6F / 255, blue: 0xDB / 255)
}

/// A `note` row: a short line of small text in its tone — dimmed without one
/// — with a dot of the tone before it.
struct NoteRow: View {
    let note: CardNote
    let theme: DeckTheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if note.dot == true {
                Circle().fill(color).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 }
            }
            Text(note.text).font(theme.smallFont).foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("row.note")
    }

    private var color: Color { note.tone.map { SoftTones.color($0, theme) } ?? theme.muted }
}

/// A meter on one line, in the card's own text: the label, a thin bar, and
/// the caption lined up on the right — a list of like measures, as an
/// account's limits (12-04: «Очень не красиво» of mono captions over the
/// bars). Its tones are soft: green, yellow, red (12-05, the page of tiles).
/// One full and `crit` is spent: an empty track tinted the tone, the caption
/// in it.
struct InlineMeter: View {
    let meter: MeterRow
    let theme: DeckTheme

    private var spent: Bool { meter.value >= 1 && meter.state == .crit }

    var body: some View {
        HStack(spacing: 8) {
            if let label = meter.label {
                Text(label).font(theme.smallFont).foregroundStyle(theme.muted).lineLimit(1)
                    .frame(width: 56, alignment: .leading)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(spent ? SoftTones.crit.opacity(0.2) : theme.text.opacity(0.12))
                    if !spent {
                        Capsule()
                            .fill(SoftTones.fill(meter.state))
                            .frame(width: max(0, geometry.size.width * meter.value))
                    }
                }
            }
            .frame(height: 4)
            if let caption = meter.caption {
                Text(caption).font(theme.smallFont.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(spent ? SoftTones.critText : theme.text).lineLimit(1)
                    .frame(minWidth: 34, alignment: .trailing)
            }
        }
        .frame(height: 18)
        .accessibilityElement(children: .combine)
    }
}

/// The soft tones of the tiles' figures (12-05): a fill from darker to
/// lighter, and the lighter one for words.
enum SoftTones {
    static let ok = (Color(red: 0x3F / 255, green: 0xB2 / 255, blue: 0x7F / 255), Color(red: 0x5F / 255, green: 0xD3 / 255, blue: 0x9A / 255))
    static let warn = (Color(red: 0xE0 / 255, green: 0xA2 / 255, blue: 0x3C / 255), Color(red: 0xF2 / 255, green: 0xC1 / 255, blue: 0x5C / 255))
    static let critPair = (Color(red: 0xE0 / 255, green: 0x60 / 255, blue: 0x5A / 255), Color(red: 0xF0 / 255, green: 0x8A / 255, blue: 0x7E / 255))
    static var crit: Color { critPair.0 }
    static var critText: Color { critPair.1 }

    static func fill(_ state: CardState?) -> LinearGradient {
        let pair = switch state {
        case .warn?: warn
        case .crit?: critPair
        default: ok
        }
        return LinearGradient(colors: [pair.0, pair.1], startPoint: .leading, endPoint: .trailing)
    }

    /// A tone's colour for small words and marks: soft on a dark panel, the
    /// palette's deeper one on a light panel — the soft ones are pale on white
    /// (12-07, the context's window in the light lab: «Места хватает» and «Тёплый»
    /// hard to read).
    static func color(_ tone: CardTone, _ theme: DeckTheme) -> Color {
        if theme.colorScheme == .light {
            return switch tone {
            case .ok, .run: theme.ok
            case .warn: theme.warn
            case .crit: theme.crit
            case .wait: Color(red: 0xB0 / 255, green: 0x4A / 255, blue: 0x2A / 255)
            case .info: theme.accent
            case .idle: theme.dim
            }
        }
        return switch tone {
        case .ok, .run: ok.1
        case .warn: warn.1
        case .crit: critPair.1
        case .wait: Color(red: 0xF0 / 255, green: 0xA0 / 255, blue: 0x7E / 255)
        case .info: Color(red: 0x9C / 255, green: 0xC0 / 255, blue: 0xFF / 255)
        case .idle: theme.dim
        }
    }
}
