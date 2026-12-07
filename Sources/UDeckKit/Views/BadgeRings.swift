import SwiftUI
import UDeckPluginFormat

/// A badge drawn as rings (task 40, page 31 «1»): an account each — its week
/// the outer ring, its 5 hours the inner, filled to the share in its tone,
/// its letter in them, its full name on hover; one not known two empty grey
/// rings; the chat's own outlined in blue and breathing softly (still with
/// Reduce Motion), its note after the rings in the badge's tone. Read aloud
/// as the badge's text.
struct BadgeRings: View {
    let badge: BarBadge
    let rings: [BadgeRing]
    let theme: DeckTheme

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(rings.enumerated()), id: \.offset) { _, ring in
                RingMark(ring: ring, theme: theme, size: size)
                    .help(ring.help ?? ring.text)
            }
            if let note = rings.first(where: { $0.selected == true })?.note, !note.isEmpty {
                Text(note)
                    .font(theme.smallFont.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(badge.tone.map { RingMark.color($0, theme) } ?? theme.text)
                    .padding(.leading, 2)
            }
        }
        .padding(.leading, 4).padding(.trailing, 9).padding(.vertical, 2)
        .background(Capsule().fill(theme.subtleFill))
        .overlay(Capsule().strokeBorder(theme.line.opacity(0.7)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(badge.text)
    }

    /// About 24 points, the letter at about 9 in it (12-07: at 18 and 6.5 the
    /// letter could not be read, and it is what tells the accounts apart).
    private var size: CGFloat { max(24, theme.textSize + 10) }
}

/// One account's rings.
struct RingMark: View {
    let ring: BadgeRing
    let theme: DeckTheme
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var breathing = false

    var body: some View {
        let width = size * 0.075
        ZStack {
            if ring.selected == true {
                Circle()
                    .strokeBorder(Self.blue(theme), lineWidth: max(1, size * 0.055))
                    .opacity(still ? 1 : (breathing ? 1 : 0.5))
                    .animation(still ? nil : .easeInOut(duration: 1.3).repeatForever(autoreverses: true), value: breathing)
            }
            arc(ring.outer, ring.outerTone, diameter: size * 0.8, width: width)
            arc(ring.inner, ring.innerTone, diameter: size * 0.56, width: width)
            Text(ring.text)
                .font(.system(size: size * (ring.text.count > 1 ? 0.3 : 0.375), weight: .semibold))
                .foregroundStyle(theme.text.opacity(0.85))
                .lineLimit(1).fixedSize()
        }
        .frame(width: size, height: size)
        .onAppear { if !still { breathing = true } }
        .accessibilityLabel(ring.help ?? ring.text)
    }

    private func arc(_ value: Double?, _ tone: CardTone?, diameter: CGFloat, width: CGFloat) -> some View {
        ZStack {
            Circle().stroke(theme.line.opacity(value == nil ? 0.9 : 1.2), lineWidth: width)
            if let value {
                Circle()
                    // A sliver even at nothing used, as the page drew it: the ring is seen to be one.
                    .trim(from: 0, to: max(value, 0.005))
                    .stroke(tone.map { Self.color($0, theme) } ?? Self.blue(theme), style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// The rings' blue, yellow and red: as page 31 drew them on a dark panel,
    /// the palette's deeper ones on a light one.
    static func color(_ tone: CardTone, _ theme: DeckTheme) -> Color {
        let dark = theme.colorScheme == .dark
        switch tone {
        case .warn, .wait: return dark ? Color(red: 0xF0 / 255, green: 0xA8 / 255, blue: 0x3A / 255) : theme.warn
        case .crit: return dark ? Color(red: 0xEC / 255, green: 0x5B / 255, blue: 0x5B / 255) : theme.crit
        case .ok, .run: return theme.ok
        case .idle: return theme.dim
        case .info: return blue(theme)
        }
    }

    static func blue(_ theme: DeckTheme) -> Color {
        theme.colorScheme == .dark ? Color(red: 0x4B / 255, green: 0x8F / 255, blue: 0xF5 / 255) : theme.accent
    }
}
